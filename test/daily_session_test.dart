import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:hifz_core/hifz_core.dart';
import 'package:jawhar/l10n/app_localizations.dart';
import 'package:jawhar/providers/daily_session_provider.dart';
import 'package:jawhar/services/card_generation_service.dart';
import 'package:jawhar/services/hifz_database_service.dart';
import 'package:jawhar/services/outbox_service.dart';
import 'package:jawhar/services/plan_generation_service.dart';
import 'package:jawhar/services/session_builder.dart';
import 'package:jawhar/widgets/jawhar/review_card.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _profileId = 'p1';
const _sabqiPage = 583;

/// Any attempt to open a connection fails the test.
class _NoNetwork extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      throw StateError('The daily session opened a network connection');
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory dir;
  late HifzDatabaseService db;
  late OutboxService outbox;
  late DailySessionProvider sessions;
  late DateTime now;
  late int started;
  late int finished;

  /// Opens the app signed out, on what is in the database.
  void openApp() {
    db = HifzDatabaseService();
    outbox = OutboxService(db);
    sessions = DailySessionProvider(
      db: db,
      outbox: outbox,
      preferences: () => (languageCode: 'en', riwaya: Riwaya.hafs),
      onStarted: () => started++,
      onFinished: () => finished++,
      clock: () => now,
    );
  }

  Future<void> closeApp() async {
    await sessions.contentLoaded;
    sessions.dispose();
    outbox.dispose();
    await db.close();
  }

  Future<void> killAndReopen(TodayInputs inputs) async {
    await closeApp();
    openApp();
    await sessions.load(inputs);
    await sessions.contentLoaded;
  }

  /// Runs an action one minute after the last one.
  Future<void> act(Future<void> Function() action) {
    now = now.add(const Duration(minutes: 1));
    return action();
  }

  final profile = MemoryProfile(
    id: _profileId,
    name: 'Test',
    createdAt: DateTime(2026),
    startDate: DateTime(2026),
  );

  /// A person with one recent page and one juz known by heart.
  Future<TodayInputs> preparePlan() async {
    await db.createProfile(profile);
    await db.savePageProgress(
      PageProgress(
        pageNumber: _sabqiPage,
        profileId: _profileId,
        status: PageStatus.learning,
        lastReviewedAt: DateTime.now().toUtc().subtract(
          const Duration(days: 2),
        ),
        reviewCount: 1,
      ),
    );
    final juz = QuranMeta.juzStartPage(29);
    for (var page = juz; page <= QuranMeta.juzEndPage(29); page++) {
      await db.savePageProgress(
        PageProgress(
          pageNumber: page,
          profileId: _profileId,
          status: PageStatus.memorized,
          memorizedAt: DateTime.utc(2026, 3),
          reviewCount: 4,
        ),
      );
    }
    await db.addJuzToRotation(_profileId, 29);
    final plan = await PlanGenerationService(db).generateTodayPlan(profile);
    return TodayInputs(profileId: _profileId, plan: plan);
  }

  setUp(() async {
    HttpOverrides.global = _NoNetwork();
    dir = Directory.systemTemp.createTempSync('daily_session_test_');
    await databaseFactory.setDatabasesPath(dir.path);
    final today = DateTime.now();
    now = DateTime(today.year, today.month, today.day, 12);
    started = 0;
    finished = 0;
    openApp();
  });

  tearDown(() async {
    await closeApp();
    HttpOverrides.global = null;
    dir.deleteSync(recursive: true);
  });

  test('a full day, signed out and offline, killed at every step', () async {
    final inputs = await preparePlan();
    final plan = inputs.plan!;
    expect(plan.sabqiPages, [_sabqiPage]);
    expect(plan.manzilPages, isNotEmpty);
    final similarTo = versesOfPage(plan.manzilPages.first).first.key;
    await db.importMutashabihatBatch([
      MutashabihatGroup(
        groupId: 'g1',
        sourceVerseKey: similarTo,
        sourceText: '',
        similarVerses: const [MutashabihatVerse(verseKey: '25:1', text: '')],
        uniqueWords: const {},
        category: MutashabihatCategory.wordSwap,
      ),
    ]);

    await sessions.load(inputs);
    expect(sessions.today!.status, TodayStatus.ready);
    expect(sessions.today!.phases, hasLength(3));

    // Understand, with no meaning on the device.
    await sessions.start();
    await sessions.contentLoaded;
    final id = sessions.session!.id;
    expect(sessions.session!.meaning, MeaningStatus.unavailable);
    await act(() => sessions.showVerse(1));
    await killAndReopen(inputs);
    expect(sessions.session!.id, id);
    expect(sessions.session!.isPaused, isTrue);
    expect(sessions.session!.currentStep, SessionStep.understand);
    expect(sessions.session!.understandIndex, 1);
    expect(sessions.today!.status, TodayStatus.inProgress);
    await act(() => sessions.completeStep(SessionStep.understand));

    // Memorise.
    await act(sessions.countListen);
    await act(sessions.countRepetition);
    await act(sessions.countRepetition);
    await killAndReopen(inputs);
    expect(sessions.session!.currentStep, SessionStep.memorise);
    expect(sessions.session!.listenCount, 1);
    expect(sessions.session!.repetitionCount, 2);
    await act(() => sessions.completeStep(SessionStep.memorise));

    // Recite.
    await act(sessions.countRecitation);
    await killAndReopen(inputs);
    expect(sessions.session!.currentStep, SessionStep.recite);
    expect(sessions.session!.recitationCount, 1);
    final passage = sessions.session!.passage;
    await act(() => sessions.rateRecitation(SelfAssessment.strong));

    // Review.
    var cards = 0;
    var similar = 0;
    for (var answered = 0; sessions.session != null; answered++) {
      expect(sessions.session!.reviewIndex, answered);
      if (answered == 1 || answered == 2) await killAndReopen(inputs);
      expect(sessions.session!.reviewIndex, answered);
      switch (sessions.session!.currentReviewItem!) {
        case PageReview():
          await act(() => sessions.ratePage(SelfAssessment.strong));
        case CardReview(:final cardId):
          cards++;
          expect(sessions.currentCard!.id, cardId);
          await act(() => sessions.rateCard(FlashcardRating.ok));
        case SimilarVersesReview(:final verseKeys):
          similar++;
          expect(verseKeys, [similarTo, '25:1']);
          await act(
            () =>
                sessions.answerSimilarVerses(MutashabihatStatus.needsPractice),
          );
      }
    }
    expect(cards, greaterThan(0));
    expect(similar, 1);

    Future<void> expectDone() async {
      expect(sessions.session, isNull);
      expect(sessions.today!.status, TodayStatus.done);
      expect(
        {for (final row in sessions.today!.phases) row.phase: row.status},
        {
          SessionPhase.sabaq: TodayRowStatus.done,
          SessionPhase.sabqi: TodayRowStatus.done,
          SessionPhase.manzil: TodayRowStatus.done,
        },
      );
      // The plan is completed, so another tap starts nothing.
      await sessions.start();
      expect(sessions.session, isNull);
    }

    expect(sessions.lastFinished!.id, id);
    await expectDone();
    await killAndReopen(inputs);
    await expectDone();
    // Once each, however often the app was killed.
    expect((started, finished), (1, 1));

    // What the day left on the device.
    final record = (await db.getSessionHistory(_profileId)).single;
    expect(record.id, id);
    expect(record.sabaqCompleted, isTrue);
    expect(record.sabqiPages, [_sabqiPage]);
    expect(record.manzilPages, plan.manzilPages);
    expect(record.durationMinutes, greaterThan(0));
    expect(record.repCount, 4);

    final progress = await db.getAllPageProgress(_profileId);
    expect(progress[plan.sabaqPage]!.status, PageStatus.learning);
    expect(progress[plan.sabaqPage]!.lastVerseLearned, passage.last);
    expect(progress[_sabqiPage]!.status, PageStatus.reviewing);
    expect(progress[plan.manzilPages.first]!.reviewCount, 5);

    final streak = await db.getStreak(_profileId);
    expect(streak.totalActiveDays, 1);
    expect(streak.lastActiveDate, DateTime(now.year, now.month, now.day));
    expect(
      (await db.getAllMutashabihat()).single.userStatus,
      MutashabihatStatus.needsPractice,
    );

    // Waiting for the first sign-in, in shapes the server reads.
    final rows = await (await db.database).query('sync_outbox');
    expect(rows.map((row) => row['uid']), everyElement(isNull));
    final payloads = {
      for (final kind in {for (final row in rows) row['kind'] as String})
        kind: [
          for (final row in rows)
            if (row['kind'] == kind)
              jsonDecode(row['payload'] as String) as Map<String, dynamic>,
        ],
    };
    final fact = SessionFact.fromJson(payloads[SessionFact.kindValue]!.single);
    expect(fact.id, id);
    expect(fact.planId, plan.id);
    expect(fact.lastVerseLearned, passage.last);
    expect(
      payloads[ReviewFact.kindValue]!.map(ReviewFact.fromJson),
      hasLength(cards),
    );
  });

  test('a review asks only for verses that are learned', () async {
    final beginner = MemoryProfile(
      id: _profileId,
      name: 'Test',
      createdAt: DateTime(2026),
      startDate: DateTime(2026),
      startingPage: 582,
    );
    await db.createProfile(beginner);
    final l10n = lookupAppLocalizations(const Locale('en'));

    // The verses of An-Naba that the answers of a day's review hold.
    Future<List<int>> asked(DateTime day) async {
      final plan = PlanGenerator.generate(
        profile: beginner,
        progress: await db.getAllPageProgress(_profileId),
        rotationJuz: const [],
        now: day,
      );
      final session = await SessionBuilder(db).build(plan, now: day);
      final cards = {
        for (final card in await db.getAllFlashcards(_profileId)) card.id: card,
      };
      final sign = RegExp('\u06DD?([\u0660-\u0669]+)');
      return [
        for (final item in session.review)
          for (final match in sign.allMatches(
            ReviewQuestion.of(
              l10n,
              item,
              item is CardReview ? cards[item.cardId] : null,
            )!.answerText,
          ))
            int.parse(
              String.fromCharCodes(
                match[1]!.codeUnits.map((unit) => unit - 0x0660 + 0x30),
              ),
            ),
      ];
    }

    final firstDay = await asked(now);
    final learned = firstDay.length;
    expect(learned, inInclusiveRange(2, 20));
    expect(firstDay, everyElement(lessThanOrEqualTo(learned)));

    await db.savePageProgress(
      PageProgress(
        pageNumber: 582,
        profileId: _profileId,
        status: PageStatus.learning,
        lastReviewedAt: now.toUtc(),
        reviewCount: 1,
        lastVerseLearned: learned,
        totalVersesOnPage: versesOfPage(582).length,
      ),
    );
    // A card from the older app that asks for the verse after the last one.
    await db.saveFlashcard(
      CardGenerationService.buildCard(
        FlashcardType.nextVerse,
        profileId: _profileId,
        surah: 78,
        verse: learned,
      ),
    );
    final secondDay = await asked(now.add(const Duration(days: 1)));
    expect(secondDay, isNotEmpty);
    expect(secondDay, everyElement(lessThanOrEqualTo(learned)));
  });

  test('without a plan, Today offers the reading portion', () async {
    await db.createProfile(profile);
    await sessions.load(
      const TodayInputs(profileId: _profileId, lastReadPage: 50),
    );
    expect(sessions.today!.status, TodayStatus.noPlan);
    expect(sessions.today!.werd!.isSuggestion, isTrue);
    expect(sessions.today!.werd!.nextPage, 50);

    await sessions.start();
    expect(sessions.session, isNull);
  });

  test('a session left overnight counts for the day it was done', () async {
    final inputs = await preparePlan();
    await sessions.load(inputs);
    await sessions.start();
    await act(() => sessions.skipStep(SessionStep.understand));
    await act(sessions.countRepetition);
    await act(() => sessions.completeStep(SessionStep.memorise));
    final startedOn = SessionEngine.localDate(now);

    now = now.add(const Duration(days: 1));
    await killAndReopen(inputs);
    expect(sessions.session, isNull);
    expect(sessions.needsNewPlan, isTrue);
    expect(sessions.today!.status, isNot(TodayStatus.done));

    final rows = await (await db.database).query('sync_outbox');
    final fact = SessionFact.fromJson(
      jsonDecode(rows.single['payload'] as String) as Map<String, dynamic>,
    );
    expect(fact.date, startedOn);
    expect(fact.sabaq.completed, isTrue);
    expect(fact.sabqi.completed, isFalse);
  });

  test('a session ended before any work leaves no record', () async {
    final inputs = await preparePlan();
    await sessions.load(inputs);
    await sessions.start();
    await act(sessions.endSession);

    expect(sessions.session, isNull);
    expect(sessions.today!.status, TodayStatus.ready);
    expect(await db.getSessionHistory(_profileId), isEmpty);
    expect(await (await db.database).query('sync_outbox'), isEmpty);
    expect((started, finished), (1, 0));
  });

  test('erasing the device ends the running session for good', () async {
    final inputs = await preparePlan();
    await sessions.load(inputs);
    await sessions.start();
    final running = act(() => sessions.showVerse(1));
    await sessions.clear();
    await running;
    await db.eraseUserData();
    // The clock timer calls this, and it must not write the session back.
    await act(sessions.tick);
    await sessions.contentLoaded;

    expect(sessions.session, isNull);
    expect(sessions.today, isNull);
    expect(await (await db.database).query('daily_sessions'), isEmpty);
  });
}
