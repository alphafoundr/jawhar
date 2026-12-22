import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:jawhar/providers/quran_reading_provider.dart';
import 'package:jawhar/providers/audio_provider.dart';
import 'package:jawhar/providers/context_provider.dart';
import 'package:jawhar/providers/theme_provider.dart';
import 'package:jawhar/providers/werd_provider.dart';
import 'package:jawhar/models/quran_models.dart';
import 'package:jawhar/widgets/audio_player_bridge.dart';
import 'package:jawhar/widgets/bottom_dock.dart';
import 'package:jawhar/widgets/context/tafsir_sheet.dart';
import 'package:jawhar/widgets/context/translation_overlay.dart';
import 'package:jawhar/widgets/context/translation_text.dart';
import 'package:jawhar/widgets/overlays.dart';
import 'package:jawhar/widgets/reading_canvas.dart';
import 'package:jawhar/providers/bookmark_provider.dart';
import 'package:jawhar/utils/verse_ref_formatter.dart';
import 'package:jawhar/utils/app_logger.dart';
import 'package:jawhar/services/mushaf_text.dart';
import 'package:jawhar/services/tafsir_service.dart';

import 'package:jawhar/widgets/top_nav_bar.dart';
import 'package:jawhar/services/local_storage_service.dart';
import 'package:jawhar/providers/locale_provider.dart';
import 'package:jawhar/l10n/app_localizations.dart';
import 'package:quran/quran.dart' as quran;
import 'package:jawhar/theme/geist_typography.dart';
import 'package:jawhar/screens/tablet_reading_view.dart';

class ReadingScreen extends StatelessWidget {
  final int initialPage;
  const ReadingScreen({super.key, this.initialPage = 1});

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    if (width >= 900) {
      return TabletReadingView(initialPage: initialPage);
    }
    return MobileReadingView(initialPage: initialPage);
  }
}

class MobileReadingView extends StatefulWidget {
  final int initialPage;
  const MobileReadingView({super.key, this.initialPage = 1});

  @override
  State<MobileReadingView> createState() => _MobileReadingViewState();
}

class _MobileReadingViewState extends State<MobileReadingView> {
  String readMode = 'read';

  bool isAudioExpanded = false;
  bool isFullScreen = false;

  /// The verse the user selected. The play button starts from it.
  int? _selectedVerseId;

  // PageView for swipe navigation (RTL: page 1 is rightmost)
  late PageController _pageController;
  static const int _totalPages = 604;

  // Track audio verse changes for auto-page-sliding
  String? _lastActiveVerseKey;

  // Saved reference to avoid context.read in dispose
  late final AudioProvider _audioProvider;
  late final ThemeProvider _themeProvider;

  // Werd progress tracking
  final Set<int> _readPagesInSession = {};
  Timer? _pageReadTimer;
  bool _hasExceededGoalThisSession = false;

  @override
  void initState() {
    super.initState();
    final startPage = widget.initialPage;

    // RTL: page 1 starts at the end of the PageView.
    // keepPage: false prevents PageStorage from restoring the old position
    // when the Consumer rebuilds the PageView on subsequent visits.
    _pageController = PageController(
      initialPage: _totalPages - startPage,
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
    _audioProvider = context.read<AudioProvider>();
    _themeProvider = context.read<ThemeProvider>();
    _lastActiveVerseKey = _audioProvider.activeVerseKey;
    _audioProvider.addListener(_onAudioChanged);

    // Track initial page for Werd progress
    _startPageReadTimer(startPage);
  }

  @override
  void dispose() {
    _pageReadTimer?.cancel();
    _audioProvider.removeListener(_onAudioChanged);
    _pageController.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(_themeProvider.systemOverlayStyle);
    super.dispose();
  }

  /// When the active verse key changes, check if we need to slide to a new page.
  void _onAudioChanged() {
    if (!mounted) return;

    final verseKey = _audioProvider.activeVerseKey;

    if (verseKey == null || verseKey == _lastActiveVerseKey) return;
    _lastActiveVerseKey = verseKey;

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

  /// Find the page containing this verse key and slide to it
  void _findAndSlideTo(String verseKey, QuranReadingProvider readingProvider) {
    final currentPage = readingProvider.activePage;

    // Try the next page first (most common case: audio advancing forward)
    final nextPage = currentPage + 1;
    if (nextPage <= _totalPages) {
      final nextVerses = readingProvider.getPageVerses(nextPage);
      if (nextVerses.any((v) => v.coveredKeys.contains(verseKey))) {
        _goToPage(nextPage);
        return;
      }
    }

    // Try previous page (less common but possible with RTL)
    final prevPage = currentPage - 1;
    if (prevPage >= 1) {
      final prevVerses = readingProvider.getPageVerses(prevPage);
      if (prevVerses.any((v) => v.coveredKeys.contains(verseKey))) {
        _goToPage(prevPage);
        return;
      }
    }
  }

  void _toggleFullScreen() {
    setState(() {
      isFullScreen = !isFullScreen;
      if (isFullScreen) {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      } else {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        SystemChrome.setSystemUIOverlayStyle(_themeProvider.systemOverlayStyle);
      }
    });
  }

  void _showOverlay(Widget Function(BuildContext sheetContext) sheetBuilder) {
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

  void _openReciterMenu() {
    _showOverlay((ctx) => ReciterMenuSheet(onClose: () => Navigator.pop(ctx)));
  }

  void _openAudioSettings() {
    _showOverlay(
      (ctx) => AudioSettingsSheet(onClose: () => Navigator.pop(ctx)),
    );
  }

  void _openNavMenu() {
    _showOverlay(
      (ctx) => NavMenuSheet(
        onClose: () => Navigator.pop(ctx),
        onPageSelected: (page) {
          Navigator.pop(ctx); // Close sheet
          _goToPage(page);
        },
      ),
    );
  }

  void _openThemePicker() {
    _showOverlay((ctx) => ThemePickerSheet(onClose: () => Navigator.pop(ctx)));
  }

  void _goToPage(int page) {
    final readingProvider = context.read<QuranReadingProvider>();
    readingProvider.loadPage(page);
    _pageController.jumpToPage(_totalPages - page);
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

  /// Switch to translation mode and highlight a specific verse.
  void _switchToTranslationMode(String verseKey) {
    final ctxProvider = context.read<ContextProvider>();
    ctxProvider.setHighlightVerse(verseKey);
    setState(() => readMode = 'tafsir');
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();

    return Scaffold(
      backgroundColor: theme.scaffoldBackground,
      body: ExcludeSemantics(
        child: Stack(
          children: [
            // Reading Canvas — PageView for swipe navigation
            Consumer<QuranReadingProvider>(
              builder: (context, readingProvider, child) {
                // Force LTR so swipe direction is always consistent:
                // drag left→right = next page. Our index math already
                // handles the Quran's RTL page ordering.
                return Directionality(
                  textDirection: TextDirection.ltr,
                  child: PageView.builder(
                    controller: _pageController,
                    reverse: false,
                    itemCount: _totalPages,
                    onPageChanged: (index) {
                      final page = _totalPages - index;
                      readingProvider.setActivePage(page);

                      // Save last-read position for the Home Screen hero card
                      _saveLastReadPosition(page, readingProvider);

                      // Track Werd reading progress
                      _startPageReadTimer(page);

                      // Prefetch adjacent page translations
                      context.read<ContextProvider>().prefetchAdjacentPages(
                        page,
                      );
                    },
                    itemBuilder: (context, index) {
                      final page = _totalPages - index;
                      return QuranPage(
                        pageNumber: page,
                        onCanvasTapped: _toggleFullScreen,
                        readMode: readMode,
                        onTranslateVerse: _switchToTranslationMode,
                        selectedVerseId: _selectedVerseId,
                        onVerseSelected: (id) =>
                            setState(() => _selectedVerseId = id),
                      );
                    },
                  ),
                );
              },
            ),

            // Top Nav Bar
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: AnimatedSlide(
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOutCubic,
                offset: isFullScreen ? const Offset(0, -1.2) : Offset.zero,
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 680),
                    child: TopNavBar(
                      readMode: readMode,
                      onReadModeChanged: (mode) =>
                          setState(() => readMode = mode),
                      onThemeTapped: _openThemePicker,
                      onNavMenuTapped: _openNavMenu,
                      isBookmarked: context
                          .watch<BookmarkProvider>()
                          .isPageBookmarked(
                            context.watch<QuranReadingProvider>().activePage,
                          ),
                      onBookmarkTapped: () {
                        final rp = context.read<QuranReadingProvider>();
                        final l = AppLocalizations.of(context);
                        String sName = '';
                        if (rp.verses.isNotEmpty) {
                          final chId =
                              int.tryParse(
                                rp.verses.first.verseKey.split(':')[0],
                              ) ??
                              1;
                          sName = VerseRefFormatter.surahName(
                            chId,
                            l!.localeName,
                          );
                        }
                        final added = context
                            .read<BookmarkProvider>()
                            .togglePageBookmark(
                              pageNumber: rp.activePage,
                              surahName: sName,
                            );
                        ScaffoldMessenger.of(context).clearSnackBars();
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              added
                                  ? '${l!.homePage} ${rp.activePage} bookmarked'
                                  : 'Bookmark removed',
                              style: TextStyle(
                                fontFamily: GeistTypography.primaryFontFamily,
                                fontSize: 13,
                              ),
                            ),
                            duration: const Duration(seconds: 2),
                            behavior: SnackBarBehavior.floating,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                theme.radiusMd,
                              ),
                            ),
                            margin: const EdgeInsets.symmetric(
                              horizontal: 24,
                              vertical: 12,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),

            // Bottom Layers
            Consumer2<QuranReadingProvider, AudioProvider>(
              builder: (context, readingProvider, audioProvider, child) {
                final l = AppLocalizations.of(context);
                String surahName = l!.loading;
                String hizbName = '...';

                if (readingProvider.verses.isNotEmpty &&
                    readingProvider.chapters.isNotEmpty) {
                  final firstVerse = readingProvider.verses.first;
                  hizbName = '${l.readingHizb} ${firstVerse.hizbNumber}';

                  int chapterId =
                      int.tryParse(firstVerse.verseKey.split(':')[0]) ?? 1;
                  surahName = VerseRefFormatter.surahName(
                    chapterId,
                    l.localeName,
                  );
                }

                String formatDuration(Duration d) {
                  final minutes = d.inMinutes
                      .remainder(60)
                      .toString()
                      .padLeft(2, '0');
                  final seconds = d.inSeconds
                      .remainder(60)
                      .toString()
                      .padLeft(2, '0');
                  if (d.inHours > 0) return '${d.inHours}:$minutes:$seconds';
                  return '$minutes:$seconds';
                }

                final currentPosStr = formatDuration(
                  audioProvider.currentPosition,
                );
                final totalDurStr = formatDuration(audioProvider.totalDuration);
                final progress = audioProvider.totalDuration.inMilliseconds > 0
                    ? (audioProvider.currentPosition.inMilliseconds /
                              audioProvider.totalDuration.inMilliseconds)
                          .clamp(0.0, 1.0)
                    : 0.0;

                // The title names the verse that plays, or the one that the
                // play button starts.
                final playingVerseLabel =
                    audioProvider.pageVerseLabel(
                      readingProvider.verses,
                      locale: l.localeName,
                      selectedVerseId: _selectedVerseId,
                    ) ??
                    surahName;
                // Determine if we are currently viewing the page that is playing
                bool isViewingPlayingPage = true;
                int? targetPage;
                if (audioProvider.activeVerseKey != null &&
                    readingProvider.verses.isNotEmpty) {
                  isViewingPlayingPage = readingProvider.verses.any(
                    audioProvider.isActiveVerse,
                  );

                  if (!isViewingPlayingPage) {
                    final parts = audioProvider.activeVerseKey!.split(':');
                    if (parts.length == 2) {
                      final surah = int.tryParse(parts[0]);
                      final ayah = int.tryParse(parts[1]);
                      if (surah != null && ayah != null) {
                        targetPage = quran.getPageNumber(surah, ayah);
                      }
                    }
                  }
                }

                return Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: AnimatedSlide(
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOutCubic,
                    offset: isFullScreen ? const Offset(0, 1.2) : Offset.zero,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 680),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AudioPlayerBridge(
                              isExpanded: isAudioExpanded,
                              isPlaying: audioProvider.isPlaying,
                              isLoading: audioProvider.isLoading,
                              currentPositionText: currentPosStr,
                              totalDurationText: totalDurStr,
                              progress: progress,
                              isViewingPlayingPage: isViewingPlayingPage,
                              playingTitle: playingVerseLabel,
                              reciterId: audioProvider.reciterId,
                              reciterName: audioProvider.reciterName,
                              repeatMode: audioProvider.repeatMode,
                              repeatCount: audioProvider.repeatCount,
                              onJumpToPlayingVerse: targetPage != null
                                  ? () => _goToPage(targetPage!)
                                  : null,
                              onToggleExpand: () => setState(
                                () => isAudioExpanded = !isAudioExpanded,
                              ),
                              onTogglePlay: () => audioProvider.togglePage(
                                readingProvider.verses,
                                selectedVerseId: _selectedVerseId,
                              ),
                              onReciterMenuTapped: _openReciterMenu,
                              onSettingsTapped: _openAudioSettings,
                              onSkipNext: () => audioProvider.skipToNextVerse(),
                              onSkipPrevious: () =>
                                  audioProvider.skipToPreviousVerse(),
                              onJumpForward: () =>
                                  audioProvider.seekForward(10),
                              onJumpBackward: () =>
                                  audioProvider.seekBackward(10),
                              onRepeatToggle: () =>
                                  audioProvider.toggleRepeatMode(),
                              onSeek: (val) =>
                                  audioProvider.seekToFraction(val),
                            ),
                            BottomDock(
                              activePage: readingProvider.activePage,
                              paginationArray: List.generate(
                                604,
                                (index) => index + 1,
                              ),
                              surahName: surahName,
                              hizbName: hizbName,
                              onPageSelected: _goToPage,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),

            // Fullscreen Overlay Info (separate Consumer so it doesn't block touches)
            if (isFullScreen)
              Consumer2<QuranReadingProvider, AudioProvider>(
                builder: (context, readingProvider, audioProvider, child) {
                  final l = AppLocalizations.of(context);
                  String surahName = l!.loading;
                  String juzName = '...';
                  String hizbName = '...';

                  if (readingProvider.verses.isNotEmpty &&
                      readingProvider.chapters.isNotEmpty) {
                    final firstVerse = readingProvider.verses.first;
                    juzName =
                        '${l.readingJuz} ${firstVerse.juzNumber.toString().padLeft(2, '0')}';
                    hizbName = '${l.readingHizb} ${firstVerse.hizbNumber}';

                    int chapterId =
                        int.tryParse(firstVerse.verseKey.split(':')[0]) ?? 1;
                    surahName = VerseRefFormatter.surahName(
                      chapterId,
                      l.localeName,
                    );
                  }

                  // Determine dynamic layout for bottom edge
                  final isOddPage = readingProvider.activePage.isOdd;
                  final theme = context.watch<ThemeProvider>();

                  // Logic for bottom row elements
                  Alignment pageNumberAlignment = Alignment.bottomLeft;
                  Alignment? hizbAlignment;
                  Alignment? indicatorAlignment;

                  final effectiveShowBookIcon = theme.showBookIconIndicator;

                  if (effectiveShowBookIcon) {
                    // Indicator is always bottom center
                    indicatorAlignment = Alignment.bottomCenter;

                    if (theme.showJuzInfo) {
                      if (theme.dynamicPageInfoEnabled) {
                        // Page and Hizb swap left/right
                        pageNumberAlignment = isOddPage
                            ? Alignment.bottomRight
                            : Alignment.bottomLeft;
                        hizbAlignment = isOddPage
                            ? Alignment.bottomLeft
                            : Alignment.bottomRight;
                      } else {
                        // Page takes Left, Hizb takes Right
                        pageNumberAlignment = Alignment.bottomLeft;
                        hizbAlignment = Alignment.bottomRight;
                      }
                    } else {
                      if (theme.dynamicPageInfoEnabled) {
                        // Page moves left/right
                        pageNumberAlignment = isOddPage
                            ? Alignment.bottomRight
                            : Alignment.bottomLeft;
                      } else {
                        // Page takes Bottom Left
                        pageNumberAlignment = Alignment.bottomLeft;
                      }
                    }
                  } else {
                    // Indicator is OFF
                    if (theme.showJuzInfo) {
                      if (theme.dynamicPageInfoEnabled) {
                        // Page and Hizb swap left/right
                        pageNumberAlignment = isOddPage
                            ? Alignment.bottomRight
                            : Alignment.bottomLeft;
                        hizbAlignment = isOddPage
                            ? Alignment.bottomLeft
                            : Alignment.bottomRight;
                      } else {
                        // Page takes Left, Hizb takes Right
                        pageNumberAlignment = Alignment.bottomLeft;
                        hizbAlignment = Alignment.bottomRight;
                      }
                    } else {
                      if (theme.dynamicPageInfoEnabled) {
                        // Page moves left/right
                        pageNumberAlignment = isOddPage
                            ? Alignment.bottomRight
                            : Alignment.bottomLeft;
                      } else {
                        // Page takes Bottom Center
                        pageNumberAlignment = Alignment.bottomCenter;
                      }
                    }
                  }

                  return Positioned.fill(
                    child: IgnorePointer(
                      child: Align(
                        alignment: Alignment.center,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 680),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              // ── Top Row (2 Infos with Gradient) ──
                              Container(
                                padding: EdgeInsets.only(
                                  left: 26,
                                  right: 26,
                                  top: MediaQuery.paddingOf(context).top > 0
                                      ? 20 // Smart padding: clears device corners but stays in 'ears'
                                      : 8,
                                  bottom: 10,
                                ),
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      theme.canvasBackground,
                                      theme.canvasBackground,
                                      theme.canvasBackground.withValues(
                                        alpha: 0.0,
                                      ),
                                    ],
                                    stops: const [0.0, 0.5, 1.0],
                                  ),
                                ),
                                child: SafeArea(
                                  bottom: false,
                                  top: false,
                                  child: Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      OverlayText(text: surahName),
                                      OverlayText(text: hizbName),
                                    ],
                                  ),
                                ),
                              ),

                              // ── Bottom Row (Dynamic with Gradient) ──
                              Container(
                                padding: EdgeInsets.only(
                                  left: 26,
                                  right: 26,
                                  top: 16,
                                  bottom:
                                      MediaQuery.paddingOf(context).bottom > 0
                                      ? 20 // Clears bottom swipe bar corners but stays low
                                      : 18,
                                ),
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.bottomCenter,
                                    end: Alignment.topCenter,
                                    colors: [
                                      theme.canvasBackground,
                                      theme.canvasBackground,
                                      theme.canvasBackground.withValues(
                                        alpha: 0.0,
                                      ),
                                    ],
                                    stops: const [0.0, 0.5, 1.0],
                                  ),
                                ),
                                child: SafeArea(
                                  top: false,
                                  bottom: false,
                                  child: SizedBox(
                                    height: 20,
                                    width: double.infinity,
                                    child: Stack(
                                      children: [
                                        Align(
                                          alignment: pageNumberAlignment,
                                          child: OverlayText(
                                            text:
                                                '${readingProvider.activePage}',
                                          ),
                                        ),
                                        if (hizbAlignment != null)
                                          Align(
                                            alignment: hizbAlignment,
                                            child: OverlayText(text: juzName),
                                          ),
                                        if (indicatorAlignment != null &&
                                            effectiveShowBookIcon)
                                          Align(
                                            alignment: indicatorAlignment,
                                            child: BookSideIndicator(
                                              isRightPage: isOddPage,
                                              theme: theme,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

class OverlayText extends StatelessWidget {
  final String text;

  const OverlayText({super.key, required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    return Text(
      text,
      style: TextStyle(
        fontFamily: GeistTypography.primaryFontFamily,
        fontSize: theme.overlayFontSize,
        fontWeight: FontWeight.w500,
        color: theme.overlayTextColor.withValues(alpha: theme.overlayOpacity),
        letterSpacing: 0.5,
      ),
    );
  }
}

/// A single Quran page that loads its own data and manages its own selection
class QuranPage extends StatefulWidget {
  final int pageNumber;
  final VoidCallback onCanvasTapped;
  final String readMode;
  final ValueChanged<String>? onTranslateVerse;
  final int? selectedVerseId;
  final ValueChanged<int?>? onVerseSelected;

  const QuranPage({
    super.key,
    required this.pageNumber,
    required this.onCanvasTapped,
    this.readMode = 'read',
    this.onTranslateVerse,
    this.selectedVerseId,
    this.onVerseSelected,
  });

  @override
  State<QuranPage> createState() => QuranPageState();
}

class QuranPageState extends State<QuranPage>
    with AutomaticKeepAliveClientMixin {
  List<Verse>? _verses;
  bool _isLoading = true;
  int? _localSelectedVerseId;
  bool _showsWarsh = false;
  late final ScrollController _tafsirScrollController;
  String? _lastScrolledVerseKey;
  final Map<String, double> _measuredHeights = {};
  double? _lastFontSize;
  AppTheme? _lastThemeMode;

  int? get _selectedVerseId => widget.selectedVerseId ?? _localSelectedVerseId;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _tafsirScrollController = ScrollController();
    _loadPage();
  }

  @override
  void dispose() {
    _tafsirScrollController.dispose();
    super.dispose();
  }

  void _loadPage() {
    final provider = context.read<QuranReadingProvider>();
    final verses = provider.getPageVerses(widget.pageNumber);
    _lastScrolledVerseKey = null;
    _showsWarsh = MushafText.isWarsh;
    setState(() {
      _verses = verses;
      _isLoading = false;
    });
  }

  void _scrollToVerse(
    int index,
    String verseKey,
    ThemeProvider theme,
    Map<String, VerseText> translations, {
    int attempt = 0,
  }) {
    if (!mounted) return;

    // Cap retries (~1s at 50ms each) so a never-arriving measurement/controller
    // cannot spin a Future.delayed chain forever.
    if (attempt > 20) {
      AppLogger.warn(
        'TafsirScroll',
        'Mobile Scroll index $index ($verseKey): giving up after $attempt attempts',
      );
      return;
    }

    final activeVerseKey = context.read<AudioProvider>().activeVerseKey;
    final highlightKey = context.read<ContextProvider>().highlightVerseKey;
    final currentKey = activeVerseKey ?? highlightKey;
    if (currentKey != verseKey) return; // Stale scroll target

    if (!_tafsirScrollController.hasClients) {
      Future.delayed(
        const Duration(milliseconds: 50),
        () => _scrollToVerse(
          index,
          verseKey,
          theme,
          translations,
          attempt: attempt + 1,
        ),
      );
      return;
    }

    // Check if we have measured the heights of the target verse and all preceding verses
    bool allMeasured = true;
    for (int i = 0; i <= index; i++) {
      if (!_measuredHeights.containsKey(_verses![i].nativeKey)) {
        allMeasured = false;
        break;
      }
    }

    if (!allMeasured) {
      AppLogger.warn(
        'TafsirScroll',
        'Mobile Scroll index $index ($verseKey): waiting for measurements...',
      );
      Future.delayed(
        const Duration(milliseconds: 50),
        () => _scrollToVerse(
          index,
          verseKey,
          theme,
          translations,
          attempt: attempt + 1,
        ),
      );
      return;
    }

    final maxScroll = _tafsirScrollController.position.maxScrollExtent;
    _lastScrolledVerseKey = verseKey;

    final double viewportHeight =
        _tafsirScrollController.position.viewportDimension;

    // Sum exact heights of preceding verses
    final double topPadding = MediaQuery.paddingOf(context).top > 0
        ? MediaQuery.paddingOf(context).top + 60
        : 60;

    double offset = topPadding;
    for (int i = 0; i < index; i++) {
      offset += _measuredHeights[_verses![i].nativeKey]!;
    }

    final targetHeight = _measuredHeights[_verses![index].nativeKey]!;
    double targetOffset = offset - (viewportHeight / 2) + (targetHeight / 2);
    targetOffset = targetOffset.clamp(0.0, maxScroll);

    AppLogger.warn(
      'TafsirScroll',
      'Mobile Scroll index $index ($verseKey): offset: $targetOffset, maxScroll: $maxScroll, viewport: $viewportHeight, topPadding: $topPadding',
    );

    if (highlightKey == verseKey) {
      context.read<ContextProvider>().clearHighlightVerse();
    }

    _tafsirScrollController.animateTo(
      targetOffset,
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeOutCubic,
    );
  }

  /// Get the verse key for the currently selected verse.
  String? get _selectedVerseKey {
    if (_selectedVerseId == null || _verses == null) return null;
    try {
      return _verses!.firstWhere((v) => v.id == _selectedVerseId).verseKey;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = context.watch<ThemeProvider>();

    // The page stays alive while the reader changes the rewaya.
    final showsWarsh = context.select<QuranReadingProvider, bool>(
      (_) => MushafText.isWarsh,
    );
    if (showsWarsh != _showsWarsh) {
      _showsWarsh = showsWarsh;
      _verses = context.read<QuranReadingProvider>().getPageVerses(
        widget.pageNumber,
      );
      _localSelectedVerseId = null;
      _measuredHeights.clear();
      _lastScrolledVerseKey = null;
    }

    if (_isLoading || _verses == null) {
      return Center(child: CircularProgressIndicator(color: theme.accentColor));
    }

    if (_verses!.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              LucideIcons.wifiOff,
              size: 32,
              color: theme.mutedText.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 12),
            Text(
              AppLocalizations.of(context)?.pageLoadError(widget.pageNumber) ??
                  'Could not load page ${widget.pageNumber}',
              style: TextStyle(
                fontFamily: GeistTypography.primaryFontFamily,
                fontSize: 14,
                color: theme.mutedText,
              ),
            ),
            const SizedBox(height: 16),
            TextButton.icon(
              onPressed: () {
                final provider = context.read<QuranReadingProvider>();
                provider.retryPage(widget.pageNumber);
                final retried = provider.getPageVerses(widget.pageNumber);
                setState(() {
                  _verses = retried;
                  _isLoading = false;
                });
              },
              icon: Icon(
                LucideIcons.refreshCw,
                size: 16,
                color: theme.accentColor,
              ),
              label: Text(
                AppLocalizations.of(context)?.retry ?? 'Retry',
                style: TextStyle(
                  fontFamily: GeistTypography.primaryFontFamily,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: theme.accentColor,
                ),
              ),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 10,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(theme.radiusMd),
                  side: BorderSide(
                    color: theme.mutedText.withValues(alpha: 0.3),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final Widget content;
    // In tafsir mode, show verse-by-verse with translations
    if (widget.readMode == 'tafsir') {
      content = _buildTafsirView(theme);
    } else {
      content = Stack(
        children: [
          // The Quran page canvas
          ReadingCanvas(
            verses: _verses!,
            pageNumber: widget.pageNumber,
            selectedVerseId: _selectedVerseId,
            onVerseSelected: (id) {
              if (widget.onVerseSelected != null) {
                widget.onVerseSelected!(id);
              } else {
                setState(() {
                  _localSelectedVerseId = id;
                });
              }
              if (id == null) {
                context.read<ContextProvider>().disableTranslation();
              }
            },
            onCanvasTapped: widget.onCanvasTapped,
            onTranslateVerse: widget.onTranslateVerse,
          ),

          // Inline translation overlay — floats at the bottom above the canvas
          Builder(
            builder: (ctx) {
              final ctxProvider = ctx.watch<ContextProvider>();
              if (!ctxProvider.translationEnabled ||
                  _selectedVerseKey == null) {
                return const SizedBox.shrink();
              }
              return Positioned(
                left: 16,
                right: 16,
                bottom: 16,
                child: TranslationOverlay(
                  verseKey: _selectedVerseKey!,
                  showDismiss: true,
                  onDismiss: () => ctxProvider.disableTranslation(),
                ),
              );
            },
          ),
        ],
      );
    }

    return Align(
      alignment: Alignment.center,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: content,
      ),
    );
  }

  /// Verse-by-verse translation view: Arabic text + translation for each verse.
  /// Uses batch page translations to avoid N individual API calls.
  Widget _buildTafsirView(ThemeProvider theme) {
    final contextProvider = context.watch<ContextProvider>();
    final l = AppLocalizations.of(context)!;
    final translations = contextProvider.getPageTranslations(widget.pageNumber);

    // Load page translations if not already cached
    if (translations.isEmpty &&
        !contextProvider.isPageLoading(widget.pageNumber)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          contextProvider.loadPageTranslations(widget.pageNumber);
        }
      });
    }

    if (contextProvider.isPageLoading(widget.pageNumber) &&
        translations.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: theme.accentColor),
            const SizedBox(height: 12),
            Text(
              l.translationLoading,
              style: TextStyle(
                fontFamily: GeistTypography.primaryFontFamily,
                fontSize: 13,
                color: theme.mutedText,
              ),
            ),
          ],
        ),
      );
    }

    // Clear height cache if typography/theme parameters change
    if (_lastFontSize != theme.quranFontSize || _lastThemeMode != theme.theme) {
      _lastFontSize = theme.quranFontSize;
      _lastThemeMode = theme.theme;
      _measuredHeights.clear();
      _lastScrolledVerseKey = null;
    }

    // Check for highlighted verse to auto-scroll
    final highlightKey = contextProvider.highlightVerseKey;

    final audio = context.watch<AudioProvider>();
    final activeVerseKey = audio.activeVerseKey;

    final scrollKey = activeVerseKey ?? highlightKey;
    if (scrollKey != null &&
        scrollKey != _lastScrolledVerseKey &&
        _verses != null) {
      final index = _verses!.indexWhere(
        activeVerseKey != null
            ? audio.isActiveVerse
            : (v) => v.coveredKeys.contains(scrollKey),
      );
      if (index >= 0) {
        _lastScrolledVerseKey = scrollKey;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _scrollToVerse(index, scrollKey, theme, translations);
        });
      }
    }

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: widget.onCanvasTapped,
      child: SingleChildScrollView(
        controller: _tafsirScrollController,
        padding: EdgeInsets.only(
          top: MediaQuery.paddingOf(context).top > 0
              ? MediaQuery.paddingOf(context).top + 60
              : 60,
          bottom: 120,
          left: 20,
          right: 20,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...List.generate(_verses!.length, (index) {
              final verse = _verses![index];
              final verseText = verse.words
                  .where((w) => w.charTypeName != 'end')
                  .map((w) => w.textUthmani)
                  .join(' ');
              final translation = contextProvider.translationFor(
                verse,
                widget.pageNumber,
              );
              final isHighlighted =
                  audio.isActiveVerse(verse) ||
                  verse.coveredKeys.contains(highlightKey);

              return LayoutBuilder(
                builder: (context, constraints) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (!mounted) return;
                    final renderBox = context.findRenderObject() as RenderBox?;
                    if (renderBox != null && renderBox.hasSize) {
                      final height = renderBox.size.height;
                      if (_measuredHeights[verse.nativeKey] != height) {
                        _measuredHeights[verse.nativeKey] = height;
                      }
                    }
                  });

                  return GestureDetector(
                    onTap: widget.onCanvasTapped,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 600),
                      curve: Curves.easeOut,
                      decoration: BoxDecoration(
                        color: isHighlighted
                            ? theme.verseHighlight
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(theme.radiusMd),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Verse actions row (Play, Tafsir, Reason on left; Badge on right)
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                children: [
                                  // Play button
                                  GestureDetector(
                                    onTap: () {
                                      final audioProvider = context
                                          .read<AudioProvider>();
                                      audioProvider.playVerseList(
                                        _verses!,
                                        startIndex: index,
                                      );
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.all(6),
                                      decoration: BoxDecoration(
                                        color: theme.pillBackground,
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(
                                        Icons.play_arrow_rounded,
                                        size: 12,
                                        color: theme.accentColor,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  // Tafsir button
                                  GestureDetector(
                                    onTap: () {
                                      final readingProv = context
                                          .read<QuranReadingProvider>();
                                      final chapterId =
                                          int.tryParse(
                                            verse.verseKey.split(':').first,
                                          ) ??
                                          1;
                                      String? surahName;
                                      try {
                                        surahName = readingProv.chapters
                                            .firstWhere((c) => c.id == chapterId)
                                            .nameSimple;
                                      } catch (_) {}
                                      showTafsirSheet(
                                        context,
                                        verseKey: verse.verseKey,
                                        surahName: surahName,
                                      );
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: theme.pillBackground,
                                        borderRadius: BorderRadius.circular(100),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(
                                            LucideIcons.bookOpen,
                                            size: 12,
                                            color: theme.accentColor,
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            l.contextTafsir,
                                            style: TextStyle(
                                              fontFamily: GeistTypography
                                                  .primaryFontFamily,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: theme.primaryText,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (contextProvider.verseHasOccasion(
                                    verse,
                                  )) ...[
                                    const SizedBox(width: 8),
                                    // Reason button
                                    GestureDetector(
                                      onTap: () {
                                        final readingProv = context
                                            .read<QuranReadingProvider>();
                                        final chapterId =
                                            int.tryParse(
                                              verse.verseKey.split(':').first,
                                            ) ??
                                            1;
                                        String? surahName;
                                        try {
                                          surahName = readingProv.chapters
                                              .firstWhere(
                                                (c) => c.id == chapterId,
                                              )
                                              .nameSimple;
                                        } catch (_) {}
                                        context
                                            .read<ContextProvider>()
                                            .loadAsbabNuzul(verse.verseKey);
                                        showTafsirSheet(
                                          context,
                                          verseKey: verse.verseKey,
                                          surahName: surahName,
                                          initialTab: TafsirTab.occasion,
                                        );
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 6,
                                        ),
                                        decoration: BoxDecoration(
                                          color: theme.accentColor.withValues(
                                            alpha: 0.08,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            100,
                                          ),
                                          border: Border.all(
                                            color: theme.accentColor.withValues(
                                              alpha: 0.15,
                                            ),
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            Icon(
                                              Icons.history_edu,
                                              size: 12,
                                              color: theme.accentColor,
                                            ),
                                            const SizedBox(width: 6),
                                            Text(
                                              AppLocalizations.of(
                                                    context,
                                                  )?.asbabNuzulTitle ??
                                                  'Reason',
                                              style: TextStyle(
                                                fontFamily: GeistTypography
                                                    .primaryFontFamily,
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color: theme.accentColor,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              // Verse key badge
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                margin: const EdgeInsets.only(bottom: 8),
                                decoration: BoxDecoration(
                                  color: theme.accentColor.withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(
                                    theme.radiusLg,
                                  ),
                                ),
                                child: Text(
                                  VerseRefFormatter.formatVerse(
                                    verse,
                                    locale: l.localeName,
                                    tier: VerseRefFormat.compact,
                                  ),
                                  style: TextStyle(
                                    fontFamily: GeistTypography.primaryFontFamily,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: theme.accentColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          // Arabic text — uses same font as ReadingCanvas
                          Directionality(
                            textDirection: TextDirection.rtl,
                            child: Text(
                              verseText,
                              textAlign: TextAlign.right,
                              style: MushafText.style(
                                fontSize: theme.quranFontSize,
                                height: theme.quranLineHeight,
                                fontWeight: FontWeight.w400,
                                color: theme.quranText,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          // Translation (from batch cache)
                          if (translation != null)
                            Container(
                              padding: const EdgeInsets.only(
                                left: 12,
                                top: 4,
                                bottom: 4,
                              ),
                              decoration: BoxDecoration(
                                border: Border(
                                  left: BorderSide(
                                    color: theme.accentColor.withValues(
                                      alpha: 0.5,
                                    ),
                                    width: 3,
                                  ),
                                ),
                              ),
                              margin: const EdgeInsets.only(top: 8),
                              child: TranslationText(
                                translation: translation,
                                // One credit stands below the page.
                                showCredit: false,
                                style: TextStyle(
                                  fontFamily: GeistTypography.primaryFontFamily,
                                  fontSize: 14,
                                  height: 1.6,
                                  color: theme.secondaryText,
                                ),
                              ),
                            )
                          else
                            Container(
                              padding: const EdgeInsets.only(
                                left: 12,
                                top: 4,
                                bottom: 4,
                              ),
                              decoration: BoxDecoration(
                                border: Border(
                                  left: BorderSide(
                                    color: theme.dividerColor.withValues(
                                      alpha: 0.3,
                                    ),
                                    width: 3,
                                  ),
                                ),
                              ),
                              margin: const EdgeInsets.only(top: 8),
                              child: Text(
                                l.translationLoading,
                                style: TextStyle(
                                  fontFamily: GeistTypography.primaryFontFamily,
                                  fontSize: 13,
                                  fontStyle: FontStyle.italic,
                                  color: theme.mutedText,
                                ),
                              ),
                            ),
                          if (index < _verses!.length - 1)
                            Divider(
                              height: 32,
                              color: theme.dividerColor.withValues(alpha: 0.3),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              );
            }),
            if (translations.isNotEmpty)
              TranslationCredit(
                resourceId: translations.values.first.resourceId,
              ),
          ],
        ),
      ),
    );
  }
}

class BookSideIndicator extends StatelessWidget {
  final bool isRightPage;
  final ThemeProvider theme;

  const BookSideIndicator({
    super.key,
    required this.isRightPage,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Left Page
        Container(
          width: 14,
          height: 16,
          decoration: BoxDecoration(
            color: !isRightPage ? null : theme.indicatorInactive,
            gradient: !isRightPage
                ? LinearGradient(
                    colors: theme.modeToggleGradient,
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  )
                : null,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(3),
              bottomLeft: Radius.circular(3),
              topRight: Radius.circular(1),
              bottomRight: Radius.circular(1),
            ),
          ),
        ),
        const SizedBox(width: 1),
        // Right Page
        Container(
          width: 14,
          height: 16,
          decoration: BoxDecoration(
            color: isRightPage ? null : theme.indicatorInactive,
            gradient: isRightPage
                ? LinearGradient(
                    colors: theme.modeToggleGradient,
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  )
                : null,
            borderRadius: const BorderRadius.only(
              topRight: Radius.circular(3),
              bottomRight: Radius.circular(3),
              topLeft: Radius.circular(1),
              bottomLeft: Radius.circular(1),
            ),
          ),
        ),
      ],
    );
  }
}
