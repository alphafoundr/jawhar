import 'package:hifz_core/hifz_core.dart';
import 'package:test/test.dart';

/// 22 December 2026, 09:00 UTC. Pages 582 to 604 are juz 30.
final _now = DateTime.utc(2026, 12, 22, 9);

DateTime _daysAgo(int days) => _now.subtract(Duration(days: days));

PageProgress _page(
  int page, {
  PageStatus status = PageStatus.reviewing,
  DateTime? memorizedAt,
}) => PageProgress(
  pageNumber: page,
  profileId: 'p1',
  status: status,
  // Always fresh: a skipped phase refreshes it too, so it must prove nothing.
  lastReviewedAt: _now,
  reviewCount: 9,
  memorizedAt: memorizedAt,
);

PageReview _review(
  SelfAssessment rating,
  int daysAgo, {
  int page = 600,
  SessionPhase phase = SessionPhase.sabqi,
}) => PageReview(
  pageNumber: page,
  reviewedAtUtc: _daysAgo(daysAgo),
  rating: rating,
  phase: phase,
);

JuzProgress _juz30(
  List<PageProgress> pages,
  List<PageReview> reviews, {
  DateTime? now,
  int tzOffsetMinutes = 0,
}) => JuzStrengthDerivation.derive(
  progress: {for (final p in pages) p.pageNumber: p},
  reviews: reviews,
  nowUtc: now ?? _now,
  tzOffsetMinutes: tzOffsetMinutes,
).last;

void main() {
  const strong = SelfAssessment.strong;
  const okay = SelfAssessment.okay;
  const needsWork = SelfAssessment.needsWork;

  test('nothing memorised has its own state, in all 30 juz', () {
    final all = JuzStrengthDerivation.derive(
      progress: const {},
      reviews: const [],
      nowUtc: _now,
      tzOffsetMinutes: 0,
    );
    expect(all.map((j) => j.juz), List.generate(30, (i) => i + 1));
    expect(all.map((j) => j.strength).toSet(), {JuzStrength.notMemorised});
    expect(all.fold<int>(0, (sum, j) => sum + j.totalPages), 604);
  });

  test('a page with only its first sabaq is being learned, also when the '
      'sabqi after it was skipped', () {
    final sabaq = _review(strong, 1, phase: SessionPhase.sabaq);
    for (final status in [PageStatus.learning, PageStatus.reviewing]) {
      final juz = _juz30([_page(600, status: status)], [sabaq]);
      expect(juz.strength, JuzStrength.notMemorised);
      expect(juz.learningPages, [600]);
      expect(juz.memorisedPages, 0);
    }
  });

  group('one memorised page, by its reviews (oldest first)', () {
    final cases = <String, (List<PageReview>, JuzStrength)>{
      'one strong': ([_review(strong, 1)], JuzStrength.solid),
      'one okay is not enough': ([_review(okay, 1)], JuzStrength.due),
      'two okays': ([_review(okay, 3), _review(okay, 1)], JuzStrength.solid),
      'last needs work': (
        [_review(strong, 5), _review(strong, 3), _review(needsWork, 1)],
        JuzStrength.slipping,
      ),
      'one okay after a slip': (
        [_review(needsWork, 3), _review(okay, 1)],
        JuzStrength.slipping,
      ),
      'two okays after a slip': (
        [_review(needsWork, 5), _review(okay, 3), _review(okay, 1)],
        JuzStrength.solid,
      ),
      'strong after a slip': (
        [_review(needsWork, 3), _review(strong, 1)],
        JuzStrength.solid,
      ),
      'an old slip stays a slip': (
        [_review(needsWork, 90)],
        JuzStrength.slipping,
      ),
      'recent review, day 9': ([_review(strong, 9)], JuzStrength.solid),
      'recent review, day 10': ([_review(strong, 10)], JuzStrength.due),
      'strong manzil, day 29': (
        [_review(strong, 29, phase: SessionPhase.manzil)],
        JuzStrength.solid,
      ),
      'strong manzil, day 30': (
        [_review(strong, 30, phase: SessionPhase.manzil)],
        JuzStrength.due,
      ),
      'okay manzil keeps the short window': (
        [_review(strong, 40), _review(okay, 10, phase: SessionPhase.manzil)],
        JuzStrength.due,
      ),
      'good review dated in the future': (
        [_review(strong, -400)],
        JuzStrength.due,
      ),
      'bad review dated in the future': (
        [_review(strong, 1), _review(needsWork, -400)],
        JuzStrength.slipping,
      ),
      'two ratings at the same instant, worse one wins': (
        [_review(needsWork, 1), _review(strong, 1, phase: SessionPhase.manzil)],
        JuzStrength.slipping,
      ),
    };
    cases.forEach((name, c) {
      test(name, () {
        final (reviews, expected) = c;
        expect(_juz30([_page(600)], reviews).strength, expected);
        expect(
          _juz30([_page(600)], reviews.reversed.toList()).strength,
          expected,
          reason: 'input order must not matter',
        );
      });
    });
  });

  test('without session history the memorized status stands for its strong '
      'manzil, and the reviewing status proves nothing', () {
    PageProgress memorized(int daysAgo) => _page(
      600,
      status: PageStatus.memorized,
      memorizedAt: _daysAgo(daysAgo),
    );
    expect(_juz30([memorized(29)], const []).strength, JuzStrength.solid);
    expect(_juz30([memorized(30)], const []).strength, JuzStrength.due);
    expect(_juz30([_page(600)], const []).strength, JuzStrength.due);
    // A rated session outranks the status.
    expect(
      _juz30([memorized(1)], [_review(needsWork, 2)]).strength,
      JuzStrength.slipping,
    );
  });

  test('the weakest page decides the juz, and every page is listed', () {
    final pages = [for (final p in [582, 590, 600]) _page(p)];
    final solid = _review(strong, 2, page: 582);
    final due = _review(strong, 20, page: 590);

    final slipping = _juz30(pages, [
      solid,
      due,
      _review(needsWork, 1, page: 600),
    ]);
    expect(slipping.strength, JuzStrength.slipping);
    expect(slipping.solidPages, [582]);
    expect(slipping.duePages, [590]);
    expect(slipping.slippingPages, [600]);
    expect((slipping.memorisedPages, slipping.totalPages), (3, 23));
    expect(slipping.nextDueOn, DateTime.utc(2026, 12, 30));

    final merelyDue = _juz30(pages, [solid, due, _review(strong, 1)]);
    expect(merelyDue.strength, JuzStrength.due);
  });

  test('days follow the local calendar', () {
    // 23:30 on 12 December in UTC+3, which is 20:30 UTC.
    final review = PageReview(
      pageNumber: 600,
      reviewedAtUtc: DateTime.utc(2026, 12, 12, 20, 30),
      rating: strong,
      phase: SessionPhase.sabqi,
    );
    JuzStrength at(DateTime now) => _juz30(
      [_page(600)],
      [review],
      now: now,
      tzOffsetMinutes: 180,
    ).strength;
    expect(at(DateTime.utc(2026, 12, 21, 20, 59)), JuzStrength.solid);
    expect(at(DateTime.utc(2026, 12, 21, 21)), JuzStrength.due);
  });

  group('reading reviews from what the app stores', () {
    test('a session gives its rated phases; a skipped one gives nothing', () {
      final reviews = PageReview.fromSession(
        SessionRecord(
          id: 's1',
          profileId: 'p1',
          date: _now,
          durationMinutes: 20,
          sabaqCompleted: true,
          sabaqAssessment: okay,
          sabaqPage: 582,
          sabqiCompleted: true, // skipped: completed without a rating
          sabqiPages: const [590],
          manzilCompleted: true,
          manzilAssessment: strong,
          manzilPages: const [1, 2],
        ),
      );
      expect(
        [for (final r in reviews) (r.pageNumber, r.rating, r.phase)],
        [
          (582, okay, SessionPhase.sabaq),
          (1, strong, SessionPhase.manzil),
          (2, strong, SessionPhase.manzil),
        ],
      );
    });

    test('a fact uses the pages really covered, else the planned page', () {
      SessionFact fact(List<int> covered) => SessionFact(
        id: IdGenerator.uuidV4(),
        coreVersion: hifzCoreVersion,
        profileId: 'p1',
        date: '2026-12-22',
        tzOffsetMinutes: 0,
        durationMinutes: 20,
        repCount: 0,
        sabaq: const SabaqOutcome(
          completed: true,
          assessment: strong,
          page: 582,
        ),
        sabqi: const PhaseOutcome(
          completed: true,
          assessment: needsWork,
          pages: [590],
        ),
        manzil: const PhaseOutcome(completed: false),
        actualPagesCovered: covered,
        planId: 'plan',
        planRevision: 0,
        planOrigin: PlanOrigin.client,
        recordedAtUtc: _now,
      );
      List<int> pages(List<int> covered) => [
        for (final r in PageReview.fromFact(fact(covered))) r.pageNumber,
      ];
      expect(pages([583, 584]), [583, 584, 590]);
      expect(pages(const []), [582, 590]);
    });

    test('a failed card makes its page slip until the page is reviewed '
        'strong again', () {
      Flashcard card(FlashcardType type) => Flashcard(
        id: 'c1',
        type: type,
        profileId: 'p1',
        verseKey: '99:1',
        questionData: const {},
        answerData: const {},
        dueDate: _now,
      );
      PageReview? read(Flashcard c) =>
          PageReview.fromFailedCard(c, pageOfVerse: (_) => 600);
      Flashcard answer(Flashcard c, FlashcardRating rating) =>
          SrsEngine.processReview(
            c,
            rating,
            clock: () => _daysAgo(1),
            localDayBoundary: SrsEngine.dayBoundaryForOffset(0),
          );

      final fresh = card(FlashcardType.nextVerse);
      expect(read(fresh), isNull, reason: 'never answered');
      expect(read(answer(fresh, FlashcardRating.ok)), isNull);
      expect(read(answer(fresh, FlashcardRating.strong)), isNull);
      expect(
        read(
          answer(card(FlashcardType.surahDetective), FlashcardRating.forgot),
        ),
        isNull,
      );

      final failed = read(answer(fresh, FlashcardRating.weak))!;
      expect(
        _juz30([_page(600)], [_review(strong, 3), failed]).strength,
        JuzStrength.slipping,
      );
      expect(
        _juz30([_page(600)], [failed, _review(strong, 0)]).strength,
        JuzStrength.solid,
      );
    });
  });
}
