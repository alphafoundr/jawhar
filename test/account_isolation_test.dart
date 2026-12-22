// One cloud slot per account, and one set of data per account on the device.
// A mistake here replaces or leaks a real person's memorisation.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hifz_core/hifz_core.dart';
import 'package:jawhar/models/bookmark_model.dart';
import 'package:jawhar/services/cloud_settings.dart';
import 'package:jawhar/services/cloud_sync_service.dart';
import 'package:jawhar/services/device_account.dart';
import 'package:jawhar/services/first_open_flow.dart';
import 'package:jawhar/services/hifz_database_service.dart';
import 'package:jawhar/services/local_storage_service.dart';
import 'package:jawhar/services/outbox_service.dart';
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

class _Auth extends ChangeNotifier {
  String? uid;

  void change(String? value) {
    uid = value;
    notifyListeners();
  }
}

void main() {
  late Directory tempDir;
  late SharedPreferences prefs;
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
    prefs = await SharedPreferences.getInstance();
    cloud = FakeCloudStore();
    auth = _Auth();
    await start();
  });

  tearDown(() async {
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
    await prefs.setInt('user_rewaya', 2);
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
