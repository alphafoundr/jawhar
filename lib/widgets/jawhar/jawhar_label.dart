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

/// A small label over a part of the screen: capitals in Latin script, plain in
/// Arabic. A screen reader gets the words as written.
class JawharCaps extends StatelessWidget {
  final String text;
  final Color color;
  final TextAlign? textAlign;

  const JawharCaps(this.text, this.color, {super.key, this.textAlign});

  @override
  Widget build(BuildContext context) {
    if (Localizations.localeOf(context).languageCode == 'ar') {
      return JawharLabel(text, JawharText.uiMeta, color, textAlign: textAlign);
    }
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: JawharLabel(
        text.toUpperCase(),
        JawharText.uiLabelCaps,
        color,
        textAlign: textAlign,
      ),
    );
  }
}

/// The thin line between two parts of a screen.
class JawharRule extends StatelessWidget {
  final JawharColors colors;

  const JawharRule({super.key, required this.colors});

  @override
  Widget build(BuildContext context) => SizedBox(
    height: JawharLayout.borderWidthHairline,
    child: ColoredBox(color: colors.borderRule),
  );
}
