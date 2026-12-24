import 'package:hifz_core/hifz_core.dart';
import 'package:jawhar/l10n/app_localizations.dart';
import 'package:jawhar/models/today_path.dart';
import 'package:jawhar/services/card_generation_service.dart';
import 'package:jawhar/services/mushaf_text.dart';
import 'package:jawhar/theme/jawhar_tokens.g.dart';
import 'package:jawhar/utils/jawhar_number.dart';
import 'package:jawhar/utils/verse_ref_formatter.dart';
import 'package:jawhar/widgets/directional_icon.dart';
import 'package:jawhar/widgets/jawhar/jawhar_label.dart';
import 'package:jawhar/widgets/jawhar/quran_text.dart';
import 'package:jawhar/widgets/jawhar/session_words.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// What one review card asks, and its answer.
class ReviewQuestion {
  final ReviewKind kind;

  /// Asks for the verse before in place of the one after.
  final bool isPrevious;

  /// Quran text to recite from or to recognise.
  final String prompt;
  final String question;

  /// Where the prompt stands, when that does not give the answer away.
  final String? place;

  /// Quran text, then names of verses. One of them may be empty.
  final String answerText;
  final String answerName;

  /// The other verse of a pair, with its own name.
  final ({String text, String name})? other;

  const ReviewQuestion._({
    required this.kind,
    required this.prompt,
    required this.question,
    this.isPrevious = false,
    this.place,
    this.answerText = '',
    this.answerName = '',
    this.other,
  });

  /// Null when the card no longer names a verse. The session passes over it.
  static ReviewQuestion? of(
    AppLocalizations l10n,
    ReviewItem item,
    Flashcard? card,
  ) => switch (item) {
    PageReview() => _page(l10n, item),
    SimilarVersesReview(:final verseKeys) => _similar(l10n, verseKeys),
    CardReview() => card == null ? null : _card(l10n, card),
  };

  static bool _isVerse(String key) => MushafText.pageOfKey(key) != null;

  static ReviewQuestion? _page(AppLocalizations l10n, PageReview item) {
    final kind = ReviewKind.of(item);
    final isWhole = kind == ReviewKind.wholePage;
    var keys = MushafText.versesToLearn(item.page);
    if (!isWhole) keys = keys.take(item.verseCount).toList();
    if (keys.isEmpty) return null;
    final (surah, _) = VerseRefFormatter.parse(keys.first);
    // Each surah on the page starts on its own line.
    final bySurah = <int, List<String>>{};
    for (final key in keys) {
      bySurah
          .putIfAbsent(VerseRefFormatter.parse(key).$1, () => [])
          .add(QuranText.ofVerse(key));
    }
    return ReviewQuestion._(
      kind: kind,
      prompt: '${QuranText.opening(keys.first)} …',
      question: isWhole ? l10n.askWholePage : l10n.askPartOfPage,
      place: isWhole
          ? l10n.todayJoin(
              VerseRefFormatter.shortSurahName(l10n, surah),
              l10n.pageNumber(jawharNumber(l10n, item.page)),
            )
          : VerseRefFormatter.title(l10n, keys),
      answerText: bySurah.values.map((verses) => verses.join(' ')).join('\n'),
    );
  }

  static ReviewQuestion? _similar(AppLocalizations l10n, List<String> keys) {
    final known = keys.where(_isVerse).toList();
    if (known.length < 2) return null;
    final [shown, other, ...] = known;
    final pair = [shown, other]..sort(_byPlace);
    final (surah, _) = VerseRefFormatter.parse(shown);
    final isOneSurah = surah == VerseRefFormatter.parse(other).$1;
    final numbers = [
      for (final key in pair) VerseRefFormatter.passageNumbers(l10n, [key])!.$2,
    ];
    final names = [
      for (final key in pair) VerseRefFormatter.short(l10n, [key]),
    ];
    return ReviewQuestion._(
      kind: ReviewKind.similarVerses,
      prompt: QuranText.ofVerse(shown, signed: false),
      question: isOneSurah
          ? l10n.askWhichVerse(numbers.first, numbers.last)
          : l10n.askWhichPlace(names.first, names.last),
      place: isOneSurah ? VerseRefFormatter.shortSurahName(l10n, surah) : null,
      answerName: VerseRefFormatter.reference(l10n, shown),
      other: (
        text: QuranText.ofVerse(other),
        name: VerseRefFormatter.reference(l10n, other),
      ),
    );
  }

  static int _byPlace(String a, String b) {
    final (surahA, verseA) = VerseRefFormatter.parse(a);
    final (surahB, verseB) = VerseRefFormatter.parse(b);
    return surahA != surahB ? surahA - surahB : verseA - verseB;
  }

  static ReviewQuestion? _next(AppLocalizations l10n, int surah, int ayah) {
    final after = MushafText.neighbour(surah, ayah, 1);
    if (after == null) return null;
    return ReviewQuestion._(
      kind: ReviewKind.nextVerse,
      prompt: MushafText.signedVerse(surah, ayah),
      question: l10n.askNextVerse,
      // verse-key: the formatter turns it into a name.
      place: VerseRefFormatter.reference(l10n, '$surah:$ayah'),
      answerText: MushafText.signedVerse(surah, after),
    );
  }

  static ReviewQuestion? _card(AppLocalizations l10n, Flashcard card) {
    if (card.type == FlashcardType.mutashabihatDuel) {
      return _similar(l10n, [
        '${card.questionData['sourceVerseKey']}',
        '${card.questionData['similarVerseKey']}',
      ]);
    }
    // A sequence such as "2:2-4" starts at its first verse.
    final key = card.verseKey.split('-').first;
    if (!_isVerse(key)) return null;
    final (surah, ayah) = VerseRefFormatter.parse(key);
    final place = VerseRefFormatter.reference(l10n, key);
    String verse(int number) => MushafText.signedVerse(surah, number);
    int? next(int number) => MushafText.neighbour(surah, number, 1);

    switch (card.type) {
      case FlashcardType.nextVerse:
        return _next(l10n, surah, ayah);
      case FlashcardType.previousVerse:
        final before = MushafText.neighbour(surah, ayah, -1);
        if (before == null) return null;
        return ReviewQuestion._(
          kind: ReviewKind.nextVerse,
          isPrevious: true,
          prompt: verse(ayah),
          question: l10n.askPreviousVerse,
          place: place,
          answerText: verse(before),
        );
      case FlashcardType.connectSequence:
        final second = next(ayah);
        final third = second == null ? null : next(second);
        if (second == null || third == null) return null;
        return ReviewQuestion._(
          kind: ReviewKind.nextVerse,
          prompt: verse(ayah),
          question: l10n.askNextTwoVerses,
          place: place,
          answerText: '${verse(second)} ${verse(third)}',
        );
      case FlashcardType.surahDetective:
        return ReviewQuestion._(
          kind: ReviewKind.whichSurah,
          prompt: verse(ayah),
          question: l10n.askWhichSurah,
          place: l10n.juzNumber(
            jawharNumber(
              l10n,
              QuranMeta.pageToJuz(MushafText.pageOf(surah, ayah)),
            ),
          ),
          answerName: place,
        );
      case FlashcardType.verseCompletion:
        final words = MushafText.wordsOf(surah, ayah);
        if (words.length < 2) {
          // One word has no rest to recite. The verse after it does.
          return _next(l10n, surah, ayah);
        }
        final start = words.length < 3
            ? words.first
            : CardGenerationService.blankEnding(
                words.join(' '),
              ).replaceAll('_', '').trim();
        return ReviewQuestion._(
          kind: ReviewKind.completeVerse,
          prompt: '$start …',
          question: l10n.askCompleteVerse,
          place: place,
          answerText: verse(ayah),
        );
      case FlashcardType.mutashabihatDuel:
        return null;
    }
  }
}

/// A review card in the colour of its kind. The answer comes under a line, in
/// the place of the question.
class ReviewCard extends StatelessWidget {
  final JawharColors colors;
  final ReviewQuestion question;
  final bool isAnswered;

  const ReviewCard({
    super.key,
    required this.colors,
    required this.question,
    required this.isAnswered,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final q = question;
    final (top, bottom) = switch (q.kind) {
      ReviewKind.nextVerse => (colors.gemSapphireTop, colors.gemSapphireBottom),
      ReviewKind.whichSurah => (colors.gemEmeraldTop, colors.gemEmeraldBottom),
      ReviewKind.similarVerses => (colors.gemRubyTop, colors.gemRubyBottom),
      ReviewKind.completeVerse => (colors.gemTopazTop, colors.gemTopazBottom),
      ReviewKind.wholePage || ReviewKind.partOfPage => (
        colors.backgroundCard,
        colors.backgroundCard,
      ),
    };
    final isGem =
        q.kind != ReviewKind.wholePage && q.kind != ReviewKind.partOfPage;
    final ink = isGem ? colors.textOnGem : colors.textPrimary;
    final icon = switch (q.kind) {
      ReviewKind.nextVerse =>
        q.isPrevious ? LucideIcons.arrowLeft : LucideIcons.arrowRight,
      ReviewKind.whichSurah => LucideIcons.bookOpen,
      ReviewKind.similarVerses => LucideIcons.copy,
      ReviewKind.completeVerse => LucideIcons.alignLeft,
      ReviewKind.wholePage || ReviewKind.partOfPage => LucideIcons.fileText,
    };
    final hasDirection =
        q.kind == ReviewKind.nextVerse || q.kind == ReviewKind.completeVerse;
    final place = q.place;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: JawharLayout.spacing3xl,
        vertical: JawharLayout.spacing2xl,
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(JawharLayout.radiusLg),
        border: Border.all(color: isGem ? top : colors.borderRule),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, bottom],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              hasDirection
                  ? DirectionalIcon(
                      icon: icon,
                      size: JawharLayout.sizeIconMd,
                      color: ink,
                    )
                  : Icon(icon, size: JawharLayout.sizeIconMd, color: ink),
              const SizedBox(width: JawharLayout.spacingMd),
              Expanded(
                child: JawharLabel(
                  q.isPrevious
                      ? l10n.kindPreviousVerse
                      : kindName(l10n, q.kind),
                  JawharText.uiBodyStrong,
                  ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: JawharLayout.spacing2xl),
          QuranText(q.prompt, color: ink, compact: true),
          const SizedBox(height: JawharLayout.spacingLg),
          if (isAnswered)
            ..._answer(ink)
          else ...[
            JawharLabel(
              q.question,
              JawharText.uiSecondary,
              ink,
              textAlign: TextAlign.center,
            ),
          ],
          if (place != null && !(isAnswered && q.other != null)) ...[
            const SizedBox(height: JawharLayout.spacingXl),
            JawharLabel(
              place,
              JawharText.uiMeta,
              ink,
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _answer(Color ink) {
    final other = question.other;
    return [
      SizedBox(
        height: JawharLayout.borderWidthHairline,
        child: ColoredBox(color: ink),
      ),
      const SizedBox(height: JawharLayout.spacingXl),
      if (question.answerText.isNotEmpty)
        QuranText(question.answerText, color: ink, compact: true),
      if (question.answerName.isNotEmpty)
        JawharLabel(
          question.answerName,
          JawharText.uiHeading,
          ink,
          textAlign: TextAlign.center,
        ),
      if (other != null) ...[
        const SizedBox(height: JawharLayout.spacingLg),
        QuranText(other.text, color: ink, compact: true),
        const SizedBox(height: JawharLayout.spacingMd),
        JawharLabel(
          other.name,
          JawharText.uiMeta,
          ink,
          textAlign: TextAlign.center,
        ),
      ],
    ];
  }
}
