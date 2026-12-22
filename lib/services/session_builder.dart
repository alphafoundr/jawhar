import 'package:hifz_core/hifz_core.dart';
import 'package:quran/quran.dart' as quran;
import 'package:jawhar/services/card_generation_service.dart';
import 'package:jawhar/services/hifz_database_service.dart';

/// The verses of a mushaf page, from the text bundled in the app.
List<PageVerse> versesOfPage(int page) => [
  for (final part in quran.getPageData(page))
    for (var ayah = part['start'] as int; ayah <= (part['end'] as int); ayah++)
      _pageVerse(part['surah'] as int, ayah),
];

final RegExp _arabicLetter = RegExp('[\u0621-\u063A\u0641-\u064A\u0671]');
final RegExp _space = RegExp(r'\s+');

PageVerse _pageVerse(int surah, int ayah) {
  final text = quran.getVerse(surah, ayah);
  return PageVerse(
    surah: surah,
    ayah: ayah,
    letters: _arabicLetter.allMatches(text).length,
    words: text.trim().split(_space).length,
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
      cards: await _db.getAllFlashcards(plan.profileId),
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
            page: request.page,
          );
          await _db.saveFlashcard(card);
          cards.add(
            StoredCard(card, phase: request.phase, page: request.page),
          );
      }
    }

    final similar = ReviewPlanner.similarVerses(
      groups: await _db.getAllMutashabihat(),
      todaysVerseKeys: {
        if (!plan.isSabaqDone) ...passage.verseKeys,
        for (final page in pages)
          for (final verse in page.learned) verse.key,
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
