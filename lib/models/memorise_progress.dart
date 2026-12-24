import 'dart:math' as math;

import 'package:hifz_core/hifz_core.dart';

/// Where a person stands in the memorise step. The session stores one count
/// over all verses, and the verse and its repetition follow from it.
class MemoriseProgress {
  /// The least a verse is repeated, however many verses share the target.
  static const int leastPerVerse = 3;

  /// The current verse, counted from 0.
  final int verse;

  /// The repetition the person is on, counted from 1.
  final int repetition;
  final int perVerse;

  /// Whether counting this repetition finishes the step.
  final bool isLast;

  const MemoriseProgress._({
    required this.verse,
    required this.repetition,
    required this.perVerse,
    required this.isLast,
  });

  /// The plan's target covers the whole portion, so the verses share it.
  factory MemoriseProgress.of(DailySession session) {
    final verses = session.passage.verseKeys.length;
    final perVerse = math.max(
      leastPerVerse,
      (session.repetitionTarget / verses).ceil(),
    );
    final last = verses * perVerse - 1;
    final done = math.min(session.repetitionCount, last);
    return MemoriseProgress._(
      verse: done ~/ perVerse,
      repetition: done % perVerse + 1,
      perVerse: perVerse,
      isLast: done == last,
    );
  }
}
