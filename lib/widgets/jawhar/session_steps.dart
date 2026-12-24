import 'package:jawhar/theme/jawhar_tokens.g.dart';
import 'package:jawhar/widgets/jawhar/jawhar_label.dart';
import 'package:jawhar/widgets/jawhar/step_mark.dart';
import 'package:material_ui/material_ui.dart';

/// One step in the header of the session.
typedef SessionStepEntry = ({
  String name,
  StepMarkState state,

  /// What a screen reader says, such as "Step 2 of 4, Memorise, done".
  String semantics,
});

/// The four marks with their names, at the top of every session screen.
class SessionSteps extends StatelessWidget {
  final JawharColors colors;
  final List<SessionStepEntry> steps;

  const SessionSteps({super.key, required this.colors, required this.steps});

  @override
  Widget build(BuildContext context) {
    // Four names side by side cannot grow without end. Past this they would
    // break inside a word.
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, step) in steps.indexed)
          Expanded(
            child: Semantics(
              label: step.semantics,
              excludeSemantics: true,
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: i == 0
                            ? const SizedBox.shrink()
                            : _line(steps[i - 1].state, startsHere: false),
                      ),
                      StepMark(colors: colors, state: step.state),
                      Expanded(
                        child: i == steps.length - 1
                            ? const SizedBox.shrink()
                            : _line(step.state, startsHere: true),
                      ),
                    ],
                  ),
                  const SizedBox(height: JawharLayout.spacingXs),
                  MediaQuery(
                    data: MediaQuery.of(context).copyWith(textScaler: scaler),
                    // On a narrow phone a name gets smaller before it breaks.
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: JawharLabel(
                        step.name,
                        step.state == StepMarkState.current
                            ? JawharText.uiMetaStrong
                            : JawharText.uiMeta,
                        step.state == StepMarkState.current
                            ? colors.textPrimary
                            : colors.textSecondary,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  /// Half of the line between two marks. It takes the colour of the step
  /// before it.
  Widget _line(StepMarkState before, {required bool startsHere}) => Padding(
    padding: EdgeInsetsDirectional.only(
      start: startsHere ? JawharLayout.spacingXs : 0,
      end: startsHere ? 0 : JawharLayout.spacingXs,
    ),
    child: SizedBox(
      height: JawharLayout.borderWidthEmphasis,
      child: ColoredBox(
        color: before == StepMarkState.done
            ? colors.iconPrimary
            : colors.iconTertiary,
      ),
    ),
  );
}
