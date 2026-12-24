import 'package:jawhar/theme/jawhar_tokens.g.dart';
import 'package:jawhar/widgets/jawhar/jawhar_button.dart';
import 'package:jawhar/widgets/jawhar/jawhar_label.dart';
import 'package:jawhar/widgets/jawhar/step_mark.dart';
import 'package:material_ui/material_ui.dart';

/// One step on Today's path: its mark, the line to the next step, and what the
/// step holds. The step the person is on is a black card with the main button.
class PathStep extends StatelessWidget {
  final JawharColors colors;
  final StepMarkState state;
  final String title;
  final String subtitle;

  /// Says "Step 1 of 4" on the card of the current step.
  final String? position;

  /// The main button of the current step.
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Stands under the subtitle, such as the kinds of review cards.
  final Widget? details;

  /// The last step has no line under it.
  final bool isLast;

  /// The space under the step.
  final double endGap;

  const PathStep({
    super.key,
    required this.colors,
    required this.state,
    required this.title,
    required this.subtitle,
    this.position,
    this.actionLabel,
    this.onAction,
    this.details,
    this.isLast = false,
    this.endGap = JawharLayout.spacing2xl,
  });

  static const double _contentStart = StepMark.size + JawharLayout.spacingLg;
  static const double _lineGap = JawharLayout.spacingXs;

  @override
  Widget build(BuildContext context) {
    final line = state == StepMarkState.done
        ? colors.iconPrimary
        : colors.iconTertiary;
    return Stack(
      children: [
        if (!isLast)
          PositionedDirectional(
            start: (StepMark.size - JawharLayout.borderWidthEmphasis) / 2,
            top: StepMark.size + _lineGap,
            bottom: _lineGap,
            width: JawharLayout.borderWidthEmphasis,
            child: ColoredBox(color: line),
          ),
        StepMark(colors: colors, state: state),
        Padding(
          padding: EdgeInsetsDirectional.only(
            start: _contentStart,
            bottom: endGap,
          ),
          child: state == StepMarkState.current ? _card() : _row(),
        ),
      ],
    );
  }

  Widget _row() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            JawharLabel(
              title,
              JawharText.uiBodyStrong,
              state == StepMarkState.done
                  ? colors.textSecondary
                  : colors.textPrimary,
            ),
            const SizedBox(height: JawharLayout.spacingXxs),
            JawharLabel(subtitle, JawharText.uiSecondary, colors.textSecondary),
          ],
        ),
      ),
      ?details,
    ],
  );

  Widget _card() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ActionCard(
        colors: colors,
        eyebrow: position,
        title: title,
        body: subtitle,
        actionLabel: actionLabel,
        onAction: onAction,
      ),
      ?details,
    ],
  );
}

/// An [OnyxCard] with a title, a line of text and the main button.
class ActionCard extends StatelessWidget {
  final JawharColors colors;
  final String? eyebrow;
  final String title;
  final String body;
  final String? actionLabel;
  final VoidCallback? onAction;
  final double padding;

  const ActionCard({
    super.key,
    required this.colors,
    required this.title,
    required this.body,
    this.eyebrow,
    this.actionLabel,
    this.onAction,
    this.padding = JawharLayout.spacingXl,
  });

  @override
  Widget build(BuildContext context) {
    final white = colors.brandOnyxText;
    return OnyxCard(
      colors: colors,
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (eyebrow != null) ...[
            JawharLabel(eyebrow!, JawharText.uiMeta, white),
            const SizedBox(height: JawharLayout.spacingXs),
          ],
          Semantics(
            header: true,
            child: JawharLabel(title, JawharText.uiHeading, white),
          ),
          const SizedBox(height: JawharLayout.spacingXs),
          JawharLabel(body, JawharText.uiSecondary, white),
          if (actionLabel != null) ...[
            const SizedBox(height: JawharLayout.spacingLg),
            JawharButton(
              colors: JawharColors.dark,
              label: actionLabel!,
              onPressed: onAction,
            ),
          ],
        ],
      ),
    );
  }
}
