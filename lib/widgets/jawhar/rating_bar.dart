import 'package:jawhar/l10n/app_localizations.dart';
import 'package:jawhar/theme/jawhar_tokens.g.dart';
import 'package:jawhar/widgets/jawhar/jawhar_label.dart';
import 'package:material_ui/material_ui.dart';

/// The four answers a person gives about their own recitation or card.
enum JawharRating { again, hard, good, easy }

/// A question and four answers side by side, two by two with large text.
class RatingBar extends StatelessWidget {
  final JawharColors colors;
  final String question;

  /// Null while an answer is being saved.
  final ValueChanged<JawharRating>? onRate;

  const RatingBar({
    super.key,
    required this.colors,
    required this.question,
    required this.onRate,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final answers = [
      for (final rating in JawharRating.values)
        _Answer(
          colors: colors,
          word: switch (rating) {
            JawharRating.again => l10n.ratingAgain,
            JawharRating.hard => l10n.ratingHard,
            JawharRating.good => l10n.ratingGood,
            JawharRating.easy => l10n.ratingEasy,
          },
          meaning: switch (rating) {
            JawharRating.again => l10n.ratingAgainMeaning,
            JawharRating.hard => l10n.ratingHardMeaning,
            JawharRating.good => l10n.ratingGoodMeaning,
            JawharRating.easy => l10n.ratingEasyMeaning,
          },
          onPressed: onRate == null ? null : () => onRate!(rating),
        ),
    ];
    final perRow = MediaQuery.textScalerOf(context).scale(16) > 16 * 1.3
        ? 2
        : 4;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: JawharLabel(
            question,
            JawharText.uiBodyStrong,
            colors.textPrimary,
          ),
        ),
        const SizedBox(height: JawharLayout.spacingLg),
        for (var first = 0; first < answers.length; first += perRow) ...[
          if (first > 0) const SizedBox(height: JawharLayout.spacingMd),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = first; i < first + perRow; i++) ...[
                  if (i > first) const SizedBox(width: JawharLayout.spacingMd),
                  Expanded(child: answers[i]),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _Answer extends StatelessWidget {
  final JawharColors colors;
  final String word;
  final String meaning;
  final VoidCallback? onPressed;

  const _Answer({
    required this.colors,
    required this.word,
    required this.meaning,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onPressed != null,
    label: '$word, $meaning',
    onTap: onPressed,
    excludeSemantics: true,
    child: Material(
      color: colors.backgroundCard,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: colors.borderControl),
        borderRadius: BorderRadius.circular(JawharLayout.radiusMd),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        focusColor: colors.backgroundHighlight,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: JawharLayout.spacingXs,
              vertical: JawharLayout.spacingMd,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                JawharLabel(
                  word,
                  JawharText.uiBodyStrong,
                  colors.textPrimary,
                  textAlign: TextAlign.center,
                ),
                JawharLabel(
                  meaning,
                  JawharText.uiMeta,
                  colors.textSecondary,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
