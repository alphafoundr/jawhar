import 'package:jawhar/services/mushaf_text.dart';
import 'package:jawhar/theme/jawhar_tokens.g.dart';
import 'package:jawhar/utils/verse_ref_formatter.dart';
import 'package:material_ui/material_ui.dart';

/// Verses in the text and the font of the mushaf the reader chose.
class QuranText extends StatelessWidget {
  final String text;
  final Color color;

  /// The smaller size, for lists and review cards.
  final bool compact;
  final TextAlign textAlign;

  const QuranText(
    this.text, {
    super.key,
    required this.color,
    this.compact = false,
    this.textAlign = TextAlign.center,
  });

  /// A whole verse, with its number sign unless [signed] is false.
  static String ofVerse(String verseKey, {bool signed = true}) {
    final (surah, ayah) = VerseRefFormatter.parse(verseKey);
    return signed
        ? MushafText.signedVerse(surah, ayah)
        : MushafText.ownWords(surah, ayah);
  }

  /// The words that stay when the rest of a verse is hidden: two, or one less
  /// than all of a shorter verse.
  static String opening(String verseKey) {
    final (surah, ayah) = VerseRefFormatter.parse(verseKey);
    final words = MushafText.wordsOf(surah, ayah);
    return words.take(words.length > 2 ? 2 : words.length - 1).join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final style = compact
        ? JawharText.quranVerseCompact
        : JawharText.quranVerse;
    // The Hafs font has more room above its letters than below them. This
    // puts the letters in the middle of their line.
    final size = MediaQuery.textScalerOf(context).scale(style.fontSize!);
    return Transform.translate(
      offset: Offset(0, MushafText.isWarsh ? 0 : -0.22 * size),
      child: Text(
        MushafText.unbroken(text),
        style: style.copyWith(
          color: color,
          fontFamily: MushafText.isWarsh ? MushafText.style().fontFamily : null,
        ),
        textAlign: textAlign,
        textDirection: TextDirection.rtl,
        locale: const Locale('ar'),
      ),
    );
  }
}
