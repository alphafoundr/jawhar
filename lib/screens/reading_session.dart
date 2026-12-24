import 'dart:async';

import 'package:flutter/services.dart';
import 'package:jawhar/providers/audio_provider.dart';
import 'package:jawhar/providers/context_provider.dart';
import 'package:jawhar/providers/locale_provider.dart';
import 'package:jawhar/providers/quran_reading_provider.dart';
import 'package:jawhar/providers/theme_provider.dart';
import 'package:jawhar/providers/werd_provider.dart';
import 'package:jawhar/services/local_storage_service.dart';
import 'package:jawhar/theme/geist_typography.dart';
import 'package:jawhar/widgets/overlays.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// What a reading screen does whatever it looks like: turn pages, follow the
/// recitation, remember the last page, count the daily werd and open the
/// sheets. The present screen and the 2.0 screen share it.
mixin ReadingSession<T extends StatefulWidget> on State<T> {
  // PageView for swipe navigation (RTL: page 1 is rightmost)
  late PageController pageController;
  static const int totalPages = 604;

  int get initialPage;

  bool isFullScreen = false;

  // Track audio verse changes for auto-page-sliding
  String? _lastActiveVerseKey;

  // Saved reference to avoid context.read in dispose
  late final AudioProvider audioProvider;
  late final ThemeProvider themeProvider;

  // Werd progress tracking
  final Set<int> _readPagesInSession = {};
  Timer? _pageReadTimer;
  bool _hasExceededGoalThisSession = false;

  @override
  void initState() {
    super.initState();
    final startPage = initialPage;

    // RTL: page 1 starts at the end of the PageView.
    // keepPage: false prevents PageStorage from restoring the old position
    // when the Consumer rebuilds the PageView on subsequent visits.
    pageController = PageController(
      initialPage: totalPages - startPage,
      keepPage: false,
    );

    // Set provider state after the first frame to avoid rebuild race
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<QuranReadingProvider>().setActivePage(startPage);

      // Wire locale to ContextProvider for language-aware translations/tafsirs
      final locale = context.read<LocaleProvider>().locale.languageCode;
      final ctxProvider = context.read<ContextProvider>();
      ctxProvider.setLocale(locale);
      // Ensure asbab al-nuzul dataset is loaded
      ctxProvider.ensureAsbabLoaded();
    });

    // Save ref for dispose, initialize _lastActiveVerseKey
    audioProvider = context.read<AudioProvider>();
    themeProvider = context.read<ThemeProvider>();
    _lastActiveVerseKey = audioProvider.activeVerseKey;
    audioProvider.addListener(_onAudioChanged);

    // Track initial page for Werd progress
    _startPageReadTimer(startPage);
  }

  @override
  void dispose() {
    _pageReadTimer?.cancel();
    audioProvider.removeListener(_onAudioChanged);
    pageController.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(themeProvider.systemOverlayStyle);
    super.dispose();
  }

  /// When the active verse key changes, check if we need to slide to a new page.
  void _onAudioChanged() {
    if (!mounted) return;

    final verseKey = audioProvider.activeVerseKey;

    if (verseKey == null || verseKey == _lastActiveVerseKey) return;
    _lastActiveVerseKey = verseKey;
    onRecitedVerse();

    // Check if the currently playing verse is on the current page
    final readingProvider = context.read<QuranReadingProvider>();
    final currentPageVerses = readingProvider.verses;

    final isOnCurrentPage = currentPageVerses.any(
      (v) => v.coveredKeys.contains(verseKey),
    );
    if (isOnCurrentPage) return;

    // The verse is NOT on the current page — find which page it belongs to
    _findAndSlideTo(verseKey, readingProvider);
  }

  /// The recitation reached another verse. The page has not followed yet.
  void onRecitedVerse() {}

  /// The user or the recitation turned the page.
  @mustCallSuper
  void onPageChanged(int index) {
    final page = totalPages - index;
    final readingProvider = context.read<QuranReadingProvider>();
    readingProvider.setActivePage(page);

    // Save last-read position for the Home Screen hero card
    _saveLastReadPosition(page, readingProvider);

    // Track Werd reading progress
    _startPageReadTimer(page);

    // Prefetch adjacent page translations
    context.read<ContextProvider>().prefetchAdjacentPages(page);
  }

  /// Find the page containing this verse key and slide to it
  void _findAndSlideTo(String verseKey, QuranReadingProvider readingProvider) {
    final currentPage = readingProvider.activePage;

    // Try the next page first (most common case: audio advancing forward)
    final nextPage = currentPage + 1;
    if (nextPage <= totalPages) {
      final nextVerses = readingProvider.getPageVerses(nextPage);
      if (nextVerses.any((v) => v.coveredKeys.contains(verseKey))) {
        goToPage(nextPage);
        return;
      }
    }

    // Try previous page (less common but possible with RTL)
    final prevPage = currentPage - 1;
    if (prevPage >= 1) {
      final prevVerses = readingProvider.getPageVerses(prevPage);
      if (prevVerses.any((v) => v.coveredKeys.contains(verseKey))) {
        goToPage(prevPage);
        return;
      }
    }
  }

  void toggleFullScreen() {
    setState(() {
      isFullScreen = !isFullScreen;
      if (isFullScreen) {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      } else {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        SystemChrome.setSystemUIOverlayStyle(themeProvider.systemOverlayStyle);
      }
    });
  }

  void showOverlay(Widget Function(BuildContext sheetContext) sheetBuilder) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true, // Allow sheets to be taller if needed
      backgroundColor: Colors.transparent, // Required for custom sheet shapes
      constraints: const BoxConstraints(maxWidth: 680),
      builder: (sheetContext) {
        return ExcludeSemantics(
          child: Padding(
            padding: EdgeInsets.only(
              top:
                  MediaQuery.of(sheetContext).size.height *
                  0.1, // Leave top space
            ),
            child: DefaultTextStyle(
              style: TextStyle(fontFamily: 'Inter'),
              child: sheetBuilder(sheetContext),
            ),
          ),
        );
      },
    );
  }

  void openReciterMenu() {
    showOverlay((ctx) => ReciterMenuSheet(onClose: () => Navigator.pop(ctx)));
  }

  void openAudioSettings() {
    showOverlay((ctx) => AudioSettingsSheet(onClose: () => Navigator.pop(ctx)));
  }

  void openNavMenu({String initialTab = 'surah'}) {
    showOverlay(
      (ctx) => NavMenuSheet(
        initialTab: initialTab,
        onClose: () => Navigator.pop(ctx),
        onPageSelected: (page) {
          Navigator.pop(ctx); // Close sheet
          goToPage(page);
        },
      ),
    );
  }

  void openThemePicker() {
    showOverlay((ctx) => ThemePickerSheet(onClose: () => Navigator.pop(ctx)));
  }

  void goToPage(int page) {
    final readingProvider = context.read<QuranReadingProvider>();
    readingProvider.loadPage(page);
    pageController.jumpToPage(totalPages - page);
  }

  /// Persist the current reading position for the Home Screen hero card.
  void _saveLastReadPosition(int page, QuranReadingProvider provider) {
    String surahName = 'Page $page';
    String? verseKey;
    if (provider.verses.isNotEmpty && provider.chapters.isNotEmpty) {
      final firstVerse = provider.verses.first;
      final chapterId = int.tryParse(firstVerse.verseKey.split(':').first) ?? 1;
      final chapter = provider.chapters.firstWhere(
        (c) => c.id == chapterId,
        orElse: () => provider.chapters.first,
      );
      surahName = chapter.nameSimple;
      verseKey = firstVerse.verseKey;
    }
    context.read<LocalStorageService>().saveLastRead(
      page: page,
      surahName: surahName,
      verseKey: verseKey,
    );
  }

  // ── Werd Progress Tracking ───────────────────────────────────────────────

  void _startPageReadTimer(int page) {
    _pageReadTimer?.cancel();

    // If already read this session, don't start timer again
    if (_readPagesInSession.contains(page)) return;

    final werdProvider = context.read<WerdProvider>();
    if (!werdProvider.hasWerd || werdProvider.config?.isEnabled != true) return;

    _pageReadTimer = Timer(const Duration(seconds: 5), () {
      if (!mounted) return;
      _markPageAsRead(page);
    });
  }

  void _markPageAsRead(int page) {
    final werdProvider = context.read<WerdProvider>();
    if (!werdProvider.hasWerd || werdProvider.config?.isEnabled != true) return;
    if (_readPagesInSession.contains(page)) return;

    _readPagesInSession.add(page);

    final config = werdProvider.config!;
    final int oldRead = config.pagesReadToday;
    final int target = config.todayTarget;

    werdProvider.incrementProgress(1);
    final int newRead = oldRead + 1;

    _checkWerdMilestones(oldRead, newRead, target);
  }

  void _checkWerdMilestones(int oldRead, int newRead, int target) {
    if (target == 0) return;

    String? message;
    IconData? icon;
    Color? iconColor;

    if (oldRead < target / 2 && newRead >= target / 2) {
      if (newRead < target) {
        message = "Halfway there! Keep it up.";
        icon = LucideIcons.star;
        iconColor = Colors.orangeAccent;
      }
    } else if (oldRead < target * 0.8 &&
        newRead >= target * 0.8 &&
        newRead < target) {
      message = "Almost there! Just a bit more.";
      icon = LucideIcons.flame;
      iconColor = Colors.orangeAccent;
    } else if (oldRead < target && newRead >= target) {
      message = "Masha'Allah! Daily Goal Completed!";
      icon = LucideIcons.checkCircle2;
      iconColor = Colors.green;
    } else if (oldRead == target &&
        newRead > target &&
        !_hasExceededGoalThisSession) {
      message = "Exceeding your daily goal! May Allah reward you.";
      icon = LucideIcons.heart;
      iconColor = Colors.pinkAccent;
      _hasExceededGoalThisSession = true;
    }

    if (message != null) {
      _showWerdSnackbar(message, icon, iconColor);
    }
  }

  void _showWerdSnackbar(String message, IconData? icon, Color? iconColor) {
    if (!mounted) return;
    final theme = context.read<ThemeProvider>();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            if (icon != null) ...[
              Icon(icon, color: iconColor ?? theme.accentColor, size: 20),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  fontFamily: GeistTypography.primaryFontFamily,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: theme.primaryText,
                ),
              ),
            ),
          ],
        ),
        backgroundColor: theme.cardColor,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(theme.radiusLg),
        ),
        margin: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        duration: const Duration(seconds: 4),
        elevation: 4,
      ),
    );
  }
}
