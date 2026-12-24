import 'package:jawhar/theme/jawhar_tokens.g.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Where a step of the session stands.
enum StepMarkState {
  /// Not reached yet, or passed over: an open ring.
  open,

  /// The step the person is on: a ring with a dot.
  current,

  /// Finished: a filled disc with a check.
  done,
}

/// The mark of a step, on Today's path and in the session header.
class StepMark extends StatelessWidget {
  static const double size = JawharLayout.sizeIconLg;

  final JawharColors colors;
  final StepMarkState state;

  const StepMark({super.key, required this.colors, required this.state});

  @override
  Widget build(BuildContext context) {
    final done = state == StepMarkState.done;
    return Container(
      width: size,
      height: size,
      // The rings are drawn a little smaller than the disc.
      padding: EdgeInsets.all(done ? 0 : 1),
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: done ? colors.iconPrimary : null,
          border: done
              ? null
              : Border.all(
                  color: state == StepMarkState.current
                      ? colors.iconPrimary
                      : colors.iconSecondary,
                  width: JawharLayout.borderWidthEmphasis,
                ),
        ),
        child: switch (state) {
          StepMarkState.open => null,
          StepMarkState.current => Center(
            child: Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colors.iconPrimary,
              ),
            ),
          ),
          StepMarkState.done => Icon(
            LucideIcons.check,
            size: JawharLayout.sizeIconSm,
            color: colors.backgroundPage,
          ),
        },
      ),
    );
  }
}
