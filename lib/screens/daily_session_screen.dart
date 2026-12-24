import 'dart:async';

import 'package:hifz_core/hifz_core.dart';
import 'package:jawhar/l10n/app_localizations.dart';
import 'package:jawhar/models/memorise_progress.dart';
import 'package:jawhar/providers/audio_provider.dart';
import 'package:jawhar/providers/daily_session_provider.dart';
import 'package:jawhar/providers/hifz_profile_provider.dart';
import 'package:jawhar/providers/notification_provider.dart';
import 'package:jawhar/providers/plan_provider.dart';
import 'package:jawhar/utils/app_logger.dart';
import 'package:jawhar/theme/jawhar_tokens.g.dart';
import 'package:jawhar/widgets/jawhar/jawhar_label.dart';
import 'package:jawhar/widgets/jawhar/rating_bar.dart';
import 'package:jawhar/widgets/jawhar/review_card.dart';
import 'package:jawhar/widgets/jawhar/session_done_view.dart';
import 'package:jawhar/widgets/jawhar/session_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Today's session in the 2.0 design. Opening it starts the session or goes on
/// where the person left. Leaving it stops the clock and keeps the place.
class DailySessionScreen extends StatefulWidget {
  const DailySessionScreen({super.key});

  /// Returns the page to read in the mushaf when the person asked for it.
  static Future<int?> open(BuildContext context) => Navigator.of(
    context,
  ).push(MaterialPageRoute<int>(builder: (_) => const DailySessionScreen()));

  @override
  State<DailySessionScreen> createState() => _DailySessionScreenState();
}

class _DailySessionScreenState extends State<DailySessionScreen>
    with WidgetsBindingObserver {
  late final DailySessionProvider _day;
  late final AudioProvider _audio;

  /// Whether an action is being saved. A second tap waits for the first.
  bool _isBusy = false;

  /// The verse this screen asked to play.
  String? _asked;

  /// The session this screen runs. Another one may not take its place.
  String? _sessionId;
  bool _isFinished = false;

  /// The place of the card that is being passed over.
  String? _skipping;

  @override
  void initState() {
    super.initState();
    _day = context.read<DailySessionProvider>();
    _audio = context.read<AudioProvider>();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_start()));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_asked != null) unawaited(_audio.stop());
    unawaited(_day.pause());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused || AppLifecycleState.detached:
        unawaited(_day.pause());
      case AppLifecycleState.resumed:
        unawaited(_day.resume());
      case AppLifecycleState.inactive || AppLifecycleState.hidden:
        break;
    }
  }

  Future<void> _start() async {
    await _run(_day.start, failure: (l10n) => l10n.sessionLoadFailed);
    if (!mounted) return;
    _sessionId = _day.session?.id;
    // Nothing to do today after all, such as a plan finished elsewhere.
    if (_sessionId == null) Navigator.of(context).pop();
  }

  /// Runs one action at a time, and says so when it could not be saved.
  Future<void> _run(
    Future<void> Function() action, {
    String Function(AppLocalizations l10n)? failure,
  }) async {
    if (_isBusy) return;
    _isBusy = true;
    try {
      await action();
    } catch (e) {
      AppLogger.warn('Session', 'An action was not saved: $e');
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        _say(failure?.call(l10n) ?? l10n.sessionSaveFailed);
      }
    } finally {
      _isBusy = false;
    }
    if (mounted && _sessionId != null && _day.session == null) _finish();
  }

  void _say(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  void _finish() {
    if (_isFinished) return;
    _isFinished = true;
    _stopAudio();
    if (_day.lastFinished?.id != _sessionId) {
      // Every step was passed over, so there is nothing to show.
      Navigator.of(context).pop();
      return;
    }
    // The rest of the app still holds the day as it was.
    final plans = context.read<PlanProvider>();
    if (plans.todayPlan?.id == _day.lastFinished?.plan.id) {
      unawaited(plans.completePlan());
    }
    unawaited(context.read<HifzProfileProvider>().refresh());
    unawaited(
      context.read<NotificationProvider?>()?.onSessionCompleted() ??
          Future<void>.value(),
    );
    setState(() {});
  }

  // ── Audio ──

  Future<void> _listen(String verseKey) async {
    if (_isPlaying(verseKey)) return _stopAudio();
    _asked = verseKey;
    unawaited(_run(_day.countListen));
    await _audio.playSingleVerseIsolated(verseKey);
    if (!mounted || _asked != verseKey) return;
    if (_audio.activeVerseKey == null) {
      _asked = null;
      _say(AppLocalizations.of(context)!.listenFailed);
    }
  }

  bool _isPlaying(String verseKey) =>
      _asked == verseKey && (_audio.isPlaying || _audio.isLoading);

  void _stopAudio() {
    if (_asked == null) return;
    _asked = null;
    unawaited(_audio.stop());
  }

  // ── Steps ──

  Future<void> _countRepetition() => _run(() async {
    final session = _day.session;
    if (session == null) return;
    final before = MemoriseProgress.of(session);
    await _day.countRepetition();
    if (before.isLast) await _day.completeStep(SessionStep.memorise);
    // The next verse starts in silence.
    if (before.repetition == before.perVerse) _stopAudio();
  });

  Future<void> _rateRecitation(JawharRating rating) => _run(
    () => _day.rateRecitation(switch (rating) {
      JawharRating.again || JawharRating.hard => SelfAssessment.needsWork,
      JawharRating.good => SelfAssessment.okay,
      JawharRating.easy => SelfAssessment.strong,
    }),
  );

  Future<void> _rateReview(JawharRating rating) => _run(
    () => switch (_day.session?.currentReviewItem) {
      CardReview() => _day.rateCard(switch (rating) {
        JawharRating.again => FlashcardRating.forgot,
        JawharRating.hard => FlashcardRating.weak,
        JawharRating.good => FlashcardRating.ok,
        JawharRating.easy => FlashcardRating.strong,
      }),
      PageReview() => _day.ratePage(switch (rating) {
        JawharRating.again || JawharRating.hard => SelfAssessment.needsWork,
        JawharRating.good => SelfAssessment.okay,
        JawharRating.easy => SelfAssessment.strong,
      }),
      SimilarVersesReview() => _day.answerSimilarVerses(
        rating == JawharRating.easy
            ? MutashabihatStatus.mastered
            : MutashabihatStatus.needsPractice,
      ),
      null => Future<void>.value(),
    },
  );

  Future<void> _skipStep(SessionStep step) {
    _stopAudio();
    return _run(() => _day.skipStep(step));
  }

  /// Passes over a card that names no verse any more.
  void _skipUnreadable(DailySession session) {
    final place = '${session.id} ${session.reviewIndex}';
    if (_skipping == place) return;
    _skipping = place;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_isBusy) {
        // Try again once the running action is done.
        setState(() => _skipping = null);
        return;
      }
      unawaited(_run(_day.skipReviewItem));
    });
  }

  @override
  Widget build(BuildContext context) {
    final day = context.watch<DailySessionProvider>();
    context.watch<AudioProvider>();
    final colors = jawharColors(context);
    return Scaffold(
      backgroundColor: colors.backgroundPage,
      body: _body(day, colors, AppLocalizations.of(context)!),
    );
  }

  Widget _body(
    DailySessionProvider day,
    JawharColors colors,
    AppLocalizations l10n,
  ) {
    final finished = day.lastFinished;
    if (_isFinished && finished != null) {
      return SessionDoneView(
        colors: colors,
        session: finished,
        tomorrow: day.tomorrow,
        onBack: () => Navigator.of(context).pop(),
        onRead: () => Navigator.of(context).pop(finished.passage.page),
      );
    }
    final session = day.session;
    if (session == null) {
      // It may also end by itself, such as after a night away.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_isBusy && _sessionId != null && _day.session == null) {
          _finish();
        }
      });
      return Center(
        child: CircularProgressIndicator(
          color: colors.iconPrimary,
          semanticsLabel: l10n.loading,
        ),
      );
    }
    final item = session.currentStep == SessionStep.review
        ? session.currentReviewItem
        : null;
    final question = item == null
        ? null
        : ReviewQuestion.of(l10n, item, day.currentCard);
    if (item != null && question == null) _skipUnreadable(session);
    return SessionView(
      colors: colors,
      session: session,
      meanings: day.meanings,
      question: question,
      playing: _asked != null && _isPlaying(_asked!) ? _asked : null,
      onLeave: () => Navigator.of(context).pop(),
      onSkipStep: _skipStep,
      onUnderstood: () => _run(() => _day.completeStep(SessionStep.understand)),
      onListen: _listen,
      onCountRepetition: _countRepetition,
      onNextCheck: () => _run(_day.countRecitation),
      onRateRecitation: _rateRecitation,
      onRateReview: _rateReview,
    );
  }
}
