import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart';
import 'package:jawhar/l10n/app_localizations.dart';
import 'package:jawhar/models/quran_models.dart';
import 'package:jawhar/providers/audio_provider.dart';
import 'package:jawhar/providers/bookmark_provider.dart';
import 'package:jawhar/providers/context_provider.dart';
import 'package:jawhar/providers/quran_reading_provider.dart';
import 'package:jawhar/providers/theme_provider.dart';
import 'package:jawhar/screens/reading_screen.dart' show QuranPage;
import 'package:jawhar/screens/reading_session.dart';
import 'package:jawhar/services/mushaf_text.dart';
import 'package:jawhar/services/offline/offline_audio_service.dart';
import 'package:jawhar/services/sharing_service.dart';
import 'package:jawhar/services/tafsir_service.dart';
import 'package:jawhar/theme/jawhar_tokens.g.dart';
import 'package:jawhar/utils/verse_ref_formatter.dart';
import 'package:jawhar/widgets/context/tafsir_sheet.dart';
import 'package:jawhar/widgets/reading/mushaf_page.dart';
import 'package:jawhar/widgets/reading/player_bar.dart';
import 'package:jawhar/widgets/reading/reading_options_sheet.dart';
import 'package:jawhar/widgets/reading/reading_parts.dart';
import 'package:jawhar/widgets/reading/verse_sheet.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// The Quran page of the 2.0 design, on phones.
class MushafReadingView extends StatefulWidget {
  final int initialPage;
  const MushafReadingView({super.key, this.initialPage = 1});

  @override
  State<MushafReadingView> createState() => _MushafReadingViewState();
}

class _MushafReadingViewState extends State<MushafReadingView>
    with ReadingSession {
  static const double _maxWidth = 680;

  final TafsirService _tafsir = TafsirService();
  late final OfflineAudioService _offline;
  StreamSubscription<void>? _network;

  /// The verse in the sheet, and the page it was opened from.
  Verse? _sheetVerse;
  int _sheetPage = 0;
  SheetHeight _height = SheetHeight.small;
  VerseTab _tab = VerseTab.translation;
  VerseTexts _texts = const VerseTexts();

  bool _showsTranslation = false;

  /// Whether the verse that the play button starts can be heard now.
  bool _canStart = true;
  int _check = 0;
  Object? _checkedFor;

  @override
  int get initialPage => widget.initialPage;

  @override
  void initState() {
    super.initState();
    _offline = context.read<OfflineAudioService>()..addListener(_checkAudio);
    _network = _offline.networkChanges.listen((_) => _checkAudio());
    audioProvider.addListener(_checkAudioIfChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkAudio());
  }

  @override
  void dispose() {
    _offline.removeListener(_checkAudio);
    unawaited(_network?.cancel());
    audioProvider.removeListener(_checkAudioIfChanged);
    super.dispose();
  }

  bool get _isArabic =>
      AppLocalizations.of(context)!.localeName.startsWith('ar');

  // ── Audio ──

  /// The verse that the play button starts.
  Verse? get _startVerse =>
      _sheetVerse ?? context.read<QuranReadingProvider>().verses.firstOrNull;

  Object get _playing =>
      (audioProvider.reciterId, audioProvider.activeNativeKey);

  void _checkAudioIfChanged() {
    // The position changes many times a second. Only a new reciter, or the end
    // of a recitation, can change the answer.
    if (_playing != _checkedFor) _checkAudio();
  }

  Future<void> _checkAudio() async {
    if (!mounted) return;
    _checkedFor = _playing;
    final verse = _startVerse;
    if (verse == null) return;
    final check = ++_check;
    final canStart = await audioProvider.canStart(verse);
    if (!mounted || check != _check || canStart == _canStart) return;
    setState(() => _canStart = canStart);
  }

  PlayerState _playerState(AudioProvider audio) {
    if (audio.isLoading) return PlayerState.loading;
    if (audio.isPlaying) return PlayerState.playing;
    if (audio.activeVerseKey == null && !_canStart) return PlayerState.offline;
    return PlayerState.paused;
  }

  /// The state of the play button in the sheet, which is about its own verse.
  PlayerState _sheetPlayerState(AudioProvider audio, Verse verse) {
    if (audio.isActiveVerse(verse)) return _playerState(audio);
    return _canStart ? PlayerState.paused : PlayerState.offline;
  }

  void _playSheetVerse(Verse verse) {
    if (audioProvider.isActiveVerse(verse)) {
      unawaited(audioProvider.togglePlay());
      return;
    }
    final verses = context.read<QuranReadingProvider>().getPageVerses(
      _sheetPage,
    );
    final index = verses.indexWhere((v) => v.id == verse.id);
    unawaited(
      audioProvider.playVerseList(verses, startIndex: math.max(0, index)),
    );
  }

  /// The sheet goes on with the recitation when it showed the verse before.
  String? _recited;

  @override
  void onRecitedVerse() {
    final before = _recited;
    _recited = audioProvider.activeVerseKey;
    final open = _sheetVerse;
    if (open == null || !open.coveredKeys.contains(before)) return;
    if (audioProvider.isActiveVerse(open)) return;
    for (final step in const [1, -1]) {
      final near = _neighbour(open, step);
      if (near != null && audioProvider.isActiveVerse(near.$1)) {
        _show(near.$1, near.$2);
        return;
      }
    }
  }

  // ── Sheet ──

  void _openVerse(Verse verse, int page) {
    if (isFullScreen) return toggleFullScreen();
    if (_sheetVerse == null) {
      _height = SheetHeight.small;
      _tab = _isArabic ? VerseTab.tafsir : VerseTab.translation;
    }
    _show(verse, page);
  }

  /// Shows [verse] in the sheet and turns to its page.
  void _show(Verse verse, int page) {
    setState(() {
      _sheetVerse = verse;
      _sheetPage = page;
      _texts = VerseTexts(
        meaning: _texts.meaning,
        occasions: _occasionsOf(verse),
        loadingDetailed: _needsDetailed,
      );
    });
    if (context.read<QuranReadingProvider>().activePage != page) {
      goToPage(page);
    }
    unawaited(_loadMeaning(verse));
    if (_needsDetailed) unawaited(_loadDetailed(verse));
    _checkAudio();
  }

  void _closeSheet() {
    if (_sheetVerse == null) return;
    setState(() {
      _sheetVerse = null;
      _texts = const VerseTexts();
    });
    _checkAudio();
  }

  bool get _needsDetailed => !_isArabic && _tab == VerseTab.tafsir;

  void _openTab(VerseTab tab) {
    final verse = _sheetVerse;
    if (verse == null) return;
    final load =
        !_isArabic && tab == VerseTab.tafsir && _texts.detailed == null;
    setState(() {
      _tab = tab;
      _texts = VerseTexts(
        meaning: _texts.meaning,
        detailed: _texts.detailed,
        loadingDetailed: load,
        occasions: _occasionsOf(verse),
      );
    });
    if (load) unawaited(_loadDetailed(verse));
  }

  List<String>? _occasionsOf(Verse verse) {
    final service = context.read<ContextProvider>().asbabService;
    if (!service.isLoaded) return null;
    final entries = {
      for (final key in verse.coveredKeys) ?service.getEntryByKey(key),
    };
    return [for (final entry in entries) ...entry.occasions];
  }

  Future<VerseText?> _load(
    Verse verse,
    Future<VerseText?> Function(String key) load,
  ) async => ContextProvider.join(
    verse.verseKey,
    await Future.wait(verse.coveredKeys.map(load)),
  );

  Future<void> _loadMeaning(Verse verse) async {
    final language = _isArabic ? 'ar' : 'en';
    final meaning = await _load(
      verse,
      (key) => _tafsir.bundledMeaning(key, language),
    );
    if (!mounted || _sheetVerse != verse) return;
    setState(
      () => _texts = VerseTexts(
        meaning: meaning,
        detailed: _texts.detailed,
        loadingDetailed: _texts.loadingDetailed,
        occasions: _texts.occasions,
      ),
    );
  }

  Future<void> _loadDetailed(Verse verse) async {
    final id = context.read<ContextProvider>().selectedDetailedTafsirId;
    final detailed = await _load(
      verse,
      (key) => _tafsir.getTafsir(key, tafsirId: id),
    );
    if (!mounted || _sheetVerse != verse) return;
    setState(
      () => _texts = VerseTexts(
        meaning: _texts.meaning,
        detailed: detailed,
        occasions: _texts.occasions,
      ),
    );
  }

  /// The verse before or after [verse] and its page, over the end of a page
  /// and of a surah. Null at both ends of the mushaf.
  (Verse, int)? _neighbour(Verse verse, int step) {
    final reading = context.read<QuranReadingProvider>();
    var page = _sheetPage;
    var verses = reading.getPageVerses(page);
    var index = verses.indexWhere((v) => v.id == verse.id) + step;
    while (true) {
      if (index < 0 || index >= verses.length) {
        page += step;
        if (page < 1 || page > ReadingSession.totalPages) return null;
        verses = reading.getPageVerses(page);
        index = step > 0 ? 0 : verses.length - 1;
        continue;
      }
      // A Warsh verse can stand on two pages. It is still one verse.
      if (verses[index].id != verse.id) return (verses[index], page);
      index += step;
    }
  }

  @override
  void onPageChanged(int index) {
    super.onPageChanged(index);
    // A swipe leaves the verse behind. Previous and next bring theirs along.
    if (_sheetVerse != null &&
        ReadingSession.totalPages - index != _sheetPage) {
      _closeSheet();
    }
    _checkAudio();
  }

  void _bookmark(Verse verse) {
    context.read<BookmarkProvider>().toggleVerseBookmark(
      verseKey: verse.verseKey,
      pageNumber: _sheetPage,
      surahName: _surahName(verse),
    );
  }

  String _surahName(Verse verse) => VerseRefFormatter.surahName(
    VerseRefFormatter.parse(verse.verseKey).$1,
    AppLocalizations.of(context)!.localeName,
  );

  Future<void> _share(Verse verse) async {
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final text = MushafText.opening(verse).text;
    final label = VerseRefFormatter.formatVerse(
      verse,
      locale: l10n.localeName,
      tier: VerseRefFormat.full,
    );
    final message = '$text\n[$label]';
    try {
      await SharingService().shareText(message);
    } catch (_) {
      // No share window on this device.
      await Clipboard.setData(ClipboardData(text: message));
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.verseCopiedForSharing)),
      );
    }
  }

  // ── Options ──

  void _openOptions() {
    final l10n = AppLocalizations.of(context)!;
    final bookmarks = context.read<BookmarkProvider>();
    final reading = context.read<QuranReadingProvider>();
    final page = reading.activePage;
    final isBookmarked = bookmarks.isPageBookmarked(page);
    showReadingOptions(
      context,
      colors: _colorsOf(context.read<ThemeProvider>()),
      options: [
        (
          icon: LucideIcons.search,
          label: l10n.readingOptionIndex,
          onTap: openNavMenu,
        ),
        (
          icon: isBookmarked ? Icons.bookmark : LucideIcons.bookmark,
          label: isBookmarked
              ? l10n.readingOptionUnbookmarkPage
              : l10n.readingOptionBookmarkPage,
          onTap: () => bookmarks.togglePageBookmark(
            pageNumber: page,
            surahName: reading.verses.isEmpty
                ? ''
                : _surahName(reading.verses.first),
          ),
        ),
        (
          icon: _showsTranslation
              ? LucideIcons.bookOpen
              : LucideIcons.languages,
          label: _showsTranslation
              ? l10n.readingOptionMushaf
              : l10n.readingOptionTranslation,
          onTap: () {
            _closeSheet();
            setState(() => _showsTranslation = !_showsTranslation);
          },
        ),
        (
          icon: LucideIcons.type,
          label: l10n.readingOptionText,
          onTap: openThemePicker,
        ),
        (
          icon: LucideIcons.mic,
          label: l10n.readingOptionReciter,
          onTap: openReciterMenu,
        ),
        (
          icon: LucideIcons.sliders,
          label: l10n.audioSettingsTitle,
          onTap: openAudioSettings,
        ),
        (
          icon: LucideIcons.maximize,
          label: l10n.readingOptionFullScreen,
          onTap: () {
            _closeSheet();
            toggleFullScreen();
          },
        ),
      ],
    );
  }

  static JawharColors _colorsOf(ThemeProvider theme) =>
      JawharColors.of(theme.isDark ? Brightness.dark : Brightness.light);

  // ── Screen ──

  @override
  Widget build(BuildContext context) {
    final colors = _colorsOf(context.watch<ThemeProvider>());
    final reading = context.watch<QuranReadingProvider>();
    final sheetVerse = _sheetVerse;
    final media = MediaQuery.of(context);

    return PopScope(
      canPop: sheetVerse == null && !isFullScreen,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        sheetVerse != null ? _closeSheet() : toggleFullScreen();
      },
      child: Scaffold(
        backgroundColor: colors.backgroundPage,
        // Flutter's accessibility bridge on Windows fails on Arabic text, so
        // the present screen leaves it out there too.
        body: ExcludeSemantics(
          excluding: !kIsWeb && defaultTargetPlatform == TargetPlatform.windows,
          child: Stack(
            children: [
              Column(
                children: [
                  SizedBox(height: media.padding.top),
                  if (!isFullScreen) _centred(_header(colors, reading)),
                  Expanded(child: _pages(colors, reading)),
                  if (!isFullScreen) ...[
                    _player(colors, reading),
                    PageStrip(
                      colors: colors,
                      page: reading.activePage,
                      pageCount: ReadingSession.totalPages,
                      onPage: goToPage,
                    ),
                  ],
                  SizedBox(height: media.padding.bottom),
                ],
              ),
              if (sheetVerse != null) ...[
                if (_height != SheetHeight.small)
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      onTap: _closeSheet,
                      child: ColoredBox(color: colors.backgroundScrimSoft),
                    ),
                  ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: _maxWidth),
                    child: _sheet(colors, sheetVerse, media),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _centred(Widget child) => Align(
    alignment: Alignment.topCenter,
    heightFactor: 1,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: _maxWidth),
      child: child,
    ),
  );

  Widget _header(JawharColors colors, QuranReadingProvider reading) {
    final first = reading.verses.firstOrNull;
    return ReadingHeader(
      colors: colors,
      surahId: first == null ? 1 : VerseRefFormatter.parse(first.verseKey).$1,
      juz: first?.juzNumber ?? 1,
      page: reading.activePage,
      onBack: Navigator.canPop(context)
          ? () => Navigator.of(context).pop()
          : null,
      onSurahTapped: openNavMenu,
      onPageTapped: _openOptions,
    );
  }

  Widget _pages(JawharColors colors, QuranReadingProvider reading) {
    final theme = context.watch<ThemeProvider>();
    final locale = AppLocalizations.of(context)!.localeName;
    // Rebuild when the recitation reaches another verse, not at every tick.
    context.select<AudioProvider, String?>((audio) => audio.activeNativeKey);
    final bookmarked = context.select<BookmarkProvider, String?>(
      (bookmarks) => bookmarks.highlightVerseKey,
    );
    final screen = MediaQuery.sizeOf(context).height;

    int? selectedOn(int page, List<Verse> verses) {
      if (_sheetVerse case final open?) {
        return page == _sheetPage ? open.id : null;
      }
      return verses
          .where(
            (verse) => audioProvider.activeVerseKey != null
                ? audioProvider.isActiveVerse(verse)
                : verse.coveredKeys.contains(bookmarked),
          )
          .firstOrNull
          ?.id;
    }

    // The page view counts from the left, and page 1 stands on the right.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: PageView.builder(
        controller: pageController,
        itemCount: ReadingSession.totalPages,
        onPageChanged: onPageChanged,
        itemBuilder: (context, index) {
          final page = ReadingSession.totalPages - index;
          if (_showsTranslation) {
            return MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: QuranPage(
                pageNumber: page,
                readMode: 'tafsir',
                onCanvasTapped: toggleFullScreen,
              ),
            );
          }
          final verses = reading.getPageVerses(page);
          return _centred(
            MushafPage(
              key: ValueKey(page),
              colors: colors,
              verses: verses,
              locale: locale,
              fontSize: theme.fitScreenHeight ? null : theme.quranFontSize,
              selectedVerseId: selectedOn(page, verses),
              coveredHeight: _sheetVerse == null || page != _sheetPage
                  ? 0
                  : math.max(
                      0,
                      screen * VerseSheet.shareOf(SheetHeight.half) - 141,
                    ),
              onVerseTap: (verse) => _openVerse(verse, page),
              onBlankTap: () =>
                  isFullScreen ? toggleFullScreen() : _closeSheet(),
            ),
          );
        },
      ),
    );
  }

  Widget _player(JawharColors colors, QuranReadingProvider reading) {
    final l10n = AppLocalizations.of(context)!;
    return ColoredBox(
      color: colors.backgroundCard,
      child: _centred(
        Consumer<AudioProvider>(
          builder: (context, audio, _) {
            final activeKey = audio.activeVerseKey;
            final active = reading.verses
                .where(audio.isActiveVerse)
                .firstOrNull;
            final start = _startVerse;
            final elsewhere = activeKey != null && active == null
                ? MushafText.pageOfKey(activeKey)
                : null;
            final total = audio.totalDuration.inMilliseconds;
            return PlayerBar(
              colors: colors,
              state: _playerState(audio),
              reciterName: audio.reciterName,
              verseLabel: active != null || activeKey == null
                  ? (active ?? start) == null
                        ? ''
                        : VerseRefFormatter.designLabel(
                            (active ?? start)!,
                            locale: l10n.localeName,
                            compact: true,
                          )
                  : VerseRefFormatter.designLabelOfKey(
                      activeKey,
                      locale: l10n.localeName,
                      compact: true,
                    ),
              progress: total == 0 || activeKey == null && !audio.isPlaying
                  ? 0
                  : audio.currentPosition.inMilliseconds / total,
              onPlayPause: () => audio.togglePage(
                reading.verses,
                selectedVerseId: _sheetVerse?.id,
              ),
              onPrevious: activeKey == null ? null : audio.skipToPreviousVerse,
              onNext: activeKey == null ? null : audio.skipToNextVerse,
              // The recitation went on to another page: go there first.
              titleHint: elsewhere == null
                  ? l10n.readingOptionReciter
                  : l10n.readingGoToPage(
                      VerseRefFormatter.designDigits(
                        elsewhere,
                        l10n.localeName,
                      ),
                    ),
              onTitleTapped: elsewhere == null
                  ? openReciterMenu
                  : () => goToPage(elsewhere),
            );
          },
        ),
      ),
    );
  }

  Widget _sheet(JawharColors colors, Verse verse, MediaQueryData media) {
    final isBookmarked = context.select<BookmarkProvider, bool>(
      (bookmarks) => bookmarks.isVerseBookmarked(verse.verseKey),
    );
    final state = context.select<AudioProvider, PlayerState>(
      (audio) => _sheetPlayerState(audio, verse),
    );
    final previous = _neighbour(verse, -1);
    final next = _neighbour(verse, 1);
    return VerseSheet(
      colors: colors,
      verse: verse,
      texts: _texts,
      height: _height,
      tab: _tab,
      playerState: state,
      isBookmarked: isBookmarked,
      maxHeight: media.size.height - media.padding.top - ReadingHeader.height,
      onHeight: (height) => setState(() => _height = height),
      onTab: _openTab,
      onPrevious: previous == null
          ? null
          : () => _show(previous.$1, previous.$2),
      onNext: next == null ? null : () => _show(next.$1, next.$2),
      onClose: _closeSheet,
      onPlayPause: () => _playSheetVerse(verse),
      onBookmark: () => _bookmark(verse),
      onShare: () => _share(verse),
      onDetailedTafsir: () => showTafsirSheet(
        context,
        verseKey: verse.verseKey,
        initialTab: TafsirTab.detailed,
      ),
    );
  }
}
