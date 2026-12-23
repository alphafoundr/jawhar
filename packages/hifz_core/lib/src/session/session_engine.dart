/// The rules of the daily session, as pure functions from one state to the
/// next. The caller stores each state it gets back.
library;

import 'dart:math' as math;

import '../dto/facts.dart';
import '../models/flashcard_models.dart';
import '../models/hifz_models.dart';
import 'daily_session.dart';
import 'passage.dart';

final class SessionEngine {
  SessionEngine._();

  /// The longest stretch counted between two saved moments. The app saves the
  /// clock every few seconds, so a longer gap means the device slept.
  static const Duration longestCountedGap = Duration(minutes: 2);

  /// After midnight a session can still be continued for this long.
  static const Duration continuesAfterMidnightFor = Duration(hours: 4);

  static DailySession start({
    required String id,
    required DailyPlan plan,
    required int planRevision,
    required SabaqPassage passage,
    required List<ReviewItem> review,
    required DateTime now,
  }) {
    final sabaq = plan.isSabaqDone ? StepStatus.doneElsewhere : StepStatus.open;
    final reviewStatus = review.isNotEmpty
        ? StepStatus.open
        : plan.sabqiDoneOffline || plan.manzilDoneOffline
        ? StepStatus.doneElsewhere
        : StepStatus.empty;
    return DailySession(
      id: id,
      plan: plan,
      planRevision: planRevision.clamp(0, FactBounds.maxRevision),
      date: localDate(plan.date),
      tzOffsetMinutes: now.timeZoneOffset.inMinutes.clamp(
        FactBounds.minTzOffsetMinutes,
        FactBounds.maxTzOffsetMinutes,
      ),
      startedAtUtc: now.toUtc(),
      lastActiveAtUtc: now.toUtc(),
      isPaused: false,
      passage: passage,
      steps: {
        SessionStep.understand: sabaq,
        SessionStep.memorise: sabaq,
        SessionStep.recite: sabaq,
        SessionStep.review: reviewStatus,
      },
      review: review,
    );
  }

  /// `YYYY-MM-DD` of the calendar day in [day]'s own components.
  static String localDate(DateTime day) =>
      '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';

  // ── Clock ──

  /// Counts the time since the last saved moment. Any action by the person
  /// goes through here and ends a pause.
  static DailySession _active(DailySession s, DateTime now) => s.isPaused
      ? s.copyWith(isPaused: false, lastActiveAtUtc: now.toUtc())
      : tick(s, now);

  /// Saves the running clock. Does nothing while paused.
  static DailySession tick(DailySession s, DateTime now) {
    final step = s.currentStep;
    if (s.isPaused || step == null) return s;
    final gap = now.toUtc().difference(s.lastActiveAtUtc);
    if (gap.isNegative) return s.copyWith(lastActiveAtUtc: now.toUtc());
    // Whole seconds only, and the rest stays for the next call.
    final whole = Duration(seconds: gap.inSeconds);
    final counted = whole > longestCountedGap ? longestCountedGap : whole;
    return s.copyWith(
      lastActiveAtUtc: s.lastActiveAtUtc.add(whole),
      secondsByStep: {
        ...s.secondsByStep,
        step: (s.secondsByStep[step] ?? 0) + counted.inSeconds,
      },
    );
  }

  static DailySession pause(DailySession s, DateTime now) =>
      tick(s, now).copyWith(isPaused: true);

  static DailySession resume(DailySession s, DateTime now) =>
      s.isPaused ? _active(s, now) : s;

  /// The state to continue from after the app was closed. The time it was
  /// closed for is not counted.
  static DailySession restored(DailySession s) => s.copyWith(isPaused: true);

  /// Whether the day has moved on and the session can no longer continue.
  static bool isExpired(DailySession s, DateTime now) =>
      localDate(now) != s.date &&
      now.toUtc().difference(s.lastActiveAtUtc) > continuesAfterMidnightFor;

  // ── Understand ──

  static DailySession meaningLoaded(
    DailySession s,
    Set<String> verseKeysOnDevice,
  ) {
    final keys = s.passage.verseKeys;
    final held = keys.where(verseKeysOnDevice.contains).length;
    return s.copyWith(
      meaning: held == 0
          ? MeaningStatus.unavailable
          : held < keys.length
          ? MeaningStatus.partial
          : MeaningStatus.available,
    );
  }

  static DailySession showVerse(DailySession s, int index, DateTime now) =>
      s.currentStep != SessionStep.understand
      ? s
      : _active(s, now).copyWith(
          understandIndex: index.clamp(0, s.passage.verseKeys.length - 1),
        );

  // ── Memorise and recite ──

  static DailySession countListen(DailySession s, DateTime now) =>
      s.currentStep != SessionStep.memorise
      ? s
      : _active(s, now).copyWith(listenCount: s.listenCount + 1);

  static DailySession countRepetition(DailySession s, DateTime now) =>
      s.currentStep != SessionStep.memorise
      ? s
      : _active(s, now).copyWith(repetitionCount: s.repetitionCount + 1);

  static DailySession countRecitation(DailySession s, DateTime now) =>
      s.currentStep != SessionStep.recite
      ? s
      : _active(s, now).copyWith(recitationCount: s.recitationCount + 1);

  /// Closes the recite step with the person's rating.
  static DailySession rateRecitation(
    DailySession s,
    SelfAssessment rating,
    DateTime now,
  ) => s.currentStep != SessionStep.recite
      ? s
      : _close(
          _active(s, now).copyWith(
            recitationRating: rating,
            recitationCount: math.max(1, s.recitationCount),
          ),
          SessionStep.recite,
          StepStatus.done,
        );

  /// Goes from recite back to memorise. The counts stay.
  static DailySession memoriseAgain(DailySession s, DateTime now) =>
      s.currentStep != SessionStep.recite
      ? s
      : _close(_active(s, now), SessionStep.memorise, StepStatus.open);

  /// Changes how far today goes, as a position on the page. A person may
  /// learn fewer verses than planned, or more of the same page.
  static DailySession setLastVerse(DailySession s, int last, DateTime now) {
    final step = s.currentStep;
    if (step == null || step == SessionStep.review) return s;
    final p = s.passage;
    final passage = SabaqPassage(
      page: p.page,
      first: p.first,
      last: last.clamp(p.first, p.versesOnPage),
      pageVerseKeys: p.pageVerseKeys,
    );
    return _active(s, now).copyWith(
      passage: passage,
      // The new verses' meaning has not been looked up yet.
      meaning: passage.last > p.last ? MeaningStatus.unknown : null,
      understandIndex: math.min(
        s.understandIndex,
        passage.verseKeys.length - 1,
      ),
    );
  }

  // ── Moving on ──

  /// Closes [step] as done. [step] must be the current one, so a double tap
  /// cannot also close the next step. Recite closes with [rateRecitation] and
  /// review with its last answer.
  static DailySession completeStep(
    DailySession s,
    SessionStep step,
    DateTime now,
  ) =>
      s.currentStep != step ||
          step == SessionStep.recite ||
          step == SessionStep.review
      ? s
      : _close(_active(s, now), step, StepStatus.done);

  /// Passes over [step], which must be the current one. What was already
  /// answered in the review step still counts.
  static DailySession skipStep(DailySession s, SessionStep step, DateTime now) {
    if (s.currentStep != step) return s;
    final active = _active(s, now);
    if (step != SessionStep.review) {
      return _close(active, step, StepStatus.skipped);
    }
    return _close(
      active.copyWith(
        review: [
          for (final item in s.review)
            item.isAnswered ? item : item.skippedCopy,
        ],
      ),
      step,
      StepStatus.skipped,
    );
  }

  static DailySession _close(
    DailySession s,
    SessionStep step,
    StepStatus status,
  ) => s.copyWith(steps: {...s.steps, step: status});

  // ── Review ──

  static DailySession ratePage(
    DailySession s,
    SelfAssessment rating,
    DateTime now,
  ) => _answer<PageReview>(s, now, (item) => item.rated(rating));

  static DailySession rateCard(
    DailySession s,
    FlashcardRating rating,
    DateTime now,
  ) => _answer<CardReview>(s, now, (item) => item.rated(rating));

  static DailySession answerSimilarVerses(
    DailySession s,
    MutashabihatStatus result,
    DateTime now,
  ) => _answer<SimilarVersesReview>(s, now, (item) => item.answered(result));

  static DailySession skipReviewItem(DailySession s, DateTime now) =>
      _answer<ReviewItem>(s, now, (item) => item.skippedCopy);

  /// Answers the current item when it is of kind [T], and closes the step
  /// after the last one.
  static DailySession _answer<T extends ReviewItem>(
    DailySession s,
    DateTime now,
    ReviewItem Function(T item) answer,
  ) {
    final item = s.currentReviewItem;
    if (s.currentStep != SessionStep.review || item is! T) return s;
    final next = _active(
      s,
      now,
    ).copyWith(review: [...s.review]..[s.reviewIndex] = answer(item));
    if (next.currentReviewItem != null) return next;
    final allSkipped = next.review.every(
      (i) => switch (i) {
        PageReview(:final skipped) ||
        CardReview(:final skipped) ||
        SimilarVersesReview(:final skipped) => skipped,
      },
    );
    return _close(
      next,
      SessionStep.review,
      allSkipped ? StepStatus.skipped : StepStatus.done,
    );
  }
}
