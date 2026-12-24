/// Page numbers as a person writes them: `22, 25-27`. [pages] is ascending.
String pageRanges(List<int> pages) {
  final parts = <String>[];
  for (var i = 0; i < pages.length; i++) {
    final first = pages[i];
    while (i + 1 < pages.length && pages[i + 1] == pages[i] + 1) {
      i++;
    }
    parts.add(first == pages[i] ? '$first' : '$first-${pages[i]}');
  }
  return parts.join(', ');
}
