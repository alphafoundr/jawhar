import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:jawhar/models/quran_models.dart';
import 'package:jawhar/models/werd_models.dart';
import 'package:jawhar/services/cloud_settings.dart';

/// Persists user reading state using SharedPreferences.
class LocalStorageService {
  static const _keyLastPage = 'last_read_page';
  static const _keyLastSurah = 'last_read_surah';
  static const _keyLastVerseKey = 'last_read_verse_key';
  static const _keyLastTimestamp = 'last_read_timestamp';
  static const _keyHasReadingHistory = 'has_reading_history';
  static const _keyWerdConfig = 'werd_config';
  static const _keyRewaya = 'user_rewaya';
  static const _keyOnboardingComplete = 'onboarding_complete';
  static const _keyReadingMode = 'reading_mode';
  static const _keyCenterLock = 'center_lock_enabled';
  static const _keyAutoScrollSpeed = 'auto_scroll_speed';
  static const _keyBookmarks = 'bookmarks';
  static const _keySessionGuidedMode = 'session_guided_mode';

  final SharedPreferences _prefs;

  LocalStorageService(this._prefs);

  /// Save the user's current reading position.
  void saveLastRead({
    required int page,
    required String surahName,
    String? verseKey,
  }) {
    _prefs.setInt(_keyLastPage, page);
    _prefs.setString(_keyLastSurah, surahName);
    if (verseKey != null) _prefs.setString(_keyLastVerseKey, verseKey);
    _prefs.setInt(_keyLastTimestamp, DateTime.now().millisecondsSinceEpoch);
    _prefs.setBool(_keyHasReadingHistory, true);
    _prefs.remove('last_read_date_estimated');
  }

  /// Returns the last read position, or null if none saved.
  LastReadPosition? getLastRead() {
    final page = _prefs.getInt(_keyLastPage);
    final surah = _prefs.getString(_keyLastSurah);
    if (page == null || surah == null) return null;

    return LastReadPosition(
      page: page,
      surahName: surah,
      verseKey: _prefs.getString(_keyLastVerseKey),
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        _prefs.getInt(_keyLastTimestamp) ?? 0,
      ),
    );
  }

  /// Whether the user has ever read something.
  bool get hasReadingHistory => _prefs.getBool(_keyHasReadingHistory) ?? false;

  // ── Rewaya (Qira'at) Preference ──

  /// Save the user's preferred rewaya (1 = Hafs, 2 = Warsh).
  void saveRewaya(int rewaya) => _prefs.setInt(_keyRewaya, rewaya);

  /// Returns the saved rewaya, or null if not yet set.
  int? get savedRewaya => _prefs.getInt(_keyRewaya);

  // ── Reciter lists, for use without a network ──

  void saveReciters(String name, List<Reciter> reciters) => _prefs.setString(
    'reciters_$name',
    jsonEncode([for (final r in reciters) r.toJson()]),
  );

  List<Reciter> storedReciters(String name) {
    try {
      final json = jsonDecode(_prefs.getString('reciters_$name') ?? '[]');
      return [
        for (final r in json as List)
          Reciter.fromStored(r as Map<String, dynamic>),
      ];
    } catch (_) {
      return const []; // A damaged copy is replaced by the next download.
    }
  }

  // ── Default Reciter Preference ──
  static const _keyDefaultReciterId = 'default_reciter_id';
  static const _keyDefaultReciterName = 'default_reciter_name';
  static const _keyDefaultReciterApiSource = 'default_reciter_api_source';
  static const _keyDefaultReciterServerUrl = 'default_reciter_server_url';
  static const _keyDefaultReciterMoshafId = 'default_reciter_moshaf_id';

  /// Save the user's preferred default reciter.
  void saveDefaultReciter({
    required int id,
    required String name,
    required String apiSource,
    String? serverUrl,
    int? moshafId,
  }) {
    _prefs.setInt(_keyDefaultReciterId, id);
    _prefs.setString(_keyDefaultReciterName, name);
    _prefs.setString(_keyDefaultReciterApiSource, apiSource);
    if (serverUrl != null) {
      _prefs.setString(_keyDefaultReciterServerUrl, serverUrl);
    } else {
      _prefs.remove(_keyDefaultReciterServerUrl);
    }
    if (moshafId != null) {
      _prefs.setInt(_keyDefaultReciterMoshafId, moshafId);
    } else {
      _prefs.remove(_keyDefaultReciterMoshafId);
    }
  }

  /// Getters for default reciter details.
  int? get defaultReciterId => _prefs.getInt(_keyDefaultReciterId);
  String? get defaultReciterName => _prefs.getString(_keyDefaultReciterName);
  String? get defaultReciterApiSource =>
      _prefs.getString(_keyDefaultReciterApiSource);
  String? get defaultReciterServerUrl =>
      _prefs.getString(_keyDefaultReciterServerUrl);
  int? get defaultReciterMoshafId => _prefs.getInt(_keyDefaultReciterMoshafId);

  // ── Onboarding ──

  /// Whether the user has completed the onboarding flow.
  bool get hasCompletedOnboarding =>
      _prefs.getBool(_keyOnboardingComplete) ?? false;

  /// Mark onboarding as complete.
  void setOnboardingComplete() => _prefs.setBool(_keyOnboardingComplete, true);

  // ── Werd (Daily Recitation) ──

  /// Save the user's werd configuration.
  void saveWerdConfig(WerdConfig config) {
    _prefs.setString(_keyWerdConfig, config.encode());
  }

  /// Returns the saved werd configuration, or null if none set.
  WerdConfig? getWerdConfig() {
    return WerdConfig.decode(_prefs.getString(_keyWerdConfig));
  }

  /// Clear the saved werd configuration.
  void clearWerdConfig() {
    _prefs.remove(_keyWerdConfig);
  }

  // ── Reading Mode Settings ──

  /// Save the user's reading mode ('page' or 'scroll').
  void saveReadingMode(String mode) => _prefs.setString(_keyReadingMode, mode);

  /// Returns the saved reading mode, or null if not set.
  String? get savedReadingMode => _prefs.getString(_keyReadingMode);

  /// Save center lock preference.
  void saveCenterLock(bool enabled) => _prefs.setBool(_keyCenterLock, enabled);

  /// Returns center lock preference (default true).
  bool get savedCenterLock => _prefs.getBool(_keyCenterLock) ?? true;

  /// Save auto-scroll speed.
  void saveAutoScrollSpeed(double speed) =>
      _prefs.setDouble(_keyAutoScrollSpeed, speed);

  /// Returns saved auto-scroll speed (default 1.0).
  double get savedAutoScrollSpeed =>
      _prefs.getDouble(_keyAutoScrollSpeed) ?? 1.0;

  // ── Session Settings ──

  /// Save session guided mode preference.
  void saveSessionGuidedMode(bool isGuided) =>
      _prefs.setBool(_keySessionGuidedMode, isGuided);

  /// Returns session guided mode preference (default true).
  bool get savedSessionGuidedMode =>
      _prefs.getBool(_keySessionGuidedMode) ?? true;

  // ── Bookmarks ──

  /// Save bookmarks as a JSON string.
  void saveBookmarks(String json) => _prefs.setString(_keyBookmarks, json);

  /// Returns the saved bookmarks JSON, or null if none.
  String? getBookmarks() => _prefs.getString(_keyBookmarks);

  // ── Bookmark Collections ──
  static const _keyBookmarkCollections = 'bookmark_collections';

  void saveCollections(String json) =>
      _prefs.setString(_keyBookmarkCollections, json);

  String? getCollections() => _prefs.getString(_keyBookmarkCollections);

  /// Remembers a deletion, so that the next merge does not bring the item back
  /// from the account.
  void noteBookmarkDeleted(String id) => noteDeleted(_prefs, 'bookmarks', id);

  void noteCollectionDeleted(String id) =>
      noteDeleted(_prefs, 'bookmark_collections', id);

  // ── Starter profile ──

  /// The starter profile exactly as the first open generated it, or null when
  /// the person chose something in it.
  String? get generatedStarter => _prefs.getString('starter_profile');

  Future<void> saveGeneratedStarter(String json) =>
      _prefs.setString('starter_profile', json);

  // ── Erase ──

  /// How the app looks and behaves on this device. [eraseUserData] keeps
  /// these and removes every other key, so a new key that holds something
  /// about the person is erased without a change here.
  static const _deviceSettings = {
    'app_locale',
    'app_theme',
    'audio_offset_ms',
    'sync.datasetEpoch',
    'sync.minSupportedBuild',
    _keyRewaya,
    _keyOnboardingComplete,
    _keyReadingMode,
    _keyCenterLock,
    _keyAutoScrollSpeed,
    _keySessionGuidedMode,
  };
  static const _deviceSettingPrefixes = [
    'default_reciter_',
    'notif_',
    'spotlight_',
    // Lists that anyone can download, kept for use without a network.
    'reciters_',
    // The counts are per install. Without these, an opt-out would end with a
    // sign-in, and an erased device would count as a new install.
    'usage_counts_',
  ];

  static bool _isDeviceSetting(String key) =>
      _deviceSettings.contains(key) ||
      _deviceSettingPrefixes.any(key.startsWith);

  /// Device settings that also travel with the account. Someone else's sign-in
  /// must not send them to the wrong one.
  static const _accountSettings = {
    _keyRewaya,
    _keyOnboardingComplete,
    _keyReadingMode,
    _keyCenterLock,
    _keyAutoScrollSpeed,
  };

  /// Whether a value is set aside when another account takes over this device.
  /// A key added later is, unless it is listed as a device setting.
  static bool belongsToAccount(String key) {
    if (key.startsWith('account.')) return false;
    // These carry their account's uid, except the edits of a profile.
    if (key.startsWith('sync.')) return key.startsWith('sync.profileEdited.');
    return _accountSettings.contains(key) || !_isDeviceSetting(key);
  }

  /// Removes what the person did or saved on this device: reading position,
  /// bookmarks, werd and sync markers. What is kept for other accounts stays.
  Future<void> eraseUserData() async {
    for (final key in _prefs.getKeys().toList()) {
      if (_isDeviceSetting(key) || key.startsWith('account.')) continue;
      await _prefs.remove(key);
    }
  }
}

/// Simple data class for last read position.
class LastReadPosition {
  final int page;
  final String surahName;
  final String? verseKey;
  final DateTime timestamp;

  const LastReadPosition({
    required this.page,
    required this.surahName,
    this.verseKey,
    required this.timestamp,
  });

  /// Friendly time description (e.g. "2 hours ago", "Yesterday").
  String get timeAgo {
    final diff = DateTime.now().difference(timestamp);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays == 1) return 'Yesterday';
    return '${diff.inDays} days ago';
  }

  /// Localized version of timeAgo using app localizations.
  String timeAgoLocalized(dynamic l) {
    final diff = DateTime.now().difference(timestamp);
    try {
      if (diff.inMinutes < 1) return l!.homeJustNow;
      if (diff.inMinutes < 60) return '${diff.inMinutes}${l!.homeMinAgo}';
      if (diff.inHours < 24) return '${diff.inHours}${l!.homeHourAgo}';
      if (diff.inDays == 1) return l!.homeYesterday;
      return '${diff.inDays} ${l!.homeDaysAgo}';
    } catch (_) {
      return timeAgo;
    }
  }
}
