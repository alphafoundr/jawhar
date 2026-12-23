/// Everything the Today screen shows, in one model.
library;

import 'dart:math' as math;

import '../models/hifz_models.dart';
import '../quran_meta/quran_meta.dart';
import 'daily_session.dart';
import 'session_engine.dart';

enum TodayStatus {
  /// A plan is ready to start.
  ready,

  /// A session was started and can be continued.
  inProgress,

  /// A session was finished today.
  done,

  /// The person does not study on this day of the week.
  restDay,

  /// The person has no memorisation plan.
  noPlan,
}

enum TodayRowStatus { todo, inProgress, done, skipped }

/// Sabaq, sabqi or manzil. A phase with nothing today has no row.
final class TodayPhase {
  final SessionPhase phase;
  final List<int> pages;
  final TodayRowStatus status;
  final int estimatedMinutes;

  const TodayPhase({
    required this.phase,
    required this.pages,
    required this.status,
    required this.estimatedMinutes,
  });
}

/// The daily reading portion.
final class TodayWerd {
  /// Where to open the mushaf.
  final int nextPage;
  final int pagesRead;
  final int targetPages;

  /// True when the person has not set a portion and this one is proposed.
  final bool isSuggestion;

  const TodayWerd({
    required this.nextPage,
    required this.pagesRead,
    required this.targetPages,
    this.isSuggestion = false,
  });

  /// Two minutes a page is a calm reading pace.
  static const int minutesPerPage = 2;
  static const int suggestedPages = 2;

  bool get isDone => pagesRead >= targetPages;
  int get minutesLeft => math.max(0, targetPages - pagesRead) * minutesPerPage;
}

/// The reading portion as the person set it.
final class WerdSettings {
  final int startPage;
  final int targetPages;
  final int pagesRead;

  /// The day [pagesRead] belongs to. An older count is worth zero today.
  final DateTime countedOn;

  const WerdSettings({
    required this.startPage,
    required this.targetPages,
    required this.pagesRead,
    required this.countedOn,
  });
}

/// How long each step should take, from the minutes in the plan.
final class SessionEstimate {
  final Map<SessionStep, int> minutes;

  const SessionEstimate(this.minutes);

  /// The sabaq minutes cover the first three steps: about a fifth for the
  /// meaning, a quarter for reciting, the rest for memorising.
  factory SessionEstimate.forPlan(DailyPlan plan) {
    final sabaq = plan.isSabaqDone ? 0 : plan.sabaqTargetMinutes;
    final understand = (sabaq * 0.2).round();
    final recite = (sabaq * 0.25).round();
    return SessionEstimate({
      SessionStep.understand: understand,
      SessionStep.memorise: sabaq - understand - recite,
      SessionStep.recite: recite,
      SessionStep.review:
          (plan.isSabqiDone ? 0 : plan.sabqiTargetMinutes) +
          (plan.isManzilDone ? 0 : plan.manzilTargetMinutes),
    });
  }

  int get total => minutes.values.fold(0, (sum, m) => sum + m);

  /// Minutes left in [session]: the open steps, less the time already spent
  /// on them.
  int leftIn(DailySession session) {
    var left = 0;
    for (final MapEntry(key: step, value: planned) in minutes.entries) {
      if (session.steps[step] != StepStatus.open) continue;
      final spent = (session.secondsByStep[step] ?? 0) ~/ 60;
      left += math.max(0, planned - spent);
    }
    return left;
  }
}

final class Today {
  final TodayStatus status;
  final List<TodayPhase> phases;

  /// Shown when the person set a portion, and always without a plan.
  final TodayWerd? werd;

  /// Minutes of the memorisation session still to do.
  final int minutesLeft;

  /// The step to continue at, when [status] is `inProgress`.
  final SessionStep? resumeAt;

  const Today({
    required this.status,
    required this.phases,
    required this.minutesLeft,
    this.werd,
    this.resumeAt,
  });

  /// [finished] are today's session records, from this engine or from the
  /// older session screen. [finishedSessions] are the states behind those this
  /// engine wrote, and say more about the review than the records do.
  /// [active] is a started session that is not finished.
  factory Today.build({
    required DateTime now,
    DailyPlan? plan,
    bool isRestDay = false,
    DailySession? active,
    List<SessionRecord> finished = const [],
    List<DailySession> finishedSessions = const [],
    WerdSettings? werd,
    int? lastReadPage,
  }) {
    // A session keeps the plan it started with.
    final shown = active?.plan ?? plan;
    final status = active != null
        ? TodayStatus.inProgress
        : finished.isNotEmpty
        ? TodayStatus.done
        : isRestDay
        ? TodayStatus.restDay
        : plan == null
        ? TodayStatus.noPlan
        : TodayStatus.ready;

    final estimate = shown == null ? null : SessionEstimate.forPlan(shown);
    final minutesLeft = switch (status) {
      TodayStatus.ready => estimate!.total,
      TodayStatus.inProgress => estimate!.leftIn(active!),
      _ => 0,
    };

    return Today(
      status: status,
      phases: switch (status) {
        TodayStatus.done => _finishedPhases(finished, finishedSessions),
        TodayStatus.ready ||
        TodayStatus.inProgress => _plannedPhases(shown!, active),
        _ => const [],
      },
      minutesLeft: minutesLeft,
      resumeAt: active?.currentStep,
      werd: _werd(
        werd,
        now: now,
        lastReadPage: lastReadPage,
        suggest: shown == null && finished.isEmpty,
      ),
    );
  }

  static List<TodayPhase> _plannedPhases(DailyPlan plan, DailySession? s) => [
    TodayPhase(
      phase: SessionPhase.sabaq,
      pages: [plan.sabaqPage],
      status: plan.isSabaqDone ? TodayRowStatus.done : _sabaqStatus(s),
      estimatedMinutes: plan.sabaqTargetMinutes,
    ),
    if (plan.hasSabqiContent)
      TodayPhase(
        phase: SessionPhase.sabqi,
        pages: plan.sabqiPages,
        status: plan.sabqiDoneOffline
            ? TodayRowStatus.done
            : _reviewStatus(s, SessionPhase.sabqi),
        estimatedMinutes: plan.sabqiTargetMinutes,
      ),
    if (plan.hasManzilContent)
      TodayPhase(
        phase: SessionPhase.manzil,
        pages: plan.manzilPages,
        status: plan.manzilDoneOffline
            ? TodayRowStatus.done
            : _reviewStatus(s, SessionPhase.manzil),
        estimatedMinutes: plan.manzilTargetMinutes,
      ),
  ];

  static TodayRowStatus _sabaqStatus(DailySession? s) {
    if (s == null) return TodayRowStatus.todo;
    final steps = [
      s.steps[SessionStep.understand],
      s.steps[SessionStep.memorise],
      s.steps[SessionStep.recite],
    ];
    if (steps.contains(StepStatus.open)) return TodayRowStatus.inProgress;
    return steps.skip(1).every((step) => step == StepStatus.skipped)
        ? TodayRowStatus.skipped
        : TodayRowStatus.done;
  }

  static TodayRowStatus _reviewStatus(DailySession? s, SessionPhase phase) {
    if (s == null) return TodayRowStatus.todo;
    final pages = s.review.whereType<PageReview>().where(
      (item) => item.phase == phase,
    );
    if (pages.every((item) => !item.isAnswered)) return TodayRowStatus.todo;
    if (pages.any((item) => !item.isAnswered)) return TodayRowStatus.inProgress;
    return pages.every((item) => item.skipped)
        ? TodayRowStatus.skipped
        : TodayRowStatus.done;
  }

  /// What was done today, over all of the day's sessions.
  static List<TodayPhase> _finishedPhases(
    List<SessionRecord> records,
    List<DailySession> sessions,
  ) {
    final done = <SessionPhase, Set<int>>{};
    final passed = <SessionPhase, Set<int>>{};
    void add(SessionPhase phase, Iterable<int> pages, {required bool isDone}) =>
        (isDone ? done : passed).putIfAbsent(phase, () => {}).addAll(pages);

    for (final s in sessions) {
      for (final row in _plannedPhases(s.plan, s)) {
        final reviewed = s.review.whereType<PageReview>().where(
          (item) => item.phase == row.phase && item.rating != null,
        );
        add(
          row.phase,
          row.phase == SessionPhase.sabaq || reviewed.isEmpty
              ? row.pages
              : reviewed.map((item) => item.page),
          isDone: row.status == TodayRowStatus.done || reviewed.isNotEmpty,
        );
      }
    }
    final known = {for (final s in sessions) s.id};
    for (final r in records.where((r) => !known.contains(r.id))) {
      add(SessionPhase.sabaq, [?r.sabaqPage], isDone: r.sabaqCompleted);
      add(SessionPhase.sabqi, r.sabqiPages, isDone: r.sabqiCompleted);
      add(SessionPhase.manzil, r.manzilPages, isDone: r.manzilCompleted);
    }

    return [
      for (final phase in const [
        SessionPhase.sabaq,
        SessionPhase.sabqi,
        SessionPhase.manzil,
      ])
        if (done[phase]?.isNotEmpty ?? false)
          TodayPhase(
            phase: phase,
            pages: done[phase]!.toList(),
            status: TodayRowStatus.done,
            estimatedMinutes: 0,
          )
        else if (passed[phase]?.isNotEmpty ?? false)
          TodayPhase(
            phase: phase,
            pages: passed[phase]!.toList(),
            status: TodayRowStatus.skipped,
            estimatedMinutes: 0,
          ),
    ];
  }

  static TodayWerd? _werd(
    WerdSettings? settings, {
    required DateTime now,
    required int? lastReadPage,
    required bool suggest,
  }) {
    if (settings == null) {
      if (!suggest) return null;
      return TodayWerd(
        nextPage: (lastReadPage ?? 1).clamp(1, QuranMeta.totalPages),
        pagesRead: 0,
        targetPages: TodayWerd.suggestedPages,
        isSuggestion: true,
      );
    }
    final sameDay =
        SessionEngine.localDate(settings.countedOn) ==
        SessionEngine.localDate(now);
    final read = sameDay ? settings.pagesRead : 0;
    final target = math.max(1, settings.targetPages);
    // A finished portion points at its last page, not past it.
    final offset = math.min(read, target - 1);
    return TodayWerd(
      nextPage: (settings.startPage + offset).clamp(1, QuranMeta.totalPages),
      pagesRead: read,
      targetPages: target,
    );
  }
}
