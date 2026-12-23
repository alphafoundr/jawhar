/// Which juz are solid, which are slipping and which are due.
///
/// The rule, in plain words
///
/// What counts as a review. Only a review the person rated counts. A phase
/// that was skipped or ticked as done outside the app is stored as completed
/// without a rating, so it proves nothing: it does not make a page solid, it
/// does not clear a slip and it does not restart the clock. A flashcard whose
/// last answer was "weak" or "forgot" counts as a "needs work" review of its
/// page. A flashcard answered well changes nothing, because one verse does not
/// prove a page. "Which surah is this?" cards are left out: they test
/// recognition, not recitation.
///
/// A page is memorised once it had a rated sabqi or manzil review. When no
/// rated session covers it at all, its status decides: reviewing and memorized
/// mean memorised. A page that only had sabaq is being learned, also when the
/// sabqi after it was skipped. It is counted apart and never makes a juz solid,
/// slipping or due.
///
/// A memorised page is, in this order:
///
/// 1. SLIPPING when its last review was "needs work", or when its last review
///    was "okay" and the one before was "needs work". One okay does not repair
///    a slip. One strong review does, and so do two okays in a row.
/// 2. DUE when it was never reviewed, when its only review is a single "okay",
///    or when its last review is too old. Too old means 30 days after a strong
///    manzil review and 10 days after any other review.
/// 3. SOLID otherwise: the last review was strong, or the last two were both
///    at least okay, and the last one is recent enough.
///
/// A juz takes the state of its weakest memorised page: slipping if any page
/// is slipping, else due if any page is due, else solid. A juz with no
/// memorised page is NOT MEMORISED. The state speaks only about the memorised
/// pages, so show it with [JuzProgress.memorisedPages] of
/// [JuzProgress.totalPages].
///
/// Doubt never makes a page solid. When two reviews carry the same instant,
/// the worse one counts as the later one. A good review dated in the future (a
/// wrong device clock) is ignored, and a "needs work" dated in the future
/// counts as today's.
///
/// When no rated session covers a page, for example on a new device that has
/// the pages but not the history, the status `memorized` stands for the strong
/// manzil review that is the only way to reach it, dated `memorizedAt`.
///
/// Days are calendar days in the person's own timezone. Nothing here reads a
/// clock, a file or the network.
library;

import '../dto/facts.dart';
import '../models/flashcard_models.dart';
import '../models/hifz_models.dart';
import '../quran_meta/quran_meta.dart';

/// State of one page. See the rule at the top of this file.
enum PageStrength { notMemorised, learning, solid, slipping, due }

/// State of one juz. See the rule at the top of this file.
enum JuzStrength { notMemorised, solid, slipping, due }

/// One rated review of one page.
final class PageReview {
  final int pageNumber;
  final DateTime reviewedAtUtc;
  final SelfAssessment rating;

  /// The phase the rating was given in. [SessionPhase.flashcards] marks a
  /// failed card.
  final SessionPhase phase;

  const PageReview({
    required this.pageNumber,
    required this.reviewedAtUtc,
    required this.rating,
    required this.phase,
  });

  /// Rated reviews in a stored session.
  ///
  /// A [SessionRecord] keeps only the planned sabaq page. Use [fromFact] when
  /// the fact is at hand, because it holds the pages actually covered.
  static List<PageReview> fromSession(SessionRecord session) => [
    if (session.sabaqCompleted && session.sabaqPage != null)
      ..._rated(
        [session.sabaqPage!],
        session.date,
        session.sabaqAssessment,
        SessionPhase.sabaq,
      ),
    if (session.sabqiCompleted)
      ..._rated(
        session.sabqiPages,
        session.date,
        session.sabqiAssessment,
        SessionPhase.sabqi,
      ),
    if (session.manzilCompleted)
      ..._rated(
        session.manzilPages,
        session.date,
        session.manzilAssessment,
        SessionPhase.manzil,
      ),
  ];

  /// Rated reviews in a session fact, with the same fallback as
  /// `ProgressDerivation`: no reported coverage means the planned page.
  static List<PageReview> fromFact(SessionFact fact) => [
    if (fact.sabaq.completed)
      ..._rated(
        fact.actualPagesCovered.isNotEmpty
            ? fact.actualPagesCovered
            : [?fact.sabaq.page],
        fact.recordedAtUtc,
        fact.sabaq.assessment,
        SessionPhase.sabaq,
      ),
    if (fact.sabqi.completed)
      ..._rated(
        fact.sabqi.pages,
        fact.recordedAtUtc,
        fact.sabqi.assessment,
        SessionPhase.sabqi,
      ),
    if (fact.manzil.completed)
      ..._rated(
        fact.manzil.pages,
        fact.recordedAtUtc,
        fact.manzil.assessment,
        SessionPhase.manzil,
      ),
  ];

  /// The card's page as a "needs work" review when the card's last answer was
  /// weak or forgot, else null.
  ///
  /// `SrsEngine` resets the interval to exactly 1 day on those two answers and
  /// never leaves it below 1.5 after a good one, so the card alone tells.
  /// [pageOfVerse] maps a `surah:ayah` key to its mushaf page. It may return
  /// null for a key it does not know.
  static PageReview? fromFailedCard(
    Flashcard card, {
    required int? Function(String verseKey) pageOfVerse,
  }) {
    final reviewedAt = card.lastReviewedAt;
    if (card.reviewCount == 0 || reviewedAt == null) return null;
    if (card.interval > 1.0) return null;
    if (card.type == FlashcardType.surahDetective) return null;
    if (card.verseKey.isEmpty) return null; // identity has not synced yet
    final page = pageOfVerse(card.verseKey);
    if (page == null) return null;
    return PageReview(
      pageNumber: page,
      reviewedAtUtc: reviewedAt.toUtc(),
      rating: SelfAssessment.needsWork,
      phase: SessionPhase.flashcards,
    );
  }

  static Iterable<PageReview> _rated(
    List<int> pages,
    DateTime at,
    SelfAssessment? rating,
    SessionPhase phase,
  ) => rating == null
      ? const []
      : pages.map(
          (page) => PageReview(
            pageNumber: page,
            reviewedAtUtc: at.toUtc(),
            rating: rating,
            phase: phase,
          ),
        );
}

/// State of one juz with the pages behind it. Page lists are ascending.
final class JuzProgress {
  final int juz;
  final JuzStrength strength;
  final int totalPages;
  final List<int> solidPages;
  final List<int> slippingPages;
  final List<int> duePages;

  /// Pages whose first sabaq is done and that had no revision yet.
  final List<int> learningPages;

  /// The calendar day (UTC midnight of the person's local date) on which the
  /// first solid page becomes due, or null when no page is solid.
  final DateTime? nextDueOn;

  const JuzProgress({
    required this.juz,
    required this.strength,
    required this.totalPages,
    required this.solidPages,
    required this.slippingPages,
    required this.duePages,
    required this.learningPages,
    required this.nextDueOn,
  });

  int get memorisedPages =>
      solidPages.length + slippingPages.length + duePages.length;
}

/// Derives [JuzProgress] from page progress and rated reviews.
final class JuzStrengthDerivation {
  JuzStrengthDerivation._();

  /// Days a page stays solid after a strong manzil review.
  static const int longTermDays = 30;

  /// Days a page stays solid after any other review. It matches the longest
  /// sabqi window of the planner.
  static const int recentDays = 10;

  /// All 30 juz in order.
  ///
  /// [progress] and [reviews] must belong to one profile. [reviews] may be in
  /// any order. [tzOffsetMinutes] is the person's current UTC offset.
  static List<JuzProgress> derive({
    required Map<int, PageProgress> progress,
    required Iterable<PageReview> reviews,
    required DateTime nowUtc,
    required int tzOffsetMinutes,
  }) {
    final now = nowUtc.toUtc();
    final byPage = <int, List<PageReview>>{};
    for (final review in reviews) {
      byPage.putIfAbsent(review.pageNumber, () => []).add(review);
    }

    return [
      for (var juz = 1; juz <= QuranMeta.totalJuz; juz++)
        _juz(juz, progress, byPage, now, tzOffsetMinutes),
    ];
  }

  static JuzProgress _juz(
    int juz,
    Map<int, PageProgress> progress,
    Map<int, List<PageReview>> reviews,
    DateTime now,
    int tzOffsetMinutes,
  ) {
    final first = QuranMeta.juzStartPage(juz);
    final last = QuranMeta.juzEndPage(juz);
    final pages = {for (final s in PageStrength.values) s: <int>[]};
    DateTime? nextDueOn;

    for (var page = first; page <= last; page++) {
      final (strength, dueOn) = _page(
        progress[page],
        reviews[page] ?? const [],
        now,
        tzOffsetMinutes,
      );
      pages[strength]!.add(page);
      if (strength == PageStrength.solid &&
          (nextDueOn == null || dueOn!.isBefore(nextDueOn))) {
        nextDueOn = dueOn;
      }
    }

    final JuzStrength strength;
    if (pages[PageStrength.slipping]!.isNotEmpty) {
      strength = JuzStrength.slipping;
    } else if (pages[PageStrength.due]!.isNotEmpty) {
      strength = JuzStrength.due;
    } else if (pages[PageStrength.solid]!.isNotEmpty) {
      strength = JuzStrength.solid;
    } else {
      strength = JuzStrength.notMemorised;
    }

    return JuzProgress(
      juz: juz,
      strength: strength,
      totalPages: last - first + 1,
      solidPages: pages[PageStrength.solid]!,
      slippingPages: pages[PageStrength.slipping]!,
      duePages: pages[PageStrength.due]!,
      learningPages: pages[PageStrength.learning]!,
      nextDueOn: nextDueOn,
    );
  }

  static (PageStrength, DateTime? dueOn) _page(
    PageProgress? progress,
    List<PageReview> reviews,
    DateTime now,
    int tzOffsetMinutes,
  ) {
    final status = progress?.status ?? PageStatus.notStarted;
    final hasRatedSession = reviews.any(
      (r) => r.phase != SessionPhase.flashcards,
    );
    final memorised = hasRatedSession
        ? reviews.any(
            (r) =>
                r.phase == SessionPhase.sabqi || r.phase == SessionPhase.manzil,
          )
        : status == PageStatus.reviewing || status == PageStatus.memorized;
    if (!memorised) {
      return status == PageStatus.notStarted
          ? (PageStrength.notMemorised, null)
          : (PageStrength.learning, null);
    }

    final history = _history(
      reviews: reviews,
      // The status speaks only when no rated session does.
      strongManzilAt:
          !hasRatedSession && progress!.status == PageStatus.memorized
          ? progress.memorizedAt
          : null,
      now: now,
    );
    if (history.isEmpty) return (PageStrength.due, null);

    final last = history.last;
    final before = history.length > 1 ? history[history.length - 2] : null;
    if (last.rating == SelfAssessment.needsWork) {
      return (PageStrength.slipping, null);
    }
    if (last.rating == SelfAssessment.okay) {
      if (before == null) return (PageStrength.due, null);
      if (before.rating == SelfAssessment.needsWork) {
        return (PageStrength.slipping, null);
      }
    }

    final longTerm =
        last.phase == SessionPhase.manzil &&
        last.rating == SelfAssessment.strong;
    final dueOn = _localDay(
      last.reviewedAtUtc,
      tzOffsetMinutes,
    ).add(Duration(days: longTerm ? longTermDays : recentDays));
    return _localDay(now, tzOffsetMinutes).isBefore(dueOn)
        ? (PageStrength.solid, dueOn)
        : (PageStrength.due, dueOn);
  }

  /// The page's usable reviews, oldest first, worst last on equal instants.
  static List<PageReview> _history({
    required List<PageReview> reviews,
    required DateTime? strongManzilAt,
    required DateTime now,
  }) {
    DateTime instant(PageReview r) =>
        r.reviewedAtUtc.isAfter(now) ? now : r.reviewedAtUtc;

    return [
        ...reviews,
        if (strongManzilAt != null)
          PageReview(
            pageNumber: 0, // the page is known; only date and rating are read
            reviewedAtUtc: strongManzilAt.toUtc(),
            rating: SelfAssessment.strong,
            phase: SessionPhase.manzil,
          ),
      ]
          .where(
            (r) =>
                r.rating == SelfAssessment.needsWork ||
                !r.reviewedAtUtc.isAfter(now),
          )
          .toList()
      ..sort((a, b) {
        final byTime = instant(a).compareTo(instant(b));
        // SelfAssessment runs from strong (0) to needsWork (2).
        return byTime != 0 ? byTime : a.rating.index.compareTo(b.rating.index);
      });
  }

  static DateTime _localDay(DateTime instantUtc, int tzOffsetMinutes) {
    final local = instantUtc.add(Duration(minutes: tzOffsetMinutes));
    return DateTime.utc(local.year, local.month, local.day);
  }
}
