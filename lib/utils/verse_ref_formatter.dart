import 'package:quran/quran.dart' as quran;
import 'package:jawhar/data/surah_metadata.dart';
import 'package:jawhar/l10n/app_localizations.dart';
import 'package:jawhar/models/quran_models.dart';
import 'package:jawhar/services/mushaf_text.dart';
import 'package:jawhar/utils/jawhar_number.dart';

enum VerseRefFormat { full, standard, compact }

class VerseRefFormatter {
  /// Converts standard digits to Eastern Arabic numerals if the locale is Arabic.
  /// (Deprecated/Disabled: Enforces Latin numbers globally as requested).
  static String localizeNumbers(String input, String locale) {
    return input;
  }

  /// Converts Eastern Arabic numerals back to Latin digits.
  static String delocalizeNumbers(String input) {
    final digits = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
    String result = input;
    for (int i = 0; i < 10; i++) {
      result = result.replaceAll(digits[i], i.toString());
    }
    return result;
  }

  static final _keyPattern = RegExp(r'^(\d+):(\d+)(?:-(\d+))?$');

  /// Parse a verseKey "12:14" → (surahId: 12, verse: 14).
  /// A range "2:1-3" gives its first verse.
  static (int surahId, int verse) parse(String verseKey) {
    final match = _keyPattern.firstMatch(verseKey);
    if (match == null) return (1, 1); // Fallback
    return (int.parse(match[1]!), int.parse(match[2]!));
  }

  /// Get surah name for a given ID and locale
  static String surahName(int surahId, String locale) {
    if (surahId < 1 || surahId > 114) return '';
    final info = allSurahs[surahId - 1];
    if (locale.startsWith('ar')) {
      return info.nameArabic;
    }
    final translation = quran.getSurahNameEnglish(surahId);
    return '${info.nameSimple} ($translation)';
  }

  /// The name alone, as the 2.0 screens show it: "Al-Mulk", without its
  /// translation.
  static String shortSurahName(AppLocalizations l10n, int surahId) {
    final info = allSurahs[surahId - 1];
    return l10n.localeName.startsWith('ar') ? info.nameArabic : info.nameSimple;
  }

  /// Verses in a row as the 2.0 screens name them: "Al-Mulk, verses 1 to 5".
  /// [verseKeys] are stored keys, in order. The numbers are the ones printed
  /// in the reader's own mushaf.
  static String passage(AppLocalizations l10n, List<String> verseKeys) {
    final (surah, first) = parse(verseKeys.first);
    final (lastSurah, last) = parse(verseKeys.last);
    String number(int n) => jawharNumber(l10n, n);
    if (surah != lastSurah) {
      return l10n.passageAcross(
        shortSurahName(l10n, surah),
        number(MushafText.numberRange(surah, first, first).$1),
        shortSurahName(l10n, lastSurah),
        number(MushafText.numberRange(lastSurah, last, last).$2),
      );
    }
    final (from, to) = MushafText.numberRange(surah, first, last);
    final name = shortSurahName(l10n, surah);
    return from == to
        ? l10n.passageVerse(name, number(from))
        : l10n.passageVerses(name, number(from), number(to));
  }

  /// The first and last number of verses in a row, or null when they run over
  /// two surahs and numbers alone would mislead.
  static (String, String)? passageNumbers(
    AppLocalizations l10n,
    List<String> verseKeys,
  ) {
    final (surah, first) = parse(verseKeys.first);
    final (lastSurah, last) = parse(verseKeys.last);
    if (surah != lastSurah) return null;
    final (from, to) = MushafText.numberRange(surah, first, last);
    return (jawharNumber(l10n, from), jawharNumber(l10n, to));
  }

  /// Format a verse reference from a verseKey like "12:14", or a range like
  /// "2:1-3".
  ///
  /// The key is in Hafs numbering, as stored. For a Warsh reader the result
  /// shows the Warsh number.
  static String format(
    String verseKey, {
    required String locale,
    VerseRefFormat tier = VerseRefFormat.standard,
    int? page,
  }) {
    final (surahId, verse) = parse(verseKey);
    final last = _keyPattern.firstMatch(verseKey)?[3];
    return formatParts(
      surahId: surahId,
      verse: verse,
      lastVerse: last == null ? null : int.parse(last),
      locale: locale,
      tier: tier,
      page: page,
    );
  }

  /// Format the reference of a verse on the page being read. In Warsh, where
  /// one Hafs verse can be two verses, this gives the number printed on it.
  static String formatVerse(
    Verse verse, {
    required String locale,
    VerseRefFormat tier = VerseRefFormat.standard,
  }) {
    final (surahId, _) = parse(verse.verseKey);
    return _build(
      surahId: surahId,
      first: verse.verseNumber,
      last: verse.verseNumber,
      locale: locale,
      tier: tier,
    );
  }

  // ── The 2.0 design ──

  /// Digits as the 2.0 design shows them: Arabic-Indic in Arabic.
  static String designDigits(Object number, String locale) =>
      locale.startsWith('ar')
      ? '$number'.replaceAllMapped(
          RegExp(r'\d'),
          (digit) => String.fromCharCode(digit[0]!.codeUnitAt(0) + 0x630),
        )
      : '$number';

  /// The surah name alone, without its English meaning.
  static String designSurahName(int surahId, String locale) =>
      locale.startsWith('ar')
      ? surahName(surahId, locale)
      : allSurahs[surahId - 1].nameSimple;

  /// "Al-Mulk · Verse 3" or "الملك، الآية ٣" for a verse on the page. With
  /// [compact] the word for verse is left out.
  static String designLabel(
    Verse verse, {
    required String locale,
    bool compact = false,
  }) => _designLabel(
    parse(verse.verseKey).$1,
    verse.verseNumber == 0 ? '' : '${verse.verseNumber}',
    locale,
    compact,
  );

  /// [designLabel] for a stored key.
  static String designLabelOfKey(
    String verseKey, {
    required String locale,
    bool compact = false,
  }) {
    final (surahId, verse) = parse(verseKey);
    return _designLabel(
      surahId,
      MushafText.numberLabel(surahId, verse),
      locale,
      compact,
    );
  }

  static String _designLabel(
    int surahId,
    String number,
    String locale,
    bool compact,
  ) {
    final name = designSurahName(surahId, locale);
    // The unnumbered basmala of Al-Fatihah in Warsh.
    if (number.isEmpty) return name;
    final isArabic = locale.startsWith('ar');
    final word = compact ? '' : (isArabic ? 'الآية ' : 'Verse ');
    return '$name${isArabic ? '،' : ' ·'} $word${designDigits(number, locale)}';
  }

  /// Format from individual parts, in Hafs numbering like [format].
  static String formatParts({
    required int surahId,
    required int verse,
    int? lastVerse,
    required String locale,
    VerseRefFormat tier = VerseRefFormat.standard,
    int? page,
  }) {
    return _build(
      surahId: surahId,
      first: MushafText.numbers(surahId, verse).$1,
      last: MushafText.numbers(surahId, lastVerse ?? verse).$2,
      locale: locale,
      tier: tier,
      page: page,
    );
  }

  /// "Verse 5" or "Verses 5 to 7" for Hafs verses of a surah that the screen
  /// already names.
  static String versesLabel(
    AppLocalizations l10n,
    int surahId,
    int firstVerse,
    int lastVerse,
  ) {
    final (first, last) = MushafText.numberRange(
      surahId,
      firstVerse,
      lastVerse,
    );
    return first == last
        ? l10n.undSurahVerse(first)
        : l10n.undSurahVersesRange(first, last);
  }

  static String _build({
    required int surahId,
    required int first,
    required int last,
    required String locale,
    required VerseRefFormat tier,
    int? page,
  }) {
    final name = surahName(surahId, locale);
    final isArabic = locale.startsWith('ar');

    // The unnumbered basmala of Al-Fatihah in Warsh: the surah name is enough.
    final isNumbered = last > 0;
    final isRange = isNumbered && first != last;
    final number = isRange
        ? '${first == 0 ? 1 : first}-$last'
        : localizeNumbers('$last', locale);
    final word = isArabic
        ? (isRange ? 'الآيات' : 'الآية')
        : (isRange ? 'Verses' : 'Verse');

    String formatted;
    switch (tier) {
      case VerseRefFormat.full:
        final surah = isArabic ? 'سورة $name' : 'Surah $name';
        final separator = isArabic ? '،' : ',';
        formatted = isNumbered ? '$surah$separator $word $number' : surah;
      case VerseRefFormat.standard:
        formatted = isNumbered ? '$name · $word $number' : name;
      case VerseRefFormat.compact:
        formatted = isNumbered ? '$name · $number' : name;
    }

    if (page != null) {
      if (isArabic) {
        final pageStr = localizeNumbers(page.toString(), locale);
        formatted += ' · ص.$pageStr';
      } else {
        formatted += ' · p.$page';
      }
    }

    return formatted;
  }
}
