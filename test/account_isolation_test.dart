// One cloud slot per account, and one set of data per account on the device.
// A mistake here replaces or leaks a real person's memorisation.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hifz_core/hifz_core.dart';
import 'package:jawhar/data/surah_metadata.dart';
import 'package:jawhar/models/bookmark_model.dart';
import 'package:jawhar/providers/audio_provider.dart';
import 'package:jawhar/providers/context_provider.dart';
import 'package:jawhar/providers/daily_session_provider.dart';
import 'package:jawhar/providers/flashcard_provider.dart';
import 'package:jawhar/providers/plan_provider.dart';
import 'package:jawhar/providers/quran_reading_provider.dart';
import 'package:jawhar/providers/session_provider.dart';
import 'package:jawhar/services/auth_service.dart';
import 'package:jawhar/services/cloud_settings.dart';
import 'package:jawhar/services/cloud_sync_service.dart';
import 'package:jawhar/services/device_account.dart';
import 'package:jawhar/services/first_open_flow.dart';
import 'package:jawhar/services/hifz_database_service.dart';
import 'package:jawhar/services/legacy_session_mirror.dart';
import 'package:jawhar/services/local_storage_service.dart';
import 'package:jawhar/services/mushaf_text.dart';
import 'package:jawhar/services/outbox_service.dart';
import 'package:jawhar/services/write_path_store.dart';
import 'package:jawhar/utils/rewaya_switch.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fake_cloud_store.dart';

MemoryProfile _profile(String id) => MemoryProfile(
  id: id,
  name: 'Invented $id',
  createdAt: DateTime(2026, 12, 1),
  startDate: DateTime(2026, 12, 1),
);

PageProgress _page(String profileId, int page, {int reviews = 1}) =>
    PageProgress(
      pageNumber: page,
      profileId: profileId,
      status: PageStatus.memorized,
      reviewCount: reviews,
    );

SessionRecord _session(String id, String profileId) => SessionRecord(
  id: id,
  profileId: profileId,
  date: DateTime(2026, 12, 20),
  durationMinutes: 20,
);

Bookmark _bookmark(String id, {DateTime? edited}) => Bookmark(
  id: id,
  type: BookmarkType.page,
  pageNumber: 5,
  surahName: 'Al-Baqarah',
  createdAt: DateTime(2026, 12, 1),
  updatedAt: edited,
);

class _Auth extends ChangeNotifier implements AuthService {
  @override
  String? uid;

  @override
  bool get isSignedIn => uid != null;

  void change(String? value) {
    uid = value;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Remembers which rewaya the reciter was asked to recite.
class _Audio extends ChangeNotifier implements AudioProvider {
  int rewaya = rewayaHafs;

  @override
  void useRewaya(int rewaya, {required bool isArabic}) => this.rewaya = rewaya;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Preferences as on Windows and Linux: a write that fails changes the values
/// in memory, returns false and does not throw.
class _Prefs implements SharedPreferences {
  final SharedPreferences _real;
  String? refused;

  /// Runs while the write of a key is waiting for the disk.
  Future<void> Function(String key)? duringWrite;

  _Prefs(this._real);

  Future<bool> _write(String key, Future<bool> write) async {
    await write;
    await duringWrite?.call(key);
    return key != refused;
  }

  @override
  Future<bool> setString(String key, String value) =>
      _write(key, _real.setString(key, value));
  @override
  Future<bool> setBool(String key, bool value) =>
      _write(key, _real.setBool(key, value));
  @override
  Future<bool> setInt(String key, int value) =>
      _write(key, _real.setInt(key, value));
  @override
  Future<bool> setDouble(String key, double value) =>
      _write(key, _real.setDouble(key, value));
  @override
  Future<bool> setStringList(String key, List<String> value) =>
      _write(key, _real.setStringList(key, value));
  @override
  Future<bool> remove(String key) => _write(key, _real.remove(key));
  @override
  Set<String> getKeys() => _real.getKeys();
  @override
  Object? get(String key) => _real.get(key);
  @override
  bool? getBool(String key) => _real.getBool(key);
  @override
  int? getInt(String key) => _real.getInt(key);
  @override
  double? getDouble(String key) => _real.getDouble(key);
  @override
  String? getString(String key) => _real.getString(key);
  @override
  List<String>? getStringList(String key) => _real.getStringList(key);
  @override
  bool containsKey(String key) => _real.containsKey(key);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory tempDir;
  late _Prefs prefs;
  late HifzDatabaseService db;
  late DeviceAccount account;
  late FakeCloudStore cloud;
  late CloudSyncService sync;
  late _Auth auth;

  /// Starts the app on what the device has stored.
  Future<void> start() async {
    db = HifzDatabaseService();
    account = DeviceAccount(prefs, db);
    await account.open();
    sync = CloudSyncService(db, account, prefs, store: cloud);
    account.follow(auth, () => auth.uid);
  }

  Future<void> stop() async {
    sync.dispose();
    account.dispose();
    await db.close();
  }

  Future<void> signIn(String uid) async {
    auth.change(uid);
    account.noteSignIn(uid);
    await sync.performInitialSync(uid);
  }

  Set<String> bookmarkIds() => {
    for (final b in Bookmark.decodeList(prefs.getString('bookmarks'))) b.id,
  };

  Future<void> saveBookmarks(List<Bookmark> bookmarks) =>
      prefs.setString('bookmarks', Bookmark.encodeList(bookmarks));

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = Directory.systemTemp.createTempSync('account_isolation_test_');
    await databaseFactory.setDatabasesPath(tempDir.path);
    SharedPreferences.setMockInitialValues({});
    prefs = _Prefs(await SharedPreferences.getInstance());
    cloud = FakeCloudStore();
    auth = _Auth();
    await start();
  });

  tearDown(() async {
    MushafText.select(rewayaHafs);
    await stop();
    tempDir.deleteSync(recursive: true);
  });

  test('a second profile never reaches the first one\'s cloud data', () async {
    await db.createProfile(_profile('first'));
    await db.savePageProgress(_page('first', 582, reviews: 9));
    await signIn('a');
    expect(cloud.docs['users/a']!['id'], 'first');
    final before = cloud.contentOf('a');

    // Used and edited while it is the active profile, on the same page.
    final second = _profile('second');
    await db.createProfile(second);
    await db.savePageProgress(_page('second', 582));
    await sync.syncProfile('a', second);
    await sync.syncProgress('a', _page('second', 582));
    await sync.syncStreak('a', 'second', const StreakData(totalActiveDays: 1));
    await sync.syncSession('a', _session('s2', 'second'));
    await sync.syncPlan(
      'a',
      DailyPlan(
        id: 'p2',
        profileId: 'second',
        date: DateTime(2026, 12, 22),
        sabaqPage: 582,
      ),
    );
    expect(cloud.contentOf('a'), before);

    await sync.syncAll('a');
    // Also after a restart, and through the merge of a new sign-in.
    await stop();
    await start();
    await sync.syncProgress('a', _page('second', 582));
    await signIn('a');

    expect(cloud.contentOf('a'), isNot(contains('second')));
    expect(cloud.docs['users/a/progress/582']!['reviewCount'], 9);
    expect((await db.getActiveProfile())!.id, 'second');
    expect((await db.getAllPageProgress('second')).keys, [582]);
    expect(sync.slotOwner('a'), 'first');
  });

  test('account A, then B, then A again: nothing crosses and nothing is lost',
      () async {
    final outbox = OutboxService(db, holds: account.holds);
    final storage = LocalStorageService(prefs);
    final reading = QuranReadingProvider(storage: storage);
    final audio = _Audio();
    final stored = StoredRewaya(
      changed: sync.localDataChanged,
      storage: storage,
      audio: audio,
      reading: reading,
      isArabic: () => false,
    );
    addTearDown(() {
      stored.dispose();
      reading.dispose();
    });
    // A refusal is for this install, whoever uses it.
    await prefs.setBool('usage_counts_opt_out', true);
    // Made before any account: it belongs to the first one that signs in.
    await db.createProfile(_profile('profile-of-a'));
    await db.savePageProgress(_page('profile-of-a', 10));
    await saveBookmarks([_bookmark('a-1')]);
    await signIn('a');
    expect(cloud.contentOf('a'), contains('a-1'));

    // Made after A signed out: it still belongs to A.
    auth.change(null);
    await saveBookmarks([_bookmark('a-1'), _bookmark('a-2')]);
    await prefs.setInt('last_read_page', 77);
    unawaited(applyRewaya(audio, reading, rewayaWarsh, isArabic: false));
    await outbox.saveSessionRecordAndEnqueue(
      _session('11111111-1111-4111-8111-111111111111', 'profile-of-a'),
      SessionFact(
        id: '11111111-1111-4111-8111-111111111111',
        coreVersion: hifzCoreVersion,
        profileId: 'profile-of-a',
        date: '2026-12-20',
        tzOffsetMinutes: 0,
        durationMinutes: 20,
        repCount: 0,
        sabaq: const SabaqOutcome(completed: true, page: 10),
        sabqi: const PhaseOutcome(completed: false),
        manzil: const PhaseOutcome(completed: false),
        planId: PlanIdentity.idFor('profile-of-a', '2026-12-20'),
        planRevision: 0,
        planOrigin: PlanOrigin.client,
        recordedAtUtc: DateTime.utc(2026, 12, 20),
      ),
    );
    final cloudOfA = cloud.contentOf('a');

    await signIn('b');
    expect(bookmarkIds(), isEmpty);
    expect(prefs.getInt('last_read_page'), isNull);
    expect(reading.selectedRewaya, rewayaHafs);
    expect(audio.rewaya, rewayaHafs);
    expect(prefs.getBool('usage_counts_opt_out'), isTrue);
    expect(prefs.getInt('user_rewaya'), isNull);
    expect(await db.getAllProfiles(), isEmpty);
    // What a drain does first for B.
    expect(await outbox.adoptOrphanRows('b'), 0);
    expect(await outbox.enqueueBackfillForUid('b'), 0);
    await db.createProfile(_profile('profile-of-b'));
    await db.savePageProgress(_page('profile-of-b', 10));
    await saveBookmarks([_bookmark('b-1')]);
    await sync.syncAll('b');
    expect(cloud.contentOf('b'), contains('b-1'));
    expect(cloud.contentOf('b'), isNot(contains('a-')));
    expect(cloud.contentOf('b'), isNot(contains('profile-of-a')));
    expect(cloud.contentOf('a'), cloudOfA);

    auth.change(null);
    await signIn('a');
    expect(bookmarkIds(), {'a-1', 'a-2'});
    expect(prefs.getInt('last_read_page'), 77);
    expect(prefs.getInt('user_rewaya'), 2);
    expect(reading.selectedRewaya, rewayaWarsh);
    expect(audio.rewaya, rewayaWarsh);
    expect((await db.getActiveProfile())!.id, 'profile-of-a');
    expect((await db.getAllPageProgress('profile-of-a')).keys, [10]);
    expect(await outbox.adoptOrphanRows('a'), 1);
    expect(cloud.contentOf('a'), isNot(contains('b-1')));
    expect(cloud.contentOf('a'), isNot(contains('profile-of-b')));

    await signIn('b');
    expect(bookmarkIds(), {'b-1'});
    expect((await db.getActiveProfile())!.id, 'profile-of-b');
  });

  test('a switch that was interrupted is finished at the next start', () async {
    await saveBookmarks([_bookmark('a-1')]);
    await signIn('a');
    await signIn('b');
    await saveBookmarks([_bookmark('b-1')]);
    auth.change(null);
    // Stopped right after the owner changed back to A: B's values are still
    // in use, and both copies are stored.
    await prefs.setString(
      'account.aside.b',
      '{"bookmarks":${_quoted(prefs.getString('bookmarks')!)}}',
    );
    final state = prefs.getString('account.state')!;
    expect(state, contains('"owner":"b"'));
    await prefs.setString(
      'account.state',
      state.replaceFirst('"owner":"b"', '"owner":"a","restoring":"a"'),
    );
    await stop();
    await start();

    expect(bookmarkIds(), {'a-1'});
    expect(account.databaseFile, HifzDatabaseService.firstFile);
    await signIn('b');
    expect(bookmarkIds(), {'b-1'});
  });

  test('a sync of A that is still waiting stores nothing in B\'s data',
      () async {
    await saveBookmarks([_bookmark('a-1')]);
    await signIn('a');
    cloud.docs['users/a/progress/3'] = _page('profile-of-a', 3).toMap();
    cloud.docs['users/a'] = _profile('profile-of-a').toMap();

    cloud.before = (call) async {
      if (call != 'readAll users/a/progress') return;
      cloud.before = null;
      auth.change('b');
      await account.claim('b');
    };
    await sync.performInitialSync('a');
    await sync.performInitialSync('b');

    expect(await db.getAllProfiles(), isEmpty);
    expect(await db.getAllPageProgress('profile-of-a'), isEmpty);
    expect(bookmarkIds(), isEmpty);
    expect(cloud.contentOf('b'), isNot(contains('a-1')));
  });

  test('a pull stores the profile last, and a push before the merge is done '
      'runs the merge instead', () async {
    cloud.docs['users/a'] = _profile('there').toMap();
    cloud.docs['users/a/progress/3'] = _page('there', 3).toMap();
    cloud.docs['users/a/meta/streak'] = {'totalActiveDays': 40};
    final starter = _profile('starter');
    await db.createProfile(starter);
    await LocalStorageService(
      prefs,
    ).saveGeneratedStarter(starterFingerprint(starter));

    cloud.failing = 'users/a/plans';
    await signIn('a');
    expect(sync.status, SyncStatus.error);
    expect((await db.getActiveProfile())!.id, 'starter');
    expect(account.isMergePending('a'), isTrue);

    cloud.failing = null;
    cloud.calls.clear();
    await sync.syncProfile('a', starter);

    expect(cloud.docs['users/a']!['id'], 'there');
    expect((await db.getActiveProfile())!.id, 'there');
    expect((await db.getStreak('there')).totalActiveDays, 40);
    expect((await db.getAllPageProgress('there')).keys, [3]);
    expect(account.isMergePending('a'), isFalse);
    final reads = [
      for (final call in cloud.calls)
        if (call.startsWith('read')) call,
    ];
    expect(reads, [
      'read users/a/meta/settings',
      'read users/a',
      'readAll users/a/progress',
      'readAll users/a/sessions',
      'readAll users/a/plans',
      'read users/a/meta/streak',
    ]);
  });

  test('A\'s open plan, session and cards leave with A, and a save that already '
      'began ends in A\'s file', () async {
    final outbox = OutboxService(db, holds: account.holds);
    final plans = PlanProvider(db, auth, sync, outbox: outbox);
    final session = SessionProvider(db, auth, sync, outbox: outbox);
    final cards = FlashcardProvider(db, auth, sync, outbox: outbox);
    final profile = _profile('profile-of-a');
    await db.createProfile(profile);
    await db.saveFlashcard(
      Flashcard(
        id: 'card-of-a',
        type: FlashcardType.nextVerse,
        profileId: profile.id,
        verseKey: '2:5',
        questionData: const {},
        answerData: const {},
        dueDate: DateTime(2026, 12, 1),
      ),
    );
    await signIn('a');
    await plans.loadOrGeneratePlan(profile);
    await cards.loadDueCards(profile.id, generate: false);
    expect(cards.hasCards, isTrue);
    final page = plans.todayPlan!.sabaqPage;
    session
      ..startSession(plans.todayPlan!)
      ..submitAssessment(SelfAssessment.strong)
      ..setActualCoverage([page]);

    // Holds the switch until the first of the saves below is stored, so that
    // it falls in the middle of them.
    final gate = Completer<void>();
    final ready = Completer<void>();
    account.pauseUploads = () {
      if (!ready.isCompleted) ready.complete();
      return gate.future;
    };
    void openGate() {
      if (!gate.isCompleted) gate.complete();
    }

    // What the providers hold in the very step of the switch.
    final seen = <Object?>[];
    final fileOfA = account.databaseFile;
    account.addListener(() {
      if (account.databaseFile == fileOfA || seen.isNotEmpty) return;
      seen.addAll([plans.hasPlan, session.plan, cards.hasCards]);
    });

    auth.change('b');
    final switched = account.claim('b');
    // B's file is open now. Without this wait, the save is over before it is.
    await ready.future;
    outbox.addListener(openGate);
    final saved = session.completeSession();
    final regenerated = plans.regeneratePlan(profile);
    final record = await saved;
    await regenerated;
    await switched;
    await sync.performInitialSync('b');

    expect(seen, [false, null, false]);
    expect(plans.hasPlan, isFalse);
    final fileOfB = await db.database;
    for (final table in [
      'session_history',
      'page_progress',
      'daily_plans',
      'streak_data',
      'flashcards',
      'sync_outbox',
    ]) {
      expect(await fileOfB.query(table), isEmpty, reason: table);
    }
    expect(cloud.contentOf('b'), isNot(contains('profile-of-a')));

    outbox.removeListener(openGate);
    await signIn('a');
    expect((await db.getSessionHistory(profile.id)).single.id, record.id);
    expect((await db.getAllPageProgress(profile.id)).keys, [page]);
    expect((await db.getStreak(profile.id)).totalActiveDays, 1);
    final queued = await (await db.database).query(
      'sync_outbox',
      where: 'entity_id = ?',
      whereArgs: [record.id],
    );
    expect(queued.single['uid'], isNot('b'));

    plans.dispose();
    session.dispose();
    cards.dispose();
  });

  test('A\'s daily session leaves with A, and an action that still waits ends '
      'in A\'s file, uncounted and unsent', () async {
    final outbox = OutboxService(db, holds: account.holds);
    final plans = PlanProvider(db, auth, sync, outbox: outbox);
    final texts = ContextProvider(accountChanged: db.file);
    var started = 0;
    var finished = 0;
    late final DailySessionProvider daily;
    // Asked for before the provider hears of the switch, and run after it.
    Future<void>? ending;
    void askForTheEnd() => ending ??= daily.endSession();
    db.file.addListener(askForTheEnd);
    daily = DailySessionProvider(
      db: db,
      outbox: outbox,
      preferences: () => (languageCode: 'en', riwaya: Riwaya.hafs),
      uid: () => auth.uid,
      mirror: LegacySessionMirror(sync, WritePathStore(prefs)),
      onStarted: () => started++,
      onFinished: () => finished++,
    );
    addTearDown(() {
      daily.dispose();
      texts.dispose();
      plans.dispose();
      outbox.dispose();
    });

    final profile = _profile('profile-of-a');
    await db.createProfile(profile);
    await signIn('a');
    await plans.loadOrGeneratePlan(profile);
    await daily.load(
      TodayInputs(profileId: profile.id, plan: plans.todayPlan),
    );
    await daily.start();
    await daily.contentLoaded;
    await daily.completeStep(SessionStep.understand);
    await daily.countRepetition();
    await daily.completeStep(SessionStep.memorise);
    final id = daily.session!.id;
    texts.setHighlightVerse('2:5');
    final cloudOfA = cloud.contentOf('a');

    // What is held in the very step of the switch.
    final seen = <Object?>[];
    final fileOfA = account.databaseFile;
    account.addListener(() {
      if (account.databaseFile == fileOfA || seen.isNotEmpty) return;
      seen.addAll([daily.session, daily.today, texts.highlightVerseKey]);
    });
    await signIn('b');
    await ending;
    db.file.removeListener(askForTheEnd);

    expect(seen, [null, null, null]);
    expect(daily.session, isNull);
    expect(daily.today, isNull);
    expect(daily.lastFinished, isNull);
    expect((started, finished), (1, 0));
    final fileOfB = await db.database;
    expect(await fileOfB.getVersion(), greaterThanOrEqualTo(9));
    for (final table in ['daily_sessions', 'session_history', 'sync_outbox']) {
      expect(await fileOfB.query(table), isEmpty, reason: table);
    }
    expect(cloud.contentOf('a'), cloudOfA);
    expect(cloud.contentOf('b'), isNot(contains('profile-of-a')));

    await signIn('a');
    expect((await db.getSessionHistory(profile.id)).single.id, id);
    final queued = await (await db.database).query(
      'sync_outbox',
      where: 'entity_id = ?',
      whereArgs: [id],
    );
    expect(queued.single['uid'], isNull);
    await daily.load(
      TodayInputs(profileId: profile.id, plan: plans.todayPlan),
    );
    expect(daily.session, isNull);
    expect(daily.today!.status, isNot(TodayStatus.inProgress));
  });

  test('a switch stops when A\'s values could not be set aside, and keeps what '
      'A edits during the copy', () async {
    await saveBookmarks([_bookmark('a-1')]);
    await signIn('a');
    final cloudOfA = cloud.contentOf('a');

    prefs.refused = 'account.aside.a';
    await signIn('b');
    expect(sync.status, SyncStatus.error);
    expect(account.databaseFile, HifzDatabaseService.firstFile);
    expect(account.readyUid, isNull);
    expect(bookmarkIds(), {'a-1'});
    expect(cloud.contentOf('b'), isNot(contains('a-1')));

    prefs.refused = null;
    prefs.duringWrite = (key) async {
      if (key != 'account.aside.a') return;
      prefs.duringWrite = null;
      await saveBookmarks([_bookmark('a-1'), _bookmark('a-2')]);
    };
    await sync.performInitialSync('b');
    expect(account.readyUid, 'b');
    expect(bookmarkIds(), isEmpty);
    expect(cloud.contentOf('a'), cloudOfA);

    await signIn('a');
    expect(bookmarkIds(), {'a-1', 'a-2'});
  });

  test('facts wait while the first merge is pending and the owner of the slot '
      'is unknown', () async {
    cloud.docs['users/a'] = _profile('there').toMap();
    cloud.failing = 'users/a';
    await signIn('a');
    expect(account.isMergePending('a'), isTrue);
    expect(sync.mayUpload('a'), isFalse);

    // The owner is known now, although the merge still fails later on.
    cloud.failing = 'users/a/plans';
    await sync.performInitialSync('a');
    expect(account.isMergePending('a'), isTrue);
    expect(sync.mayUpload('a'), isTrue);
  });

  test('a bookmark deleted while signed out stays deleted, unless it was '
      'edited elsewhere later', () async {
    await saveBookmarks([
      _bookmark('kept'),
      _bookmark('deleted'),
      _bookmark('edited-later'),
    ]);
    await signIn('a');
    auth.change(null);

    final deletedAt = DateTime(2026, 12, 10);
    await saveBookmarks([_bookmark('kept')]);
    noteDeleted(prefs, 'bookmarks', 'deleted', at: deletedAt);
    noteDeleted(prefs, 'bookmarks', 'edited-later', at: deletedAt);
    cloud.docs['users/a/meta/settings']!['bookmarks'] = Bookmark.encodeList([
      _bookmark('kept'),
      _bookmark('deleted'),
      _bookmark('edited-later', edited: DateTime(2026, 12, 11)),
    ]);

    // The push fails, so the deletions must still count the next time.
    var fail = true;
    cloud.before = (call) async {
      if (fail && call == 'write users/a/meta/settings') {
        throw StateError('offline');
      }
    };
    await signIn('a');
    expect(bookmarkIds(), {'kept', 'edited-later'});
    expect(pendingDeletions(prefs)['bookmarks'], hasLength(2));

    fail = false;
    await signIn('a');
    expect(bookmarkIds(), {'kept', 'edited-later'});
    expect(
      cloud.docs['users/a/meta/settings']!['bookmarks'],
      prefs.getString('bookmarks'),
    );
    expect(pendingDeletions(prefs)['bookmarks'], isEmpty);
  });
}

String _quoted(String text) => '"${text.replaceAll('"', r'\"')}"';
