/// Checks what the AI wrote against the pages the plan really assigns.
///
/// The AI knows only counts, so the plan takes its review pages from the
/// person's progress. A text written for other pages must not be shown.
library;

final class AiRecipeCheck {
  AiRecipeCheck._();

  /// Whether a validated AI recipe can be shown for a phase that assigns
  /// [assigned]. [written] are the pages the AI wrote it for. When they
  /// differ, only a recipe that names no place in the Quran fits.
  static bool fits(
    Map<String, dynamic> recipe, {
    required List<int> assigned,
    required List<int> written,
  }) {
    final steps = recipe['steps'] as List;
    if (steps.isEmpty) return false;
    final text = [
      for (final step in steps) (step as Map)['instruction'] as String,
      ...(recipe['tips'] as List).cast<String>(),
    ].join('\n');

    final samePages =
        assigned.length == written.length &&
        assigned.toSet().containsAll(written);
    return namesOnly(text, assigned) &&
        (samePages || !_place.hasMatch(_latinDigits(text)));
  }

  /// Whether every page that [text] names is one of [assigned].
  static bool namesOnly(String text, Iterable<int> assigned) =>
      assigned.toSet().containsAll(_pagesIn(_latinDigits(text)));

  /// A number, or a word for a part of the Quran.
  static final _place = RegExp(
    r'\d|\b(surah?|juz)\b|سور|جزء',
    caseSensitive: false,
  );

  /// `page 582`, `pages 580–582 and 590`, `الصفحات 580 إلى 582`.
  static final _pageList = RegExp(
    r'(?:\bpages?|\bpp?\.|صفح\S*)\s*'
    r'(\d+(?:\s*(?:[-–—,،&]|and|to|through|و|إلى|حتى)\s*\d+)*)',
    caseSensitive: false,
  );
  static final _numberOrRange = RegExp(
    r'(\d+)(?:\s*(?:[-–—]|to|through|إلى|حتى)\s*(\d+))?',
    caseSensitive: false,
  );
  static final _number = RegExp(r'\d+');

  /// No surah has more verses than this, and no repetition count or duration
  /// comes near it. A larger number is a page even without the word.
  static const int _longestSurah = 286;
  static const int _lastPage = 604;

  static Set<int> _pagesIn(String text) {
    final pages = <int>{
      for (final match in _number.allMatches(text))
        if (int.tryParse(match[0]!) case final number?
            when number > _longestSurah && number <= _lastPage)
          number,
    };
    for (final list in _pageList.allMatches(text)) {
      for (final match in _numberOrRange.allMatches(list[1]!)) {
        final from = int.tryParse(match[1]!) ?? 0;
        final to = int.tryParse(match[2] ?? '') ?? from;
        pages.addAll([from, to]);
        for (var page = from; page < to && page <= _lastPage; page++) {
          pages.add(page);
        }
      }
    }
    return pages;
  }

  /// Turns Arabic and Persian digits into Latin ones.
  static String _latinDigits(String text) => String.fromCharCodes([
    for (final rune in text.runes)
      if (rune >= 0x0660 && rune <= 0x0669)
        rune - 0x0660 + 0x30
      else if (rune >= 0x06F0 && rune <= 0x06F9)
        rune - 0x06F0 + 0x30
      else
        rune,
  ]);
}
