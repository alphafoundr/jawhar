import 'package:jawhar/providers/theme_provider.dart';
import 'package:jawhar/theme/jawhar_tokens.g.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// The 2.0 colours for the theme the person chose.
JawharColors jawharColors(BuildContext context) =>
    context.watch<ThemeProvider>().isDark
    ? JawharColors.dark
    : JawharColors.light;

/// Interface text whose lines keep the height of their style. Arabic comes
/// from a second font, whose own metrics would make each line taller.
class JawharLabel extends StatelessWidget {
  final String text;
  final TextStyle style;
  final Color color;
  final TextAlign? textAlign;

  const JawharLabel(
    this.text,
    this.style,
    this.color, {
    super.key,
    this.textAlign,
  });

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: style.copyWith(color: color),
    strutStyle: StrutStyle.fromTextStyle(style, forceStrutHeight: true),
    textAlign: textAlign,
  );
}
