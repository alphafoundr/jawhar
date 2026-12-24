import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hifz_core/hifz_core.dart';
import 'package:jawhar/models/today_path.dart';
import 'package:jawhar/models/werd_models.dart';
import 'package:jawhar/services/card_generation_service.dart';
import 'package:jawhar/services/daily_session_store.dart';
import 'package:jawhar/services/hifz_database_service.dart';
import 'package:jawhar/services/legacy_session_mirror.dart';
import 'package:jawhar/services/outbox_service.dart';
import 'package:jawhar/services/session_builder.dart';
import 'package:jawhar/utils/app_logger.dart';

/// What Today is built from. The screen passes what the profile, plan and
/// reading-portion providers hold.
class TodayInputs {
  final String? profileId;
  final DailyPlan? plan;
  final bool isRestDay;
  final WerdConfig? werd;
  final int? lastReadPage;

  /// The person behind [profileId]. Needed only to say what comes tomorrow.
  final MemoryProfile? profile;

  const TodayInputs({
    this.profileId,
    this.profile,
    this.plan,
    this.isRestDay = false,
    this.werd,
    this.lastReadPage,
  });
}

/// The language and transmission to show today's verses in.
typedef ContentPreferences = ({String languageCode, Riwaya riwaya});

/// What the provider holds for the person using the device: where their rows
/// are, and what was read from them. [db] is pinned, so it stays on that
/// person's file.
///
/// An action takes the one in use when it is asked for and keeps it to its
/// end, so an action that is still waiting never touches the rows of whoever
/// uses the device next.
class _Held {
  final HifzDatabaseService db;
  final DailySessionStore store;
  final SessionBuilder builder;

  _Held(this.db, OutboxService outbox)
    : store = DailySessionStore(db, outbox),
      builder = SessionBuilder(db);

  TodayInputs inputs = const TodayInputs();
  Today? today;
  DailySession? session;
  DailySession? lastFinished;
  Flashcard? currentCard;
  Map<String, VerseMeaning> meanings = const {};
  Map<String, VerseAudio> audio = const {};
  FinishedToday finished = (records: const [], sessions: const []);

  /// The session that would start now, while none has started today.
  DailySession? preview;
  TodayPath? path;
  TomorrowPortion? tomorrow;
}

/// Drives Today and the four-step session.
///
/// Every action is saved to SQLite before listeners hear of it, so the app
/// can be killed at any moment. Nothing here waits for a network. Actions run
/// one after another, and one that does not fit the current step does nothing.
class DailySessionProvider extends ChangeNotifier {
  static const Duration _clockSaveInterval = Duration(seconds: 15);

  final HifzDatabaseService _db;
  final OutboxService _outbox;
  final String? Function() _uid;
  final LegacySessionMirror? _mirror;
  final VerseMeaningSource _meaningSource;
  final VerseAudioSource _audioSource;
  final ContentPreferences Function() _preferences;
  final VoidCallback? _onStarted;
  final VoidCallback? _onFinished;
  final DateTime Function() _clock;

  /// [onStarted] runs once when a session begins and [onFinished] once when
  /// one is recorded. Usage counts connect here.
  DailySessionProvider({
    required HifzDatabaseService db,
    required OutboxService outbox,
    required ContentPreferences Function() preferences,
    String? Function()? uid,
    LegacySessionMirror? mirror,
    VerseMeaningSource meanings = const NoVerseMeanings(),
    VerseAudioSource audio = const NoVerseAudio(),
    VoidCallback? onStarted,
    VoidCallback? onFinished,
    DateTime Function()? clock,
  }) : _db = db,
       _outbox = outbox,
       _held = _Held(db.pinned(), outbox),
       _preferences = preferences,
       _uid = uid ?? (() => null),
       _mirror = mirror,
       _meaningSource = meanings,
       _audioSource = audio,
       _onStarted = onStarted,
       _onFinished = onFinished,
       _clock = clock ?? DateTime.now {
    _db.file.addListener(clear);
  }

  _Held _held;

  Future<void> _queue = Future.value();
  Future<void> _contentLoad = Future.value();
  Timer? _clockTimer;
  bool _disposed = false;

  /// Forgets what is in memory. It runs when another account takes over the
  /// device, and must run before the rows are erased. Stored sessions stay:
  /// the next [load] reads them.
  ///
  /// Completes when the actions asked for before it are over. They end in the
  /// file they began in and no longer change what is shown.
  Future<void> clear() {
    _held = _Held(_db.pinned(), _outbox);
    _syncClockTimer();
    notifyListeners();
    return _queue;
  }

  /// Null until the first [load], and again after [clear].
  Today? get today => _held.today;

  /// Today's four steps with their verses, cards and minutes. Null without a
  /// plan for today and on a rest day.
  TodayPath? get path => _held.path;

  /// What comes tomorrow. Set once today is finished, unless the AI writes
  /// this person's plans, because nobody knows its next plan yet.
  TomorrowPortion? get tomorrow => _held.tomorrow;

  /// The session in progress, or null.
  DailySession? get session => _held.session;

  /// The session that just ended, for the done moment.
  DailySession? get lastFinished => _held.lastFinished;

  /// The flashcard to show when the review is at one.
  Flashcard? get currentCard => _held.currentCard;

  /// Meanings of today's verses that are on the device. `session.meaning`
  /// says whether any are missing.
  Map<String, VerseMeaning> get meanings => _held.meanings;
  Map<String, VerseAudio> get audio => _held.audio;

  /// True when the plan passed to [load] is for another day. The screen then
  /// asks the plan provider for today's.
  bool get needsNewPlan => _needsNewPlan(_held);

  bool _needsNewPlan(_Held on) {
    final plan = on.inputs.plan;
    return plan != null &&
        SessionEngine.localDate(plan.date) != SessionEngine.localDate(_clock());
  }

  /// Completes when the content lookup started last is over.
  @visibleForTesting
  Future<void> get contentLoaded => _contentLoad;

  Future<T> _run<T>(Future<T> Function(_Held on) action) {
    final on = _held;
    final result = _queue.then((_) => action(on));
    _queue = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  // ── Today ──

  /// Builds Today and picks up an unfinished session. Call it when the screen
  /// opens, when the app returns to the front, and when an input changes.
  Future<void> load(TodayInputs inputs) => _run((on) async {
    on.inputs = inputs;
    final profileId = inputs.profileId;
    final held = on.session;
    var active = profileId == null
        ? null
        : await on.store.loadActive(profileId);
    if (active != null) {
      // The one in memory keeps running. One from storage waits for a tap.
      active = active.id == held?.id ? held! : SessionEngine.restored(active);
      if (active.isComplete || SessionEngine.isExpired(active, _clock())) {
        // Work that was done counts, on the day it was done.
        await _end(on, active);
        active = null;
      }
    }
    on.session = active;
    if (active == null) {
      on.meanings = const {};
      on.audio = const {};
    } else if (active.id != held?.id) {
      _startContentLoad(active);
    }
    await _loadFinished(on);
    await _loadAhead(on);
    await _refresh(on);
  });

  Future<void> _loadFinished(_Held on) async {
    final profileId = on.inputs.profileId;
    on.finished = profileId == null
        ? (records: const [], sessions: const [])
        : await on.store.finishedOn(profileId, _clock());
  }

  /// Looks at what is not started yet: today's session, or tomorrow's.
  Future<void> _loadAhead(_Held on) async {
    on.preview = null;
    on.tomorrow = null;
    if (on.session != null) return;
    final plan = on.inputs.plan;
    final profile = on.inputs.profile;
    final isFinished =
        on.finished.records.isNotEmpty || (plan?.isCompleted ?? false);
    if (!isFinished) {
      if (plan == null || _needsNewPlan(on)) return;
      on.preview = await on.builder.preview(plan, now: _clock());
    } else if (profile != null && !(plan?.isAiGenerated ?? false)) {
      try {
        on.tomorrow = await on.builder.tomorrow(
          profile,
          now: _clock(),
          todaysPages: {for (final s in on.finished.sessions) s.passage.page},
        );
      } catch (e) {
        // The finished day matters more than the line about the next one.
        AppLogger.warn('Session', 'Tomorrow is unknown: $e');
      }
    }
  }

  Future<void> _refresh(_Held on) async {
    final item = on.session?.currentReviewItem;
    final card =
        on.session?.currentStep == SessionStep.review && item is CardReview
        ? await on.db.getFlashcard(item.cardId)
        : null;
    on.currentCard = card == null
        ? null
        : CardGenerationService.forReader(card);
    _publish(on);
  }

  void _publish(_Held on) {
    if (!identical(on, _held)) return;
    final werd = on.inputs.werd;
    on.today = Today.build(
      now: _clock(),
      plan: _needsNewPlan(on) ? null : on.inputs.plan,
      isRestDay: on.inputs.isRestDay,
      active: on.session,
      finished: on.finished.records,
      finishedSessions: on.finished.sessions,
      werd: werd == null || !werd.isEnabled
          ? null
          : WerdSettings(
              startPage: werd.startPage,
              targetPages: werd.todayTarget,
              pagesRead: werd.pagesReadToday,
              countedOn: werd.lastResetDate,
            ),
      lastReadPage: on.inputs.lastReadPage,
    );
    on.path = _pathOf(on);
    _syncClockTimer();
    notifyListeners();
  }

  TodayPath? _pathOf(_Held on) {
    final session = on.session;
    if (session != null) return TodayPath.ahead(session, isStarted: true);
    if (on.finished.records.isNotEmpty) {
      return TodayPath.finished(on.finished);
    }
    final preview = on.preview;
    if (preview != null) return TodayPath.ahead(preview, isStarted: false);
    final plan = on.inputs.plan;
    return plan != null && plan.isCompleted && !_needsNewPlan(on)
        ? TodayPath.completed
        : null;
  }

  // ── Session ──

  /// Starts today's session, or continues the unfinished one. Does nothing
  /// without a plan for today, or when that plan is already completed.
  Future<void> start() => _run((on) async {
    final held = on.session;
    if (held != null) {
      await _save(on, SessionEngine.resume(held, _clock()));
      return;
    }
    final plan = on.inputs.plan;
    if (plan == null || _needsNewPlan(on)) return;
    // The stored plan decides: the one passed in may be older than the last
    // session, and a regenerated plan keeps its id.
    if (await on.store.isPlanCompleted(plan.id)) return;
    final session = await on.builder.build(plan, now: _clock());
    on.lastFinished = null;
    _startContentLoad(session);
    await _save(on, session);
    if (on.db.isInUse) _onStarted?.call();
  });

  Future<void> resume() => _change(SessionEngine.resume);
  Future<void> pause() => _change(SessionEngine.pause);

  Future<void> showVerse(int index) =>
      _change((s, now) => SessionEngine.showVerse(s, index, now));
  Future<void> countListen() => _change(SessionEngine.countListen);
  Future<void> countRepetition() => _change(SessionEngine.countRepetition);
  Future<void> countRecitation() => _change(SessionEngine.countRecitation);
  Future<void> memoriseAgain() => _change(SessionEngine.memoriseAgain);
  Future<void> rateRecitation(SelfAssessment rating) =>
      _change((s, now) => SessionEngine.rateRecitation(s, rating, now));

  /// Changes the last verse of today, as a position on the page.
  Future<void> setLastVerse(int position) => _run((on) async {
    final before = on.session;
    if (before == null) return;
    final after = SessionEngine.setLastVerse(before, position, _clock());
    if (after.passage.last > before.passage.last) _startContentLoad(after);
    await _save(on, after);
  });

  Future<void> completeStep(SessionStep step) =>
      _change((s, now) => SessionEngine.completeStep(s, step, now));
  Future<void> skipStep(SessionStep step) =>
      _change((s, now) => SessionEngine.skipStep(s, step, now));

  Future<void> ratePage(SelfAssessment rating) =>
      _change((s, now) => SessionEngine.ratePage(s, rating, now));
  Future<void> skipReviewItem() => _change(SessionEngine.skipReviewItem);

  Future<void> rateCard(FlashcardRating rating) => _run((on) async {
    final before = on.session;
    final item = before?.currentReviewItem;
    if (before == null ||
        before.currentStep != SessionStep.review ||
        item is! CardReview) {
      return;
    }
    final now = _clock();
    final card = await on.db.getFlashcard(item.cardId);
    if (card == null) {
      // Deleted since the session started.
      await _save(on, SessionEngine.skipReviewItem(before, now));
      return;
    }
    final next = SessionEngine.rateCard(before, rating, now);
    final uid = _uid();
    final saved = await on.store.rateCard(
      next,
      card,
      rating,
      now: now,
      uid: uid,
    );
    // The next sign-in of an account that left sends its rows.
    if (on.db.isInUse) _mirror?.review(uid, saved.card, saved.review);
    await _saved(on, next);
  });

  Future<void> answerSimilarVerses(MutashabihatStatus result) => _run((
    on,
  ) async {
    final before = on.session;
    final item = before?.currentReviewItem;
    if (before == null ||
        before.currentStep != SessionStep.review ||
        item is! SimilarVersesReview) {
      return;
    }
    final next = SessionEngine.answerSimilarVerses(before, result, _clock());
    await on.store.answerSimilarVerses(next, item.groupId, result);
    await _saved(on, next);
  });

  /// Ends the session now. The steps left are recorded as skipped.
  Future<void> endSession() => _change((s, now) {
    var ended = s;
    for (var step = s.currentStep; step != null; step = ended.currentStep) {
      ended = SessionEngine.skipStep(ended, step, now);
    }
    return ended;
  });

  /// Saves the running clock. The provider calls it on a timer.
  Future<void> tick() => _change(SessionEngine.tick);

  Future<void> _change(
    DailySession Function(DailySession s, DateTime now) rule,
  ) => _run((on) async {
    final before = on.session;
    if (before == null) return;
    final after = rule(before, _clock());
    if (!identical(after, before)) await _save(on, after);
  });

  Future<void> _save(_Held on, DailySession next) async {
    await on.store.save(next);
    await _saved(on, next);
  }

  /// Goes on from a state that is already stored.
  Future<void> _saved(_Held on, DailySession next) async {
    if (next.isComplete) {
      await _end(on, next);
      on.session = null;
      await _loadFinished(on);
      await _loadAhead(on);
    } else {
      on.session = next;
    }
    await _refresh(on);
  }

  Future<void> _end(_Held on, DailySession session) async {
    if (!SessionOutcome.hasWork(session)) {
      await on.store.close(session);
      return;
    }
    final uid = _uid();
    final done = await on.store.record(session, uid: uid);
    on.lastFinished = session;
    // The counts ask who uses the device now, which may be a child.
    if (on.db.isInUse) {
      _mirror?.session(uid, done);
      _onFinished?.call();
    }
    final plan = on.inputs.plan;
    if (plan?.id == session.plan.id) {
      on.inputs = TodayInputs(
        profileId: on.inputs.profileId,
        profile: on.inputs.profile,
        plan: plan!.copyWith(isCompleted: true),
        isRestDay: on.inputs.isRestDay,
        werd: on.inputs.werd,
        lastReadPage: on.inputs.lastReadPage,
      );
    }
  }

  // ── Meaning and audio ──

  /// Looks up today's verses beside the session, never in front of it.
  void _startContentLoad(DailySession session) {
    _contentLoad = _loadContent(session.id, session.passage.verseKeys);
  }

  Future<void> _loadContent(String sessionId, List<String> verseKeys) async {
    final (:languageCode, :riwaya) = _preferences();
    var meanings = const <String, VerseMeaning>{};
    var audio = const <String, VerseAudio>{};
    try {
      meanings = await _meaningSource.meaningsFor(
        verseKeys,
        languageCode: languageCode,
        riwaya: riwaya,
      );
    } catch (e) {
      AppLogger.warn('Session', 'Meaning lookup failed: $e');
    }
    try {
      audio = await _audioSource.audioFor(verseKeys, riwaya: riwaya);
    } catch (e) {
      AppLogger.warn('Session', 'Audio lookup failed: $e');
    }
    await _run((on) async {
      final current = on.session;
      if (current == null || current.id != sessionId) return;
      on.meanings = meanings;
      on.audio = audio;
      await _save(
        on,
        SessionEngine.meaningLoaded(current, meanings.keys.toSet()),
      );
    });
  }

  // ── Clock ──

  void _syncClockTimer() {
    final running = !_disposed && !(_held.session?.isPaused ?? true);
    if (!running) {
      _clockTimer?.cancel();
      _clockTimer = null;
      return;
    }
    _clockTimer ??= Timer.periodic(_clockSaveInterval, (_) {
      unawaited(tick());
    });
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _db.file.removeListener(clear);
    _clockTimer?.cancel();
    super.dispose();
  }
}
