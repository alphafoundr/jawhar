import 'dart:math' as math;

import 'package:jawhar/l10n/app_localizations.dart';
import 'package:jawhar/models/quran_models.dart';
import 'package:jawhar/services/mushaf_text.dart';
import 'package:jawhar/services/tafsir_service.dart';
import 'package:jawhar/theme/jawhar_tokens.g.dart';
import 'package:jawhar/utils/verse_ref_formatter.dart';
import 'package:jawhar/widgets/reading/player_bar.dart';
import 'package:jawhar/widgets/reading/reading_parts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

enum SheetHeight { small, half, full }

/// Arabic has no translation tab.
enum VerseTab { translation, tafsir, occasion }

/// The texts of the verse in the sheet.
class VerseTexts {
  /// The translation in English, the brief tafsir in Arabic. From the bundle.
  final VerseText? meaning;

  /// The English tafsir, which needs a connection.
  final VerseText? detailed;
  final bool loadingDetailed;

  /// Null while the occasions are not on the device. Empty for a verse that
  /// has none.
  final List<String>? occasions;

  const VerseTexts({
    this.meaning,
    this.detailed,
    this.loadingDetailed = false,
    this.occasions,
  });
}

/// The sheet of one verse over the page, at three heights.
class VerseSheet extends StatefulWidget {
  final JawharColors colors;
  final Verse verse;
  final VerseTexts texts;
  final SheetHeight height;
  final VerseTab tab;
  final PlayerState playerState;
  final bool isBookmarked;

  /// The most the sheet may take, up to the header of the page.
  final double maxHeight;
  final ValueChanged<SheetHeight> onHeight;
  final ValueChanged<VerseTab> onTab;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final VoidCallback onClose;
  final VoidCallback onPlayPause;
  final VoidCallback onBookmark;
  final VoidCallback onShare;

  /// Opens the long Arabic tafsir, which needs a connection.
  final VoidCallback onDetailedTafsir;

  const VerseSheet({
    super.key,
    required this.colors,
    required this.verse,
    required this.texts,
    required this.height,
    required this.tab,
    required this.playerState,
    required this.isBookmarked,
    required this.maxHeight,
    required this.onHeight,
    required this.onTab,
    required this.onPrevious,
    required this.onNext,
    required this.onClose,
    required this.onPlayPause,
    required this.onBookmark,
    required this.onShare,
    required this.onDetailedTafsir,
  });

  /// The largest share of the screen that a height takes.
  static double shareOf(SheetHeight height) =>
      height == SheetHeight.small ? 0.5 : 0.62;

  @override
  State<VerseSheet> createState() => _VerseSheetState();
}

class _VerseSheetState extends State<VerseSheet> {
  bool _notesOpen = true;
  double? _dragHeight;
  double _dragStart = 0;
  double _smallest = 0;

  JawharColors get _colors => widget.colors;

  @override
  void didUpdateWidget(VerseSheet old) {
    super.didUpdateWidget(old);
    if (old.verse.nativeKey != widget.verse.nativeKey) _notesOpen = true;
  }

  // ── Height ──

  void _onDragStart(DragStartDetails _) {
    _dragStart = context.size?.height ?? 0;
    if (widget.height == SheetHeight.small) _smallest = _dragStart;
    if (_smallest == 0) _smallest = math.min(_dragStart, widget.maxHeight / 2);
    _dragHeight = _dragStart;
  }

  void _onDragUpdate(DragUpdateDetails details) {
    final height = (_dragHeight ?? _dragStart) - (details.primaryDelta ?? 0);
    setState(() => _dragHeight = height.clamp(0.0, widget.maxHeight));
  }

  void _onDragEnd(DragEndDetails details) {
    final moved = (_dragHeight ?? _dragStart) - _dragStart;
    final speed = details.primaryVelocity ?? 0;
    setState(() => _dragHeight = null);
    if (moved > 40 || speed < -400) {
      final far = moved > widget.maxHeight * 0.35;
      widget.onHeight(
        widget.height == SheetHeight.small && !far
            ? SheetHeight.half
            : SheetHeight.full,
      );
    } else if (moved < -40 || speed > 400) {
      switch (widget.height) {
        case SheetHeight.full:
          widget.onHeight(SheetHeight.half);
        case SheetHeight.half:
          widget.onHeight(SheetHeight.small);
        case SheetHeight.small:
          widget.onClose();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final screen = MediaQuery.sizeOf(context).height;
    final isFull = widget.height == SheetHeight.full;
    // At full height, and with large text or in a low window, the buttons
    // stand at the end of the text.
    final tight =
        isFull ||
        screen < 600 ||
        MediaQuery.textScalerOf(context).scale(16) > 22;
    final cap = isFull
        ? widget.maxHeight
        : math.min(
            widget.maxHeight,
            math.max(320.0, screen * VerseSheet.shareOf(widget.height)),
          );
    final drag = _dragHeight;
    final hasTabs = widget.height != SheetHeight.small;

    final body = Padding(
      padding: const EdgeInsets.symmetric(horizontal: JawharLayout.spacing3xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [..._content(l10n), if (tight) _actions(l10n)],
      ),
    );

    final sheet = Container(
      height: drag != null
          ? math.max(drag, _smallest)
          : isFull
          ? cap
          : null,
      constraints: BoxConstraints(
        maxHeight: drag == null ? cap : widget.maxHeight,
      ),
      decoration: BoxDecoration(
        color: _colors.backgroundRaised,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(JawharLayout.radiusLg),
        ),
        boxShadow: [BoxShadow(color: _colors.borderControl, spreadRadius: 1)],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _handle(l10n),
              _header(l10n),
              if (hasTabs) _tabs(l10n),
              const SizedBox(height: JawharLayout.spacingMd),
              if (isFull || drag != null)
                Expanded(child: SingleChildScrollView(child: body))
              else
                Flexible(child: SingleChildScrollView(child: body)),
              if (!tight)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: JawharLayout.spacing3xl,
                  ),
                  child: _actions(l10n),
                ),
            ],
          ),
        ),
      ),
    );

    // Pulled below its smallest height, the sheet slides out.
    final below = drag == null ? 0.0 : math.max(0.0, _smallest - drag);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragStart: _onDragStart,
      onVerticalDragUpdate: _onDragUpdate,
      onVerticalDragEnd: _onDragEnd,
      onVerticalDragCancel: () => setState(() => _dragHeight = null),
      child: Transform.translate(
        offset: Offset(0, below),
        child: drag != null || MediaQuery.disableAnimationsOf(context)
            ? sheet
            : AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                clipBehavior: Clip.none,
                child: sheet,
              ),
      ),
    );
  }

  // ── Top ──

  Widget _handle(AppLocalizations l10n) => ExcludeSemantics(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 8),
      child: Center(
        child: Container(
          width: 40,
          height: 4,
          decoration: BoxDecoration(
            color: _colors.borderControl,
            borderRadius: BorderRadius.circular(JawharLayout.radiusFull),
          ),
        ),
      ),
    ),
  );

  Widget _header(AppLocalizations l10n) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final left = LucideIcons.chevronLeft;
    final right = LucideIcons.chevronRight;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(24, 0, 24, 0),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: DesignText(
                VerseRefFormatter.designLabel(
                  widget.verse,
                  locale: l10n.localeName,
                ),
                JawharText.uiBodyStrong,
                _colors.textPrimary,
              ),
            ),
          ),
          PlainIconButton(
            colors: _colors,
            icon: isRtl ? right : left,
            tooltip: l10n.versePrevious,
            onPressed: widget.onPrevious,
          ),
          PlainIconButton(
            colors: _colors,
            icon: isRtl ? left : right,
            tooltip: l10n.verseNext,
            onPressed: widget.onNext,
          ),
          PlainIconButton(
            colors: _colors,
            icon: LucideIcons.x,
            tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
            onPressed: widget.onClose,
          ),
        ],
      ),
    );
  }

  Widget _tabs(AppLocalizations l10n) {
    final isArabic = l10n.localeName.startsWith('ar');
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, JawharLayout.spacingMd, 24, 0),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: _colors.borderRule)),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            spacing: JawharLayout.spacing4xl,
            children: [
              if (!isArabic)
                _tab(l10n.readingTranslation, VerseTab.translation),
              _tab(l10n.readingTafsir, VerseTab.tafsir),
              _tab(l10n.verseOccasion, VerseTab.occasion),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tab(String label, VerseTab tab) {
    final isOpen = tab == widget.tab;
    return Semantics(
      button: true,
      selected: isOpen,
      child: InkWell(
        onTap: () => widget.onTab(tab),
        child: Container(
          constraints: const BoxConstraints(minHeight: JawharLayout.sizeTouch),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: isOpen ? _colors.borderAccent : Colors.transparent,
                width: JawharLayout.borderWidthEmphasis,
              ),
            ),
          ),
          child: DesignText(
            label,
            isOpen ? JawharText.uiMetaStrong : JawharText.uiMeta,
            isOpen ? _colors.textPrimary : _colors.textSecondary,
          ),
        ),
      ),
    );
  }

  // ── Texts ──

  List<Widget> _content(AppLocalizations l10n) {
    final isArabic = l10n.localeName.startsWith('ar');
    final isFull = widget.height == SheetHeight.full;
    final isSmall = widget.height == SheetHeight.small;
    final texts = widget.texts;
    final tab = isSmall
        ? (isArabic ? VerseTab.tafsir : VerseTab.translation)
        : widget.tab;
    return [
      if (isFull) ...[_verseText(), const SizedBox(height: 8)],
      ...switch (tab) {
        VerseTab.translation => _meaning(l10n, texts.meaning),
        VerseTab.tafsir when isArabic => [
          ..._meaning(l10n, texts.meaning),
          if (!isSmall)
            _link(l10n.verseDetailedTafsir, widget.onDetailedTafsir),
        ],
        VerseTab.tafsir => _detailed(l10n),
        VerseTab.occasion => _occasions(l10n),
      },
    ];
  }

  Widget _verseText() {
    final style = JawharText.quranVerseCompact.copyWith(
      color: _colors.textPrimary,
    );
    final number = widget.verse.verseNumber;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: MushafText.unbroken(MushafText.opening(widget.verse).text),
            style: MushafText.isWarsh
                ? style.copyWith(fontFamily: MushafText.style().fontFamily)
                : style,
          ),
          if (number > 0)
            TextSpan(
              text:
                  '\u00A0\u06DD${VerseRefFormatter.designDigits(number, 'ar')}',
              style: style,
            ),
        ],
      ),
      strutStyle: StrutStyle.fromTextStyle(
        JawharText.quranVerseCompact,
        forceStrutHeight: true,
      ),
      textDirection: TextDirection.rtl,
    );
  }

  DesignText _text(String text, {TextDirection? direction}) => DesignText(
    text,
    // Arabic letters stand taller, so the drawing gives them the smaller size.
    AppLocalizations.of(context)!.localeName.startsWith('ar')
        ? JawharText.uiBody
        : JawharText.uiBodyLarge,
    _colors.textPrimary,
    textDirection: direction,
  );

  List<Widget> _meaning(AppLocalizations l10n, VerseText? text) {
    if (text == null) return const [SizedBox(height: 24)];
    final notes = text.noteCount;
    final isFull = widget.height == SheetHeight.full;
    return [
      _text(text.parts.map((part) => part.text).join('\n\n')),
      if (notes > 0 && widget.height != SheetHeight.small)
        if (isFull && _notesOpen)
          _notesCard(l10n, text)
        else
          Padding(
            padding: const EdgeInsets.only(top: JawharLayout.spacingMd),
            child: _link(l10n.translationNotesCount(notes), () {
              setState(() => _notesOpen = true);
              widget.onHeight(SheetHeight.full);
            }, icon: LucideIcons.chevronDown),
          ),
      if (TafsirService.creditFor(text.resourceId) case final credit?)
        _credit(credit.label, credit.url),
    ];
  }

  Widget _notesCard(AppLocalizations l10n, VerseText text) => Container(
    margin: const EdgeInsets.only(top: JawharLayout.spacingMd),
    padding: const EdgeInsetsDirectional.fromSTEB(24, 8, 24, 24),
    decoration: BoxDecoration(
      color: _colors.backgroundCard,
      borderRadius: BorderRadius.circular(JawharLayout.radiusLg),
      border: Border.all(color: _colors.borderRule),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: DesignText(
                l10n.translationNotesCount(text.noteCount),
                JawharText.uiBodyStrong,
                _colors.textPrimary,
              ),
            ),
            PlainIconButton(
              colors: _colors,
              icon: LucideIcons.x,
              tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              onPressed: () => setState(() => _notesOpen = false),
            ),
          ],
        ),
        const SizedBox(height: JawharLayout.spacingLg),
        for (final (index, part) in text.parts.indexed)
          if (part.notes case final notes?) ...[
            // The numbers start again in every verse, so each text stands
            // above its own notes.
            if (text.parts.length > 1)
              Padding(
                padding: EdgeInsetsDirectional.only(
                  top: index == 0 ? 0 : 16,
                  bottom: 8,
                ),
                child: DesignText(
                  part.text,
                  JawharText.uiSecondary,
                  _colors.textSecondary,
                ),
              ),
            DesignText(
              notes.split(RegExp(r'\n\s*')).join('\n\n'),
              JawharText.uiBody,
              _colors.textPrimary,
            ),
          ],
      ],
    ),
  );

  List<Widget> _detailed(AppLocalizations l10n) {
    final text = widget.texts.detailed;
    if (widget.texts.loadingDetailed) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Center(
            child: SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: _colors.iconPrimary,
              ),
            ),
          ),
        ),
      ];
    }
    if (text == null) return [_text(l10n.tafsirEmptyDetailed)];
    return [
      _text(text.parts.map((part) => part.text).join('\n\n')),
      _credit(l10n.tafsirSourceDetailed),
    ];
  }

  List<Widget> _occasions(AppLocalizations l10n) {
    final occasions = widget.texts.occasions;
    if (occasions == null) return [_text(l10n.verseOccasionNotOnDevice)];
    if (occasions.isEmpty) return [_text(l10n.tafsirEmptyOccasion)];
    return [
      for (final (index, occasion) in occasions.indexed) ...[
        if (occasions.length > 1)
          Padding(
            padding: EdgeInsets.only(top: index == 0 ? 0 : 16, bottom: 4),
            child: DesignText(
              l10n.tafsirNarrationLabel(index + 1),
              JawharText.uiMetaStrong,
              _colors.textSecondary,
            ),
          ),
        _text(occasion, direction: TextDirection.rtl),
      ],
      _credit(l10n.verseOccasionCredit),
    ];
  }

  Widget _credit(String label, [String? url]) {
    final text = Padding(
      padding: const EdgeInsets.symmetric(vertical: JawharLayout.spacingMd),
      // Lines break between the parts, never inside "version 1.0.22".
      child: DesignText(
        label.split(' · ').map((p) => p.replaceAll(' ', '\u00A0')).join(' · '),
        JawharText.uiMeta,
        _colors.textSecondary,
      ),
    );
    if (url == null) return text;
    return Semantics(
      link: true,
      child: InkWell(
        onTap: () async {
          try {
            await launchUrl(
              Uri.parse(url),
              mode: LaunchMode.externalApplication,
            );
          } catch (_) {
            // No browser to open. The credit itself stays readable.
          }
        },
        child: text,
      ),
    );
  }

  Widget _link(String label, VoidCallback onTap, {IconData? icon}) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: JawharLayout.sizeTouch),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: JawharLayout.spacingMd,
            children: [
              Flexible(
                child: DesignText(
                  label,
                  JawharText.uiMetaStrong,
                  _colors.textPrimary,
                ),
              ),
              if (icon != null)
                Icon(
                  icon,
                  size: JawharLayout.sizeIconMd,
                  color: _colors.iconPrimary,
                ),
            ],
          ),
        ),
      ),
    ),
  );

  // ── Actions ──

  Widget _actions(AppLocalizations l10n) {
    final isArabic = l10n.localeName.startsWith('ar');
    final state = widget.playerState;
    final offline = state == PlayerState.offline;
    final isPlaying = state == PlayerState.playing;
    return Padding(
      padding: const EdgeInsets.only(top: JawharLayout.spacingMd, bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _action(
            icon: offline
                ? LucideIcons.wifiOff
                : isPlaying
                ? LucideIcons.pause
                : LucideIcons.play,
            label: isPlaying ? l10n.versePause : l10n.versePlay,
            hint: offline ? l10n.playerNotDownloaded : null,
            filled: !offline,
            loading: state == PlayerState.loading,
            onPressed: offline || state == PlayerState.loading
                ? null
                : widget.onPlayPause,
          ),
          // Pulled up, the tabs lead to the other texts.
          if (widget.height == SheetHeight.small)
            _action(
              icon: LucideIcons.bookOpen,
              label: isArabic ? l10n.verseOccasion : l10n.readingTafsir,
              onPressed: () {
                widget.onTab(isArabic ? VerseTab.occasion : VerseTab.tafsir);
                widget.onHeight(SheetHeight.half);
              },
            ),
          _action(
            icon: widget.isBookmarked ? Icons.bookmark : LucideIcons.bookmark,
            label: l10n.verseBookmark,
            toggled: widget.isBookmarked,
            onPressed: widget.onBookmark,
          ),
          _action(
            icon: LucideIcons.share2,
            label: l10n.verseShare,
            onPressed: widget.onShare,
          ),
        ],
      ),
    );
  }

  Widget _action({
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
    String? hint,
    bool filled = false,
    bool loading = false,
    bool? toggled,
  }) => Expanded(
    child: Column(
      spacing: JawharLayout.spacingXs,
      children: [
        RoundButton(
          colors: _colors,
          icon: icon,
          label: hint == null ? label : '$label. $hint',
          filled: filled,
          loading: loading,
          toggled: toggled,
          onPressed: onPressed,
        ),
        ExcludeSemantics(
          child: DesignText(
            label,
            JawharText.uiMeta,
            _colors.textPrimary,
            textAlign: TextAlign.center,
          ),
        ),
      ],
    ),
  );
}
