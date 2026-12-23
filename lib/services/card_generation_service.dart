import 'dart:math';
import 'package:quran/quran.dart' as quran;
import 'package:jawhar/models/flashcard_models.dart';
import 'package:jawhar/models/hifz_models.dart';
import 'package:jawhar/services/hifz_database_service.dart';
import 'package:jawhar/services/mushaf_text.dart';
import 'package:jawhar/utils/app_logger.dart';

/// Generates flashcards from memorized content.
/// Creates verse-specific cards using the quran package for offline text.
class CardGenerationService {
  final HifzDatabaseService _db;

  CardGenerationService(this._db);

  /// Max cards to keep in the due queue at any time.
  static const int _maxDueCards = 30;

  /// Generate new flashcards for a profile based on their progress.
  /// Skips generation if enough due cards already exist.
  Future<int> generateCards(String profileId) async {
    // Check if there are already enough due cards (use stats count, not limited query)
    final stats = await _db.getFlashcardStats(profileId);
    final dueCount = (stats['due'] as num?)?.toInt() ?? 0;
    if (dueCount >= _maxDueCards) {
      AppLogger.info(
        'CardGen',
        '[Flashcard Gen] Already $dueCount due cards — skipping generation',
      );
      return 0;
    }

    final progress = await _db.getAllPageProgress(profileId);
    AppLogger.info(
      'CardGen',
      '[Flashcard Gen] Profile: $profileId, progress: ${progress.length} pages',
    );
    if (progress.isEmpty) return 0;

    // Collect all verses from eligible pages
    final verses = <_VerseRef>[];
    final seen = <String>{};
    for (final entry in progress.entries) {
      final status = entry.value.status;
      if (status == PageStatus.learning ||
          status == PageStatus.memorized ||
          status == PageStatus.reviewing) {
        for (final key in MushafText.keysOnPage(entry.key)) {
          // A few Warsh verses run over two pages.
          if (!seen.add(key)) continue;
          final [surah, ayah] = key.split(':').map(int.parse).toList();
          verses.add(_VerseRef(surah, ayah));
        }
      }
    }

    AppLogger.info(
      'CardGen',
      '[Flashcard Gen] Total eligible verses: ${verses.length}',
    );
    if (verses.isEmpty) return 0;

    final random = Random();
    final budget = _maxDueCards - dueCount;

    // Split budget across 6 types
    final perType = (budget / 6).ceil();
    final nvBudget = perType;
    final sdBudget = perType;
    final vcBudget = perType;
    final pvBudget = perType;
    final csBudget = perType;
    final mdBudget =
        (budget - nvBudget - sdBudget - vcBudget - pvBudget - csBudget).clamp(
          0,
          budget,
        );

    final createdCards = <Flashcard>[];

    createdCards.addAll(
      await _generateNextVerseCards(profileId, verses, random, max: nvBudget),
    );
    createdCards.addAll(
      await _generateSurahDetectiveCards(
        profileId,
        verses,
        random,
        max: sdBudget,
      ),
    );
    createdCards.addAll(
      await _generateVerseCompletionCards(
        profileId,
        verses,
        random,
        max: vcBudget,
      ),
    );
    createdCards.addAll(
      await _generatePreviousVerseCards(
        profileId,
        verses,
        random,
        max: pvBudget,
      ),
    );
    createdCards.addAll(
      await _generateConnectSequenceCards(
        profileId,
        verses,
        random,
        max: csBudget,
      ),
    );
    createdCards.addAll(
      await _generateMutashabihatDuelCards(profileId, max: mdBudget),
    );

    for (final card in createdCards) {
      await _db.saveFlashcard(card);
    }

    AppLogger.info(
      'CardGen',
      '[Flashcard Gen] Total created: ${createdCards.length} new flashcards',
    );
    return createdCards.length;
  }

  /// Builds the card that asks [type] about one verse, with the text and the
  /// page of the reader's own mushaf. The id is the same every time, so a
  /// verse never gets two cards of one type.
  static Flashcard buildCard(
    FlashcardType type, {
    required String profileId,
    required int surah,
    required int verse,
  }) {
    final verseText = MushafText.verse(surah, verse);
    final page = MushafText.pageOf(surah, verse);
    final surahName = quran.getSurahNameArabic(surah);
    final place = {'surah': surah, 'verse': verse};
    final String code;
    final Map<String, dynamic> question;
    final Map<String, dynamic> answer;

    switch (type) {
      case FlashcardType.nextVerse:
      case FlashcardType.previousVerse:
        final isNext = type == FlashcardType.nextVerse;
        final other = MushafText.neighbour(surah, verse, isNext ? 1 : -1);
        if (other == null) {
          throw ArgumentError.value(verse, 'verse', 'has no such neighbour');
        }
        code = isNext ? 'nv' : 'pv';
        question = {
          'instruction': isNext ? 'ما الآية التالية؟' : 'ما الآية السابقة؟',
          'verseText': verseText,
          ...place,
          'surahName': surahName,
          'page': page,
        };
        answer = {
          'verseText': MushafText.verse(surah, other),
          'surah': surah,
          'verse': other,
          'surahName': surahName,
        };
      case FlashcardType.surahDetective:
        code = 'sd';
        question = {
          'instruction': 'من أي سورة هذه الآية؟',
          'verseText': verseText,
          ...place,
          'page': page,
        };
        answer = {
          ...place,
          'surahName': surahName,
          'surahNameEn': quran.getSurahNameEnglish(surah),
          'surahNumber': surah,
        };
      case FlashcardType.verseCompletion:
        code = 'vc';
        question = {
          'instruction': 'أكمل الآية',
          'blankedText': blankEnding(verseText),
          ...place,
          'surahName': surahName,
          'page': page,
        };
        answer = {'verseText': verseText, ...place, 'surahName': surahName};
      case FlashcardType.connectSequence:
      case FlashcardType.mutashabihatDuel:
        throw ArgumentError.value(type, 'type', 'needs more than one verse');
    }

    return Flashcard(
      id: '${profileId}_${code}_${surah}_$verse',
      type: type,
      profileId: profileId,
      verseKey: '$surah:$verse',
      questionData: question,
      answerData: answer,
      dueDate: DateTime.now(),
    );
  }

  /// A stored card with the text and page of the mushaf the reader uses now.
  /// The card may be older than their choice. Nothing is saved.
  static Flashcard forReader(Flashcard card) {
    final question = {...card.questionData};
    final answer = {...card.answerData};
    switch (card.type) {
      case FlashcardType.nextVerse:
      case FlashcardType.previousVerse:
      case FlashcardType.surahDetective:
      case FlashcardType.verseCompletion:
        // A damaged key names no verse. The card then stays as stored.
        if (MushafText.pageOfKey(card.verseKey) == null) return card;
        final [surah, verse] = card.verseKey.split(':').map(int.parse).toList();
        final step = switch (card.type) {
          FlashcardType.nextVerse => 1,
          FlashcardType.previousVerse => -1,
          _ => 0,
        };
        if (step != 0 && MushafText.neighbour(surah, verse, step) == null) {
          return card;
        }
        final fresh = buildCard(
          card.type,
          profileId: card.profileId,
          surah: surah,
          verse: verse,
        );
        question.addAll(fresh.questionData);
        answer.addAll(fresh.answerData);
      case FlashcardType.connectSequence:
        final verses = [
          for (final v in question['verses'] as List? ?? const [])
            {
              ...v as Map<String, dynamic>,
              'text': MushafText.verseOrEmpty(
                v['surah'] as int?,
                v['verse'] as int?,
              ),
            },
        ];
        question['verses'] = verses;
        question['page'] =
            MushafText.pageOfKey(card.verseKey.split('-').first) ??
            question['page'];
        answer['verses'] = verses;
      case FlashcardType.mutashabihatDuel:
        question['sourceText'] = MushafText.verseByKey(
          '${question['sourceVerseKey']}',
        );
        question['similarText'] = MushafText.verseByKey(
          '${question['similarVerseKey']}',
        );
    }
    return Flashcard(
      id: card.id,
      type: card.type,
      profileId: card.profileId,
      verseKey: card.verseKey,
      questionData: question,
      answerData: answer,
      interval: card.interval,
      easeFactor: card.easeFactor,
      dueDate: card.dueDate,
      lastReviewedAt: card.lastReviewedAt,
      reviewCount: card.reviewCount,
    );
  }

  /// Next Verse: show a verse, ask what comes after it.
  Future<List<Flashcard>> _generateNextVerseCards(
    String profileId,
    List<_VerseRef> verses,
    Random random, {
    int max = 10,
    bool isSandbox = false,
  }) async {
    if (max <= 0) return [];
    final created = <Flashcard>[];
    // Pick up to max random verses (not the last verse of a surah)
    final eligible = verses
        .where(
          (v) =>
              v.verse < quran.getVerseCount(v.surah) &&
              !MushafText.overlap(v.surah, v.verse, v.verse + 1),
        )
        .toList();
    if (eligible.isEmpty) return [];

    eligible.shuffle(random);
    final sampleSize = min(max, eligible.length);

    for (int i = 0; i < sampleSize; i++) {
      final v = eligible[i];
      final verseKey = '${v.surah}:${v.verse}';

      if (!isSandbox) {
        final exists = await _db.flashcardExists(
          profileId,
          verseKey,
          FlashcardType.nextVerse,
        );
        if (exists) continue;
      }

      final card = buildCard(
        FlashcardType.nextVerse,
        profileId: profileId,
        surah: v.surah,
        verse: v.verse,
      );

      created.add(card);
      if (created.length >= max) break;
    }
    return created;
  }

  /// Surah Detective: show a verse, ask which surah it's from.
  Future<List<Flashcard>> _generateSurahDetectiveCards(
    String profileId,
    List<_VerseRef> verses,
    Random random, {
    int max = 8,
    bool isSandbox = false,
  }) async {
    if (max <= 0) return [];
    final created = <Flashcard>[];
    final shuffled = List.of(verses)..shuffle(random);
    final sampleSize = min(max, shuffled.length);

    for (int i = 0; i < sampleSize; i++) {
      final v = shuffled[i];
      final verseKey = '${v.surah}:${v.verse}';

      if (!isSandbox) {
        final exists = await _db.flashcardExists(
          profileId,
          verseKey,
          FlashcardType.surahDetective,
        );
        if (exists) continue;
      }

      final card = buildCard(
        FlashcardType.surahDetective,
        profileId: profileId,
        surah: v.surah,
        verse: v.verse,
      );

      created.add(card);
      if (created.length >= max) break;
    }
    return created;
  }

  /// Mutashabihat Duel: from imported mutashabihat dataset.
  Future<List<Flashcard>> _generateMutashabihatDuelCards(
    String profileId, {
    int max = 5,
    bool isSandbox = false,
  }) async {
    if (max <= 0) return [];
    final created = <Flashcard>[];

    // In sandbox, we don't care about needsPractice status
    final groups = isSandbox
        ? await _db.getAllMutashabihat()
        : await _db.getMutashabihatByStatus(MutashabihatStatus.needsPractice);

    if (isSandbox) groups.shuffle(Random());

    for (final group in groups) {
      if (group.similarVerses.isEmpty) continue;

      final verseKey = group.sourceVerseKey;

      if (!isSandbox) {
        final exists = await _db.flashcardExists(
          profileId,
          verseKey,
          FlashcardType.mutashabihatDuel,
        );
        if (exists) continue;
      }

      // Parse verse keys to get actual text
      final sourceparts = group.sourceVerseKey.split(':');
      String sourceText = '';
      String similarText = '';
      try {
        final sSurah = int.parse(sourceparts[0]);
        final sVerse = int.parse(sourceparts[1]);
        sourceText = MushafText.verse(sSurah, sVerse);
        final simParts = group.similarVerses.first.verseKey.split(':');
        final simSurah = int.parse(simParts[0]);
        final simVerse = int.parse(simParts[1]);
        similarText = MushafText.verse(simSurah, simVerse);
      } catch (e) {
        AppLogger.info(
          'CardGen',
          '[Flashcard Gen] Failed to parse mutashabihat verse: $e',
        );
        continue;
      }

      final card = Flashcard(
        id: '${profileId}_md_${group.groupId}',
        type: FlashcardType.mutashabihatDuel,
        profileId: profileId,
        verseKey: verseKey,
        questionData: {
          'groupId': group.groupId,
          'sourceVerseKey': group.sourceVerseKey,
          'similarVerseKey': group.similarVerses.first.verseKey,
          'instruction': 'أي الآيتين من السورة الصحيحة؟',
          'sourceText': sourceText,
          'similarText': similarText,
        },
        answerData: {
          'correctVerseKey': group.sourceVerseKey,
          'groupId': group.groupId,
        },
        dueDate: DateTime.now(),
      );

      created.add(card);

      if (created.length >= max) break;
    }
    return created;
  }

  /// Verse Completion: show partial verse with blanked words, ask user to recall.
  Future<List<Flashcard>> _generateVerseCompletionCards(
    String profileId,
    List<_VerseRef> verses,
    Random random, {
    int max = 6,
    bool isSandbox = false,
  }) async {
    if (max <= 0) return [];
    final created = <Flashcard>[];
    // Need verses with at least 5 words to blank meaningfully
    final eligible = verses.where((v) {
      final text = MushafText.verse(v.surah, v.verse);
      return text.split(' ').length >= 5;
    }).toList();
    if (eligible.isEmpty) return [];

    eligible.shuffle(random);
    final sampleSize = min(max, eligible.length);

    for (int i = 0; i < sampleSize; i++) {
      final v = eligible[i];
      final verseKey = '${v.surah}:${v.verse}';

      if (!isSandbox) {
        final exists = await _db.flashcardExists(
          profileId,
          verseKey,
          FlashcardType.verseCompletion,
        );
        if (exists) continue;
      }

      final card = buildCard(
        FlashcardType.verseCompletion,
        profileId: profileId,
        surah: v.surah,
        verse: v.verse,
      );

      created.add(card);
      if (created.length >= max) break;
    }
    return created;
  }

  /// The verse with about its last third of words replaced by blanks.
  static String blankEnding(String fullText) {
    final words = fullText.split(' ');
    if (words.length < 3) return fullText;
    final visibleCount = (words.length * 0.7).round().clamp(
      2,
      words.length - 1,
    );
    final visibleText = words.sublist(0, visibleCount).join(' ');
    return '$visibleText ${'___ ' * (words.length - visibleCount)}'.trim();
  }

  /// Whether a card shows the reader two different texts. In Warsh, a "next
  /// verse" card made in Hafs can have the same verse on both sides.
  static bool isAnswerable(Flashcard card) {
    if (!MushafText.isWarsh) return true;
    final surah = int.tryParse('${card.questionData['surah']}');
    if (surah == null) return true;
    final List<int?> ayahs;
    switch (card.type) {
      case FlashcardType.nextVerse:
      case FlashcardType.previousVerse:
        ayahs = [
          int.tryParse('${card.questionData['verse']}'),
          int.tryParse('${card.answerData['verse']}'),
        ];
      case FlashcardType.connectSequence:
        ayahs = [
          for (final v in card.questionData['verses'] as List? ?? const [])
            int.tryParse('${(v as Map)['verse']}'),
        ];
      case FlashcardType.surahDetective:
      case FlashcardType.verseCompletion:
      case FlashcardType.mutashabihatDuel:
        return true;
    }
    final known = ayahs.nonNulls.toList();
    for (var i = 0; i + 1 < known.length; i++) {
      if (MushafText.overlap(surah, known[i], known[i + 1])) return false;
    }
    return true;
  }

  static bool _joined(_VerseRef a, _VerseRef b) =>
      MushafText.overlap(a.surah, a.verse, b.verse);

  /// Previous Verse: show a verse, ask what came before it.
  Future<List<Flashcard>> _generatePreviousVerseCards(
    String profileId,
    List<_VerseRef> verses,
    Random random, {
    int max = 6,
    bool isSandbox = false,
  }) async {
    if (max <= 0) return [];
    final created = <Flashcard>[];
    // Must not be the first verse of a surah
    final eligible = verses
        .where(
          (v) =>
              v.verse > 1 && !MushafText.overlap(v.surah, v.verse, v.verse - 1),
        )
        .toList();
    if (eligible.isEmpty) return [];

    eligible.shuffle(random);
    final sampleSize = min(max, eligible.length);

    for (int i = 0; i < sampleSize; i++) {
      final v = eligible[i];
      final verseKey = '${v.surah}:${v.verse}';

      if (!isSandbox) {
        final exists = await _db.flashcardExists(
          profileId,
          verseKey,
          FlashcardType.previousVerse,
        );
        if (exists) continue;
      }

      final card = buildCard(
        FlashcardType.previousVerse,
        profileId: profileId,
        surah: v.surah,
        verse: v.verse,
      );

      created.add(card);
      if (created.length >= max) break;
    }
    return created;
  }

  /// Connect Sequence: scramble 3 consecutive verses, user reorders.
  Future<List<Flashcard>> _generateConnectSequenceCards(
    String profileId,
    List<_VerseRef> verses,
    Random random, {
    int max = 4,
    bool isSandbox = false,
  }) async {
    if (max <= 0) return [];
    final created = <Flashcard>[];

    // Group verses by surah so we can pick consecutive sequences
    final bySurah = <int, List<_VerseRef>>{};
    for (final v in verses) {
      bySurah.putIfAbsent(v.surah, () => []).add(v);
    }

    // Find surahs with at least 3 consecutive memorized verses
    final candidates = <List<_VerseRef>>[];
    for (final entry in bySurah.entries) {
      final sorted = List<_VerseRef>.from(entry.value)
        ..sort((a, b) => a.verse.compareTo(b.verse));
      for (int i = 0; i < sorted.length - 2; i++) {
        if (sorted[i].verse + 1 == sorted[i + 1].verse &&
            sorted[i + 1].verse + 1 == sorted[i + 2].verse &&
            !_joined(sorted[i], sorted[i + 1]) &&
            !_joined(sorted[i + 1], sorted[i + 2])) {
          candidates.add([sorted[i], sorted[i + 1], sorted[i + 2]]);
        }
      }
    }

    if (candidates.isEmpty) return [];
    candidates.shuffle(random);

    for (final seq in candidates) {
      if (created.length >= max) break;
      final anchorKey = '${seq[0].surah}:${seq[0].verse}-${seq[2].verse}';

      if (!isSandbox) {
        final exists = await _db.flashcardExists(
          profileId,
          anchorKey,
          FlashcardType.connectSequence,
        );
        if (exists) continue;
      }

      final surahName = quran.getSurahNameArabic(seq[0].surah);
      // Build verse data in correct order
      final correctOrder = seq
          .map(
            (v) => {
              'surah': v.surah,
              'verse': v.verse,
              'text': MushafText.verse(v.surah, v.verse),
            },
          )
          .toList();

      // Create a shuffled index order
      final indices = [0, 1, 2];
      indices.shuffle(random);

      final card = Flashcard(
        id: '${profileId}_cs_${seq[0].surah}_${seq[0].verse}',
        type: FlashcardType.connectSequence,
        profileId: profileId,
        verseKey: anchorKey,
        questionData: {
          'instruction':
              '\u0631\u062a\u0628 \u0627\u0644\u0622\u064a\u0627\u062a',
          'surahName': surahName,
          'surah': seq[0].surah,
          'page': MushafText.pageOf(seq[0].surah, seq[0].verse),
          'shuffledIndices': indices,
          'verses': correctOrder,
        },
        answerData: {
          'correctOrder': [0, 1, 2],
          'verses': correctOrder,
        },
        dueDate: DateTime.now(),
      );

      created.add(card);
    }
    return created;
  }

  /// Generate playful sandbox cards (no DB saves, random Amma verses).
  Future<List<Flashcard>> generatePlayfulCards(
    String profileId,
    FlashcardType? type, {
    int count = 10,
  }) async {
    final verses = <_VerseRef>[];
    for (int surah = 78; surah <= 114; surah++) {
      final verseCount = quran.getVerseCount(surah);
      for (int v = 1; v <= verseCount; v++) {
        verses.add(_VerseRef(surah, v));
      }
    }

    final random = Random();
    final cards = <Flashcard>[];

    if (type == null) {
      // Mixed
      cards.addAll(
        await _generateNextVerseCards(
          profileId,
          verses,
          random,
          max: 2,
          isSandbox: true,
        ),
      );
      cards.addAll(
        await _generateSurahDetectiveCards(
          profileId,
          verses,
          random,
          max: 2,
          isSandbox: true,
        ),
      );
      cards.addAll(
        await _generateVerseCompletionCards(
          profileId,
          verses,
          random,
          max: 2,
          isSandbox: true,
        ),
      );
      cards.addAll(
        await _generatePreviousVerseCards(
          profileId,
          verses,
          random,
          max: 2,
          isSandbox: true,
        ),
      );
      cards.addAll(
        await _generateConnectSequenceCards(
          profileId,
          verses,
          random,
          max: 1,
          isSandbox: true,
        ),
      );
      cards.addAll(
        await _generateMutashabihatDuelCards(
          profileId,
          max: 1,
          isSandbox: true,
        ),
      );
    } else {
      switch (type) {
        case FlashcardType.nextVerse:
          cards.addAll(
            await _generateNextVerseCards(
              profileId,
              verses,
              random,
              max: count,
              isSandbox: true,
            ),
          );
          break;
        case FlashcardType.surahDetective:
          cards.addAll(
            await _generateSurahDetectiveCards(
              profileId,
              verses,
              random,
              max: count,
              isSandbox: true,
            ),
          );
          break;
        case FlashcardType.mutashabihatDuel:
          cards.addAll(
            await _generateMutashabihatDuelCards(
              profileId,
              max: count,
              isSandbox: true,
            ),
          );
          break;
        case FlashcardType.verseCompletion:
          cards.addAll(
            await _generateVerseCompletionCards(
              profileId,
              verses,
              random,
              max: count,
              isSandbox: true,
            ),
          );
          break;
        case FlashcardType.previousVerse:
          cards.addAll(
            await _generatePreviousVerseCards(
              profileId,
              verses,
              random,
              max: count,
              isSandbox: true,
            ),
          );
          break;
        case FlashcardType.connectSequence:
          cards.addAll(
            await _generateConnectSequenceCards(
              profileId,
              verses,
              random,
              max: count,
              isSandbox: true,
            ),
          );
          break;
      }
    }

    cards.shuffle(random);
    return cards.take(count).toList();
  }
}

class _VerseRef {
  final int surah;
  final int verse;
  const _VerseRef(this.surah, this.verse);
}
