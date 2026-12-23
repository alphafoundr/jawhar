/// The state of one daily session. Immutable, and complete enough to continue
/// after the app is killed: everything counted so far is in here.
library;

import '../models/flashcard_models.dart';
import '../models/hifz_models.dart';
import 'passage.dart';

/// The four steps, in order.
enum SessionStep { understand, memorise, recite, review }

enum StepStatus {
  /// Not finished: either ahead or the current one.
  open,
  done,

  /// The person chose to pass over it.
  skipped,

  /// There was nothing to do in it today.
  empty,

  /// The person had already done it away from the app.
  doneElsewhere,
}

/// Whether the meaning of today's verses is on the device.
enum MeaningStatus { unknown, available, partial, unavailable }

/// One thing to do in the review step.
sealed class ReviewItem {
  const ReviewItem();

  bool get isAnswered;
  ReviewItem get skippedCopy;
  Map<String, dynamic> toJson();

  static ReviewItem fromJson(Map<String, dynamic> json) =>
      switch (json['kind']) {
        'page' => PageReview.fromJson(json),
        'card' => CardReview.fromJson(json),
        'similar' => SimilarVersesReview.fromJson(json),
        final other => throw FormatException('Unknown review item "$other"'),
      };
}

/// Recite a page from memory and rate it.
final class PageReview extends ReviewItem {
  final SessionPhase phase;
  final int page;

  /// How many verses from the top of the page are memorised so far.
  final int verseCount;

  /// False for a page that still has verses to memorise. It is reviewed, and
  /// it is not promoted: promotion would make the plan skip its other verses.
  final bool countsForProgress;
  final SelfAssessment? rating;
  final bool skipped;

  const PageReview({
    required this.phase,
    required this.page,
    required this.verseCount,
    this.countsForProgress = true,
    this.rating,
    this.skipped = false,
  });

  @override
  bool get isAnswered => rating != null || skipped;

  PageReview _with({SelfAssessment? rating, bool skipped = false}) =>
      PageReview(
        phase: phase,
        page: page,
        verseCount: verseCount,
        countsForProgress: countsForProgress,
        rating: rating,
        skipped: skipped,
      );

  PageReview rated(SelfAssessment rating) => _with(rating: rating);

  @override
  PageReview get skippedCopy => _with(skipped: true);

  @override
  Map<String, dynamic> toJson() => {
    'kind': 'page',
    'phase': phase.name,
    'page': page,
    'verseCount': verseCount,
    'countsForProgress': countsForProgress,
    'rating': rating?.name,
    'skipped': skipped,
  };

  factory PageReview.fromJson(Map<String, dynamic> json) => PageReview(
    phase: SessionPhase.values.byName(json['phase'] as String),
    page: json['page'] as int,
    verseCount: json['verseCount'] as int,
    countsForProgress: json['countsForProgress'] as bool,
    rating: _enumOrNull(SelfAssessment.values, json['rating']),
    skipped: json['skipped'] as bool,
  );
}

/// Answer one flashcard. The card itself stays in the card store.
final class CardReview extends ReviewItem {
  final SessionPhase phase;
  final int page;
  final String cardId;
  final FlashcardType type;
  final FlashcardRating? rating;
  final bool skipped;

  const CardReview({
    required this.phase,
    required this.page,
    required this.cardId,
    required this.type,
    this.rating,
    this.skipped = false,
  });

  @override
  bool get isAnswered => rating != null || skipped;

  CardReview _with({FlashcardRating? rating, bool skipped = false}) =>
      CardReview(
        phase: phase,
        page: page,
        cardId: cardId,
        type: type,
        rating: rating,
        skipped: skipped,
      );

  CardReview rated(FlashcardRating rating) => _with(rating: rating);

  @override
  CardReview get skippedCopy => _with(skipped: true);

  @override
  Map<String, dynamic> toJson() => {
    'kind': 'card',
    'phase': phase.name,
    'page': page,
    'cardId': cardId,
    'type': type.name,
    'rating': rating?.name,
    'skipped': skipped,
  };

  factory CardReview.fromJson(Map<String, dynamic> json) => CardReview(
    phase: SessionPhase.values.byName(json['phase'] as String),
    page: json['page'] as int,
    cardId: json['cardId'] as String,
    type: FlashcardType.values.byName(json['type'] as String),
    rating: _enumOrNull(FlashcardRating.values, json['rating']),
    skipped: json['skipped'] as bool,
  );
}

/// An offer to compare verses that are easy to confuse.
final class SimilarVersesReview extends ReviewItem {
  final String groupId;

  /// The verse on one of today's pages, then the ones it resembles.
  final List<String> verseKeys;

  /// What the person said after comparing them.
  final MutashabihatStatus? result;
  final bool skipped;

  const SimilarVersesReview({
    required this.groupId,
    required this.verseKeys,
    this.result,
    this.skipped = false,
  });

  @override
  bool get isAnswered => result != null || skipped;

  SimilarVersesReview answered(MutashabihatStatus result) =>
      SimilarVersesReview(
        groupId: groupId,
        verseKeys: verseKeys,
        result: result,
      );

  @override
  SimilarVersesReview get skippedCopy => SimilarVersesReview(
    groupId: groupId,
    verseKeys: verseKeys,
    skipped: true,
  );

  @override
  Map<String, dynamic> toJson() => {
    'kind': 'similar',
    'groupId': groupId,
    'verseKeys': verseKeys,
    'result': result?.name,
    'skipped': skipped,
  };

  factory SimilarVersesReview.fromJson(Map<String, dynamic> json) =>
      SimilarVersesReview(
        groupId: json['groupId'] as String,
        verseKeys: (json['verseKeys'] as List).cast<String>(),
        result: _enumOrNull(MutashabihatStatus.values, json['result']),
        skipped: json['skipped'] as bool,
      );
}

/// A session in progress or just finished. Change it only with
/// `SessionEngine`.
final class DailySession {
  static const int formatVersion = 1;

  /// Also the id of the session fact, so recording twice is impossible.
  final String id;
  final DailyPlan plan;
  final int planRevision;

  /// The local calendar day the session belongs to, `YYYY-MM-DD`.
  final String date;
  final int tzOffsetMinutes;
  final DateTime startedAtUtc;

  /// The last moment the person did something, or the clock was saved.
  final DateTime lastActiveAtUtc;
  final bool isPaused;

  final SabaqPassage passage;
  final Map<SessionStep, StepStatus> steps;
  final Map<SessionStep, int> secondsByStep;

  final MeaningStatus meaning;

  /// Index in the passage of the verse being read in the understand step.
  final int understandIndex;

  final int listenCount;
  final int repetitionCount;
  final int recitationCount;
  final SelfAssessment? recitationRating;

  final List<ReviewItem> review;

  const DailySession({
    required this.id,
    required this.plan,
    required this.planRevision,
    required this.date,
    required this.tzOffsetMinutes,
    required this.startedAtUtc,
    required this.lastActiveAtUtc,
    required this.isPaused,
    required this.passage,
    required this.steps,
    this.secondsByStep = const {},
    this.meaning = MeaningStatus.unknown,
    this.understandIndex = 0,
    this.listenCount = 0,
    this.repetitionCount = 0,
    this.recitationCount = 0,
    this.recitationRating,
    this.review = const [],
  });

  String get profileId => plan.profileId;

  /// The step to work on, null when all four are closed.
  SessionStep? get currentStep {
    for (final step in SessionStep.values) {
      if (steps[step] == StepStatus.open) return step;
    }
    return null;
  }

  bool get isComplete => currentStep == null;

  /// Index of the next unanswered review item, or -1.
  int get reviewIndex => review.indexWhere((item) => !item.isAnswered);
  ReviewItem? get currentReviewItem =>
      reviewIndex < 0 ? null : review[reviewIndex];

  int get activeSeconds => secondsByStep.values.fold(0, (sum, s) => sum + s);

  /// Every round of listening, repeating and reciting.
  int get repCount => listenCount + repetitionCount + recitationCount;
  int get repetitionTarget => plan.sabaqRepetitionTarget;

  DailySession copyWith({
    DateTime? lastActiveAtUtc,
    bool? isPaused,
    SabaqPassage? passage,
    Map<SessionStep, StepStatus>? steps,
    Map<SessionStep, int>? secondsByStep,
    MeaningStatus? meaning,
    int? understandIndex,
    int? listenCount,
    int? repetitionCount,
    int? recitationCount,
    SelfAssessment? recitationRating,
    List<ReviewItem>? review,
  }) => DailySession(
    id: id,
    plan: plan,
    planRevision: planRevision,
    date: date,
    tzOffsetMinutes: tzOffsetMinutes,
    startedAtUtc: startedAtUtc,
    lastActiveAtUtc: lastActiveAtUtc ?? this.lastActiveAtUtc,
    isPaused: isPaused ?? this.isPaused,
    passage: passage ?? this.passage,
    steps: steps ?? this.steps,
    secondsByStep: secondsByStep ?? this.secondsByStep,
    meaning: meaning ?? this.meaning,
    understandIndex: understandIndex ?? this.understandIndex,
    listenCount: listenCount ?? this.listenCount,
    repetitionCount: repetitionCount ?? this.repetitionCount,
    recitationCount: recitationCount ?? this.recitationCount,
    recitationRating: recitationRating ?? this.recitationRating,
    review: review ?? this.review,
  );

  Map<String, dynamic> toJson() => {
    'format': formatVersion,
    'id': id,
    'plan': plan.toMap(),
    'planRevision': planRevision,
    'date': date,
    'tzOffsetMinutes': tzOffsetMinutes,
    'startedAtUtc': startedAtUtc.toIso8601String(),
    'lastActiveAtUtc': lastActiveAtUtc.toIso8601String(),
    'isPaused': isPaused,
    'passage': passage.toJson(),
    'steps': {for (final e in steps.entries) e.key.name: e.value.name},
    'secondsByStep': {
      for (final e in secondsByStep.entries) e.key.name: e.value,
    },
    'meaning': meaning.name,
    'understandIndex': understandIndex,
    'listenCount': listenCount,
    'repetitionCount': repetitionCount,
    'recitationCount': recitationCount,
    'recitationRating': recitationRating?.name,
    'review': [for (final item in review) item.toJson()],
  };

  /// Throws [FormatException] for a state written by a newer app.
  factory DailySession.fromJson(Map<String, dynamic> json) {
    if (json['format'] != formatVersion) {
      throw FormatException('Unknown session format "${json['format']}"');
    }
    final steps = (json['steps'] as Map).cast<String, String>();
    final seconds = (json['secondsByStep'] as Map).cast<String, int>();
    return DailySession(
      id: json['id'] as String,
      plan: DailyPlan.fromMap((json['plan'] as Map).cast<String, dynamic>()),
      planRevision: json['planRevision'] as int,
      date: json['date'] as String,
      tzOffsetMinutes: json['tzOffsetMinutes'] as int,
      startedAtUtc: DateTime.parse(json['startedAtUtc'] as String),
      lastActiveAtUtc: DateTime.parse(json['lastActiveAtUtc'] as String),
      isPaused: json['isPaused'] as bool,
      passage: SabaqPassage.fromJson(
        (json['passage'] as Map).cast<String, dynamic>(),
      ),
      steps: {
        for (final step in SessionStep.values)
          step: StepStatus.values.byName(steps[step.name]!),
      },
      secondsByStep: {
        for (final e in seconds.entries)
          SessionStep.values.byName(e.key): e.value,
      },
      meaning: MeaningStatus.values.byName(json['meaning'] as String),
      understandIndex: json['understandIndex'] as int,
      listenCount: json['listenCount'] as int,
      repetitionCount: json['repetitionCount'] as int,
      recitationCount: json['recitationCount'] as int,
      recitationRating: _enumOrNull(
        SelfAssessment.values,
        json['recitationRating'],
      ),
      review: [
        for (final item in json['review'] as List)
          ReviewItem.fromJson((item as Map).cast<String, dynamic>()),
      ],
    );
  }
}

T? _enumOrNull<T extends Enum>(List<T> values, Object? name) =>
    name == null ? null : values.byName(name as String);
