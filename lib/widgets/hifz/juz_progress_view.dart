import 'dart:math' as math;

import 'package:hifz_core/hifz_core.dart' show JuzProgress, JuzStrength;
import 'package:jawhar/l10n/app_localizations.dart';
import 'package:jawhar/theme/jawhar_tokens.g.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_drawing/path_drawing.dart';

/// What the grid says about a juz. [learning] is a page state in the engine.
/// The grid shows it for a juz with learning pages and no memorised page.
enum _JuzState { solid, learning, due, slipping, notStarted }

_JuzState _stateOf(JuzProgress juz) => switch (juz.strength) {
  JuzStrength.solid => _JuzState.solid,
  JuzStrength.due => _JuzState.due,
  JuzStrength.slipping => _JuzState.slipping,
  JuzStrength.notMemorised =>
    juz.learningPages.isEmpty ? _JuzState.notStarted : _JuzState.learning,
};

String _word(AppLocalizations l10n, _JuzState state) => switch (state) {
  _JuzState.solid => l10n.juzGridSolid,
  _JuzState.learning => l10n.juzGridLearning,
  _JuzState.due => l10n.juzGridDue,
  _JuzState.slipping => l10n.juzGridSlipping,
  _JuzState.notStarted => l10n.juzGridNotStarted,
};

/// Digits as the 2.0 drawings show them: Arabic-Indic in Arabic.
String _digits(AppLocalizations l10n, int number) =>
    l10n.localeName.startsWith('ar')
    ? String.fromCharCodes(
        '$number'.codeUnits.map((digit) => digit - 0x30 + 0x0660),
      )
    : '$number';

/// The Progress screen of the 2.0 design, without its data source.
class JuzProgressView extends StatelessWidget {
  final JawharColors colors;

  /// All 30 juz, or null while they load.
  final List<JuzProgress>? juz;
  final bool failed;

  /// Null when the screen is a tab, which has no way back.
  final VoidCallback? onBack;
  final VoidCallback onShare;
  final VoidCallback onRetry;
  final ValueChanged<JuzProgress> onReview;

  const JuzProgressView({
    super.key,
    required this.colors,
    required this.juz,
    required this.onBack,
    required this.onShare,
    required this.onRetry,
    required this.onReview,
    this.failed = false,
  });

  static const int _maxDueRows = 3;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final juz = this.juz;
    return Scaffold(
      backgroundColor: colors.backgroundPage,
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 550),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _topBar(context, l10n),
                Expanded(
                  child: failed
                      ? _loadFailed(l10n)
                      : juz == null
                      ? Center(
                          child: CircularProgressIndicator(
                            color: colors.iconPrimary,
                            semanticsLabel: l10n.loading,
                          ),
                        )
                      : _content(context, l10n, juz),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _topBar(BuildContext context, AppLocalizations l10n) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: JawharLayout.spacingMd),
        child: Row(
          children: [
            if (onBack != null)
              _iconButton(
                isRtl ? LucideIcons.arrowRight : LucideIcons.arrowLeft,
                l10n.fcBack,
                onBack!,
              ),
            Expanded(
              child: Padding(
                padding: EdgeInsetsDirectional.only(
                  start: onBack == null
                      ? JawharLayout.spacingXl
                      : JawharLayout.spacingMd,
                  end: JawharLayout.spacingMd,
                ),
                child: Semantics(
                  header: true,
                  child: _Text(
                    l10n.juzGridTitle,
                    JawharText.uiDisplay,
                    colors.textPrimary,
                  ),
                ),
              ),
            ),
            _iconButton(LucideIcons.share2, l10n.juzGridShare, onShare),
          ],
        ),
      ),
    );
  }

  Widget _iconButton(IconData icon, String label, VoidCallback onPressed) =>
      IconButton(
        onPressed: onPressed,
        tooltip: label,
        constraints: const BoxConstraints.tightFor(
          width: JawharLayout.sizeTouch,
          height: JawharLayout.sizeTouch,
        ),
        icon: Icon(
          icon,
          size: JawharLayout.sizeIconLg,
          color: colors.iconPrimary,
        ),
      );

  Widget _loadFailed(AppLocalizations l10n) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(JawharLayout.spacing3xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Text(
            l10n.juzGridLoadFailed,
            JawharText.uiBody,
            colors.textPrimary,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: JawharLayout.spacingXl),
          _CardButton(colors: colors, label: l10n.retry, onPressed: onRetry),
        ],
      ),
    ),
  );

  Widget _content(
    BuildContext context,
    AppLocalizations l10n,
    List<JuzProgress> juz,
  ) {
    // Slipping first, then due, each in the order of the mushaf.
    final toReview = [
      ...juz.where((j) => j.strength == JuzStrength.slipping),
      ...juz.where((j) => j.strength == JuzStrength.due),
    ].take(_maxDueRows);
    final nothingMemorised = juz.every((j) => j.memorisedPages == 0);
    final message = nothingMemorised
        ? l10n.juzGridEmpty
        : l10n.juzGridNothingDue;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        JawharLayout.spacing3xl,
        0,
        JawharLayout.spacing3xl,
        JawharLayout.spacing3xl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: _Text(
              l10n.juzGridDueNow,
              JawharText.uiBodyStrong,
              colors.textPrimary,
            ),
          ),
          if (toReview.isEmpty)
            _Text(message, JawharText.uiSecondary, colors.textSecondary),
          for (final due in toReview) _dueRow(context, l10n, due),
          const SizedBox(height: JawharLayout.spacingLg),
          _legend(l10n, juz),
          const SizedBox(height: JawharLayout.spacingLg),
          _grid(context, l10n, juz),
        ],
      ),
    );
  }

  Widget _dueRow(BuildContext context, AppLocalizations l10n, JuzProgress juz) {
    final number = _digits(l10n, juz.juz);
    final state = _stateOf(juz);
    final info = MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          _Text(
            l10n.juzGridJuz(number),
            JawharText.uiBodyStrong,
            colors.textPrimary,
          ),
          _StateLabel(colors: colors, state: state, text: _word(l10n, state)),
        ],
      ),
    );
    final button = _CardButton(
      colors: colors,
      label: l10n.juzGridReview,
      semanticsLabel: l10n.juzGridReviewJuz(number),
      onPressed: () => onReview(juz),
    );
    // Side by side, large text would break the words. It gets two lines.
    final stacked = MediaQuery.textScalerOf(context).scale(16) > 16 * 1.6;

    return Container(
      constraints: const BoxConstraints(minHeight: 56),
      padding: stacked
          ? const EdgeInsets.symmetric(vertical: JawharLayout.spacingMd)
          : EdgeInsets.zero,
      alignment: AlignmentDirectional.centerStart,
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: colors.borderRule,
            width: JawharLayout.borderWidthHairline,
          ),
        ),
      ),
      child: stacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                info,
                const SizedBox(height: JawharLayout.spacingMd),
                button,
              ],
            )
          : Row(
              children: [
                Expanded(child: info),
                const SizedBox(width: JawharLayout.spacingMd),
                button,
              ],
            ),
    );
  }

  Widget _legend(AppLocalizations l10n, List<JuzProgress> juz) {
    final counts = <_JuzState, int>{};
    for (final j in juz) {
      counts.update(_stateOf(j), (n) => n + 1, ifAbsent: () => 1);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (counts.keys.any((state) => state != _JuzState.notStarted))
          Padding(
            padding: const EdgeInsets.only(bottom: JawharLayout.spacingXs),
            child: Wrap(
              spacing: JawharLayout.spacingXl,
              runSpacing: JawharLayout.spacingXs,
              children: [
                for (final state in _JuzState.values)
                  if (state != _JuzState.notStarted && counts[state] != null)
                    _StateLabel(
                      colors: colors,
                      state: state,
                      text: l10n.juzGridStateCount(
                        _word(l10n, state),
                        _digits(l10n, counts[state]!),
                      ),
                    ),
              ],
            ),
          ),
        if (counts[_JuzState.notStarted] != null)
          _Text(
            l10n.juzGridDashedNote,
            JawharText.uiSecondary,
            colors.textSecondary,
          ),
      ],
    );
  }

  Widget _grid(
    BuildContext context,
    AppLocalizations l10n,
    List<JuzProgress> juz,
  ) {
    const gap = JawharLayout.spacingMd;
    final widestWord = _widestWord(context, l10n);
    return LayoutBuilder(
      builder: (context, constraints) {
        // Five columns, or fewer when large text needs wider cells.
        final cell = widestWord + 2 * JawharLayout.spacingXs;
        final columns = ((constraints.maxWidth + gap) / (cell + gap))
            .floor()
            .clamp(1, 5);
        return Column(
          children: [
            for (var first = 0; first < juz.length; first += columns) ...[
              if (first > 0) const SizedBox(height: gap),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = first; i < first + columns; i++) ...[
                      if (i > first) const SizedBox(width: gap),
                      Expanded(
                        child: i < juz.length
                            ? _cell(l10n, juz[i])
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  /// Only the words that stand in a cell count. "Not started" does not.
  double _widestWord(BuildContext context, AppLocalizations l10n) {
    var widest = 0.0;
    for (final state in _JuzState.values) {
      if (state == _JuzState.notStarted) continue;
      final painter = TextPainter(
        text: TextSpan(text: _word(l10n, state), style: JawharText.uiMeta),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      widest = math.max(widest, painter.width);
      painter.dispose();
    }
    return widest;
  }

  Widget _cell(AppLocalizations l10n, JuzProgress juz) {
    final state = _stateOf(juz);
    final started = state != _JuzState.notStarted;
    final number = _digits(l10n, juz.juz);
    final label = l10n.juzGridJuzState(
      l10n.juzGridJuz(number),
      _word(l10n, state),
    );
    final pages = l10n.juzGridPages(
      _digits(l10n, juz.memorisedPages),
      _digits(l10n, juz.totalPages),
    );
    final content = Container(
      constraints: const BoxConstraints(minHeight: 60),
      padding: const EdgeInsets.symmetric(vertical: JawharLayout.spacingXxs),
      decoration: started
          ? BoxDecoration(
              color: colors.backgroundCard,
              borderRadius: BorderRadius.circular(JawharLayout.radiusSm),
            )
          : null,
      child: Column(
        children: [
          _Text(number, JawharText.uiBodyStrong, colors.textPrimary),
          if (started) ...[
            const SizedBox(height: JawharLayout.spacingXxs),
            _Mark(colors: colors, state: state),
            const SizedBox(height: JawharLayout.spacingXxs),
            _Text(
              _word(l10n, state),
              JawharText.uiMeta,
              colors.textSecondary,
              maxLines: 1,
              softWrap: false,
            ),
          ],
        ],
      ),
    );
    return Semantics(
      container: true,
      label: started ? '$label. $pages' : label,
      excludeSemantics: true,
      child: started
          ? content
          : CustomPaint(
              painter: _DashedOutline(colors.borderControl),
              child: content,
            ),
    );
  }
}

/// Text whose lines keep the height of their style. Arabic comes from a second
/// font, whose own metrics would make every line a little taller.
class _Text extends StatelessWidget {
  final String text;
  final TextStyle style;
  final Color color;
  final TextAlign? textAlign;
  final int? maxLines;
  final bool? softWrap;

  const _Text(
    this.text,
    this.style,
    this.color, {
    this.textAlign,
    this.maxLines,
    this.softWrap,
  });

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: style.copyWith(color: color),
    strutStyle: StrutStyle.fromTextStyle(style, forceStrutHeight: true),
    textAlign: textAlign,
    maxLines: maxLines,
    softWrap: softWrap,
  );
}

/// A mark with its word beside it.
class _StateLabel extends StatelessWidget {
  final JawharColors colors;
  final _JuzState state;
  final String text;

  const _StateLabel({
    required this.colors,
    required this.state,
    required this.text,
  });

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _Mark(colors: colors, state: state),
      const SizedBox(width: JawharLayout.spacingSm),
      Flexible(child: _Text(text, JawharText.uiMeta, colors.textSecondary)),
    ],
  );
}

class _CardButton extends StatelessWidget {
  final JawharColors colors;
  final String label;
  final String? semanticsLabel;
  final VoidCallback onPressed;

  const _CardButton({
    required this.colors,
    required this.label,
    required this.onPressed,
    this.semanticsLabel,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: semanticsLabel ?? label,
    onTap: onPressed,
    excludeSemantics: true,
    child: Material(
      color: colors.backgroundCard,
      borderRadius: BorderRadius.circular(JawharLayout.radiusMd),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        focusColor: colors.backgroundHighlight,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: JawharLayout.sizeButtonMd,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: JawharLayout.spacingXl,
              vertical: JawharLayout.spacingMd,
            ),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: _Text(label, JawharText.uiButton, colors.textPrimary),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The shape that carries a state besides its colour: a disc, a ring, a
/// triangle or a diamond.
class _Mark extends StatelessWidget {
  final JawharColors colors;
  final _JuzState state;

  const _Mark({required this.colors, required this.state});

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size.square(JawharLayout.spacingLg),
    painter: _MarkPainter(state, switch (state) {
      _JuzState.solid => colors.statusSolidMark,
      _JuzState.learning => colors.statusLearningMark,
      _JuzState.due => colors.statusDueMark,
      _JuzState.slipping => colors.statusSlippingMark,
      _JuzState.notStarted => colors.borderControl,
    }),
  );
}

class _MarkPainter extends CustomPainter {
  final _JuzState state;
  final Color color;

  const _MarkPainter(this.state, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final center = size.center(Offset.zero);
    switch (state) {
      case _JuzState.solid:
        canvas.drawCircle(center, 5, paint);
      case _JuzState.learning || _JuzState.notStarted:
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = JawharLayout.borderWidthEmphasis;
        canvas.drawCircle(center, 4, paint);
      case _JuzState.due:
        // The drawing's triangle: a 12 by 11 box, its base 3/4 down.
        canvas.drawPath(
          Path()..addPolygon(const [
            Offset(6, 0),
            Offset(11.2, 8.25),
            Offset(0.8, 8.25),
          ], true),
          paint,
        );
      case _JuzState.slipping:
        canvas.drawPath(
          Path()..addPolygon(const [
            Offset(6, 0),
            Offset(12, 6),
            Offset(6, 12),
            Offset(0, 6),
          ], true),
          paint,
        );
    }
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      old.state != state || old.color != color;
}

class _DashedOutline extends CustomPainter {
  final Color color;

  const _DashedOutline(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    const width = JawharLayout.borderWidthHairline;
    final outline = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(width / 2),
          const Radius.circular(JawharLayout.radiusSm),
        ),
      );
    canvas.drawPath(
      dashPath(outline, dashArray: CircularIntervalList<double>([3, 3])),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = width,
    );
  }

  @override
  bool shouldRepaint(_DashedOutline old) => old.color != color;
}
