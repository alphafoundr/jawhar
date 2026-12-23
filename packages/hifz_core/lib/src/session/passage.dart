/// Which verses are today's new ones.
///
/// The plan assigns printed lines, and the person memorises whole verses. The
/// device has no table of which verse sits on which line, so the share of the
/// page's letters stands in for the share of its lines.
library;

import 'dart:math' as math;

import '../models/hifz_models.dart';
import '../quran_meta/quran_meta.dart';

/// One verse of a mushaf page, with what the engine needs to know about it.
final class PageVerse {
  final int surah;
  final int ayah;

  /// Letters without the vowel marks. Weighs the verse on the page.
  final int letters;
  final int words;

  const PageVerse({
    required this.surah,
    required this.ayah,
    required this.letters,
    required this.words,
  });

  String get key => '$surah:$ayah';
}

/// Today's new verses: positions [first] to [last] of a page, counted from 1.
/// Positions, not verse numbers, are what page progress stores.
final class SabaqPassage {
  final int page;
  final int first;
  final int last;

  /// Every verse key of the page, in order.
  final List<String> pageVerseKeys;

  const SabaqPassage({
    required this.page,
    required this.first,
    required this.last,
    required this.pageVerseKeys,
  });

  int get versesOnPage => pageVerseKeys.length;
  List<String> get verseKeys => pageVerseKeys.sublist(first - 1, last);
  bool get finishesPage => last == versesOnPage;

  Map<String, dynamic> toJson() => {
    'page': page,
    'first': first,
    'last': last,
    'pageVerseKeys': pageVerseKeys,
  };

  factory SabaqPassage.fromJson(Map<String, dynamic> json) => SabaqPassage(
    page: json['page'] as int,
    first: json['first'] as int,
    last: json['last'] as int,
    pageVerseKeys: (json['pageVerseKeys'] as List).cast<String>(),
  );
}

/// Turns the plan's lines into verses.
final class PassagePlanner {
  PassagePlanner._();

  /// Today's new verses for [plan], given the verses of its sabaq page.
  /// [progress] is that page's stored progress. A page left part-way
  /// continues at its first unlearned verse.
  static SabaqPassage passageFor({
    required DailyPlan plan,
    required List<PageVerse> pageVerses,
    PageProgress? progress,
  }) {
    if (pageVerses.isEmpty) {
      throw ArgumentError.value(pageVerses, 'pageVerses', 'has no verses');
    }
    final count = pageVerses.length;
    final totalLetters = math.max(
      1,
      pageVerses.fold<int>(0, (sum, v) => sum + v.letters),
    );
    double linesOf(PageVerse v) =>
        v.letters * QuranMeta.linesPerPage / totalLetters;

    final learned = learnedVerses(progress, count);
    var first = plan.sabaqStartVerse ?? (learned < count ? learned + 1 : 1);
    if (first == 1 && plan.sabaqLineStart > 1) {
      // A second session on the same page starts at a later line.
      var above = 0.0;
      while (first < count) {
        final lines = linesOf(pageVerses[first - 1]);
        if (above + lines / 2 >= plan.sabaqLineStart - 1) break;
        above += lines;
        first++;
      }
    }
    first = first.clamp(1, count);

    final wanted = math.max(1, plan.sabaqLineEnd - plan.sabaqLineStart + 1);
    var last = first;
    var taken = linesOf(pageVerses[first - 1]);
    while (last < count) {
      final next = linesOf(pageVerses[last]);
      // Take the next verse when most of it fits.
      if (taken + next / 2 > wanted) break;
      taken += next;
      last++;
    }
    var left = 0.0;
    for (var i = last; i < count; i++) {
      left += linesOf(pageVerses[i]);
    }
    // The generator does the same: a leftover too small for a day joins today.
    if (plan.sabaqLineEnd >= QuranMeta.linesPerPage || left < wanted / 2) {
      last = count;
    }

    return SabaqPassage(
      page: plan.sabaqPage,
      first: first,
      last: last,
      pageVerseKeys: [for (final v in pageVerses) v.key],
    );
  }

  /// How many verses of a page are memorised, from the page's start.
  static int learnedVerses(PageProgress? progress, int versesOnPage) {
    if (progress == null || progress.status == PageStatus.notStarted) return 0;
    if (!isPartlyLearned(progress)) return versesOnPage;
    return progress.lastVerseLearned!.clamp(0, versesOnPage);
  }

  /// Whether a page still has verses to memorise after the last session.
  static bool isPartlyLearned(PageProgress? progress) {
    final last = progress?.lastVerseLearned;
    final total = progress?.totalVersesOnPage;
    return progress?.status == PageStatus.learning &&
        last != null &&
        total != null &&
        last < total;
  }
}
