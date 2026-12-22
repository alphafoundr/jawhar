import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hifz_core/hifz_core.dart';
import 'package:jawhar/models/werd_models.dart';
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

  const TodayInputs({
    this.profileId,
    this.plan,
    this.isRestDay = false,
    this.werd,
    this.lastReadPage,
  });
}

/// The language and transmission to show today's verses in.
typedef ContentPreferences = ({String languageCode, Riwaya riwaya});

/// Drives Today and the four-step session.
///
/// Every action is saved to SQLite before listeners hear of it, so the app
/// can be killed at any moment. Nothing here waits for a network. Actions run
/// one after another, and one that does not fit the current step does nothing.
class DailySessionProvider extends ChangeNotifier {
  static const Duration _clockSaveInterval = Duration(seconds: 15);

  final HifzDatabaseService _db;
  final DailySessionStore _store;
  final SessionBuilder _builder;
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
       _store = DailySessionStore(db, outbox),
       _builder = SessionBuilder(db),
       _preferences = preferences,
       _uid = uid ?? (() => null),
       _mirror = mirror,
       _meaningSource = meanings,
       _audioSource = audio,
       _onStarted = onStarted,
       _onFinished = onFinished,
       _clock = clock ?? DateTime.now;

  TodayInputs _inputs = const TodayInputs();
  Today? _today;
  DailySession? _session;
  DailySession? _lastFinished;
  Flashcard? _currentCard;
  Map<String, VerseMeaning> _meanings = const {};
  Map<String, VerseAudio> _audio = const {};
  FinishedToday _finished = (records: const [], sessions: const []);

  Future<void> _queue = Future.value();
  Future<void> _contentLoad = Future.value();
  Timer? _clockTimer;
  bool _disposed = false;

  /// Null until the first [load].
  Today? get today => _today;

  /// The session in progress, or null.
  DailySession? get session => _session;

  /// The session that just ended, for the done moment.
  DailySession? get lastFinished => _lastFinished;

  /// The flashcard to show when the review is at one.
  Flashcard? get currentCard => _currentCard;

  /// Meanings of today's verses that are on the device. `session.meaning`
  /// says whether any are missing.
  Map<String, VerseMeaning> get meanings => _meanings;
  Map<String, VerseAudio> get audio => _audio;

  /// True when the plan passed to [load] is for another day. The screen then
  /// asks the plan provider for today's.
  bool get needsNewPlan {
    final plan = _inputs.plan;
    return plan != null &&
        SessionEngine.localDate(plan.date) != SessionEngine.localDate(_clock());
  }

  /// Completes when the content lookup started last is over.
  @visibleForTesting
  Future<void> get contentLoaded => _contentLoad;

  Future<T> _run<T>(Future<T> Function() action) {
    final result = _queue.then((_) => action());
    _queue = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  // ── Today ──

  /// Builds Today and picks up an unfinished session. Call it when the screen
  /// opens, when the app returns to the front, and when an input changes.
  Future<void> load(TodayInputs inputs) => _run(() async {
    _inputs = inputs;
    final profileId = inputs.profileId;
    final held = _session;
    var active = profileId == null ? null : await _store.loadActive(profileId);
    if (active != null) {
      // The one in memory keeps running. One from storage waits for a tap.
      active = active.id == held?.id ? held! : SessionEngine.restored(active);
      if (active.isComplete || SessionEngine.isExpired(active, _clock())) {
        // Work that was done counts, on the day it was done.
        await _end(active);
        active = null;
      }
    }
    _session = active;
    if (active == null) {
      _meanings = const {};
      _audio = const {};
    } else if (active.id != held?.id) {
      _startContentLoad(active);
    }
    await _loadFinished();
    await _refresh();
  });

  Future<void> _loadFinished() async {
    final profileId = _inputs.profileId;
    _finished = profileId == null
        ? (records: const [], sessions: const [])
        : await _store.finishedOn(profileId, _clock());
  }

  Future<void> _refresh() async {
    final item = _session?.currentReviewItem;
    _currentCard =
        _session?.currentStep == SessionStep.review && item is CardReview
        ? await _db.getFlashcard(item.cardId)
        : null;
    _publish();
  }

  void _publish() {
    final werd = _inputs.werd;
    _today = Today.build(
      now: _clock(),
      plan: needsNewPlan ? null : _inputs.plan,
      isRestDay: _inputs.isRestDay,
      active: _session,
      finished: _finished.records,
      finishedSessions: _finished.sessions,
      werd: werd == null || !werd.isEnabled
          ? null
          : WerdSettings(
              startPage: werd.startPage,
              targetPages: werd.todayTarget,
              pagesRead: werd.pagesReadToday,
              countedOn: werd.lastResetDate,
            ),
      lastReadPage: _inputs.lastReadPage,
    );
    _syncClockTimer();
    notifyListeners();
  }

  // ── Session ──

  /// Starts today's session, or continues the unfinished one. Does nothing
  /// without a plan for today, or when that plan is already completed.
  Future<void> start() => _run(() async {
    final held = _session;
    if (held != null) {
      await _save(SessionEngine.resume(held, _clock()));
      return;
    }
    final plan = _inputs.plan;
    if (plan == null || needsNewPlan) return;
    // The stored plan decides: the one passed in may be older than the last
    // session, and a regenerated plan keeps its id.
    if (await _store.isPlanCompleted(plan.id)) return;
    final session = await _builder.build(plan, now: _clock());
    _lastFinished = null;
    _startContentLoad(session);
    await _save(session);
    _onStarted?.call();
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
  Future<void> setLastVerse(int position) => _run(() async {
    final before = _session;
    if (before == null) return;
    final after = SessionEngine.setLastVerse(before, position, _clock());
    if (after.passage.last > before.passage.last) _startContentLoad(after);
    await _save(after);
  });

  Future<void> completeStep(SessionStep step) =>
      _change((s, now) => SessionEngine.completeStep(s, step, now));
  Future<void> skipStep(SessionStep step) =>
      _change((s, now) => SessionEngine.skipStep(s, step, now));

  Future<void> ratePage(SelfAssessment rating) =>
      _change((s, now) => SessionEngine.ratePage(s, rating, now));
  Future<void> skipReviewItem() => _change(SessionEngine.skipReviewItem);

  Future<void> rateCard(FlashcardRating rating) => _run(() async {
    final before = _session;
    final item = before?.currentReviewItem;
    if (before == null ||
        before.currentStep != SessionStep.review ||
        item is! CardReview) {
      return;
    }
    final now = _clock();
    final card = await _db.getFlashcard(item.cardId);
    if (card == null) {
      // Deleted since the session started.
      await _save(SessionEngine.skipReviewItem(before, now));
      return;
    }
    final next = SessionEngine.rateCard(before, rating, now);
    final uid = _uid();
    final saved = await _store.rateCard(next, card, rating, now: now, uid: uid);
    _mirror?.review(uid, saved.card, saved.review);
    await _saved(next);
  });

  Future<void> answerSimilarVerses(MutashabihatStatus result) => _run(() async {
    final before = _session;
    final item = before?.currentReviewItem;
    if (before == null ||
        before.currentStep != SessionStep.review ||
        item is! SimilarVersesReview) {
      return;
    }
    final next = SessionEngine.answerSimilarVerses(before, result, _clock());
    await _store.answerSimilarVerses(next, item.groupId, result);
    await _saved(next);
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
  ) => _run(() async {
    final before = _session;
    if (before == null) return;
    final after = rule(before, _clock());
    if (!identical(after, before)) await _save(after);
  });

  Future<void> _save(DailySession next) async {
    await _store.save(next);
    await _saved(next);
  }

  /// Goes on from a state that is already stored.
  Future<void> _saved(DailySession next) async {
    if (next.isComplete) {
      await _end(next);
      _session = null;
      await _loadFinished();
    } else {
      _session = next;
    }
    await _refresh();
  }

  Future<void> _end(DailySession session) async {
    if (!SessionOutcome.hasWork(session)) {
      await _store.close(session);
      return;
    }
    final uid = _uid();
    final done = await _store.record(session, uid: uid);
    _mirror?.session(uid, done);
    _lastFinished = session;
    _onFinished?.call();
    final plan = _inputs.plan;
    if (plan?.id == session.plan.id) {
      _inputs = TodayInputs(
        profileId: _inputs.profileId,
        plan: plan!.copyWith(isCompleted: true),
        isRestDay: _inputs.isRestDay,
        werd: _inputs.werd,
        lastReadPage: _inputs.lastReadPage,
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
    await _run(() async {
      final current = _session;
      if (current == null || current.id != sessionId) return;
      _meanings = meanings;
      _audio = audio;
      await _save(SessionEngine.meaningLoaded(current, meanings.keys.toSet()));
    });
  }

  // ── Clock ──

  void _syncClockTimer() {
    final running = !_disposed && _session != null && !_session!.isPaused;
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
    _clockTimer?.cancel();
    super.dispose();
  }
}
