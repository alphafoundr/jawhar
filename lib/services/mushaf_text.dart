import 'package:flutter/painting.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:quran/quran.dart' as quran;

import 'package:jawhar/data/surah_metadata.dart';
import 'package:jawhar/models/quran_models.dart';
import 'package:jawhar/services/uthmani_text_service.dart';
import 'package:jawhar/services/warsh_text_service.dart';
import 'package:jawhar/utils/verse_ref_formatter.dart';

/// The Quran text, numbers and font of the transmission the reader chose.
///
/// Callers name a verse by its Hafs number, which is how the app stores every
/// verse. In Warsh the answer is every Warsh verse that holds its words.
/// Screens use this class instead of `quran.getVerse`, so that a Warsh reader
/// never sees Hafs text. `scripts/ci/check-reader-text.mjs` enforces it.
class MushafText {
  MushafText._();

  static final WarshTextService _warsh = WarshTextService();
  static final UthmaniTextService _uthmani = UthmaniTextService();

  static int _rewaya = rewayaHafs;

  /// Set by `QuranReadingProvider` only, after the Warsh mushaf is loaded.
  static void select(int rewaya) => _rewaya = rewaya;

  static bool get isWarsh => _rewaya == rewayaWarsh && _warsh.isLoaded;

  /// Whether the reader sees Hafs in the spelling of the printed mushaf. Only
  /// the 2.0 design loads that text. Otherwise Hafs has modern spelling.
  static bool get isUthmani => !isWarsh && _uthmani.isLoaded;

  /// The Hafs text of a verse, whatever the reader chose.
  static String hafsVerse(int surah, int ayah) => _uthmani.isLoaded
      ? _uthmani.verse(surah, ayah)
      : quran.getVerse(surah, ayah);

  static String verse(int surah, int ayah) {
    final range = isWarsh ? _warsh.rangeOf(surah, ayah) : null;
    if (range == null) return hafsVerse(surah, ayah);
    return [
      for (var a = range.$1; a <= range.$2; a++) _warsh.verse(surah, a)!.text,
    ].join(' ');
  }

  /// The text of a verse on the page, apart from the basmala above its surah.
  ///
  /// The Hafs source puts the basmala before the first verse of a surah. Print
  /// gives it a line of its own, because it is not part of that verse. The
  /// basmala is null where none stands above the verse.
  static ({String? basmala, String text}) opening(Verse verse) {
    final text = verse.words
        .where((word) => word.charTypeName != 'end')
        .map((word) => word.textUthmani)
        .join(' ');
    final surah = VerseRefFormatter.parse(verse.verseKey).$1;
    // Al-Fatihah has it as a verse, and At-Tawbah has none.
    if (verse.verseNumber != 1 || surah == 1 || surah == 9) {
      return (basmala: null, text: text);
    }
    if (isWarsh) return (basmala: _warsh.verse(1, 0)?.text, text: text);
    return _splitBasmala(text);
  }

  static ({String? basmala, String text}) _splitBasmala(String text) {
    final basmala = text.split(' ').take(4).join(' ');
    // Before surahs 95 and 97 the Uthmani text doubles the first letter, which
    // joins the last letter of the surah before.
    final isBasmala =
        _bare(basmala) == _bare(hafsVerse(1, 1)) &&
        text.length > basmala.length;
    return isBasmala
        ? (basmala: basmala, text: text.substring(basmala.length + 1))
        : (basmala: null, text: text);
  }

  /// [text] for the screen, where a pause mark stays on the line of its word.
  /// Only the space before the mark differs. Copies keep the original.
  static String unbroken(String text) =>
      text.replaceAll(_spaceBeforeSign, '\u00A0');

  static final _spaceBeforeSign = RegExp(' (?=[\u06D6-\u06DC\u06E9])');

  // Marks for the reciter: pauses, and in Uthmani also the ones that depend on
  // the next or the previous word (sukun, madd, small letters).
  static final _pauses = RegExp('[\u06D6-\u06DC\u06DE\u06E9]');
  static final _joins = RegExp('[\u0652\u0653\u06E2\u06E5\u06E6\u06ED]');
  static final _firstShadda = RegExp('^(.[\u064B-\u0650]?)\u0651');

  /// A word without the marks that change with the words around it, to compare
  /// it with the same word in another verse. Never for the screen.
  static String bareWord(String word) {
    final bare = word.replaceAll(_pauses, '');
    return isWarsh ? bare : _bare(bare);
  }

  static String _bare(String word) => word
      .replaceAll(_joins, '')
      .replaceFirstMapped(_firstShadda, (match) => match[1]!);

  /// The number or numbers to show for a Hafs verse: `(6, 7)` for the last
  /// verse of Al-Fatihah in Warsh, `(0, 0)` for its unnumbered basmala.
  static (int, int) numbers(int surah, int ayah) =>
      (isWarsh ? _warsh.rangeOf(surah, ayah) : null) ?? (ayah, ayah);

  /// The number as text, `6-7` when the verse is two verses in Warsh. Empty
  /// for the unnumbered basmala.
  static String numberLabel(int surah, int ayah) {
    final (first, last) = numbers(surah, ayah);
    if (last == 0) return '';
    return first == last ? '$first' : '$first-$last';
  }

  /// The Hafs verses whose meaning belongs with what the reader sees for this
  /// verse. In Warsh, Al-Baqarah 1 and 2 are one verse, so its meaning is
  /// that of both.
  static List<String> meaningKeys(String verseKey) {
    final parts = verseKey.split(':').map(int.tryParse).toList();
    if (!isWarsh || parts.length != 2 || parts.contains(null)) {
      return [verseKey];
    }
    final surah = parts[0]!;
    final range = _warsh.rangeOf(surah, parts[1]!);
    if (range == null) return [verseKey];
    final ayahs = <int>{
      for (var a = range.$1; a <= range.$2; a++)
        ..._warsh.hafsAyahsOf(surah, a),
    };
    return [for (final a in ayahs) '$surah:$a'];
  }

  /// The text of a verse named by its stored key, or empty for a key that
  /// names no verse.
  static String verseByKey(String verseKey) {
    final parts = verseKey.split(':').map(int.tryParse).toList();
    if (parts.length != 2) return '';
    return verseOrEmpty(parts[0], parts[1]);
  }

  /// [verse] for numbers read from stored data, which may be damaged.
  static String verseOrEmpty(int? surah, int? ayah) {
    if (surah == null || surah < 1 || surah > quran.totalSurahCount) return '';
    if (ayah == null || ayah < 1 || ayah > quran.getVerseCount(surah)) {
      return '';
    }
    return verse(surah, ayah);
  }

  /// The first and last number to show for several Hafs verses in a row.
  static (int, int) numberRange(int surah, int first, int last) {
    final start = numbers(surah, first).$1;
    final end = numbers(surah, last).$2;
    return (start < 1 ? 1 : start, end < 1 ? 1 : end);
  }

  /// Several Hafs verses as running text, each followed by its number sign.
  /// A Warsh verse that holds two of them appears once.
  static String passage(int surah, Iterable<int> ayahs) {
    String sign(int number) =>
        ' ﴿${VerseRefFormatter.delocalizeNumbers(quran.getVerseEndSymbol(number))}﴾';
    if (!isWarsh) {
      return [for (final a in ayahs) hafsVerse(surah, a) + sign(a)].join(' ');
    }
    final native = <int>{};
    for (final a in ayahs) {
      final (first, last) = numbers(surah, a);
      for (var n = first; n <= last; n++) {
        native.add(n);
      }
    }
    return [
      for (final n in native)
        _warsh.verse(surah, n)!.text + (n == 0 ? '' : sign(n)),
    ].join(' ');
  }

  /// The words of a verse without the basmala that opens its surah. The Hafs
  /// text has that basmala in front of verse 1, where it is not part of what a
  /// person recites as the verse. In Al-Fatihah the basmala is verse 1.
  static String ownWords(int surah, int ayah) {
    final text = verse(surah, ayah);
    if (isWarsh || ayah != 1 || surah == 1 || surah == 9) return text;
    return _splitBasmala(text).text;
  }

  /// [ownWords] one by one. A pause mark stays with the word before it, so it
  /// never counts as a word.
  static List<String> wordsOf(int surah, int ayah) =>
      unbroken(ownWords(surah, ayah).trim()).split(' ');

  /// A verse followed by the number sign its mushaf prints. A Hafs verse that
  /// is two verses in Warsh gets both signs, each after its own words.
  static String signedVerse(int surah, int ayah) {
    final (first, last) = numbers(surah, ayah);
    if (!isWarsh) return '${ownWords(surah, ayah)} ${numberSign(ayah)}';
    return [
      for (var n = first; n <= last; n++)
        _warsh.verse(surah, n)!.text + (n == 0 ? '' : ' ${numberSign(n)}'),
    ].join(' ');
  }

  /// The printed sign around a verse number, in the font of [style].
  static String numberSign(int number) {
    final digits = String.fromCharCodes(
      '$number'.codeUnits.map((unit) => unit - 0x30 + 0x0660),
    );
    // The Warsh font draws the ornament around the digits by itself.
    return isWarsh ? digits : '\u06DD$digits';
  }

  /// A verse with [reach] verses before and after it. `isTarget` marks the
  /// verse itself.
  static List<({String text, bool isTarget})> around(
    int surah,
    int ayah, {
    int reach = 2,
  }) {
    final (first, last) = numbers(surah, ayah);
    final count = isWarsh
        ? _warsh.verseCount(surah)
        : quran.getVerseCount(surah);
    final start = first - reach < 1 ? 1 : first - reach;
    final end = last + reach > count ? count : last + reach;
    return [
      for (var n = start; n <= end; n++)
        (
          text: isWarsh ? _warsh.verse(surah, n)!.text : hafsVerse(surah, n),
          isTarget: n >= first && n <= last,
        ),
    ];
  }

  /// The page of the chosen mushaf where a Hafs verse starts. The two printed
  /// mushafs break some pages at another verse, so 60 verses start one page
  /// earlier or later in Warsh.
  static int pageOf(int surah, int ayah) {
    final range = isWarsh ? _warsh.rangeOf(surah, ayah) : null;
    if (range == null) return quran.getPageNumber(surah, ayah);
    return _warsh.verse(surah, range.$1)!.firstPage;
  }

  /// [pageOf] for a stored key, or null for a key that names no verse.
  static int? pageOfKey(String? verseKey) {
    final parts = (verseKey ?? '').split(':').map(int.tryParse).toList();
    if (parts.length != 2) return null;
    final surah = parts[0], ayah = parts[1];
    if (surah == null || surah < 1 || surah > quran.totalSurahCount) {
      return null;
    }
    if (ayah == null || ayah < 1 || ayah > quran.getVerseCount(surah)) {
      return null;
    }
    return pageOf(surah, ayah);
  }

  /// The first verse of each of the 60 hizbs.
  // dart format off
  static const hizbStarts = [
    '1:1', '2:75', '2:142', '2:203', '2:253',
    '3:15', '3:93', '3:171', '4:24', '4:88',
    '4:148', '5:27', '5:82', '6:36', '6:111',
    '7:1', '7:88', '7:171', '8:41', '9:34',
    '9:93', '10:26', '11:6', '11:84', '12:53',
    '13:19', '15:1', '16:51', '17:1', '17:99',
    '18:75', '20:1', '21:1', '22:1', '23:1',
    '24:21', '25:21', '26:111', '27:56', '28:51',
    '29:46', '31:22', '33:31', '34:24', '36:28',
    '37:145', '39:32', '40:41', '41:47', '43:24',
    '46:1', '48:18', '51:31', '55:1', '58:1',
    '62:1', '67:1', '72:1', '78:1', '87:1',
  ];
  // dart format on

  /// Every Hafs verse with words on a page of the chosen mushaf.
  static List<String> keysOnPage(int page) {
    if (isWarsh) {
      return {
        for (final v in _warsh.page(page))
          for (final a in _warsh.hafsAyahsOf(v.surah, v.ayah)) '${v.surah}:$a',
      }.toList();
    }
    return [
      for (final s in quran.getPageData(page))
        for (var a = s['start'] as int; a <= (s['end'] as int); a++)
          '${s['surah']}:$a',
    ];
  }

  /// Whether two Hafs verses show some of the same words. In Warsh, Al-Baqarah
  /// 1 and 2 are one verse, so a card that asks for one after the other would
  /// show the same text twice.
  static bool overlap(int surah, int a, int b) {
    final (firstA, lastA) = numbers(surah, a);
    final (firstB, lastB) = numbers(surah, b);
    return firstA <= lastB && firstB <= lastA;
  }

  /// The nearest Hafs verse after ([step] 1) or before ([step] -1) this one
  /// that shows other words, or null at the end of the surah.
  static int? neighbour(int surah, int ayah, int step) {
    final count = quran.getVerseCount(surah);
    var other = ayah + step;
    while (other >= 1 && other <= count && overlap(surah, ayah, other)) {
      other += step;
    }
    return other >= 1 && other <= count ? other : null;
  }

  /// The stored key that stands for everything the reader sees as one verse.
  /// In Warsh, Al-Baqarah 1 and 2 are one verse, and `2:1` stands for both. A
  /// sequence such as `2:2-4` gives the key of its first verse.
  static String shownKey(String verseKey) {
    final key = verseKey.split('-').first;
    if (!isWarsh || pageOfKey(key) == null) return key;
    final [surah, ayah] = key.split(':').map(int.parse).toList();
    int width(int a) {
      final (first, last) = numbers(surah, a);
      return last - first;
    }

    // The widest verse holds the words of the others. The first one wins.
    var shown = ayah;
    for (final other in meaningKeys(key)) {
      final a = int.parse(other.split(':').last);
      if (width(a) > width(shown) || (width(a) == width(shown) && a < shown)) {
        shown = a;
      }
    }
    return '$surah:$shown';
  }

  /// The verses to learn on a page, each shown once. A verse that runs over
  /// two pages belongs to the page where it starts.
  static List<String> versesToLearn(int page) => {
    for (final key in keysOnPage(page))
      if (pageOfKey(key) == page) shownKey(key),
  }.toList();

  /// The style for Quran text. The Warsh text uses marks that only the
  /// publisher's own font draws. In Hafs, [plain] picks the Amiri font that
  /// cards and lists use in place of the page font.
  static TextStyle style({
    bool plain = false,
    double? fontSize,
    double? height,
    FontWeight? fontWeight,
    Color? color,
    Color? backgroundColor,
  }) {
    if (isWarsh) {
      return TextStyle(
        fontFamily: 'KfgqpcWarsh',
        fontSize: fontSize,
        height: height,
        fontWeight: fontWeight,
        color: color,
        backgroundColor: backgroundColor,
      );
    }
    final font = plain ? GoogleFonts.amiri : GoogleFonts.amiriQuran;
    return font(
      fontSize: fontSize,
      height: height,
      fontWeight: fontWeight,
      color: color,
      backgroundColor: backgroundColor,
    );
  }
}
