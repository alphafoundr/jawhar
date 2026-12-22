import 'dart:convert';

import 'package:hifz_core/hifz_core.dart';
import 'package:hifz_core/session_testing.dart';
import 'package:test/test.dart';

final _day = DateTime(2026, 12, 22);
final _start = DateTime(2026, 12, 22, 6);

DailyPlan _plan({
  int lineStart = 1,
  int lineEnd = 6,
  int? startVerse,
  List<int> sabqi = const [],
  List<int> manzil = const [],
  bool sabaqElsewhere = false,
}) => DailyPlan(
  id: PlanIdentity.idFor('p1', '2026-12-22'),
  profileId: 'p1',
  date: _day,
  sabaqPage: 50,
  sabaqLineStart: lineStart,
  sabaqLineEnd: lineEnd,
  sabaqStartVerse: startVerse,
  sabaqTargetMinutes: 20,
  sabqiPages: sabqi,
  sabqiTargetMinutes: 10,
  manzilPages: manzil,
  manzilTargetMinutes: 10,
  sabaqDoneOffline: sabaqElsewhere,
);

/// Ten verses of equal length: one and a half lines each.
List<PageVerse> _verses(int surah) => [
  for (var ayah = 1; ayah <= 10; ayah++)
    PageVerse(surah: surah, ayah: ayah, letters: 30, words: 8),
];

PageProgress _progress(
  int page, {
  PageStatus status = PageStatus.learning,
  int? last,
}) => PageProgress(
  pageNumber: page,
  profileId: 'p1',
  status: status,
  lastVerseLearned: last,
  totalVersesOnPage: last == null ? null : 10,
);

DailySession _session({
  DailyPlan? plan,
  List<ReviewItem> review = const [],
  DateTime? now,
}) {
  final p = plan ?? _plan();
  return SessionEngine.start(
    id: '11111111-1111-4111-8111-111111111111',
    plan: p,
    planRevision: 0,
    passage: PassagePlanner.passageFor(plan: p, pageVerses: _verses(3)),
    review: review,
    now: now ?? _start,
  );
}

DailySession _reload(DailySession s) => SessionEngine.restored(
  DailySession.fromJson(
    (jsonDecode(jsonEncode(s.toJson())) as Map).cast<String, dynamic>(),
  ),
);

Flashcard _card(
  String id,
  String verseKey,
  FlashcardType type, {
  double ease = 2.5,
  int dueInDays = -1,
}) => Flashcard(
  id: id,
  type: type,
  profileId: 'p1',
  verseKey: verseKey,
  questionData: const {},
  answerData: const {},
  easeFactor: ease,
  dueDate: _day.add(Duration(days: dueInDays)),
);

void main() {
  group('passage', () {
    test('turns the planned lines into whole verses', () {
      final p = PassagePlanner.passageFor(
        plan: _plan(),
        pageVerses: _verses(3),
      );
      expect(p.verseKeys, ['3:1', '3:2', '3:3', '3:4']);
      expect(p.finishesPage, isFalse);
    });

    test('continues a page at its first unlearned verse, to its end', () {
      final p = PassagePlanner.passageFor(
        plan: _plan(startVerse: 5),
        pageVerses: _verses(3),
        progress: _progress(50, last: 4),
      );
      expect((p.first, p.last), (5, 8));

      final end = PassagePlanner.passageFor(
        plan: _plan(startVerse: 9),
        pageVerses: _verses(3),
        progress: _progress(50, last: 8),
      );
      expect((end.first, end.last, end.finishesPage), (9, 10, true));
    });

    test('a later line range starts lower on the page', () {
      final p = PassagePlanner.passageFor(
        plan: _plan(lineStart: 7, lineEnd: 12),
        pageVerses: _verses(3),
      );
      expect(p.first, 5);
    });
  });

  group('session', () {
    test('runs the four steps and records them', () {
      var s = _session(
        plan: _plan(sabqi: [48, 49], manzil: [1]),
        review: const [
          PageReview(phase: SessionPhase.sabqi, page: 48, verseCount: 10),
          PageReview(phase: SessionPhase.sabqi, page: 49, verseCount: 10),
          PageReview(phase: SessionPhase.manzil, page: 1, verseCount: 7),
        ],
      );
      var now = _start;
      DateTime later([int seconds = 60]) =>
          now = now.add(Duration(seconds: seconds));

      s = SessionEngine.meaningLoaded(s, {'3:1'});
      expect(s.meaning, MeaningStatus.partial);
      s = SessionEngine.showVerse(s, 99, later());
      expect(s.understandIndex, 3);
      s = SessionEngine.completeStep(s, SessionStep.understand, later());
      s = SessionEngine.completeStep(s, SessionStep.understand, later());
      expect(s.currentStep, SessionStep.memorise, reason: 'double tap');

      s = SessionEngine.countListen(s, later());
      s = SessionEngine.countRepetition(s, later());
      s = SessionEngine.completeStep(s, SessionStep.memorise, later());
      s = SessionEngine.countRecitation(s, later());
      s = SessionEngine.memoriseAgain(s, later());
      expect((s.currentStep, s.repetitionCount), (SessionStep.memorise, 1));
      s = SessionEngine.countRepetition(s, later());
      s = SessionEngine.completeStep(s, SessionStep.memorise, later());
      s = SessionEngine.rateRecitation(s, SelfAssessment.okay, later());

      s = SessionEngine.ratePage(s, SelfAssessment.strong, later());
      s = SessionEngine.ratePage(s, SelfAssessment.okay, later());
      s = SessionEngine.ratePage(s, SelfAssessment.strong, later());
      expect(s.isComplete, isTrue);

      final fact = SessionOutcome.factFor(s, recordedAt: now);
      // The fact keeps its wire shape.
      expect(Fact.fromJson(fact.toJson()).toJson(), fact.toJson());
      expect(fact.date, '2026-12-22');
      expect(fact.repCount, 4);
      expect(fact.durationMinutes, 14);
      expect(fact.sabaq.assessment, SelfAssessment.okay);
      expect((fact.lastVerseLearned, fact.totalVersesOnPage), (4, 10));
      expect(fact.sabqi.pages, [48, 49]);
      expect(fact.sabqi.assessment, SelfAssessment.okay);
      expect(fact.manzil.assessment, SelfAssessment.strong);
    });

    test('continues at every step with its counts after a restart', () {
      var s = _session(
        plan: _plan(sabqi: [49]),
        review: const [
          PageReview(phase: SessionPhase.sabqi, page: 49, verseCount: 10),
          CardReview(
            phase: SessionPhase.sabqi,
            page: 49,
            cardId: 'c1',
            type: FlashcardType.nextVerse,
          ),
          SimilarVersesReview(groupId: 'g1', verseKeys: ['3:1', '2:1']),
        ],
      );
      final now = _start.add(const Duration(seconds: 30));
      final actions = <DailySession Function(DailySession)>[
        (s) => SessionEngine.showVerse(s, 2, now),
        (s) => SessionEngine.completeStep(s, SessionStep.understand, now),
        (s) => SessionEngine.countRepetition(s, now),
        (s) => SessionEngine.completeStep(s, SessionStep.memorise, now),
        (s) => SessionEngine.countRecitation(s, now),
        (s) => SessionEngine.rateRecitation(s, SelfAssessment.strong, now),
        (s) => SessionEngine.ratePage(s, SelfAssessment.strong, now),
        (s) => SessionEngine.rateCard(s, FlashcardRating.ok, now),
        (s) => SessionEngine.answerSimilarVerses(
          s,
          MutashabihatStatus.mastered,
          now,
        ),
      ];
      for (final act in actions) {
        s = act(s);
        final back = _reload(s);
        expect(back.toJson(), {...s.toJson(), 'isPaused': true});
        s = back;
      }
      expect(s.isComplete, isTrue);
    });

    test('a skipped step is recorded as skipped and earns nothing', () {
      var s = _session();
      expect(s.steps[SessionStep.review], StepStatus.empty);
      s = SessionEngine.skipStep(s, SessionStep.understand, _start);
      expect(s.steps[SessionStep.understand], StepStatus.skipped);
      s = SessionEngine.skipStep(s, SessionStep.memorise, _start);
      s = SessionEngine.skipStep(s, SessionStep.recite, _start);
      expect(s.isComplete, isTrue);
      expect(SessionOutcome.hasWork(s), isFalse);
      final fact = SessionOutcome.factFor(s, recordedAt: _start);
      expect(fact.sabaq.completed, isFalse);
      expect(fact.actualPagesCovered, isEmpty);
    });

    test('skipping the review keeps the answers already given', () {
      var s = _session(
        plan: _plan(sabqi: [48, 49], sabaqElsewhere: true),
        review: const [
          PageReview(phase: SessionPhase.sabqi, page: 48, verseCount: 10),
          PageReview(phase: SessionPhase.sabqi, page: 49, verseCount: 10),
        ],
      );
      expect(s.currentStep, SessionStep.review);
      s = SessionEngine.ratePage(s, SelfAssessment.strong, _start);
      s = SessionEngine.skipStep(s, SessionStep.review, _start);
      final fact = SessionOutcome.factFor(s, recordedAt: _start);
      expect((fact.sabqi.completed, fact.sabqi.pages), (true, [48]));
    });

    test('the clock leaves out pauses, restarts and sleep', () {
      DateTime at(int seconds) => _start.add(Duration(seconds: seconds));
      var s = SessionEngine.tick(_session(), at(15));
      s = SessionEngine.pause(s, at(30));
      s = SessionEngine.tick(s, at(500));
      expect(s.activeSeconds, 30);
      s = SessionEngine.resume(s, at(600));
      s = SessionEngine.tick(s, at(610));
      expect(s.activeSeconds, 40);
      s = SessionEngine.tick(s, at(9000));
      expect(s.activeSeconds, 160);
      s = SessionEngine.tick(s, at(0));
      expect(s.activeSeconds, 160);
    });

    test('expires hours after midnight, not at midnight', () {
      final late = DateTime(2026, 12, 22, 23, 50);
      final s = _session(now: late);
      expect(
        SessionEngine.isExpired(s, late.add(const Duration(minutes: 30))),
        isFalse,
      );
      expect(
        SessionEngine.isExpired(s, late.add(const Duration(hours: 9))),
        isTrue,
      );
    });

    test('a page learned over two days keeps its remaining verses', () {
      final profile = MemoryProfile(
        id: 'p1',
        name: 'T',
        createdAt: _day,
        startDate: _day,
        startingPage: 50,
      );
      // Day two: verses 5 to 8 are new, verses 1 to 4 are reviewed.
      final before = {50: _progress(50, last: 4)};
      final plan = _plan(startVerse: 5, sabqi: [50]);
      final queue = ReviewPlanner.queue(
        pages: [
          ReviewPage(
            phase: SessionPhase.sabqi,
            page: 50,
            verses: _verses(3),
            progress: before[50],
          ),
        ],
        cards: const [],
        similar: const [],
      );
      expect((queue.single as PageReview).verseCount, 4);
      var s = _session(plan: plan, review: queue);
      s = SessionEngine.skipStep(s, SessionStep.understand, _start);
      s = SessionEngine.completeStep(s, SessionStep.memorise, _start);
      s = SessionEngine.setLastVerse(s, 7, _start);
      s = SessionEngine.rateRecitation(s, SelfAssessment.strong, _start);
      s = SessionEngine.ratePage(s, SelfAssessment.strong, _start);

      final after = ProgressDerivation.applySessionFact(
        prior: before,
        fact: SessionOutcome.factFor(s, recordedAt: _start),
      );
      final next = PlanGenerator.generate(
        profile: profile,
        progress: after,
        rotationJuz: const [],
        now: _start.add(const Duration(days: 1)),
      );
      expect((next.sabaqPage, next.sabaqStartVerse), (50, 8));
    });

    test('refuses a state from a newer app', () {
      expect(
        () => DailySession.fromJson({..._session().toJson(), 'format': 2}),
        throwsFormatException,
      );
    });
  });

  group('review planner', () {
    ReviewPage page(int number, int surah, PageStatus status) => ReviewPage(
      phase: SessionPhase.sabqi,
      page: number,
      verses: _verses(surah),
      progress: _progress(number, status: status),
    );

    List<PlannedCard> choose(
      List<ReviewPage> pages,
      List<Flashcard> cards, {
      int minutes = 20,
    }) => ReviewPlanner.chooseCards(
      pages: pages,
      cards: cards,
      reviewMinutes: minutes,
      now: _start,
    );

    test('picks one card a verse, by how solid the page is', () {
      final cards = [
        _card('next', '3:1', FlashcardType.nextVerse),
        _card('complete', '3:1', FlashcardType.verseCompletion),
        _card('previous', '3:1', FlashcardType.previousVerse),
        _card('later', '3:2', FlashcardType.nextVerse, dueInDays: 5),
      ];
      String pick(PageStatus status) =>
          (choose([page(49, 3, status)], cards).single as StoredCard).card.id;
      expect(pick(PageStatus.learning), 'complete');
      expect(pick(PageStatus.reviewing), 'next');
      expect(pick(PageStatus.memorized), 'previous');
    });

    test('puts confusable verses first and helps with a hard card', () {
      final pages = [page(49, 3, PageStatus.memorized)];
      final hard = _card('p', '3:1', FlashcardType.previousVerse, ease: 2.1);
      final help = _card('c', '3:1', FlashcardType.verseCompletion);
      final duel = _card('d', '3:1', FlashcardType.mutashabihatDuel);
      String pick(List<Flashcard> cards) =>
          (choose(pages, cards).single as StoredCard).card.id;
      expect(pick([hard, help]), 'c');
      expect(pick([hard, help, duel]), 'd');
    });

    test('asks for a card on a page with none, inside its learned verses', () {
      final planned = choose([page(49, 3, PageStatus.reviewing)], const []);
      final request = (planned.single as NewCard).request;
      expect(request.page, 49);
      expect(request.type, isNot(FlashcardType.connectSequence));
      final waiting = [
        _card('later', '3:2', FlashcardType.nextVerse, dueInDays: 5),
      ];
      expect(choose([page(49, 3, PageStatus.reviewing)], waiting), isEmpty);
    });

    test('a short day still touches every page', () {
      final cards = [
        for (final surah in [3, 4, 5])
          for (var ayah = 1; ayah <= 5; ayah++)
            _card('$surah-$ayah', '$surah:$ayah', FlashcardType.nextVerse),
      ];
      final pages = [
        for (final surah in [3, 4, 5]) page(surah, surah, PageStatus.learning),
      ];
      expect(choose(pages, cards, minutes: 4).map((c) => c.page), [3, 3, 4, 5]);
      expect(choose(pages, cards, minutes: 60), hasLength(9));
    });

    test('offers similar verses on today\'s pages, practice first', () {
      MutashabihatGroup group(
        String id,
        String source,
        String other, [
        MutashabihatStatus status = MutashabihatStatus.notStudied,
      ]) => MutashabihatGroup(
        groupId: id,
        sourceVerseKey: source,
        sourceText: '',
        similarVerses: [MutashabihatVerse(verseKey: other, text: '')],
        uniqueWords: const {},
        category: MutashabihatCategory.wordSwap,
        userStatus: status,
      );
      final offers = ReviewPlanner.similarVerses(
        groups: [
          group('a', '2:5', '3:1'),
          group('b', '3:2', '2:9', MutashabihatStatus.needsPractice),
          group('c', '3:3', '2:8', MutashabihatStatus.mastered),
          group('d', '9:1', '8:1'),
          group('e', '3:4', '2:7'),
        ],
        todaysVerseKeys: {'3:1', '3:2', '3:3', '3:4'},
        exceptGroupIds: {'e'},
      );
      expect(offers.map((o) => o.groupId), ['b', 'a']);
      expect(offers.last.verseKeys, ['3:1', '2:5']);
    });
  });

  group('today', () {
    test('without a plan offers a reading portion', () {
      final today = Today.build(now: _start, lastReadPage: 77);
      expect(today.status, TodayStatus.noPlan);
      expect(today.phases, isEmpty);
      expect(today.werd!.isSuggestion, isTrue);
      expect(today.werd!.nextPage, 77);
    });

    test('yesterday\'s reading does not count today', () {
      WerdSettings read(DateTime on) => WerdSettings(
        startPage: 10,
        targetPages: 4,
        pagesRead: 3,
        countedOn: on,
      );
      final same = Today.build(now: _start, werd: read(_day)).werd!;
      expect((same.pagesRead, same.nextPage, same.minutesLeft), (3, 13, 2));
      final old = Today.build(
        now: _start,
        werd: read(_day.subtract(const Duration(days: 1))),
      ).werd!;
      expect((old.pagesRead, old.nextPage), (0, 10));
    });

    test('goes from ready to in progress to done', () {
      final plan = _plan(sabqi: [49]);
      final ready = Today.build(now: _start, plan: plan);
      expect(ready.status, TodayStatus.ready);
      expect(ready.minutesLeft, 30);
      expect(ready.werd, isNull);

      var s = _session(
        plan: plan,
        review: const [
          PageReview(
            phase: SessionPhase.sabqi,
            page: 49,
            verseCount: 4,
            countsForProgress: false,
          ),
        ],
      );
      s = SessionEngine.skipStep(s, SessionStep.understand, _start);
      final going = Today.build(now: _start, plan: plan, active: s);
      expect(going.status, TodayStatus.inProgress);
      expect(going.resumeAt, SessionStep.memorise);
      expect(going.minutesLeft, 26);
      expect(going.phases.map((p) => p.status), [
        TodayRowStatus.inProgress,
        TodayRowStatus.todo,
      ]);

      s = SessionEngine.completeStep(s, SessionStep.memorise, _start);
      s = SessionEngine.rateRecitation(s, SelfAssessment.strong, _start);
      s = SessionEngine.ratePage(s, SelfAssessment.strong, _start);
      final record = SessionOutcome.recordFor(
        SessionOutcome.factFor(s, recordedAt: _start),
      );
      final done = Today.build(
        now: _start,
        plan: plan,
        finished: [record],
        finishedSessions: [s],
      );
      expect(done.status, TodayStatus.done);
      expect(done.minutesLeft, 0);
      expect(done.phases.map((p) => (p.phase, p.status)), [
        (SessionPhase.sabaq, TodayRowStatus.done),
        (SessionPhase.sabqi, TodayRowStatus.done),
      ]);
    });

    test('reads a day finished in the older session screen', () {
      final today = Today.build(
        now: _start,
        plan: _plan(),
        finished: [
          SessionRecord(
            id: 'r',
            profileId: 'p1',
            date: _start,
            durationMinutes: 5,
            sabaqCompleted: true,
            sabaqPage: 50,
            sabqiPages: const [49],
          ),
        ],
      );
      expect(today.status, TodayStatus.done);
      expect(today.phases.map((p) => p.status), [
        TodayRowStatus.done,
        TodayRowStatus.skipped,
      ]);
    });

    test('a rest day has no session', () {
      expect(
        Today.build(now: _start, isRestDay: true).status,
        TodayStatus.restDay,
      );
    });
  });

  test('content sources leave out what the device does not hold', () async {
    const sources = <VerseMeaningSource>[
      NoVerseMeanings(),
      FakeVerseMeanings({
        '3:1': VerseMeaning(verseKey: '3:1', translation: 'x'),
      }),
    ];
    final held = [
      for (final source in sources)
        (await source.meaningsFor(
          ['3:1', '3:2'],
          languageCode: 'en',
          riwaya: Riwaya.hafs,
        )).keys,
    ];
    expect(held, [
      isEmpty,
      ['3:1'],
    ]);
    final audio = FakeVerseAudio({
      '3:1': VerseAudio(file: Uri.file('/a.mp3')),
    });
    expect(
      (await audio.audioFor(['3:1', '3:2'], riwaya: Riwaya.warsh)).keys,
      ['3:1'],
    );
    expect(
      await const NoVerseAudio().audioFor(['3:1'], riwaya: Riwaya.hafs),
      isEmpty,
    );
  });
}
