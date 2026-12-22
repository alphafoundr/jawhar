import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:sqflite/sqflite.dart';
import 'package:jawhar/models/hifz_models.dart';
import 'package:jawhar/models/flashcard_models.dart';
import 'package:jawhar/services/account_slot.dart';
import 'package:jawhar/services/cloud_settings.dart';
import 'package:jawhar/services/cloud_store.dart';
import 'package:jawhar/services/device_account.dart';
import 'package:jawhar/services/first_open_flow.dart';
import 'package:jawhar/services/hifz_database_service.dart';
import 'package:jawhar/services/local_storage_service.dart';
import 'package:jawhar/services/write_path_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:jawhar/utils/app_logger.dart';

/// Sync status for UI display.
enum SyncStatus { idle, syncing, synced, error }

/// Cloud sync service — bridges local SQLite ↔ Cloud Firestore.
///
/// Architecture: SQLite is the source of truth. Firestore is the sync layer.
/// All writes go to SQLite first, then pushed to Firestore in the background.
/// On new device login, Firestore data is pulled into SQLite.
///
/// Every write goes through [AccountSlot], which keeps the account's one slot
/// to one profile. This class can only read from the cloud by itself.
///
/// Extends ChangeNotifier so UI can react to sync status changes.
class CloudSyncService extends ChangeNotifier {
  final HifzDatabaseService _db;
  final DeviceAccount _account;
  final SharedPreferences _prefs;
  final CloudReader _cloud;
  late final AccountSlot _slot;
  final WritePathStore? _writePathStore;

  SyncStatus _status = SyncStatus.idle;
  DateTime? _lastSyncTime;
  String? _lastError;

  /// The merge or full sync that is running, and for whom. A write of an
  /// account that signed out may never end, so it must not block the next one.
  Object? _operation;
  String? _operationUid;
  bool _settingsChangedDuringSync = false;
  bool _disposed = false;

  final ValueNotifier<int> _localDataChanged = ValueNotifier(0);

  /// Fires when a sync changed bookmarks, settings or profiles on this device.
  /// Whoever keeps a copy in memory reads it again.
  Listenable get localDataChanged => _localDataChanged;

  Future<void>? _merging;
  String? _mergingUid;

  /// Accounts whose merge was tried since the app started.
  final Set<String> _mergeTried = {};

  /// Set when a profile was edited and the edit has not reached the cloud.
  static String _profileEditedKey(String id) => 'sync.profileEdited.$id';

  Future<void> noteProfileEdited(String profileId) =>
      _prefs.setBool(_profileEditedKey(profileId), true);

  /// The profile that owns the account's cloud slot, when this device knows it.
  String? slotOwner(String uid) => _slot.ownerOf(uid);

  /// Whether the queue of facts may be sent. While the merge after a sign-in is
  /// pending, it waits for a first try and for a known owner of the slot: on an
  /// account without a profile, the server would store the pages of two
  /// profiles over each other. The facts stay in the queue meanwhile.
  bool mayUpload(String uid) =>
      !_account.isMergePending(uid) ||
      (_merging == null &&
          _mergeTried.contains(uid) &&
          _slot.ownerOf(uid) != null);

  SyncStatus get status => _status;
  DateTime? get lastSyncTime => _lastSyncTime;
  String? get lastError => _lastError;
  bool get isSyncing => _status == SyncStatus.syncing;

  /// [writePathStore] backs the §5 force-update gate (see [_syncGated]).
  factory CloudSyncService(
    HifzDatabaseService db,
    DeviceAccount account,
    SharedPreferences prefs, {
    WritePathStore? writePathStore,
    CloudStore? store,
  }) => CloudSyncService._(
    db,
    account,
    prefs,
    writePathStore,
    store ?? FirestoreCloudStore(),
  );

  CloudSyncService._(
    this._db,
    this._account,
    this._prefs,
    this._writePathStore,
    CloudStore store,
  ) : _cloud = store {
    _slot = AccountSlot(
      store,
      _account,
      _prefs,
      onOwnerChanged: notifyListeners,
    );
    _account.addListener(_onAccountChanged);
    _onAccountChanged();
  }

  String? _shownFile;

  void _onAccountChanged() {
    if (_disposed) return;
    final file = _account.databaseFile;
    if (_shownFile != null && _shownFile != file) _localDataChanged.value++;
    _shownFile = file;

    final uid = _account.readyUid;
    if (uid != null && _account.isMergePending(uid)) {
      unawaited(performInitialSync(uid));
    }
  }

  /// §5 force-update gate, legacy half: when the running build is below the
  /// server's `minSupportedBuild`, every legacy Firestore push/pull is a
  /// silent no-op (sync is blocked; the local SQLite write the caller
  /// already made — the offline core loop — is untouched, and the outbox
  /// keeps enqueueing for the post-update drain). Account deletion
  /// (`AccountDeletion`) does not pass through here and is never gated.
  bool get _syncGated => _writePathStore?.updateRequired ?? false;

  void _setStatus(SyncStatus s) {
    _status = s;
    notifyListeners();
  }

  // ════════════════════════════════════════════
  // INITIAL SYNC (First Login)
  // ════════════════════════════════════════════

  /// Joins this device with the account after a sign-in.
  ///
  /// First the data of the account is put in place ([DeviceAccount.claim]).
  /// Settings are merged next, always with [mergeCloudSettings]. Then:
  /// 1. The account has no profile: the active one takes the slot and is
  ///    pushed.
  /// 2. Its profile is on this device: progress is merged and pushed.
  /// 3. Its profile is not here: it is pulled, and becomes the active one when
  ///    this device has nothing or an untouched starter.
  ///
  /// Any other profile stays on this device as it is.
  ///
  /// Each step can run again. If it stops half-way, the account stays marked
  /// ([DeviceAccount.isMergePending]) and the next push starts it over. A call
  /// during a merge joins it.
  Future<void> performInitialSync(String uid) {
    final running = _merging;
    if (running != null && _mergingUid == uid) return running;
    _mergingUid = uid;
    late final Future<void> merge;
    // In a later step, so that `_merging` is set before anything listens.
    merge = Future<void>.microtask(() => _merge(uid)).whenComplete(() {
      _mergeTried.add(uid);
      if (identical(_merging, merge)) _merging = null;
      notifyListeners();
    });
    return _merging = merge;
  }

  Future<void> _merge(String uid) async {
    await _account.setMergePending(uid, true);
    if (_syncGated) {
      AppLogger.warn('Sync', '[SYNC] initial sync skipped: update required');
      return;
    }
    final operation = _begin(uid);
    if (operation == null) return;

    try {
      AppLogger.info('Sync', '[SYNC] Starting initial sync');
      await _account.claim(uid);
      _requireAccount(uid);
      await _mergeSettings(uid);

      // From the server: a cached "not found" would push over real data.
      final cloudProfile = _readProfile(await _slot.refresh(uid));
      final ownerId = _slot.ownerOf(uid);
      final active = await _db.getActiveProfile();
      final owner = ownerId == null ? active : await _profileHere(ownerId);
      _requireAccount(uid);

      if (ownerId == null) {
        if (owner == null) {
          AppLogger.info('Sync', '[SYNC] No data found locally or in cloud');
        } else {
          AppLogger.info('Sync', '[SYNC] First login, pushing local data');
          // Pages can exist without a profile document. Take them in first,
          // so that the push does not lower them.
          await _pullProgress(uid, owner.id);
          await _pushAllToCloud(uid, owner);
        }
      } else if (owner != null) {
        AppLogger.info('Sync', '[SYNC] Merging local and cloud data');
        await _mergeData(uid, owner, cloudProfile);
      } else if (cloudProfile != null) {
        AppLogger.info('Sync', '[SYNC] Pulling the cloud profile');
        await _pullAllFromCloud(
          uid,
          cloudProfile,
          activate: active == null || await _isUntouchedStarter(active),
        );
      } else {
        throw const FormatException('unreadable cloud profile');
      }

      if (_settingsChangedDuringSync) {
        _settingsChangedDuringSync = false;
        await _writeSettings(uid);
      }
      await _account.setMergePending(uid, false);
      _end(operation);
      AppLogger.info('Sync', '[SYNC] Initial sync complete');
    } catch (e) {
      AppLogger.info('Sync', '[SYNC] Initial sync error: $e');
      _end(operation, error: e);
    } finally {
      if (!_disposed) _localDataChanged.value++;
    }
  }

  /// Starts a merge or a full sync, or returns null when one is running for
  /// this account.
  Object? _begin(String uid) {
    if (_operation != null && _operationUid == uid) return null;
    final operation = _operation = Object();
    _operationUid = uid;
    _lastError = null;
    _setStatus(SyncStatus.syncing);
    return operation;
  }

  /// Ends it, unless the next account's sync took its place.
  void _end(Object operation, {Object? error}) {
    if (!identical(_operation, operation)) return;
    _operation = null;
    if (error == null) {
      _lastSyncTime = DateTime.now();
    } else {
      _lastError = error.toString();
    }
    _setStatus(error == null ? SyncStatus.synced : SyncStatus.error);
  }

  /// Stops a sync whose account no longer owns the data on this device. Call
  /// it after every wait for the cloud, before anything is stored here.
  void _requireAccount(String uid) {
    if (!_account.holds(uid)) throw const AccountChangedException();
  }

  /// The database, taken before the check so that it is the account's own.
  Future<Database> _databaseOf(String uid) async {
    final db = await _db.database;
    _requireAccount(uid);
    return db;
  }

  Future<MemoryProfile?> _profileHere(String id) async =>
      (await _db.getAllProfiles()).where((p) => p.id == id).firstOrNull;

  /// Merges the account's settings into this device and pushes the result.
  Future<void> _mergeSettings(String uid) async {
    final cloud = await _cloud.read(
      '${AccountSlot.root(uid)}/meta/settings',
      fromServer: true,
    );
    _requireAccount(uid);
    if (cloud != null) {
      final pushedAt = cloud['updatedAt'];
      mergeCloudSettings(
        _prefs,
        cloud,
        pushedAt: pushedAt is DateTime ? pushedAt : null,
      );
      // At once, so that an open screen does not write its old list back.
      _localDataChanged.value++;
    }
    await _writeSettings(uid);
  }

  MemoryProfile? _readProfile(Map<String, dynamic>? data) {
    if (data == null) return null;
    try {
      return MemoryProfile.fromMap(data);
    } catch (e) {
      AppLogger.warn('Sync', '[SYNC] Cloud profile parse error: $e');
      return null;
    }
  }

  /// Whether [local] is the starter exactly as the first open generated it,
  /// without any use.
  Future<bool> _isUntouchedStarter(MemoryProfile local) async {
    final generated = LocalStorageService(_prefs).generatedStarter;
    return generated == starterFingerprint(local) &&
        !await _db.hasUse(local.id);
  }

  /// Manual full sync with retry: pushes the settings and everything of the
  /// profile that owns the account's slot, active or not.
  Future<void> syncAll(String uid) async {
    if (_syncGated) {
      AppLogger.warn('Sync', '[SYNC] full sync skipped: update required');
      return;
    }
    if (!_account.holds(uid) || _account.isMergePending(uid)) {
      return performInitialSync(uid);
    }
    final operation = _begin(uid);
    if (operation == null) return;

    try {
      await _withRetry(() async {
        final ownerId = await _slot.resolve(uid);
        final profile = ownerId == null
            ? await _db.getActiveProfile()
            : await _profileHere(ownerId);
        if (profile == null) {
          await _writeSettings(uid);
        } else {
          await _pushAllToCloud(uid, profile);
        }
      });
      _end(operation);
      AppLogger.info('Sync', '[SYNC] Full sync complete');
    } catch (e) {
      AppLogger.info('Sync', '[SYNC] Full sync error: $e');
      _end(operation, error: e);
    }
  }

  /// Retry wrapper with exponential backoff (3 attempts, 1s → 2s → 4s).
  /// Non-recoverable errors are not retried.
  Future<T> _withRetry<T>(
    Future<T> Function() fn, {
    int maxAttempts = 3,
  }) async {
    int attempt = 0;
    while (true) {
      try {
        return await fn();
      } catch (e) {
        attempt++;
        if (!_isRecoverableError(e)) {
          AppLogger.info(
            'Sync',
            '[SYNC] Non-recoverable error, not retrying: ${e.runtimeType}',
          );
          rethrow; // Let the top-level catch handle status transition
        }
        if (attempt >= maxAttempts) rethrow;
        final delay = Duration(seconds: 1 << (attempt - 1)); // 1s, 2s, 4s
        AppLogger.info(
          'Sync',
          '[SYNC] Retry $attempt/$maxAttempts after ${delay.inSeconds}s',
        );
        await Future.delayed(delay);
      }
    }
  }

  /// Classifies whether an error is likely transient (retryable).
  bool _isRecoverableError(Object e) {
    if (e is FirebaseException) {
      switch (e.code) {
        case 'unavailable':
        case 'deadline-exceeded':
        case 'resource-exhausted':
        case 'aborted':
        case 'internal':
          return true;
        default:
          return false;
      }
    }
    return e is TimeoutException;
  }

  // ════════════════════════════════════════════
  // PUSH: Local → Cloud (fire-and-forget)
  // ════════════════════════════════════════════

  /// Runs one push of [profileId]'s data. [AccountSlot] refuses it when the
  /// slot belongs to another profile.
  ///
  /// While the account still waits for its merge, the merge runs instead and
  /// covers the push. Plans, sessions and flashcards have ids of their own and
  /// go at once ([afterMerge] false).
  Future<void> _push(
    String what,
    String uid,
    Future<bool> Function() write, {
    bool afterMerge = true,
  }) async {
    // Data made here belongs to the account that holds this device.
    if (_syncGated || !_account.holds(uid)) return;
    try {
      if (afterMerge && _account.isMergePending(uid)) {
        return await performInitialSync(uid);
      }
      final done = await write();
      AppLogger.info(
        'Sync',
        done
            ? '[SYNC] $what pushed'
            : '[SYNC] $what kept on this device: not the account\'s profile',
      );
    } on EmptySlotException {
      await performInitialSync(uid);
    } on AccountChangedException {
      AppLogger.info('Sync', '[SYNC] $what not pushed: the account changed');
    } on SlotUnknownException catch (e) {
      // Offline, and never online since the sign-in on this version. The merge
      // sends it later.
      await _account.setMergePending(uid, true);
      AppLogger.info('Sync', '[SYNC] $what waits: $e');
    } catch (e) {
      _recordBackgroundError('$what push', e);
    }
  }

  /// Push the full local profile to Firestore.
  Future<void> syncProfile(String uid, MemoryProfile profile) =>
      _push('Profile', uid, () => _writeProfile(uid, profile));

  /// Push settings (SharedPreferences values) to Firestore.
  Future<void> syncSettings(String uid) {
    if (_operation != null && _account.isMergePending(uid)) {
      _settingsChangedDuringSync = true;
    }
    return _push('Settings', uid, () async {
      await _writeSettings(uid);
      return true;
    });
  }

  /// Push a single page progress update.
  Future<void> syncProgress(String uid, PageProgress progress) => _push(
    'Page ${progress.pageNumber}',
    uid,
    () => _slot.write(
      uid,
      progress.profileId,
      'progress/${progress.pageNumber}',
      progress.toMap(),
      merge: true,
    ),
  );

  /// Push a session record (append-only).
  Future<void> syncSession(String uid, SessionRecord session) => _push(
    'Session',
    uid,
    () => _slot.write(
      uid,
      session.profileId,
      'sessions/${session.id}',
      session.toMap(),
      stamp: 'createdAt',
    ),
    afterMerge: false,
  );

  /// Push a daily plan (append-only).
  Future<void> syncPlan(String uid, DailyPlan plan) => _push(
    'Plan',
    uid,
    () => _slot.write(
      uid,
      plan.profileId,
      'plans/${plan.id}',
      plan.toMap(),
      stamp: 'createdAt',
    ),
    afterMerge: false,
  );

  /// Push the streak of [profileId].
  Future<void> syncStreak(String uid, String profileId, StreakData streak) =>
      _push('Streak', uid, () => _writeStreak(uid, profileId, streak));

  Future<bool> _writeProfile(String uid, MemoryProfile profile) async {
    final done = await _slot.write(
      uid,
      profile.id,
      '',
      profile.toMap(),
      merge: true,
    );
    if (done && _account.holds(uid)) {
      await _prefs.remove(_profileEditedKey(profile.id));
    }
    return done;
  }

  Future<void> _writeSettings(String uid) async {
    var sent = const <String, Map<String, int>>{};
    await _slot.writeSettings(uid, () {
      sent = pendingDeletions(_prefs);
      return settingsForCloud(_prefs);
    });
    if (_account.holds(uid)) forgetDeletions(_prefs, sent);
  }

  Future<bool> _writeStreak(String uid, String profileId, StreakData streak) =>
      _slot.write(uid, profileId, 'meta/streak', {
        'totalActiveDays': streak.totalActiveDays,
        'lastActiveDate': streak.lastActiveDate?.toIso8601String(),
      }, merge: true);

  void _recordBackgroundError(String operation, Object error) {
    AppLogger.info('Sync', '[SYNC] $operation error: $error');
    _lastError = error.toString();
    _setStatus(SyncStatus.error);
  }

  // ════════════════════════════════════════════
  // PULL: Cloud → Local
  // ════════════════════════════════════════════

  /// Brings the account's data to a device that does not have it. The profile
  /// comes last, so a pull that stops half-way is seen as not done and runs
  /// again.
  Future<void> _pullAllFromCloud(
    String uid,
    MemoryProfile profile, {
    required bool activate,
  }) async {
    await _pullProgress(uid, profile.id);
    await _pullSessions(uid);
    await _pullPlans(uid);

    final streak = await _cloud.read('${AccountSlot.root(uid)}/meta/streak');
    _requireAccount(uid);
    await _db.restoreProfile(
      profile,
      activate: activate,
      streak: _readStreak(streak),
    );
  }

  StreakData _readStreak(Map<String, dynamic>? data) {
    final days = data?['totalActiveDays'];
    final last = data?['lastActiveDate'];
    return StreakData(
      totalActiveDays: days is int ? days : 0,
      lastActiveDate: last is String ? DateTime.tryParse(last) : null,
    );
  }

  /// Merges the account's page progress into the profile each page belongs
  /// to: the higher status and the higher review count win.
  Future<void> _pullProgress(String uid, String cloudProfileId) async {
    final docs = await _cloud.readAll('${AccountSlot.root(uid)}/progress');
    final db = await _databaseOf(uid);
    for (final MapEntry(key: id, value: data) in docs.entries) {
      final PageProgress cloud;
      try {
        cloud = PageProgress.fromMap({
          ...data,
          'pageNumber': data['pageNumber'] ?? int.parse(id),
          'profileId': data['profileId'] ?? cloudProfileId,
        });
      } catch (e) {
        AppLogger.warn(
          'Sync',
          '[SYNC] Skipping malformed progress record $id: $e',
        );
        continue;
      }
      await db.transaction((txn) async {
        const where = 'pageNumber = ? AND profileId = ?';
        final whereArgs = [cloud.pageNumber, cloud.profileId];
        final rows = await txn.query(
          'page_progress',
          where: where,
          whereArgs: whereArgs,
        );
        if (rows.isEmpty) {
          await txn.insert('page_progress', cloud.toMap());
          return;
        }
        final local = PageProgress.fromMap(rows.first);
        await txn.update(
          'page_progress',
          {
            'status': max(cloud.status.index, local.status.index),
            'reviewCount': max(cloud.reviewCount, local.reviewCount),
            'memorizedAt': (cloud.memorizedAt ?? local.memorizedAt)
                ?.toIso8601String(),
          },
          where: where,
          whereArgs: whereArgs,
        );
      });
    }
    AppLogger.info('Sync', '[SYNC] Pulled ${docs.length} progress records');
  }

  /// Adds the account's sessions that this device does not have.
  Future<void> _pullSessions(String uid) async {
    final docs = await _cloud.readAll('${AccountSlot.root(uid)}/sessions');
    final db = await _databaseOf(uid);
    for (final MapEntry(key: id, value: data) in docs.entries) {
      data.remove('createdAt');
      try {
        final session = SessionRecord.fromMap(data);
        await db.insert(
          'session_history',
          session.toMap(),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      } catch (e) {
        AppLogger.warn(
          'Sync',
          '[SYNC] Skipping malformed session record $id: $e',
        );
      }
    }
    AppLogger.info(
      'Sync',
      '[SYNC] Pulled ${docs.length} session records',
    );
  }

  /// Adds the account's daily plans that this device does not have.
  Future<void> _pullPlans(String uid) async {
    final docs = await _cloud.readAll('${AccountSlot.root(uid)}/plans');
    final db = await _databaseOf(uid);
    for (final MapEntry(key: id, value: data) in docs.entries) {
      data.remove('createdAt');
      try {
        final plan = DailyPlan.fromMap(data);
        await db.insert(
          'daily_plans',
          plan.toMap(),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      } catch (e) {
        AppLogger.warn(
          'Sync',
          '[SYNC] Skipping malformed plan record $id: $e',
        );
      }
    }
    AppLogger.info(
      'Sync',
      '[SYNC] Pulled ${docs.length} plan records',
    );
  }

  /// Push everything of [profile] to Firestore. Errors propagate.
  Future<void> _pushAllToCloud(String uid, MemoryProfile profile) async {
    // First: on an empty account, this takes the slot.
    if (!await _writeProfile(uid, profile)) return;
    await _writeSettings(uid);
    final streak = await _db.getStreak(profile.id);
    await _writeStreak(uid, profile.id, streak);

    final db = await _databaseOf(uid);
    final progressRows = await db.query(
      'page_progress',
      where: 'profileId = ?',
      whereArgs: [profile.id],
    );
    for (final row in progressRows) {
      await _slot.write(
        uid,
        profile.id,
        'progress/${row['pageNumber']}',
        row,
      );
    }
    AppLogger.info(
      'Sync',
      '[SYNC] Pushed ${progressRows.length} progress records',
    );

    final sessionRows = await db.query(
      'session_history',
      where: 'profileId = ?',
      whereArgs: [profile.id],
    );
    for (final row in sessionRows) {
      await _slot.write(
        uid,
        profile.id,
        'sessions/${row['id']}',
        row,
        stamp: 'createdAt',
      );
    }
    AppLogger.info(
      'Sync',
      '[SYNC] Pushed ${sessionRows.length} session records',
    );

    final planRows = await db.query(
      'daily_plans',
      where: 'profileId = ?',
      whereArgs: [profile.id],
    );
    for (final row in planRows) {
      await _slot.write(
        uid,
        profile.id,
        'plans/${row['id']}',
        row,
        stamp: 'createdAt',
      );
    }
    AppLogger.info('Sync', '[SYNC] Pushed ${planRows.length} plan records');

    final cardRows = await db.query(
      'flashcards',
      where: 'profile_id = ?',
      whereArgs: [profile.id],
    );
    for (final row in cardRows) {
      await _slot.write(
        uid,
        profile.id,
        'flashcards/${row['id']}',
        row,
        merge: true,
      );
    }
    AppLogger.info(
      'Sync',
      '[SYNC] Pushed ${cardRows.length} flashcard records',
    );

    if (cardRows.isNotEmpty) {
      final reviewRows = await db.rawQuery(
        '''
        SELECT reviews.*
        FROM flashcard_reviews AS reviews
        INNER JOIN flashcards AS cards ON cards.id = reviews.card_id
        WHERE cards.profile_id = ?
        ''',
        [profile.id],
      );
      for (final row in reviewRows) {
        await _slot.write(
          uid,
          profile.id,
          'flashcard_reviews/${row['id']}',
          row,
          stamp: 'syncedAt',
          merge: true,
        );
      }
      AppLogger.info(
        'Sync',
        '[SYNC] Pushed ${reviewRows.length} flashcard review records',
      );
    }
  }

  /// Merges the account with [owner], the profile on this device that owns its
  /// slot. Settings are already merged. [cloudProfile] is null when it could
  /// not be read.
  Future<void> _mergeData(
    String uid,
    MemoryProfile owner,
    MemoryProfile? cloudProfile,
  ) async {
    final edited = _prefs.getBool(_profileEditedKey(owner.id)) ?? false;
    if (cloudProfile == null || edited) {
      // Edited here since the last push, so this side is the newer one.
      await _writeProfile(uid, owner);
    } else {
      await _db.updateProfile(
        cloudProfile.copyWith(isActive: owner.isActive),
      );
    }

    await _pullProgress(uid, owner.id);
    await _pullSessions(uid);

    final db = await _databaseOf(uid);
    final progress = await db.query(
      'page_progress',
      where: 'profileId = ?',
      whereArgs: [owner.id],
    );
    for (final row in progress) {
      await _slot.write(
        uid,
        owner.id,
        'progress/${row['pageNumber']}',
        row,
        merge: true,
      );
    }

    final sessions = await db.query(
      'session_history',
      where: 'profileId = ?',
      whereArgs: [owner.id],
    );
    for (final row in sessions) {
      await _slot.write(
        uid,
        owner.id,
        'sessions/${row['id']}',
        row,
        stamp: 'createdAt',
        merge: true,
      );
    }

    final here = await _db.getStreak(owner.id);
    final there = _readStreak(
      await _cloud.read('${AccountSlot.root(uid)}/meta/streak'),
    );
    final dates = [
      ?here.lastActiveDate,
      ?there.lastActiveDate,
    ]..sort();
    await _writeStreak(
      uid,
      owner.id,
      StreakData(
        totalActiveDays: max(here.totalActiveDays, there.totalActiveDays),
        lastActiveDate: dates.lastOrNull,
      ),
    );
  }

  /// Push a single flashcard update.
  Future<void> syncFlashcard(String uid, Flashcard card) => _push(
    'Flashcard',
    uid,
    () => _slot.write(
      uid,
      card.profileId,
      'flashcards/${card.id}',
      card.toMap(),
      merge: true,
    ),
    afterMerge: false,
  );

  /// Push a review of one of [profileId]'s flashcards.
  Future<void> syncFlashcardReview(
    String uid,
    String profileId,
    FlashcardReview review,
  ) => _push(
    'Flashcard review',
    uid,
    () => _slot.write(
      uid,
      profileId,
      'flashcard_reviews/${review.id}',
      review.toMap(),
      stamp: 'syncedAt',
    ),
    afterMerge: false,
  );

  @override
  void dispose() {
    _disposed = true;
    _account.removeListener(_onAccountChanged);
    _localDataChanged.dispose();
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_disposed) {
      super.notifyListeners();
    }
  }
}
