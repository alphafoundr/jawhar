import 'dart:math' as math;

import 'package:jawhar/models/quran_models.dart';
import 'package:jawhar/services/mushaf_text.dart';
import 'package:jawhar/theme/jawhar_tokens.g.dart';
import 'package:jawhar/utils/verse_ref_formatter.dart';
import 'package:flutter/semantics.dart' show SemanticsProperties;
import 'package:material_ui/material_ui.dart';

/// One page of the mushaf in the 2.0 design.
///
/// The text fills the page when [fontSize] is null. A phone set to larger
/// text gets larger letters, and the page then scrolls.
class MushafPage extends StatefulWidget {
  final JawharColors colors;
  final List<Verse> verses;
  final String locale;

  /// The verse with the grey fill and the bar beside its lines.
  final int? selectedVerseId;
  final double? fontSize;

  /// How much of the bottom of the page a sheet covers.
  final double coveredHeight;
  final ValueChanged<Verse> onVerseTap;

  /// A tap beside the text.
  final VoidCallback onBlankTap;

  const MushafPage({
    super.key,
    required this.colors,
    required this.verses,
    required this.locale,
    required this.onVerseTap,
    required this.onBlankTap,
    this.selectedVerseId,
    this.fontSize,
    this.coveredHeight = 0,
  });

  @override
  State<MushafPage> createState() => _MushafPageState();
}

class _MushafPageState extends State<MushafPage> {
  final ScrollController _scroll = ScrollController();
  _PageLayout? _layout;
  Object? _layoutKey;

  @override
  void didUpdateWidget(MushafPage old) {
    super.didUpdateWidget(old);
    if (old.selectedVerseId != widget.selectedVerseId ||
        old.coveredHeight != widget.coveredHeight) {
      _showSelectionAfterLayout();
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.selectedVerseId != null) _showSelectionAfterLayout();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _layout?.dispose();
    super.dispose();
  }

  void _showSelectionAfterLayout() =>
      WidgetsBinding.instance.addPostFrameCallback((_) => _showSelection());

  /// Scrolls the selected verse into the part of the page that shows.
  void _showSelection() {
    if (!mounted || !_scroll.hasClients) return;
    final layout = _layout;
    final position = _scroll.position;
    var target = math.min(position.pixels, position.maxScrollExtent);
    final lines = layout?.linesOf(widget.selectedVerseId) ?? const [];
    if (layout != null && lines.isNotEmpty) {
      final top = lines.first.top;
      final visible = position.viewportDimension - widget.coveredHeight;
      final isVisible = top >= target && lines.last.bottom <= target + visible;
      if (widget.coveredHeight > 0 || !isVisible) {
        // Three lines of the page stay above the verse.
        target = (top - 3 * layout.lineHeight + 2 * layout.factor).clamp(
          0.0,
          position.maxScrollExtent,
        );
      }
    }
    if ((target - position.pixels).abs() < 1) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(target);
    } else {
      _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
      );
    }
  }

  _PageLayout _layoutFor(Size size) {
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final key = (
      widget.verses,
      size,
      scale,
      widget.fontSize,
      widget.colors,
      MushafText.isWarsh,
    );
    final present = _layout;
    if (present != null && key == _layoutKey) return present;
    present?.dispose();
    _layoutKey = key;
    return _layout = _PageLayout.build(
      verses: widget.verses,
      colors: widget.colors,
      size: size,
      textScale: scale,
      fontSize: widget.fontSize,
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final viewport = constraints.biggest;
      final layout = _layoutFor(viewport);
      return SingleChildScrollView(
        controller: _scroll,
        padding: EdgeInsets.only(bottom: widget.coveredHeight),
        child: GestureDetector(
          onTapUp: (details) {
            final verse = layout.verseAt(details.localPosition);
            verse == null ? widget.onBlankTap() : widget.onVerseTap(verse);
          },
          child: CustomPaint(
            size: Size(viewport.width, layout.height),
            painter: _PagePainter(
              layout: layout,
              colors: widget.colors,
              selectedVerseId: widget.selectedVerseId,
              locale: widget.locale,
              onVerseTap: widget.onVerseTap,
            ),
          ),
        ),
      );
    },
  );
}

/// The verses of one surah on the page.
class _Passage {
  final TextPainter text;
  final List<({Verse verse, int start, int end})> ranges;
  double top = 0;

  _Passage(this.text, this.ranges);
}

/// The title of a surah, and its basmala when it has one.
class _Opening {
  final TextPainter title;
  final TextPainter? basmala;
  double top = 0;

  _Opening(this.title, this.basmala);
}

/// Where everything on the page stands. The numbers are those of the drawing,
/// at 16 px letters, times [factor].
class _PageLayout {
  static const double sideMargin = 10;
  static const double textInset = 22;
  static const double _frame = 4;
  static const double _bottomGap = 12;
  static const double _titleHeight = 40;
  static const double _basmalaHeight = 35;
  static const double _minFont = 12;
  static const double _maxFont = 28;

  final Size size;
  final double fontSize;
  final List<_Opening> openings;
  final List<_Passage> passages;
  late final double height;

  _PageLayout._(this.size, this.fontSize, this.openings, this.passages);

  double get factor => fontSize / JawharText.quranPage.fontSize!;
  double get lineHeight => fontSize * JawharText.quranPage.height!;

  static _PageLayout build({
    required List<Verse> verses,
    required JawharColors colors,
    required Size size,
    required double textScale,
    required double? fontSize,
  }) {
    if (fontSize != null) {
      return _at(verses, colors, size, fontSize * textScale);
    }
    var low = _minFont, high = _maxFont;
    for (var i = 0; i < 7; i++) {
      final middle = (low + high) / 2;
      final trial = _at(verses, colors, size, middle);
      final fits = trial.height <= size.height;
      trial.dispose();
      fits ? low = middle : high = middle;
    }
    final base = JawharText.quranPage.fontSize!;
    return _at(
      verses,
      colors,
      size,
      textScale > 1 ? math.max(low, base * textScale) : low,
    );
  }

  static TextPainter _painter(
    InlineSpan span,
    double width,
    TextAlign align, [
    double? lineHeight,
  ]) => TextPainter(
    text: span,
    textDirection: TextDirection.rtl,
    textAlign: align,
    strutStyle: lineHeight == null
        ? null
        : StrutStyle(
            fontFamily: JawharText.quranPage.fontFamily,
            fontSize: span.style!.fontSize,
            height: lineHeight / span.style!.fontSize!,
            leadingDistribution: TextLeadingDistribution.even,
            forceStrutHeight: true,
          ),
  )..layout(minWidth: width, maxWidth: width);

  static _PageLayout _at(
    List<Verse> verses,
    JawharColors colors,
    Size size,
    double fontSize,
  ) {
    final factor = fontSize / JawharText.quranPage.fontSize!;
    final width = math.max(1.0, size.width - 2 * textInset + 1);
    final warshFamily = MushafText.isWarsh
        ? MushafText.style().fontFamily
        : null;
    final sign = JawharText.quranPage.copyWith(
      fontSize: fontSize,
      color: colors.textPrimary,
    );
    final body = sign.copyWith(fontFamily: warshFamily);
    final heading = JawharText.quranHeading;

    final openings = <_Opening>[];
    final passages = <_Passage>[];
    final blocks = <Object>[];
    var spans = <InlineSpan>[];
    var ranges = <({Verse verse, int start, int end})>[];
    var offset = 0;

    void closePassage() {
      if (spans.isEmpty) return;
      final passage = _Passage(
        _painter(
          TextSpan(style: body, children: spans),
          width,
          TextAlign.justify,
          fontSize * JawharText.quranPage.height!,
        ),
        ranges,
      );
      passages.add(passage);
      blocks.add(passage);
      spans = [];
      ranges = [];
      offset = 0;
    }

    for (final (index, verse) in verses.indexed) {
      final (:basmala, :text) = MushafText.opening(verse);
      // In Warsh, Al-Fatihah opens with a basmala that has no number.
      final opens =
          verse.verseNumber == 0 ||
          (verse.verseNumber == 1 &&
              !(index > 0 && verses[index - 1].verseNumber == 0));
      if (opens) {
        closePassage();
        final surah = VerseRefFormatter.parse(verse.verseKey).$1;
        final opening = _Opening(
          _painter(
            TextSpan(
              text: 'سورة ${VerseRefFormatter.surahName(surah, 'ar')}',
              style: heading.copyWith(
                fontSize: heading.fontSize! * factor,
                color: colors.textPrimary,
              ),
            ),
            width,
            TextAlign.center,
          ),
          basmala == null
              ? null
              : _painter(
                  TextSpan(
                    text: basmala,
                    style: heading.copyWith(
                      fontFamily: warshFamily,
                      fontSize: heading.fontSize! * factor,
                      color: colors.textPrimary,
                    ),
                  ),
                  width,
                  TextAlign.center,
                ),
        );
        openings.add(opening);
        blocks.add(opening);
      }

      if (spans.isNotEmpty) {
        spans.add(const TextSpan(text: ' '));
        offset++;
      }
      // The space does not break, so the sign never opens a line.
      final end = verse.verseNumber == 0
          ? ''
          : '\u00A0\u06DD'
                '${VerseRefFormatter.designDigits(verse.verseNumber, 'ar')}';
      spans.add(TextSpan(text: MushafText.unbroken(text)));
      if (end.isNotEmpty) spans.add(TextSpan(text: end, style: sign));
      final length = text.length + end.length;
      ranges.add((verse: verse, start: offset, end: offset + length));
      offset += length;
    }
    closePassage();

    final layout = _PageLayout._(size, fontSize, openings, passages);
    var y = _frame;
    for (final block in blocks) {
      switch (block) {
        case _Opening():
          block.top = y;
          y += _titleHeight * factor;
          if (block.basmala != null) y += _basmalaHeight * factor;
        case _Passage():
          // The letters stand a little above the middle of their line.
          block.top = y - 4 * factor;
          y += block.text.height;
      }
    }
    final content = y + _frame + _bottomGap;
    layout.height = math.max(content, size.height);

    // A short page, such as Al-Fatihah, stands in the middle.
    final slack = size.height - content;
    if (slack > layout.lineHeight) {
      for (final block in blocks) {
        switch (block) {
          case _Opening():
            block.top += slack / 2;
          case _Passage():
            block.top += slack / 2;
        }
      }
    }
    return layout;
  }

  /// The lines that a verse covers, from first to last.
  List<Rect> linesOf(int? verseId) {
    for (final passage in passages) {
      for (final range in passage.ranges) {
        if (range.verse.id != verseId) continue;
        final lines = <int, Rect>{};
        final boxes = passage.text.getBoxesForSelection(
          TextSelection(baseOffset: range.start, extentOffset: range.end),
        );
        for (final box in boxes) {
          final rect = box.toRect();
          if (rect.width <= 0) continue;
          final line = (rect.center.dy / lineHeight).floor();
          lines[line] = lines[line]?.expandToInclude(rect) ?? rect;
        }
        final order = lines.keys.toList()..sort();
        // The measured boxes can stop short of the edge on a stretched line.
        // Where the verse goes on to another line, it fills this one.
        final opensLine =
            passage.text
                .getLineBoundary(TextPosition(offset: range.start))
                .start >=
            range.start;
        double left(int line) =>
            line == order.last ? math.max(0, lines[line]!.left) : 0;
        double right(int line) => line != order.first || opensLine
            ? passage.text.width
            : math.min(passage.text.width, lines[line]!.right);
        return [
          for (final line in order)
            Rect.fromLTRB(
              textInset + left(line),
              passage.top + line * lineHeight + 5 * factor,
              textInset + right(line),
              passage.top + (line + 1) * lineHeight - 3 * factor,
            ),
        ];
      }
    }
    return const [];
  }

  Verse? verseAt(Offset point) {
    for (final passage in passages) {
      final local = point - Offset(textInset, passage.top);
      if (local.dy < 0 || local.dy >= passage.text.height) continue;
      final position = passage.text.getPositionForOffset(local).offset;
      for (final range in passage.ranges) {
        if (position <= range.end) return range.verse;
      }
    }
    return null;
  }

  void dispose() {
    for (final opening in openings) {
      opening.title.dispose();
      opening.basmala?.dispose();
    }
    for (final passage in passages) {
      passage.text.dispose();
    }
  }
}

class _PagePainter extends CustomPainter {
  final _PageLayout layout;
  final JawharColors colors;
  final int? selectedVerseId;
  final String locale;
  final ValueChanged<Verse> onVerseTap;

  _PagePainter({
    required this.layout,
    required this.colors,
    required this.selectedVerseId,
    required this.locale,
    required this.onVerseTap,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rule = Paint()
      ..color = colors.borderRule
      ..style = PaintingStyle.stroke
      ..strokeWidth = JawharLayout.borderWidthHairline;
    final outer = RRect.fromLTRBR(
      _PageLayout.sideMargin,
      0,
      size.width - _PageLayout.sideMargin,
      size.height - _PageLayout._bottomGap,
      const Radius.circular(JawharLayout.radiusSm),
    );
    final inner = outer.deflate(3);
    canvas
      ..drawRRect(outer.deflate(0.5), rule)
      ..drawRRect(inner, Paint()..color = colors.backgroundCard)
      ..drawRRect(inner.deflate(0.5), rule);

    final lines = layout.linesOf(selectedVerseId);
    final fill = Paint()..color = colors.backgroundHighlight;
    for (final line in lines) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          line,
          const Radius.circular(JawharLayout.radiusSm),
        ),
        fill,
      );
    }
    if (lines.isNotEmpty) {
      final right = size.width - _PageLayout.sideMargin - 6;
      canvas.drawRect(
        Rect.fromLTRB(right - 3, lines.first.top, right, lines.last.bottom),
        Paint()..color = colors.iconPrimary,
      );
    }

    final f = layout.factor;
    const left = _PageLayout.textInset;
    final right = size.width - left;
    for (final opening in layout.openings) {
      final top = opening.top + 4 * f;
      final bottom = opening.top + 39 * f;
      for (final y in [top, bottom]) {
        final line = y.roundToDouble() + 0.5;
        canvas.drawLine(Offset(left, line), Offset(right, line), rule);
      }
      opening.title.paint(
        canvas,
        Offset(left, (top + bottom - opening.title.height) / 2),
      );
      final basmala = opening.basmala;
      if (basmala != null) {
        final middle = opening.top + (_PageLayout._titleHeight + 14.5) * f;
        basmala.paint(canvas, Offset(left, middle - basmala.height / 2));
      }
    }
    for (final passage in layout.passages) {
      passage.text.paint(canvas, Offset(left, passage.top));
    }
  }

  /// One node for each verse, so that a screen reader can choose a verse.
  @override
  SemanticsBuilderCallback get semanticsBuilder =>
      (size) => [
        for (final passage in layout.passages)
          for (final range in passage.ranges)
            if (layout.linesOf(range.verse.id) case final lines
                when lines.isNotEmpty)
              CustomPainterSemantics(
                rect: lines.reduce((a, b) => a.expandToInclude(b)),
                properties: SemanticsProperties(
                  button: true,
                  selected: range.verse.id == selectedVerseId,
                  label:
                      '${VerseRefFormatter.designLabel(range.verse, locale: locale)}. '
                      '${MushafText.opening(range.verse).text}',
                  textDirection: TextDirection.rtl,
                  onTap: () => onVerseTap(range.verse),
                ),
              ),
      ];

  @override
  bool shouldRepaint(_PagePainter old) =>
      !identical(old.layout, layout) ||
      old.selectedVerseId != selectedVerseId ||
      old.colors != colors;

  @override
  bool shouldRebuildSemantics(_PagePainter old) =>
      shouldRepaint(old) || old.locale != locale;
}
