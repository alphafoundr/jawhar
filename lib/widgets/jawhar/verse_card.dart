import 'package:jawhar/l10n/app_localizations.dart';
import 'package:jawhar/theme/jawhar_tokens.g.dart';
import 'package:jawhar/widgets/jawhar/jawhar_label.dart';
import 'package:jawhar/widgets/jawhar/notes_sheet.dart';
import 'package:jawhar/widgets/jawhar/quran_text.dart';
import 'package:material_ui/material_ui.dart';

/// The verse a person memorises or checks, inside a double outline like the
/// frame of a mushaf page.
class VerseCard extends StatelessWidget {
  final JawharColors colors;
  final String verseKey;

  /// Shows the first words and bars in place of the rest.
  final bool isHidden;
  final String? translation;
  final VerseNotes? notes;

  const VerseCard({
    super.key,
    required this.colors,
    required this.verseKey,
    this.isHidden = false,
    this.translation,
    this.notes,
  });

  static const double _gap = 2;
  static const double _outline = JawharLayout.borderWidthHairline;
  static const double _top = 36 - 2 * _outline - _gap;

  @override
  Widget build(BuildContext context) {
    final border = Border.all(color: colors.borderRule, width: _outline);
    return Container(
      decoration: BoxDecoration(
        border: border,
        borderRadius: BorderRadius.circular(JawharLayout.radiusSm),
      ),
      padding: const EdgeInsets.all(_gap),
      child: Container(
        decoration: BoxDecoration(
          color: colors.backgroundCard,
          border: border,
          borderRadius: BorderRadius.circular(JawharLayout.radiusXs),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: isHidden ? _hidden(context) : _shown(),
        ),
      ),
    );
  }

  List<Widget> _shown() {
    final translation = this.translation;
    final notes = this.notes;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(
          JawharLayout.spacingXl,
          _top,
          JawharLayout.spacingXl,
          JawharLayout.spacingMd,
        ),
        child: QuranText(
          QuranText.ofVerse(verseKey),
          color: colors.textPrimary,
        ),
      ),
      if (translation != null) ...[
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: JawharLayout.spacingXl,
          ),
          child: JawharRule(colors: colors),
        ),
        const SizedBox(height: JawharLayout.spacingLg),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: JawharLayout.spacingXl,
          ),
          child: JawharLabel(
            translation,
            JawharText.uiBody,
            colors.textSecondary,
            textAlign: TextAlign.center,
          ),
        ),
      ],
      if (notes != null)
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: JawharLayout.spacingXl,
          ),
          child: NotesButton(colors: colors, notes: notes),
        )
      else
        const SizedBox(
          height: JawharLayout.spacing3xl - 2 * _outline - _gap + 1,
        ),
    ];
  }

  List<Widget> _hidden(BuildContext context) {
    final opening = QuranText.opening(verseKey);
    return [
      const SizedBox(height: _top),
      if (opening.isNotEmpty)
        QuranText(opening, color: colors.textPrimary)
      else
        const SizedBox(height: JawharLayout.spacing7xl),
      Semantics(
        label: AppLocalizations.of(context)!.textHidden,
        child: Column(
          children: [
            const SizedBox(height: JawharLayout.spacing2xl),
            for (final (i, width) in const [260.0, 220.0, 140.0].indexed) ...[
              if (i > 0) const SizedBox(height: JawharLayout.spacing3xl),
              Container(
                width: width,
                height: 12,
                decoration: BoxDecoration(
                  color: colors.backgroundDisabled,
                  borderRadius: BorderRadius.circular(JawharLayout.radiusFull),
                ),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: _top),
    ];
  }
}
