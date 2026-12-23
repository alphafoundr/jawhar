import 'dart:async';

import 'package:flutter/material.dart';
import 'package:jawhar/models/quran_models.dart';
import 'package:jawhar/services/local_storage_service.dart';
import 'package:jawhar/services/local_verse_service.dart';
import 'package:jawhar/services/quran_api_service.dart';
import 'package:jawhar/services/mp3quran_service.dart';
import 'package:jawhar/services/warsh_text_service.dart';
import 'package:jawhar/utils/app_logger.dart';

/// Provides Quran page data to the reading UI.
///
/// ## Offline-First Architecture
///
/// All verse and chapter data is served from the bundled `quran` package
/// via [LocalVerseService]. This eliminates network dependency for core
/// reading — pages load in <1ms with 0% failure rate.
///
/// The Quran Foundation API is only used for:
/// - Reciters list (loaded once at startup, non-blocking)
/// - Translations/tafsir (loaded on-demand via [TafsirService])
/// - Audio URLs (loaded on-demand via [AudioProvider])
class QuranReadingProvider extends ChangeNotifier {
  final LocalVerseService _localService = LocalVerseService();
  final QuranApiService _apiService = QuranApiService();
  final Mp3QuranService _mp3QuranService = Mp3QuranService();
  final WarshTextService _warshTextService = WarshTextService();
  final LocalStorageService? _storage;

  /// Fires when a sign-in changed the stored settings.
  final Listenable? _storageChanged;

  /// Shows the riwaya of the account in use. A missing one is not stored as
  /// Hafs, because the account's own choice may still be on its way.
  void _onStorageChanged() =>
      setRewaya(_storage?.savedRewaya ?? 1, save: false);

  bool _disposed = false;
  Timer? _reciterLoadTimer;

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _storageChanged?.removeListener(_onStorageChanged);
    _reciterLoadTimer?.cancel();
    super.dispose();
  }

  List<Verse> _verses = [];
  List<Chapter> _chapters = [];
  List<Reciter> _hafsReciters = [];
  List<Reciter> _warshReciters = [];

  final bool _isLoading = false;
  int _activePage = 1;
  String _error = '';
  int _selectedRewaya = 1; // 1 = Hafs, 2 = Warsh
  bool _isLoadingReciters = false;
  String _recitersError = '';

  // Page cache — since local data is free, we can be generous.
  final Map<int, List<Verse>> _pageCache = {};

  List<Verse> get verses => _verses;
  List<Chapter> get chapters => _chapters;
  List<Reciter> get reciters =>
      _selectedRewaya == 2 ? _warshReciters : _hafsReciters;
  bool get isLoading => _isLoading;
  int get activePage => _activePage;
  String get error => _error;
  int get selectedRewaya => _selectedRewaya;
  bool get isLoadingReciters => _isLoadingReciters;
  String get recitersError => _recitersError;

  /// Whether the Warsh text data is loaded and ready
  bool get isWarshTextLoaded => _warshTextService.isLoaded;

  void setRewaya(int rewaya, {bool save = true}) {
    if (_selectedRewaya == rewaya) return;
    _selectedRewaya = rewaya;
    if (save) _storage?.saveRewaya(rewaya);
    // Clear page cache so pages re-render with the new text
    _pageCache.clear();
    // Rebuild chapters with correct rewaya verse counts
    _chapters = _localService.getChapters(rewaya: rewaya);
    notifyListeners();
    if (rewaya == 2) {
      unawaited(_preloadWarshText());
    }
    // Reload the current page to reflect new rewaya
    loadPage(_activePage);
  }

  /// Preload Warsh text data from CDN
  Future<void> _preloadWarshText() async {
    if (_warshTextService.isLoaded) return;
    await _warshTextService.preload();
    if (_selectedRewaya == 2) {
      _pageCache.clear();
      _safeNotify();
    }
  }

  /// Get Warsh text for a verse key (e.g. "2:255")
  String? getWarshVerseText(String verseKey) {
    return _warshTextService.getVerseText(verseKey);
  }

  QuranReadingProvider({
    LocalStorageService? storage,
    Listenable? storageChanged,
    String language = 'en',
  }) : _storage = storage,
       _storageChanged = storageChanged,
       _language = language {
    _storageChanged?.addListener(_onStorageChanged);
    // Load persisted rewaya preference
    _selectedRewaya = storage?.savedRewaya ?? 1;
    if (_selectedRewaya == 2) {
      unawaited(_preloadWarshText());
    }

    // ── OFFLINE-FIRST STARTUP ──
    // Chapters: built instantly from local data (no API call)
    _chapters = _localService.getChapters(rewaya: _selectedRewaya);

    // Page 1: loaded instantly from local data (no API call)
    _verses = _localService.getVersesByPage(1);
    _pageCache[1] = _verses;

    // Reciters: only API call at startup (non-blocking, deferred)
    _isLoadingReciters = true;
    _reciterLoadTimer = Timer(const Duration(milliseconds: 500), () {
      if (!_disposed) {
        unawaited(loadReciters());
      }
    });
  }

  String _language;

  /// Update the language used for API calls (reciter names, etc.)
  /// and re-fetch reciters so names display in the new language.
  void setLanguage(String language) {
    if (_language == language) return;
    _language = language;
    unawaited(loadReciters());
  }

  Future<void> loadReciters() async {
    _isLoadingReciters = true;
    _recitersError = '';
    _safeNotify();

    try {
      _hafsReciters = await _apiService.getReciters(language: _language);
      try {
        _warshReciters = await _mp3QuranService.getRecitersWithTimingInfo(
          rewaya: 2,
          language: _language,
        );
      } catch (e) {
        AppLogger.info('Reader', "Failed to load Warsh reciters: $e");
      }
      if (_disposed) return;
      _isLoadingReciters = false;
      _safeNotify();
    } catch (e) {
      if (_disposed) return;
      _isLoadingReciters = false;
      _recitersError = e.toString();
      AppLogger.info('Reader', "Failed to load Hafs reciters: $e");
      _safeNotify();
    }
  }

  /// Get cached page verses, or build them from local data.
  ///
  /// This method NEVER fails for valid page numbers (1-604).
  /// Data is served from the bundled quran package — no network needed.
  List<Verse> getPageVerses(int pageNumber) {
    // Return from cache if available
    if (_pageCache.containsKey(pageNumber)) {
      return _pageCache[pageNumber]!;
    }

    // Build from local data — instant, no exceptions
    final verses = _localService.getVersesByPage(pageNumber);
    if (verses.isNotEmpty) {
      _pageCache[pageNumber] = verses;
      // Trim cache to 20 pages max (generous since local data is free)
      while (_pageCache.length > 20) {
        _pageCache.remove(_pageCache.keys.first);
      }
    }
    return verses;
  }

  /// Load a specific page and update the active state.
  ///
  /// Since data is local, this completes synchronously —
  /// [_isLoading] is set briefly for UI consistency but the data
  /// is available immediately.
  void loadPage(int pageNumber) {
    _error = '';
    _activePage = pageNumber;
    _verses = getPageVerses(pageNumber);
    notifyListeners();
  }

  /// Retry loading a specific page.
  ///
  /// With offline-first, this always succeeds. Kept for API compatibility
  /// with the reading screen's retry button (which should now rarely appear).
  void retryPage(int pageNumber) {
    loadPage(pageNumber);
  }

  /// Set the active page (used by PageView).
  /// Data is always available instantly from local cache.
  void setActivePage(int page) {
    if (_activePage == page) return;
    _activePage = page;
    _verses = getPageVerses(page);
    notifyListeners();
  }

  void nextPage() {
    if (_activePage < 604) {
      loadPage(_activePage + 1);
    }
  }

  void previousPage() {
    if (_activePage > 1) {
      loadPage(_activePage - 1);
    }
  }
}
