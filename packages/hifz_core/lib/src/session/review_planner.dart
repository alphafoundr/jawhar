/// Fills the review step: the pages to recite, the flashcards for them, and
/// similar verses to compare. The person never picks a card type.
library;

import 'dart:math' as math;

import '../models/flashcard_models.dart';
import '../models/hifz_models.dart';
import 'daily_session.dart';
import 'passage.dart';

/// A page the plan asks to review today.
final class ReviewPage {
  final SessionPhase phase;
  final int page;
  final PageProgress? progress;

  /// Every verse of the page, in order.
  final List<PageVerse> verses;

  const ReviewPage({
    required this.phase,
    required this.page,
    required this.verses,
    this.progress,
  });

  /// The verses memorised so far. A page with no stored progress is in the
  /// plan because the person said they know it, so it counts as whole.
  List<PageVerse> get learned =>
      progress == null || progress!.status == PageStatus.notStarted
      ? verses
      : verses.sublist(
          0,
          PassagePlanner.learnedVerses(progress, verses.length),
        );
}

/// A flashcard the engine wants and the card store does not have yet.
final class CardRequest {
  final FlashcardType type;
  final PageVerse verse;
  final int page;
  final SessionPhase phase;

  const CardRequest({
    required this.type,
    required this.verse,
    required this.page,
    required this.phase,
  });
}

/// One place in the queue: a stored card, or one to create first.
sealed class PlannedCard {
  SessionPhase get phase;
  int get page;
}

final class StoredCard implements PlannedCard {
  final Flashcard card;
  @override
  final SessionPhase phase;
  @override
  final int page;

  const StoredCard(this.card, {required this.phase, required this.page});
}

final class NewCard implements PlannedCard {
  final CardRequest request;

  const NewCard(this.request);

  @override
  SessionPhase get phase => request.phase;
  @override
  int get page => request.page;
}

final class ReviewPlanner {
  ReviewPlanner._();

  static const int maxCards = 12;
  static const int maxCardsPerPage = 3;
  static const int maxSimilarOffers = 2;

  /// Card types from the most help to the least, for each strength of the
  /// page. A page just learned gets the verse's own opening as a cue. A page
  /// held for long is asked without one.
  static const _fromMostHelp = [
    FlashcardType.verseCompletion,
    FlashcardType.nextVerse,
    FlashcardType.connectSequence,
    FlashcardType.previousVerse,
    FlashcardType.surahDetective,
  ];
  static const _forRecent = [
    FlashcardType.nextVerse,
    FlashcardType.connectSequence,
    FlashcardType.previousVerse,
    FlashcardType.verseCompletion,
    FlashcardType.surahDetective,
  ];
  static const _forSolid = [
    FlashcardType.previousVerse,
    FlashcardType.connectSequence,
    FlashcardType.surahDetective,
    FlashcardType.nextVerse,
    FlashcardType.verseCompletion,
  ];

  /// Below this ease a card was forgotten, or answered weakly twice.
  static const double _strugglingEase = 2.4;

  static List<FlashcardType> _preference(
    PageProgress? progress, {
    bool struggling = false,
  }) {
    if (struggling) return _fromMostHelp;
    return switch (progress?.status) {
      PageStatus.learning => _fromMostHelp,
      PageStatus.memorized => _forSolid,
      _ => _forRecent,
    };
  }

  /// The cards to answer today, page by page.
  ///
  /// [cards] are all of the person's cards, due or not. Each verse is asked
  /// at most once. A page that has no card at all gets a new one.
  static List<PlannedCard> chooseCards({
    required List<ReviewPage> pages,
    required List<Flashcard> cards,
    required int reviewMinutes,
    required DateTime now,
  }) {
    final byVerse = <String, List<Flashcard>>{};
    for (final card in cards) {
      byVerse.putIfAbsent(_firstVerse(card.verseKey), () => []).add(card);
    }

    final perPage = <List<PlannedCard>>[];
    for (final page in pages) {
      final learned = page.learned;
      final due = <Flashcard>[];
      var hasCards = false;
      for (final verse in learned) {
        final stored = byVerse[verse.key] ?? const <Flashcard>[];
        hasCards = hasCards || stored.isNotEmpty;
        final dueHere = stored.where((c) => !c.dueDate.isAfter(now)).toList();
        if (dueHere.isNotEmpty) due.add(_pickType(dueHere, page.progress));
      }
      due.sort((a, b) {
        final byDate = a.dueDate.compareTo(b.dueDate);
        return byDate != 0 ? byDate : a.id.compareTo(b.id);
      });
      final chosen = <PlannedCard>[
        for (final card in due.take(maxCardsPerPage))
          StoredCard(card, phase: page.phase, page: page.page),
      ];
      if (!hasCards) {
        final request = _newCard(page, learned, now);
        if (request != null) chosen.add(NewCard(request));
      }
      perPage.add(chosen);
    }

    // One card a page, then a second, so a tight day still touches each page.
    final budget = math.min(maxCards, math.max(2, reviewMinutes));
    final keep = List.filled(perPage.length, 0);
    var left = budget;
    for (var round = 0; round < maxCardsPerPage; round++) {
      for (var i = 0; i < perPage.length && left > 0; i++) {
        if (perPage[i].length > round) {
          keep[i]++;
          left--;
        }
      }
    }
    return [
      for (var i = 0; i < perPage.length; i++) ...perPage[i].take(keep[i]),
    ];
  }

  /// A sequence card covers `2:1-3` and belongs to its first verse.
  static String _firstVerse(String verseKey) => verseKey.split('-').first;

  static Flashcard _pickType(List<Flashcard> due, PageProgress? progress) {
    // Verses the person confuses come first.
    for (final card in due) {
      if (card.type == FlashcardType.mutashabihatDuel) return card;
    }
    final order = _preference(
      progress,
      struggling: due.any((c) => c.easeFactor < _strugglingEase),
    );
    return due.reduce(
      (a, b) => order.indexOf(b.type) < order.indexOf(a.type) ? b : a,
    );
  }

  /// A first card for [page]. The verse changes from day to day.
  static CardRequest? _newCard(
    ReviewPage page,
    List<PageVerse> learned,
    DateTime now,
  ) {
    if (learned.isEmpty) return null;
    final day = DateTime.utc(now.year, now.month, now.day);
    final index =
        day.difference(DateTime.utc(2024)).inDays % learned.length;
    final verse = learned[index];
    bool isNeighbour(int i) =>
        i >= 0 && i < learned.length && learned[i].surah == verse.surah;
    final type = _preference(page.progress).firstWhere(
      (type) => switch (type) {
        FlashcardType.nextVerse => isNeighbour(index + 1),
        FlashcardType.previousVerse => isNeighbour(index - 1),
        FlashcardType.verseCompletion => verse.words >= 5,
        FlashcardType.surahDetective => true,
        // These need more than one verse's text.
        FlashcardType.connectSequence ||
        FlashcardType.mutashabihatDuel => false,
      },
    );
    return CardRequest(
      type: type,
      verse: verse,
      page: page.page,
      phase: page.phase,
    );
  }

  /// Similar verses to offer: groups that touch one of [todaysVerseKeys] and
  /// are not mastered. Those marked for practice come first.
  static List<SimilarVersesReview> similarVerses({
    required List<MutashabihatGroup> groups,
    required Set<String> todaysVerseKeys,
    Set<String> exceptGroupIds = const {},
  }) {
    final offers = <(MutashabihatGroup, List<String>)>[];
    for (final group in groups) {
      if (group.userStatus == MutashabihatStatus.mastered ||
          exceptGroupIds.contains(group.groupId)) {
        continue;
      }
      final keys = {
        group.sourceVerseKey,
        for (final verse in group.similarVerses) verse.verseKey,
      }.toList();
      final mine = keys.indexWhere(todaysVerseKeys.contains);
      if (mine < 0 || keys.length < 2) continue;
      final own = keys.removeAt(mine);
      offers.add((group, [own, ...keys]));
    }
    int rank((MutashabihatGroup, List<String>) offer) =>
        offer.$1.userStatus == MutashabihatStatus.needsPractice ? 0 : 1;
    offers.sort((a, b) {
      final byRank = rank(a).compareTo(rank(b));
      return byRank != 0 ? byRank : a.$1.groupId.compareTo(b.$1.groupId);
    });
    return [
      for (final (group, keys) in offers.take(maxSimilarOffers))
        SimilarVersesReview(groupId: group.groupId, verseKeys: keys),
    ];
  }

  /// The review queue: each page, then its cards, then the similar verses.
  /// [cards] are the stored cards of [chooseCards], with the new ones created.
  static List<ReviewItem> queue({
    required List<ReviewPage> pages,
    required List<StoredCard> cards,
    required List<SimilarVersesReview> similar,
  }) => [
    for (final page in pages) ...[
      PageReview(
        phase: page.phase,
        page: page.page,
        verseCount: page.learned.length,
        countsForProgress: !PassagePlanner.isPartlyLearned(page.progress),
      ),
      for (final planned in cards)
        if (planned.page == page.page && planned.phase == page.phase)
          CardReview(
            phase: planned.phase,
            page: planned.page,
            cardId: planned.card.id,
            type: planned.card.type,
          ),
    ],
    ...similar,
  ];
}
