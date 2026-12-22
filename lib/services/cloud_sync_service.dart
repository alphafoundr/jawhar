import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:sqflite/sqflite.dart';
import 'package:jawhar/models/hifz_models.dart';
import 'package:jawhar/models/flashcard_models.dart';
import 'package:jawhar/services/cloud_settings.dart';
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
/// Extends ChangeNotifier so UI can react to sync status changes.
class CloudSyncService extends ChangeNotifier {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final HifzDatabaseService _db;
  final WritePathStore? _writePathStore;

  SyncStatus _status = SyncStatus.idle;
  DateTime? _lastSyncTime;
  String? _lastError;
  bool _syncOperationActive = false;
  bool _settingsChangedDuringSync = false;
  bool _disposed = false;

  final ValueNotifier<int> _localDataChanged = ValueNotifier(0);

  /// Fires when a sync changed bookmarks, settings or profiles on this device.
  /// Whoever keeps a copy in memory reads it again.
  Listenable get localDataChanged => _localDataChanged;

  /// Set from the sign-in until the first merge succeeds. While it is set,
  /// a push would replace the account's data with a device that has not seen
  /// it, so the pushes below run the merge instead.
  static String mergePendingKey(String uid) => 'sync.mergePending.$uid';

  /// Set when a profile was edited and the edit has not reached the cloud.
  static String _profileEditedKey(String id) => 'sync.profileEdited.$id';

  Future<bool> _isMergePending(String uid) async =>
      (await SharedPreferences.getInstance()).getBool(mergePendingKey(uid)) ??
      false;

  Future<void> noteProfileEdited(String profileId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_profileEditedKey(profileId), true);
  }

  SyncStatus get status => _status;
  DateTime? get lastSyncTime => _lastSyncTime;
  String? get lastError => _lastError;
  bool get isSyncing => _status == SyncStatus.syncing;

  /// [writePathStore] backs the §5 force-update gate (see [_syncGated]).
  CloudSyncService(this._db, {WritePathStore? writePathStore})
    : _writePathStore = writePathStore;

  /// §5 force-update gate, legacy half: when the running build is below the
  /// server's `minSupportedBuild`, every legacy Firestore push/pull is a
  /// silent no-op (sync is blocked; the local SQLite write the caller
  /// already made — the offline core loop — is untouched, and the outbox
  /// keeps enqueueing for the post-update drain). Account deletion
  /// (`AccountDeletion`) does not pass through here and is never gated.
  bool get _syncGated => _writePathStore?.updateRequired ?? false;

  /// Reference to the user's root document.
  DocumentReference _userDoc(String uid) =>
      _firestore.collection('users').doc(uid);

  void _setStatus(SyncStatus s) {
    _status = s;
    notifyListeners();
  }

  // ════════════════════════════════════════════
  // INITIAL SYNC (First Login)
  // ════════════════════════════════════════════

  /// Joins this device with the account after a sign-in.
  ///
  /// Settings are merged first, always with [mergeCloudSettings]. Then:
  /// 1. Cloud profile, and nothing or an untouched starter here: the cloud
  ///    profile becomes the active one. The starter keeps its row.
  /// 2. No cloud profile: this device is pushed.
  /// 3. Both: progress is merged and pushed.
  ///
  /// Each step can run again. If it stops half-way, [mergePendingKey] stays
  /// set and the next push starts it over.
  Future<void> performInitialSync(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(mergePendingKey(uid), true);
    if (_syncGated) {
      AppLogger.warn('Sync', '[SYNC] initial sync skipped: update required');
      return;
    }
    if (_syncOperationActive) return;
    _syncOperationActive = true;
    _setStatus(SyncStatus.syncing);
    _lastError = null;

    try {
      AppLogger.info('Sync', '[SYNC] Starting initial sync');
      await _mergeSettings(uid);

      // From the server: a cached "not found" would push over real data.
      final cloudDoc = await _userDoc(
        uid,
      ).get(const GetOptions(source: Source.server));
      final cloudProfile = _readProfile(cloudDoc);
      final localProfile = await _db.getActiveProfile();

      if (cloudProfile != null &&
          (localProfile == null ||
              await _isUntouchedStarter(localProfile, cloudProfile.id))) {
        AppLogger.info('Sync', '[SYNC] Pulling the cloud profile');
        await _pullAllFromCloud(uid, cloudProfile);
      } else if (localProfile != null && !cloudDoc.exists) {
        AppLogger.info('Sync', '[SYNC] First login, pushing local data');
        // Pages can exist without a profile document. Take them in first, so
        // that the push does not lower them.
        await _pullProgress(uid, localProfile.id);
        await _pushAllToCloud(uid, localProfile);
      } else if (localProfile != null) {
        AppLogger.info('Sync', '[SYNC] Merging local and cloud data');
        await _mergeData(uid, localProfile, cloudProfile);
      } else if (cloudDoc.exists) {
        throw const FormatException('unreadable cloud profile');
      } else {
        AppLogger.info('Sync', '[SYNC] No data found locally or in cloud');
      }

      if (_settingsChangedDuringSync) {
        _settingsChangedDuringSync = false;
        await _writeSettings(uid);
      }
      await prefs.remove(mergePendingKey(uid));
      _lastSyncTime = DateTime.now();
      _setStatus(SyncStatus.synced);
      AppLogger.info('Sync', '[SYNC] Initial sync complete');
    } catch (e) {
      AppLogger.info('Sync', '[SYNC] Initial sync error: $e');
      _lastError = e.toString();
      _setStatus(SyncStatus.error);
    } finally {
      _syncOperationActive = false;
      _localDataChanged.value++;
    }
  }

  /// Merges the account's settings into this device and pushes the result.
  Future<void> _mergeSettings(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    final doc = await _userDoc(uid)
        .collection('meta')
        .doc('settings')
        .get(const GetOptions(source: Source.server));
    final cloud = doc.data();
    if (cloud != null) {
      final pushedAt = cloud['updatedAt'];
      mergeCloudSettings(
        prefs,
        cloud,
        pushedAt: pushedAt is Timestamp ? pushedAt.toDate() : null,
      );
      // At once, so that an open screen does not write its old list back.
      _localDataChanged.value++;
    }
    await _writeSettings(uid);
  }

  MemoryProfile? _readProfile(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>?;
    if (data == null) return null;
    try {
      return MemoryProfile.fromMap(data);
    } catch (e) {
      AppLogger.warn('Sync', '[SYNC] Cloud profile parse error: $e');
      return null;
    }
  }

  /// Whether [local] is the starter exactly as the first open generated it,
  /// without any use, on a device that has never seen the account's profile.
  Future<bool> _isUntouchedStarter(MemoryProfile local, String cloudId) async {
    final prefs = await SharedPreferences.getInstance();
    final generated = LocalStorageService(prefs).generatedStarter;
    if (generated != starterFingerprint(local)) return false;
    final profiles = await _db.getAllProfiles();
    if (profiles.any((p) => p.id == cloudId)) return false;
    return !await _db.hasUse(local.id);
  }

  /// Manual full sync with retry — pushes everything to cloud.
  Future<void> syncAll(String uid) async {
    if (_syncGated) {
      AppLogger.warn('Sync', '[SYNC] full sync skipped: update required');
      return;
    }
    if (await _isMergePending(uid)) return performInitialSync(uid);
    if (_syncOperationActive) return;
    _syncOperationActive = true;
    _setStatus(SyncStatus.syncing);
    _lastError = null;

    try {
      final profile = await _db.getActiveProfile();
      if (profile == null) {
        _setStatus(SyncStatus.idle);
        return;
      }

      await _withRetry(() => _pushAllToCloud(uid, profile));
      _lastSyncTime = DateTime.now();
      _setStatus(SyncStatus.synced);
      AppLogger.info('Sync', '[SYNC] Full sync complete');
    } catch (e) {
      AppLogger.info('Sync', '[SYNC] Full sync error: $e');
      _lastError = e.toString();
      _setStatus(SyncStatus.error);
    } finally {
      _syncOperationActive = false;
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

  /// Push the full local profile to Firestore.
  Future<void> syncProfile(String uid, MemoryProfile profile) async {
    if (_syncGated) return;
    try {
      if (await _isMergePending(uid)) return performInitialSync(uid);
      await _writeProfile(uid, profile);
      AppLogger.info('Sync', '[SYNC] Profile pushed');
    } catch (e) {
      _recordBackgroundError('Profile push', e);
    }
  }

  /// Push settings (SharedPreferences values) to Firestore.
  Future<void> syncSettings(String uid) async {
    if (_syncGated) return;
    try {
      if (await _isMergePending(uid)) {
        if (_syncOperationActive) _settingsChangedDuringSync = true;
        return performInitialSync(uid);
      }
      await _writeSettings(uid);
      AppLogger.info('Sync', '[SYNC] Settings pushed');
    } catch (e) {
      _recordBackgroundError('Settings push', e);
    }
  }

  /// Push a single page progress update.
  Future<void> syncProgress(
    String uid,
    int pageNumber,
    Map<String, dynamic> progressData,
  ) async {
    if (_syncGated) return;
    try {
      if (await _isMergePending(uid)) return performInitialSync(uid);
      await _userDoc(uid).collection('progress').doc('$pageNumber').set({
        ...progressData,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      _recordBackgroundError('Progress push for page $pageNumber', e);
    }
  }

  /// Push a session record (append-only).
  Future<void> syncSession(String uid, SessionRecord session) async {
    if (_syncGated) return;
    try {
      await _userDoc(uid).collection('sessions').doc(session.id).set({
        ...session.toMap(),
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      _recordBackgroundError('Session push', e);
    }
  }

  /// Push a daily plan (append-only).
  Future<void> syncPlan(String uid, DailyPlan plan) async {
    if (_syncGated) return;
    try {
      await _userDoc(uid).collection('plans').doc(plan.id).set({
        ...plan.toMap(),
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      _recordBackgroundError('Plan push', e);
    }
  }

  /// Push streak data.
  Future<void> syncStreak(String uid, StreakData streak) async {
    if (_syncGated) return;
    try {
      if (await _isMergePending(uid)) return performInitialSync(uid);
      await _writeStreak(uid, streak);
    } catch (e) {
      _recordBackgroundError('Streak push', e);
    }
  }

  Future<void> _writeProfile(String uid, MemoryProfile profile) async {
    await _userDoc(uid).set({
      ...profile.toMap(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_profileEditedKey(profile.id));
  }

  Future<void> _writeSettings(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    await _userDoc(uid).collection('meta').doc('settings').set({
      ...settingsForCloud(prefs),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> _writeStreak(String uid, StreakData streak) {
    return _userDoc(uid).collection('meta').doc('streak').set({
      'totalActiveDays': streak.totalActiveDays,
      'lastActiveDate': streak.lastActiveDate?.toIso8601String(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  void _recordBackgroundError(String operation, Object error) {
    AppLogger.info('Sync', '[SYNC] $operation error: $error');
    _lastError = error.toString();
    _setStatus(SyncStatus.error);
  }

  // ════════════════════════════════════════════
  // PULL: Cloud → Local
  // ════════════════════════════════════════════

  /// Brings the account's data to a device that has none. The profile comes
  /// last, so a pull that stops half-way is seen as not done and runs again.
  Future<void> _pullAllFromCloud(String uid, MemoryProfile profile) async {
    await _pullProgress(uid, profile.id);
    await _pullSessions(uid);
    await _pullPlans(uid);

    final streakDoc = await _userDoc(
      uid,
    ).collection('meta').doc('streak').get();
    await _db.restoreProfile(
      profile,
      activate: true,
      streak: _readStreak(streakDoc.data()),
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
    final snap = await _userDoc(uid).collection('progress').get();
    final db = await _db.database;
    for (final doc in snap.docs) {
      final PageProgress cloud;
      try {
        final data = doc.data();
        cloud = PageProgress.fromMap({
          ...data,
          'pageNumber': data['pageNumber'] ?? int.parse(doc.id),
          'profileId': data['profileId'] ?? cloudProfileId,
        });
      } catch (e) {
        AppLogger.warn(
          'Sync',
          '[SYNC] Skipping malformed progress record ${doc.id}: $e',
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
    AppLogger.info('Sync', '[SYNC] Pulled ${snap.docs.length} progress records');
  }

  /// Adds the account's sessions that this device does not have.
  Future<void> _pullSessions(String uid) async {
    final sessionsSnap = await _userDoc(uid).collection('sessions').get();
    for (final doc in sessionsSnap.docs) {
      final data = doc.data();
      data.remove('createdAt');
      final db = await _db.database;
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
          '[SYNC] Skipping malformed session record ${doc.id}: $e',
        );
      }
    }
    AppLogger.info(
      'Sync',
      '[SYNC] Pulled ${sessionsSnap.docs.length} session records',
    );
  }

  /// Adds the account's daily plans that this device does not have.
  Future<void> _pullPlans(String uid) async {
    final plansSnap = await _userDoc(uid).collection('plans').get();
    for (final doc in plansSnap.docs) {
      final data = doc.data();
      data.remove('createdAt');
      final db = await _db.database;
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
          '[SYNC] Skipping malformed plan record ${doc.id}: $e',
        );
      }
    }
    AppLogger.info(
      'Sync',
      '[SYNC] Pulled ${plansSnap.docs.length} plan records',
    );
  }

  /// Push all local data to Firestore.
  Future<void> _pushAllToCloud(String uid, MemoryProfile profile) async {
    // 1. Push profile (direct write — propagates errors)
    await _writeProfile(uid, profile);

    // 2. Push settings (direct write — propagates errors)
    await _writeSettings(uid);

    // 3. Push streak (direct write — propagates errors)
    final streak = await _db.getStreak(profile.id);
    await _writeStreak(uid, streak);

    // 4. Push all page progress
    final db = await _db.database;
    final progressRows = await db.query(
      'page_progress',
      where: 'profileId = ?',
      whereArgs: [profile.id],
    );
    for (final row in progressRows) {
      await _userDoc(uid)
          .collection('progress')
          .doc('${row['pageNumber']}')
          .set({...row, 'updatedAt': FieldValue.serverTimestamp()});
    }
    AppLogger.info(
      'Sync',
      '[SYNC] Pushed ${progressRows.length} progress records',
    );

    // 5. Push all session history
    final sessionRows = await db.query(
      'session_history',
      where: 'profileId = ?',
      whereArgs: [profile.id],
    );
    for (final row in sessionRows) {
      await _userDoc(uid).collection('sessions').doc(row['id'] as String).set({
        ...row,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
    AppLogger.info(
      'Sync',
      '[SYNC] Pushed ${sessionRows.length} session records',
    );

    // 6. Push all daily plans
    final planRows = await db.query(
      'daily_plans',
      where: 'profileId = ?',
      whereArgs: [profile.id],
    );
    for (final row in planRows) {
      await _userDoc(uid).collection('plans').doc(row['id'] as String).set({
        ...row,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
    AppLogger.info('Sync', '[SYNC] Pushed ${planRows.length} plan records');

    // 7. Push all flashcards
    final cardRows = await db.query(
      'flashcards',
      where: 'profile_id = ?',
      whereArgs: [profile.id],
    );
    for (final row in cardRows) {
      await _userDoc(uid).collection('flashcards').doc(row['id'] as String).set(
        {...row, 'updatedAt': FieldValue.serverTimestamp()},
        SetOptions(merge: true),
      );
    }
    AppLogger.info(
      'Sync',
      '[SYNC] Pushed ${cardRows.length} flashcard records',
    );

    // 8. Push flashcard reviews (parameterized query)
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
        final reviewId = row['id'] as String;
        await _userDoc(uid).collection('flashcard_reviews').doc(reviewId).set({
          ...row,
          'syncedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }
      AppLogger.info(
        'Sync',
        '[SYNC] Pushed ${reviewRows.length} flashcard review records',
      );
    }
  }

  /// Merges a device and an account that both have a profile. Settings are
  /// already merged. [cloudProfile] is null when it could not be read.
  Future<void> _mergeData(
    String uid,
    MemoryProfile local,
    MemoryProfile? cloudProfile,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final ownerId = cloudProfile?.id ?? local.id;
    if (cloudProfile == null) {
      await _writeProfile(uid, local);
    } else if (cloudProfile.id == local.id) {
      if (prefs.getBool(_profileEditedKey(local.id)) ?? false) {
        // Edited here since the last push, so this side is the newer one.
        await _writeProfile(uid, local);
      } else {
        await _db.updateProfile(cloudProfile.copyWith(isActive: true));
      }
    } else {
      // Two real profiles. Keep both, and leave the one in use active.
      final known = await _db.getAllProfiles();
      if (!known.any((p) => p.id == cloudProfile.id)) {
        await _db.restoreProfile(cloudProfile, activate: false);
      }
    }

    await _pullProgress(uid, ownerId);
    await _pullSessions(uid);

    // The account has one document per page, so only the pages of its own
    // profile go back. Another profile's page would replace them.
    final db = await _db.database;
    final progress = await db.query(
      'page_progress',
      where: 'profileId = ?',
      whereArgs: [ownerId],
    );
    for (final row in progress) {
      await _userDoc(
        uid,
      ).collection('progress').doc('${row['pageNumber']}').set({
        ...row,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }

    // Sessions have their own ids, so every profile's can go.
    final sessions = await db.query(
      'session_history',
      where: 'profileId = ?',
      whereArgs: [local.id],
    );
    for (final row in sessions) {
      await _userDoc(uid).collection('sessions').doc(row['id'] as String).set({
        ...row,
        'createdAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }

    if (ownerId != local.id) return;
    final here = await _db.getStreak(local.id);
    final streakDoc = await _userDoc(
      uid,
    ).collection('meta').doc('streak').get();
    final there = _readStreak(streakDoc.data());
    final dates = [
      ?here.lastActiveDate,
      ?there.lastActiveDate,
    ]..sort();
    await _writeStreak(
      uid,
      StreakData(
        totalActiveDays: max(here.totalActiveDays, there.totalActiveDays),
        lastActiveDate: dates.lastOrNull,
      ),
    );
  }

  /// Push a single flashcard update.
  Future<void> syncFlashcard(String uid, Flashcard card) async {
    if (_syncGated) return;
    try {
      await _userDoc(uid).collection('flashcards').doc(card.id).set({
        ...card.toMap(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      _recordBackgroundError('Flashcard push', e);
    }
  }

  /// Push a flashcard review.
  Future<void> syncFlashcardReview(String uid, FlashcardReview review) async {
    if (_syncGated) return;
    try {
      final reviewId = review.id;
      await _userDoc(uid).collection('flashcard_reviews').doc(reviewId).set({
        ...review.toMap(),
        'syncedAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      _recordBackgroundError('Flashcard review push', e);
    }
  }

  @override
  void dispose() {
    _disposed = true;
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
