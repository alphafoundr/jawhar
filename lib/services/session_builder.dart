import 'package:hifz_core/hifz_core.dart';
import 'package:jawhar/services/card_generation_service.dart';
import 'package:jawhar/services/hifz_database_service.dart';
import 'package:jawhar/services/mushaf_text.dart';

/// The verses of a page of the reader's own mushaf, from the text bundled in
/// the app.
List<PageVerse> versesOfPage(int page) => [
  for (final key in MushafText.versesToLearn(page)) _pageVerse(key),
];

// U+06D2 is how the Warsh mushaf writes a final yeh.
final RegExp _arabicLetter = RegExp(
  '[\u0621-\u063A\u0641-\u064A\u0671\u06D2]',
);
final RegExp _space = RegExp(r'\s+');

PageVerse _pageVerse(String key) {
  final [surah, ayah] = key.split(':').map(int.parse).toList();
  final text = MushafText.verse(surah, ayah);
  return PageVerse(
    surah: surah,
    ayah: ayah,
    letters: _arabicLetter.allMatches(text).length,
    words: text.trim().split(_space).length,
  );
}

/// [card] under the key that its verse has in [versesOfPage]. The planner
/// finds cards by that key. This copy is never saved.
Flashcard _underShownKey(Flashcard card) {
  final key = MushafText.shownKey(card.verseKey);
  if (key == card.verseKey.split('-').first) return card;
  return Flashcard(
    id: card.id,
    type: card.type,
    profileId: card.profileId,
    verseKey: key,
    questionData: card.questionData,
    answerData: card.answerData,
    interval: card.interval,
    easeFactor: card.easeFactor,
    dueDate: card.dueDate,
    lastReviewedAt: card.lastReviewedAt,
    reviewCount: card.reviewCount,
  );
}

/// Gathers what the device knows about today's pages and starts a session
/// from it. Reads only SQLite and the bundled text.
class SessionBuilder {
  final HifzDatabaseService _db;

  SessionBuilder(this._db);

  Future<DailySession> build(DailyPlan plan, {required DateTime now}) async {
    final progress = await _db.getAllPageProgress(plan.profileId);
    final passage = PassagePlanner.passageFor(
      plan: plan,
      pageVerses: versesOfPage(plan.sabaqPage),
      progress: progress[plan.sabaqPage],
    );

    ReviewPage reviewPage(SessionPhase phase, int page) => ReviewPage(
      phase: phase,
      page: page,
      verses: versesOfPage(page),
      progress: progress[page],
    );
    // A page in both phases is reviewed once, as recent review.
    final sabqi = plan.isSabqiDone ? const <int>[] : plan.sabqiPages;
    final pages = [
      for (final page in sabqi) reviewPage(SessionPhase.sabqi, page),
      if (!plan.isManzilDone)
        for (final page in plan.manzilPages)
          if (!sabqi.contains(page)) reviewPage(SessionPhase.manzil, page),
    ];

    final cards = <StoredCard>[];
    for (final planned in ReviewPlanner.chooseCards(
      pages: pages,
      cards: [
        for (final card in await _db.getAllFlashcards(plan.profileId))
          if (CardGenerationService.isAnswerable(card)) _underShownKey(card),
      ],
      reviewMinutes: plan.sabqiTargetMinutes + plan.manzilTargetMinutes,
      now: now,
    )) {
      switch (planned) {
        case StoredCard():
          cards.add(planned);
        case NewCard(:final request):
          final card = CardGenerationService.buildCard(
            request.type,
            profileId: plan.profileId,
            surah: request.verse.surah,
            verse: request.verse.ayah,
          );
          await _db.saveFlashcard(card);
          cards.add(StoredCard(card, phase: request.phase, page: request.page));
      }
    }

    final similar = ReviewPlanner.similarVerses(
      groups: await _db.getAllMutashabihat(),
      todaysVerseKeys: {
        if (!plan.isSabaqDone)
          for (final key in passage.verseKeys) ...MushafText.meaningKeys(key),
        for (final page in pages)
          for (final verse in page.learned)
            ...MushafText.meaningKeys(verse.key),
      },
      exceptGroupIds: {
        for (final planned in cards)
          if (planned.card.type == FlashcardType.mutashabihatDuel)
            ?planned.card.questionData['groupId'] as String?,
      },
    );

    return SessionEngine.start(
      id: IdGenerator.uuidV4(),
      plan: plan,
      planRevision: await _db.getSessionCountForDate(plan.profileId, now),
      passage: passage,
      review: ReviewPlanner.queue(pages: pages, cards: cards, similar: similar),
      now: now,
    );
  }
}
