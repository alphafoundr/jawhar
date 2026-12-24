import 'package:jawhar/theme/jawhar_tokens.g.dart';
import 'package:jawhar/widgets/jawhar/jawhar_label.dart';
import 'package:material_ui/material_ui.dart';

/// The one main action of a screen: black in light mode, white in dark mode.
///
/// On an [OnyxCard] pass [JawharColors.dark], because that card is dark in
/// both modes.
class JawharButton extends StatefulWidget {
  final JawharColors colors;
  final String label;
  final VoidCallback? onPressed;

  const JawharButton({
    super.key,
    required this.colors,
    required this.label,
    required this.onPressed,
  });

  @override
  State<JawharButton> createState() => _JawharButtonState();
}

class _JawharButtonState extends State<JawharButton> {
  bool _pressed = false;
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final enabled = widget.onPressed != null;
    final (start, end) = _pressed
        ? (c.buttonPrimaryPressedStart, c.buttonPrimaryPressedEnd)
        : _hovered
        ? (c.buttonPrimaryHoverStart, c.buttonPrimaryHoverEnd)
        : (c.buttonPrimaryStart, c.buttonPrimaryEnd);
    final radius = BorderRadius.circular(JawharLayout.radiusLg);

    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      onTap: widget.onPressed,
      excludeSemantics: true,
      child: CustomPaint(
        foregroundPainter: _focused ? _FocusRing(c.borderFocus) : null,
        child: Material(
          type: MaterialType.transparency,
          child: Ink(
            decoration: enabled
                ? BoxDecoration(
                    borderRadius: radius,
                    border: Border.all(color: c.buttonPrimaryBorder),
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [start, end],
                    ),
                  )
                : BoxDecoration(
                    borderRadius: radius,
                    color: c.backgroundDisabled,
                  ),
            child: InkWell(
              onTap: widget.onPressed,
              borderRadius: radius,
              splashFactory: NoSplash.splashFactory,
              overlayColor: const WidgetStatePropertyAll(Colors.transparent),
              onHighlightChanged: (on) => setState(() => _pressed = on),
              onHover: (on) => setState(() => _hovered = on),
              onFocusChange: (on) => setState(() => _focused = on),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  // The border takes a point above and one below.
                  minHeight: JawharLayout.sizeButton - 2,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: JawharLayout.spacingXl,
                    vertical: JawharLayout.spacingMd,
                  ),
                  child: Center(
                    heightFactor: 1,
                    child: JawharLabel(
                      widget.label,
                      JawharText.uiButton,
                      enabled ? c.buttonPrimaryText : c.textDisabled,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A ring outside the button, so it shows on a button of the same colour.
class _FocusRing extends CustomPainter {
  final Color color;

  const _FocusRing(this.color);

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRRect(
    RRect.fromRectAndRadius(
      (Offset.zero & size).inflate(3),
      const Radius.circular(JawharLayout.radiusLg + 3),
    ),
    Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = JawharLayout.borderWidthFocus,
  );

  @override
  bool shouldRepaint(_FocusRing old) => old.color != color;
}

/// The black card that holds what to do now. Its content is white in both
/// modes.
class OnyxCard extends StatelessWidget {
  final JawharColors colors;
  final double padding;
  final Widget child;

  const OnyxCard({
    super.key,
    required this.colors,
    required this.child,
    this.padding = JawharLayout.spacingXl,
  });

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.all(padding),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(JawharLayout.radiusLg),
      border: Border.all(color: colors.brandOnyxBorder),
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [colors.brandOnyxStart, colors.brandOnyxEnd],
      ),
    ),
    child: child,
  );
}
