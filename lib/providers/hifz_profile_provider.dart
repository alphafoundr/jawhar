import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:jawhar/models/hifz_models.dart';
import 'package:jawhar/services/auth_service.dart';
import 'package:jawhar/services/cloud_sync_service.dart';
import 'package:jawhar/services/hifz_database_service.dart';
import 'package:jawhar/services/write_path_store.dart';
import 'package:jawhar/utils/app_logger.dart';

/// Manages the active Hifz profile and profile CRUD operations.
/// Replaces the old HifzProvider (which tracked surah-level progress).
class HifzProfileProvider extends ChangeNotifier {
  final HifzDatabaseService _db;
  final AuthService _auth;
  final CloudSyncService _sync;
  final WritePathStore? _writePathStore;

  MemoryProfile? _activeProfile;
  List<MemoryProfile> _allProfiles = [];
  StreakData _streakData = const StreakData();
  bool _isLoading = true;

  int _profileGen = 0;
  bool _disposed = false;

  HifzProfileProvider(
    this._db,
    this._auth,
    this._sync, {
    WritePathStore? writePathStore,
  }) : _writePathStore = writePathStore {
    _db.file.addListener(_onAccountChanged);
    _sync.localDataChanged.addListener(_onLocalDataChanged);
    _sync.addListener(_onSyncChanged);
    unawaited(_init());
  }

  String? _shownSlotOwner;

  void _onSyncChanged() {
    final owner = _slotOwner;
    if (owner == _shownSlotOwner) return;
    _shownSlotOwner = owner;
    _safeNotify();
  }

  String? get _slotOwner {
    final uid = _auth.uid;
    return uid == null ? null : _sync.slotOwner(uid);
  }

  /// Another account took over the device. The previous person's profile must
  /// not start a plan in the new file, so it goes before the new one is read.
  void _onAccountChanged() {
    _activeProfile = null;
    _allProfiles = [];
    _streakData = const StreakData();
    _isLoading = true;
    _safeNotify();
    unawaited(_init());
  }

  void _onLocalDataChanged() => unawaited(refresh());

  bool _isCurrent(int generation) => !_disposed && generation == _profileGen;

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  // ── Getters ──

  /// Whether a hifz profile exists and is active.
  bool get hasActiveProfile => _activeProfile != null;

  /// The currently active profile (null if none).
  MemoryProfile? get activeProfile => _activeProfile;

  /// All profiles on this device.
  List<MemoryProfile> get allProfiles => _allProfiles;

  /// Whether a profile is saved on this device only, because the account's
  /// cloud copy belongs to another profile. False while signed out, and while
  /// the owner is not known. The text for it is `profileDeviceOnly`.
  bool isDeviceOnly(String profileId) {
    final owner = _slotOwner;
    return owner != null && owner != profileId;
  }

  /// [isDeviceOnly] for the active profile.
  bool get activeProfileIsDeviceOnly {
    final id = _activeProfile?.id;
    return id != null && isDeviceOnly(id);
  }

  /// Streak data for the active profile.
  StreakData get streak => _streakData;

  /// Whether initial load is still happening.
  bool get isLoading => _isLoading;

  /// Number of profiles.
  int get profileCount => _allProfiles.length;

  // ── Initialization ──

  Future<void> _init() async {
    final generation = ++_profileGen;
    try {
      final profiles = await _db.getAllProfiles();
      if (!_isCurrent(generation)) return;
      var activeProfile = await _db.getActiveProfile();
      if (!_isCurrent(generation)) return;

      if (activeProfile == null && profiles.isNotEmpty) {
        await _db.switchProfile(profiles.first.id);
        if (!_isCurrent(generation)) return;
        activeProfile = profiles.first;
      }

      var streak = const StreakData();
      if (activeProfile != null) {
        streak = await _db.getStreak(activeProfile.id);
        if (!_isCurrent(generation)) return;
      }

      _allProfiles = profiles;
      _activeProfile = activeProfile;
      _streakData = streak;
    } catch (error) {
      AppLogger.info('HifzProfile', 'Profile initialization failed: $error');
    } finally {
      if (_isCurrent(generation)) {
        _isLoading = false;
        _safeNotify();
      }
    }
  }

  // ── Profile CRUD ──

  /// Create a new profile and set it as active.
  Future<void> createProfile(MemoryProfile profile) async {
    final generation = ++_profileGen;
    await _db.createProfile(profile);
    if (!_isCurrent(generation)) return;
    final profiles = await _db.getAllProfiles();
    if (!_isCurrent(generation)) return;
    _activeProfile = profile;
    _allProfiles = profiles;
    _streakData = const StreakData();
    _safeNotify();

    // On an account without a profile, this one takes the cloud slot.
    if (_auth.isSignedIn) {
      unawaited(_sync.syncProfile(_auth.uid!, profile));
    }
  }

  /// Switch to a different profile.
  Future<void> switchProfile(String profileId) async {
    final gen = ++_profileGen;
    await _db.switchProfile(profileId);
    if (!_isCurrent(gen)) return;
    final active = await _db.getActiveProfile();
    if (!_isCurrent(gen)) return;
    var streak = _streakData;
    if (active != null) {
      streak = await _db.getStreak(active.id);
      if (!_isCurrent(gen)) return;
    }
    _activeProfile = active;
    _streakData = streak;
    _safeNotify();
  }

  /// Update the active profile's settings.
  Future<void> updateProfile(MemoryProfile updatedProfile) async {
    final generation = ++_profileGen;
    final db = _db.pinned();
    await _sync.noteProfileEdited(updatedProfile.id);
    await db.updateProfile(updatedProfile);
    if (!_isCurrent(generation)) return;
    final profiles = await _db.getAllProfiles();
    if (!_isCurrent(generation)) return;
    if (_activeProfile?.id == updatedProfile.id) {
      _activeProfile = updatedProfile;
    }
    _allProfiles = profiles;
    _safeNotify();

    // Cloud sync (fire-and-forget)
    if (_auth.isSignedIn) {
      unawaited(_sync.syncProfile(_auth.uid!, updatedProfile));
    }
  }

  /// Delete a profile. If it's the active one, try to activate another.
  Future<void> deleteProfile(String profileId) async {
    final generation = ++_profileGen;
    await _db.deleteProfile(profileId);
    if (!_isCurrent(generation)) return;
    final profiles = await _db.getAllProfiles();
    if (!_isCurrent(generation)) return;
    _allProfiles = profiles;
    if (_activeProfile?.id == profileId) {
      if (_allProfiles.isNotEmpty) {
        await _db.switchProfile(_allProfiles.first.id);
        if (!_isCurrent(generation)) return;
        _activeProfile = _allProfiles.first;
        final streak = await _db.getStreak(_activeProfile!.id);
        if (!_isCurrent(generation)) return;
        _streakData = streak;
      } else {
        _activeProfile = null;
        _streakData = const StreakData();
      }
    }
    _safeNotify();
  }

  // ── Streak ──

  /// Record today as an active day for the current profile.
  Future<void> recordActiveDay() async {
    final profile = _activeProfile;
    if (profile == null) return;
    final generation = ++_profileGen;
    await _db.recordActiveDay(profile.id);
    if (!_isCurrent(generation)) return;
    final streak = await _db.getStreak(profile.id);
    if (!_isCurrent(generation)) return;
    _streakData = streak;
    _safeNotify();

    // Legacy cloud sync (fire-and-forget) — skipped for "facts" users.
    // NOTE: a standalone active-day has no fact kind in the §5 contract
    // (streak is derived from session facts); for facts users this event
    // stays in the optimistic local counter only.
    if (_auth.isSignedIn &&
        !(_writePathStore?.isFactsUser(_auth.uid) ?? false)) {
      unawaited(_sync.syncStreak(_auth.uid!, profile.id, _streakData));
    }
  }

  /// Get missed days for the current profile (excluding rest days).
  Future<int> getMissedDays() async {
    if (_activeProfile == null) return 0;
    return _db.getMissedDays(
      _activeProfile!.id,
      activeDays: _activeProfile!.activeDays,
    );
  }

  // ── Convenience ──

  /// Refresh all data from the database.
  Future<void> refresh() async {
    final generation = ++_profileGen;
    try {
      final profiles = await _db.getAllProfiles();
      if (!_isCurrent(generation)) return;
      final activeProfile = await _db.getActiveProfile();
      if (!_isCurrent(generation)) return;
      var streak = const StreakData();
      if (activeProfile != null) {
        streak = await _db.getStreak(activeProfile.id);
        if (!_isCurrent(generation)) return;
      }
      _allProfiles = profiles;
      _activeProfile = activeProfile;
      _streakData = streak;
    } finally {
      // It may have replaced the first load, which would have ended this.
      if (_isCurrent(generation)) {
        _isLoading = false;
        _safeNotify();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _db.file.removeListener(_onAccountChanged);
    _sync.localDataChanged.removeListener(_onLocalDataChanged);
    _sync.removeListener(_onSyncChanged);
    _profileGen++;
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_disposed) {
      super.notifyListeners();
    }
  }
}
