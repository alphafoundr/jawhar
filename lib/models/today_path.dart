import 'package:hifz_core/hifz_core.dart';

/// The kinds of review cards as the screens name them.
enum ReviewKind {
  nextVerse,
  whichSurah,
  similarVerses,
  completeVerse,

  /// Recite a page from memory.
  wholePage,

  /// Recite the verses learned so far of a page that is not finished.
  partOfPage;

  static ReviewKind of(ReviewItem item) => switch (item) {
    PageReview(:final countsForProgress) =>
      countsForProgress ? wholePage : partOfPage,
    SimilarVersesReview() => similarVerses,
    CardReview(:final type) => switch (type) {
      FlashcardType.nextVerse ||
      FlashcardType.previousVerse ||
      FlashcardType.connectSequence => nextVerse,
      FlashcardType.surahDetective => whichSurah,
      FlashcardType.verseCompletion => completeVerse,
      FlashcardType.mutashabihatDuel => similarVerses,
    },
  };
}

/// Today's four steps: the ones ahead, or what became of them.
class TodayPath {
  final Map<SessionStep, StepStatus> steps;
  final Map<SessionStep, int> minutes;

  /// Minutes still to do, over all steps.
  final int minutesLeft;

  /// Today's new verses, empty when only the older session screen knows them.
  final List<String> verseKeys;
  final int page;

  /// Printed lines of the mushaf that the plan gives for today.
  final int lines;

  /// Review cards by kind. Kinds without a card are absent.
  final Map<ReviewKind, int> cards;

  /// True when the review holds the new verses and nothing older.
  final bool reviewsOnlyNewVerses;

  /// Whether the person already started.
  final bool isStarted;

  const TodayPath({
    required this.steps,
    this.minutes = const {},
    this.minutesLeft = 0,
    this.verseKeys = const [],
    this.page = 0,
    this.lines = 0,
    this.cards = const {},
    this.reviewsOnlyNewVerses = false,
    this.isStarted = false,
  });

  /// The step to do now, or null when all are over.
  SessionStep? get current {
    for (final step in SessionStep.values) {
      if (steps[step] == StepStatus.open) return step;
    }
    return null;
  }

  int get cardCount => cards.values.fold(0, (sum, n) => sum + n);

  /// The path of a session that is running, or that would start now.
  factory TodayPath.ahead(DailySession session, {required bool isStarted}) {
    final open = session.review.where((item) => !item.isAnswered);
    final planned = SessionEstimate.forPlan(session.plan);
    final estimate = SessionEstimate({
      ...planned.minutes,
      // The plan has no minutes for cards about the new verses alone.
      if (planned.minutes[SessionStep.review] == 0)
        SessionStep.review: session.review.length,
    });
    return TodayPath(
      steps: session.steps,
      minutes: estimate.minutes,
      minutesLeft: estimate.leftIn(session),
      verseKeys: session.passage.verseKeys,
      page: session.passage.page,
      lines: session.plan.sabaqLineEnd - session.plan.sabaqLineStart + 1,
      cards: _count(open),
      reviewsOnlyNewVerses:
          session.review.isNotEmpty &&
          session.review.every(
            (item) => item is CardReview && item.phase == SessionPhase.sabaq,
          ),
      isStarted: isStarted,
    );
  }

  /// What was done today, over all of the day's sessions. [records] without a
  /// session come from the older session screen, which knows pages only.
  factory TodayPath.finished(FinishedWork work) {
    const order = [
      StepStatus.done,
      StepStatus.doneElsewhere,
      StepStatus.skipped,
      StepStatus.empty,
    ];
    final steps = <SessionStep, StepStatus>{};
    void add(SessionStep step, StepStatus status) {
      final before = steps[step];
      if (before == null || order.indexOf(status) < order.indexOf(before)) {
        steps[step] = status;
      }
    }

    final verses = <String>{};
    final cards = <ReviewItem>[];
    for (final s in work.sessions) {
      s.steps.forEach(add);
      final learned = [
        s.steps[SessionStep.memorise],
        s.steps[SessionStep.recite],
      ].contains(StepStatus.done);
      if (learned) verses.addAll(s.passage.verseKeys);
      cards.addAll(s.review.where(_wasRated));
    }
    final known = {for (final s in work.sessions) s.id};
    for (final r in work.records.where((r) => !known.contains(r.id))) {
      final learned = r.sabaqCompleted ? StepStatus.done : StepStatus.skipped;
      add(SessionStep.understand, learned);
      add(SessionStep.memorise, learned);
      add(SessionStep.recite, learned);
      add(
        SessionStep.review,
        r.sabqiPages.isEmpty && r.manzilPages.isEmpty
            ? StepStatus.empty
            : r.sabqiCompleted || r.manzilCompleted
            ? StepStatus.done
            : StepStatus.skipped,
      );
    }
    return TodayPath(
      steps: steps,
      verseKeys: verses.toList(),
      cards: _count(cards),
      isStarted: true,
    );
  }

  /// A plan that another device or the older screen marked as completed.
  static const TodayPath completed = TodayPath(
    steps: {
      SessionStep.understand: StepStatus.done,
      SessionStep.memorise: StepStatus.done,
      SessionStep.recite: StepStatus.done,
      SessionStep.review: StepStatus.done,
    },
    isStarted: true,
  );

  static bool _wasRated(ReviewItem item) => switch (item) {
    PageReview(:final rating) => rating != null,
    CardReview(:final rating) => rating != null,
    SimilarVersesReview(:final result) => result != null,
  };

  static Map<ReviewKind, int> _count(Iterable<ReviewItem> items) {
    final counts = <ReviewKind, int>{};
    for (final item in items) {
      counts.update(ReviewKind.of(item), (n) => n + 1, ifAbsent: () => 1);
    }
    return counts;
  }
}

/// The records and the session states of one day.
typedef FinishedWork = ({
  List<SessionRecord> records,
  List<DailySession> sessions,
});

/// What the next day holds, for the line under a finished path.
class TomorrowPortion {
  final bool isRestDay;
  final List<String> verseKeys;
  final bool hasReview;

  /// Whether that review holds the page learned today.
  final bool reviewsToday;

  const TomorrowPortion({
    this.isRestDay = false,
    this.verseKeys = const [],
    this.hasReview = false,
    this.reviewsToday = false,
  });
}
