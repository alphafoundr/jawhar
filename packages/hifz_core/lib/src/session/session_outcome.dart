/// What a session leaves behind: the history record and the session fact.
library;

import '../dto/facts.dart';
import '../models/hifz_models.dart';
import '../version.dart';
import 'daily_session.dart';

final class SessionOutcome {
  SessionOutcome._();

  /// Whether the session holds memorisation or review worth recording.
  /// Reading the meaning alone does not make a day of hifz.
  static bool hasWork(DailySession s) =>
      _sabaqCompleted(s) ||
      s.plan.sabqiDoneOffline ||
      s.plan.manzilDoneOffline ||
      s.review.any(
        (item) => switch (item) {
          PageReview(:final rating) => rating != null,
          CardReview(:final rating) => rating != null,
          SimilarVersesReview() => false,
        },
      );

  /// Today's verses count as learned when they were memorised or recited.
  static bool _sabaqCompleted(DailySession s) {
    bool closed(SessionStep step) =>
        s.steps[step] == StepStatus.done ||
        s.steps[step] == StepStatus.doneElsewhere;
    return closed(SessionStep.memorise) || closed(SessionStep.recite);
  }

  /// The session as a fact in its existing shape. [recordedAt] is when it
  /// ended.
  static SessionFact factFor(DailySession s, {required DateTime recordedAt}) {
    final sabaqCompleted = _sabaqCompleted(s);
    return SessionFact(
      id: s.id,
      coreVersion: hifzCoreVersion,
      profileId: s.profileId,
      date: s.date,
      tzOffsetMinutes: s.tzOffsetMinutes,
      durationMinutes: (s.activeSeconds / 60).ceil().clamp(
        0,
        FactBounds.maxDurationMinutes,
      ),
      repCount: s.repCount.clamp(0, FactBounds.maxRepCount),
      sabaq: SabaqOutcome(
        completed: sabaqCompleted,
        assessment: s.recitationRating,
        page: s.passage.page,
      ),
      sabqi: _phase(
        s,
        SessionPhase.sabqi,
        s.plan.sabqiPages,
        doneOffline: s.plan.sabqiDoneOffline,
      ),
      manzil: _phase(
        s,
        SessionPhase.manzil,
        s.plan.manzilPages,
        doneOffline: s.plan.manzilDoneOffline,
      ),
      actualPagesCovered: [if (sabaqCompleted) s.passage.page],
      // Always sent, so the plan knows where to continue on this page.
      lastVerseLearned: sabaqCompleted ? s.passage.last : null,
      totalVersesOnPage: sabaqCompleted ? s.passage.versesOnPage : null,
      planId: s.plan.id,
      planRevision: s.planRevision,
      planOrigin: PlanOrigin.client,
      recordedAtUtc: recordedAt.toUtc(),
    );
  }

  static PhaseOutcome _phase(
    DailySession s,
    SessionPhase phase,
    List<int> planned, {
    required bool doneOffline,
  }) {
    // Same meaning as today: a phase with nothing planned is complete.
    if (doneOffline || planned.isEmpty) {
      return PhaseOutcome(
        completed: true,
        // Today's page may still have verses to memorise. See
        // [PageReview.countsForProgress].
        pages: [
          for (final page in planned)
            if (page != s.passage.page) page,
        ],
      );
    }
    final rated = [
      for (final item in s.review)
        if (item is PageReview && item.phase == phase && item.rating != null)
          item,
    ];
    return PhaseOutcome(
      completed: rated.isNotEmpty,
      assessment: assessmentOf([for (final item in rated) item.rating!]),
      pages: [
        for (final item in rated)
          if (item.countsForProgress) item.page,
      ],
    );
  }

  /// One rating for a phase from the ratings of its pages. Strong needs every
  /// page strong, because it marks all of them memorised.
  static SelfAssessment? assessmentOf(List<SelfAssessment> ratings) {
    if (ratings.isEmpty) return null;
    if (ratings.every((r) => r == SelfAssessment.strong)) {
      return SelfAssessment.strong;
    }
    final weak = ratings.where((r) => r == SelfAssessment.needsWork).length;
    return weak * 2 >= ratings.length
        ? SelfAssessment.needsWork
        : SelfAssessment.okay;
  }

  /// The history record that belongs to [fact].
  static SessionRecord recordFor(SessionFact fact) => SessionRecord(
    id: fact.id,
    profileId: fact.profileId,
    date: fact.recordedAtUtc,
    durationMinutes: fact.durationMinutes,
    sabaqCompleted: fact.sabaq.completed,
    sabqiCompleted: fact.sabqi.completed,
    manzilCompleted: fact.manzil.completed,
    sabaqAssessment: fact.sabaq.assessment,
    sabqiAssessment: fact.sabqi.assessment,
    manzilAssessment: fact.manzil.assessment,
    sabaqPage: fact.sabaq.page,
    sabqiPages: fact.sabqi.pages,
    manzilPages: fact.manzil.pages,
    repCount: fact.repCount,
  );
}
