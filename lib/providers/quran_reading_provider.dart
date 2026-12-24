import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:jawhar/data/surah_metadata.dart';
import 'package:jawhar/models/quran_models.dart';
import 'package:jawhar/services/local_storage_service.dart';
import 'package:jawhar/services/local_verse_service.dart';
import 'package:jawhar/services/quran_api_service.dart';
import 'package:jawhar/services/mp3quran_service.dart';
import 'package:jawhar/services/mushaf_text.dart';
import 'package:jawhar/services/warsh_text_service.dart';
import 'package:jawhar/utils/app_logger.dart';

/// Provides Quran page data to the reading UI.
///
/// ## Offline-First Architecture
///
/// All verse and chapter data is served from the bundled `quran` package
/// (Hafs) or the bundled King Fahd Complex mushaf (Warsh) via [LocalVerseService]. This eliminates network dependency for core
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

  bool _disposed = false;
  Timer? _reciterLoadTimer;

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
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

  /// [save] is false when the choice comes from storage. Only
  /// `rewaya_switch.dart` calls this, because the reciter changes with it.
  Future<void> setRewaya(int rewaya, {bool save = true}) async {
    if (_selectedRewaya == rewaya) return;
    _selectedRewaya = rewaya;
    if (save) _storage?.saveRewaya(rewaya);
    await _applyRewaya();
  }

  /// Show the pages of the chosen rewaya. The Warsh mushaf is in the app
  /// bundle, so this never waits for the network.
  Future<void> _applyRewaya() async {
    if (_selectedRewaya == rewayaWarsh && !_warshTextService.isLoaded) {
      try {
        await _warshTextService.preload();
      } catch (e) {
        // Only a damaged install gets here. The pages stay in Hafs, with Hafs
        // numbers, and the log says why.
        AppLogger.error('Warsh', 'The bundled Warsh mushaf did not load', e);
      }
      if (_disposed) return;
    }
    MushafText.select(_selectedRewaya);
    _pageCache.clear();
    _chapters = _localService.getChapters(rewaya: _selectedRewaya);
    loadPage(_activePage);
  }

  QuranReadingProvider({LocalStorageService? storage, String language = 'en'})
    : _storage = storage,
      _language = language {
    // Load persisted rewaya preference
    _selectedRewaya = storage?.savedRewaya ?? 1;
    if (_selectedRewaya == rewayaWarsh && !_warshTextService.isLoaded) {
      unawaited(_applyRewaya());
    }
    MushafText.select(_selectedRewaya);

    // ── OFFLINE-FIRST STARTUP ──
    // Chapters: built instantly from local data (no API call)
    _chapters = _localService.getChapters(rewaya: _selectedRewaya);

    // Page 1: loaded instantly from local data (no API call)
    _verses = _localService.getVersesByPage(1, rewaya: _selectedRewaya);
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

    _hafsReciters = await _recitersOrStored(
      'hafs',
      () => _apiService.getReciters(language: _language),
      onError: (e) => _recitersError = '$e',
    );
    _warshReciters = await _recitersOrStored(
      'warsh',
      () => _mp3QuranService.getRecitersWithTimingInfo(
        rewaya: rewayaWarsh,
        language: _language,
      ),
      onError: (e) {
        if (_selectedRewaya == rewayaWarsh) _recitersError = '$e';
      },
    );
    if (_disposed) return;
    _isLoadingReciters = false;
    _safeNotify();
  }

  /// The list from the network, or the last one that arrived.
  Future<List<Reciter>> _recitersOrStored(
    String name,
    Future<List<Reciter>> Function() load, {
    required void Function(Object error) onError,
  }) async {
    try {
      final reciters = await load();
      if (reciters.isNotEmpty) _storage?.saveReciters(name, reciters);
      return reciters;
    } catch (e) {
      AppLogger.info('Reader', 'Failed to load the $name reciters: $e');
      final stored = _storage?.storedReciters(name) ?? const [];
      if (stored.isEmpty) onError(e);
      return stored;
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
    final verses = _localService.getVersesByPage(
      pageNumber,
      rewaya: _selectedRewaya,
    );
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
