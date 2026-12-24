import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:hifz_core/hifz_core.dart'
    show
        FactBounds,
        PhaseOutcome,
        PlanOrigin,
        SabaqOutcome,
        SessionFact,
        hifzCoreVersion;
import 'package:lucide_icons/lucide_icons.dart';
import 'package:jawhar/models/hifz_models.dart';
import 'package:jawhar/models/session_recipe_models.dart';
import 'package:jawhar/services/auth_service.dart';
import 'package:jawhar/services/cloud_sync_service.dart';
import 'package:jawhar/services/hifz_database_service.dart';
import 'package:jawhar/services/card_generation_service.dart';
import 'package:jawhar/services/outbox_service.dart';
import 'package:jawhar/services/usage_counts_service.dart';
import 'package:jawhar/services/write_path_store.dart';
import 'package:jawhar/utils/app_logger.dart';
import 'package:jawhar/utils/id_generator.dart';

/// Manages the active Hifz session state.
/// Tracks timer, rep counts, phase progression, and self-assessments.
class SessionProvider extends ChangeNotifier {
  final HifzDatabaseService _db;
  final AuthService _auth;
  final CloudSyncService _sync;
  final OutboxService? _outbox;
  final WritePathStore? _writePathStore;
  final UsageCountsService? _usageCounts;

  DailyPlan? _plan;
  SessionPhase _currentPhase = SessionPhase.sabaq;
  bool _isActive = false;
  bool _isPaused = false;

  // Timer state (managed by the UI Stopwatch, not a Dart Timer)
  int _elapsedSeconds = 0;
  final ValueNotifier<int> _elapsedSecondsNotifier = ValueNotifier(0);
  int _targetSeconds = 0; // Countdown target (0 = no countdown, count up)
  int _repCount = 0;
  int _totalSessionReps = 0; // Accumulated across all phases

  // Per-phase assessments
  SelfAssessment? _sabaqAssessment;
  SelfAssessment? _sabqiAssessment;
  SelfAssessment? _manzilAssessment;

  /// The session only reviews the plan's manzil pages. See [startSession].
  bool _reviewOnly = false;

  // Phase completion
  bool _sabaqDone = false;
  bool _sabqiDone = false;
  bool _manzilDone = false;

  // Show assessment
  bool _showingAssessment = false;

  // Actual coverage tracking (CE-3)
  bool _showingCoverageDialog = false;
  List<int> _actualPagesCovered = [];
  int? _lastVerseLearned; // CE-9: verse-level coverage
  int? _totalVersesOnPage; // CE-9: total verses on the page

  /// Whether the spotlight mask feature is currently active.
  bool _isSpotlightActive = false;

  // ── Recipe-guided mode ──
  bool _isGuidedMode = true;
  Map<String, SessionRecipe> _recipes = {}; // keyed by phase name
  int _currentStepIndex = 0;
  int _stepRepCount = 0; // rep count for current step

  SessionProvider(
    this._db,
    this._auth,
    this._sync, {
    OutboxService? outbox,
    WritePathStore? writePathStore,
    UsageCountsService? usageCounts,
  }) : _outbox = outbox,
       _writePathStore = writePathStore,
       _usageCounts = usageCounts {
    // An open session belongs to the person who had the device before.
    _db.file.addListener(clearSession);
  }

  bool _disposed = false;

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  // ── Getters ──

  DailyPlan? get plan => _plan;
  SessionPhase get currentPhase => _currentPhase;
  bool get isActive => _isActive;
  bool get isPaused => _isPaused;
  int get elapsedSeconds => _elapsedSeconds;
  ValueNotifier<int> get elapsedSecondsListenable => _elapsedSecondsNotifier;
  int get targetSeconds => _targetSeconds;
  int get repCount => _repCount;

  /// Seconds remaining on the countdown (negative = overtime).
  int get remainingSeconds =>
      _targetSeconds > 0 ? _targetSeconds - _elapsedSeconds : 0;

  /// Whether the user has gone past the allocated time.
  bool get isOvertime => _targetSeconds > 0 && _elapsedSeconds > _targetSeconds;
  bool get showingAssessment => _showingAssessment;
  bool get showingCoverageDialog => _showingCoverageDialog;
  List<int> get actualPagesCovered => _actualPagesCovered;

  /// Whether the spotlight mask feature is currently active.
  bool get isSpotlightActive => _isSpotlightActive;

  bool get sabaqDone => _sabaqDone;
  bool get sabqiDone => _sabqiDone;
  bool get manzilDone => _manzilDone;

  SelfAssessment? get sabaqAssessment => _sabaqAssessment;
  SelfAssessment? get sabqiAssessment => _sabqiAssessment;
  SelfAssessment? get manzilAssessment => _manzilAssessment;

  int get totalRepCount => _totalSessionReps;

  // Recipe-guided mode getters
  bool get isGuidedMode => _isGuidedMode;
  int get currentStepIndex => _currentStepIndex;
  int get stepRepCount => _stepRepCount;

  /// Get the recipe for the current phase (may be null/empty).
  SessionRecipe? get currentRecipe {
    final key = _currentPhase.name; // 'sabaq', 'sabqi', 'manzil'
    return _recipes[key];
  }

  /// Get the current step from the active recipe (null if no recipe or past end).
  RecipeStep? get currentStep {
    final recipe = currentRecipe;
    if (recipe == null || recipe.isEmpty) return null;
    if (_currentStepIndex >= recipe.steps.length) return null;
    return recipe.steps[_currentStepIndex];
  }

  /// Whether the current step target has been met.
  bool get isStepComplete {
    final step = currentStep;
    if (step == null) return false;
    return _stepRepCount >= step.target;
  }

  /// Whether there are recipes loaded and guided mode makes sense.
  bool get hasRecipes => _recipes.values.any((r) => r.isNotEmpty);

  bool get isSessionComplete => _sabaqDone && _sabqiDone && _manzilDone;

  /// Number of active (non-offline, non-empty) phases in this session.
  int get activePhaseCount {
    int c = 0;
    if (_plan != null) {
      if (!_plan!.isSabaqDone) c++;
      if (!_plan!.isSabqiDone) c++;
      if (!_plan!.isManzilDone) c++;
    }
    return c;
  }

  /// Current step number (1-based) among active phases.
  int get currentStepNumber {
    int step = 0;
    if (_plan != null) {
      if (!_plan!.isSabaqDone) {
        step++;
        if (_currentPhase == SessionPhase.sabaq) return step;
      }
      if (!_plan!.isSabqiDone) {
        step++;
        if (_currentPhase == SessionPhase.sabqi) return step;
      }
      if (!_plan!.isManzilDone) {
        step++;
        if (_currentPhase == SessionPhase.manzil) return step;
      }
    }
    return step;
  }

  String get currentPhaseLabel {
    switch (_currentPhase) {
      case SessionPhase.sabaq:
        return 'New Memorization';
      case SessionPhase.sabqi:
        return 'Recent Review';
      case SessionPhase.manzil:
        return 'Long-term Review';
      case SessionPhase.flashcards:
        return 'Flashcards';
    }
  }

  IconData get currentPhaseIcon {
    switch (_currentPhase) {
      case SessionPhase.sabaq:
        return LucideIcons.bookOpen;
      case SessionPhase.sabqi:
        return LucideIcons.repeat;
      case SessionPhase.manzil:
        return LucideIcons.library;
      case SessionPhase.flashcards:
        return LucideIcons.layers;
    }
  }

  // ── Session lifecycle ──

  /// Start a session with the given plan.
  ///
  /// With [reviewOnly] the session covers the plan's manzil pages and nothing
  /// else. It records no sabaq and no sabqi, so it never touches the page the
  /// person is learning.
  void startSession(DailyPlan plan, {bool reviewOnly = false}) {
    _plan = plan;
    _reviewOnly = reviewOnly;
    _isActive = true;
    _isPaused = false;
    _setElapsedSeconds(0);
    _targetSeconds = 0;
    _repCount = 0;
    _totalSessionReps = 0;
    _sabaqAssessment = null;
    _sabqiAssessment = null;
    _manzilAssessment = null;
    // Derived: a phase counts as already done when the user marked it
    // offline OR it was generated empty (the retired generation-time
    // auto-skip flags are replaced by these emptiness checks).
    _sabaqDone = reviewOnly || plan.isSabaqDone;
    _sabqiDone = reviewOnly || plan.isSabqiDone;
    _manzilDone = plan.isManzilDone;
    _showingAssessment = false;
    _showingCoverageDialog = false;
    _isSpotlightActive = false;
    _actualPagesCovered = [];

    // Start with the first non-offline phase
    if (!_sabaqDone) {
      _currentPhase = SessionPhase.sabaq;
    } else if (!_sabqiDone) {
      _currentPhase = SessionPhase.sabqi;
    } else if (!_manzilDone) {
      _currentPhase = SessionPhase.manzil;
    }

    // Reset guided mode state
    _currentStepIndex = 0;
    _stepRepCount = 0;

    _usageCounts?.sessionStarted();
    notifyListeners();
  }

  /// Load recipes for the current session (call after startSession).
  void loadRecipes(List<SessionRecipe> recipes) {
    _recipes = {};
    for (final r in recipes) {
      _recipes[r.phase] = r;
    }
    _currentStepIndex = 0;
    _stepRepCount = 0;
    notifyListeners();
  }

  /// Toggle between guided and free mode.
  void toggleGuidedMode() {
    _isGuidedMode = !_isGuidedMode;
    notifyListeners();
  }

  /// Toggles the Spotlight Mask state.
  void toggleSpotlightActive() {
    _isSpotlightActive = !_isSpotlightActive;
    notifyListeners();
  }

  /// Set the Spotlight Mask state explicitly.
  void setSpotlightActive(bool active) {
    if (_isSpotlightActive != active) {
      _isSpotlightActive = active;
      notifyListeners();
    }
  }

  /// Set guided mode explicitly.
  void setGuidedMode(bool guided) {
    _isGuidedMode = guided;
    notifyListeners();
  }

  /// Increment elapsed time by 1 second (called from UI timer).
  void tick() {
    if (!_isActive || _isPaused) return;
    _setElapsedSeconds(_elapsedSeconds + 1);
  }

  /// Count a repetition.
  void countRep() {
    _repCount++;
    _totalSessionReps++;
    _stepRepCount++;
    notifyListeners();
  }

  /// Reset rep counter to 0.
  void resetReps() {
    _repCount = 0;
    notifyListeners();
  }

  /// Set the countdown target in minutes.
  void setTargetTime(int minutes) {
    _targetSeconds = minutes * 60;
    notifyListeners();
  }

  /// Adjust countdown target by delta minutes (e.g., +1 or -1).
  void adjustTime(int deltaMinutes) {
    _targetSeconds = (_targetSeconds + deltaMinutes * 60).clamp(60, 7200);
    notifyListeners();
  }

  /// Toggle pause/resume.
  void togglePause() {
    _isPaused = !_isPaused;
    notifyListeners();
  }

  /// Complete the current phase and request self-assessment.
  void finishPhase() {
    _showingAssessment = true;
    notifyListeners();
  }

  /// Submit self-assessment for the current phase.
  void submitAssessment(SelfAssessment assessment) {
    switch (_currentPhase) {
      case SessionPhase.sabaq:
        _sabaqAssessment = assessment;
        _sabaqDone = true;
        _showingAssessment = false;
        // Show coverage dialog for sabaq only
        _showingCoverageDialog = true;
        _repCount = 0;
        notifyListeners();
        return; // Don't advance yet — wait for coverage input
      case SessionPhase.sabqi:
        _sabqiAssessment = assessment;
        _sabqiDone = true;
        break;
      case SessionPhase.manzil:
        _manzilAssessment = assessment;
        _manzilDone = true;
        break;
      case SessionPhase.flashcards:
        break;
    }

    _showingAssessment = false;
    _repCount = 0;

    // Move to the next incomplete phase
    if (!isSessionComplete) {
      _advanceToNextPhase();
    }

    notifyListeners();
  }

  /// Set the actual pages covered during sabaq and advance.
  /// [pages] is the list of page numbers actually covered.
  /// CE-9: [lastVerseLearned] and [totalVersesOnPage] track partial page progress.
  void setActualCoverage(
    List<int> pages, {
    int? lastVerseLearned,
    int? totalVersesOnPage,
  }) {
    _actualPagesCovered = pages;
    _lastVerseLearned = lastVerseLearned;
    _totalVersesOnPage = totalVersesOnPage;
    _showingCoverageDialog = false;

    // Move to the next incomplete phase
    if (!isSessionComplete) {
      _advanceToNextPhase();
    }

    notifyListeners();
  }

  /// Skip the current phase.
  void skipPhase() {
    switch (_currentPhase) {
      case SessionPhase.sabaq:
        _sabaqDone = true;
        break;
      case SessionPhase.sabqi:
        _sabqiDone = true;
        break;
      case SessionPhase.manzil:
        _manzilDone = true;
        break;
      case SessionPhase.flashcards:
        break;
    }
    _repCount = 0;
    _stepRepCount = 0;
    _currentStepIndex = 0;
    _showingAssessment = false;

    if (!isSessionComplete) {
      _advanceToNextPhase();
    }
    notifyListeners();
  }

  /// Advance to next step in the recipe (guided mode).
  void nextStep() {
    final recipe = currentRecipe;
    if (recipe == null || recipe.isEmpty) return;
    if (_currentStepIndex < recipe.steps.length - 1) {
      _currentStepIndex++;
      _stepRepCount = 0;
      notifyListeners();
    }
  }

  /// Go back to previous step in the recipe (guided mode).
  void previousStep() {
    if (_currentStepIndex > 0) {
      _currentStepIndex--;
      _stepRepCount = 0;
      notifyListeners();
    }
  }

  /// Skip the current recipe step (guided mode).
  void skipStep() {
    nextStep();
  }

  void _advanceToNextPhase() {
    if (!_sabaqDone) {
      _currentPhase = SessionPhase.sabaq;
    } else if (!_sabqiDone) {
      _currentPhase = SessionPhase.sabqi;
    } else if (!_manzilDone) {
      _currentPhase = SessionPhase.manzil;
    }
    // Reset step tracking for the new phase
    _currentStepIndex = 0;
    _stepRepCount = 0;

    // Reset timer for the new phase's allocated minutes
    _setElapsedSeconds(0);
    if (_plan != null) {
      int phaseMinutes;
      switch (_currentPhase) {
        case SessionPhase.sabaq:
          phaseMinutes = _plan!.sabaqTargetMinutes;
          break;
        case SessionPhase.sabqi:
          phaseMinutes = _plan!.sabqiTargetMinutes;
          break;
        case SessionPhase.manzil:
          phaseMinutes = _plan!.manzilTargetMinutes;
          break;
        default:
          phaseMinutes = 0;
      }
      _targetSeconds = phaseMinutes * 60;
    }
  }

  /// Complete the session and save it to the database.
  ///
  /// Everything it needs is read before the first wait. When another account
  /// takes over meanwhile, [clearSession] runs and the save still ends in the
  /// file of the person who did the session.
  Future<SessionRecord> completeSession() async {
    final db = _db.pinned();
    final plan = _plan;
    final reviewOnly = _reviewOnly;
    final sabaqDone = _sabaqDone && !reviewOnly;
    final sabqiDone = _sabqiDone && !reviewOnly;
    final manzilDone = _manzilDone;
    final manzilAssessment = _manzilAssessment;
    final lastVerseLearned = _lastVerseLearned;
    final totalVersesOnPage = _totalVersesOnPage;

    _isActive = false;
    _isPaused = false;
    _isSpotlightActive = false;

    // Determine actual sabaq pages: use reported coverage, or fall back to planned page
    final coveredPages = _actualPagesCovered.isNotEmpty
        ? _actualPagesCovered
        : (plan != null && !reviewOnly ? [plan.sabaqPage] : <int>[]);

    final record = SessionRecord(
      id: IdGenerator.uuidV4(),
      profileId: plan?.profileId ?? '',
      date: DateTime.now().toUtc(),
      durationMinutes: (_elapsedSeconds / 60).ceil(),
      sabaqCompleted: sabaqDone,
      sabqiCompleted: sabqiDone,
      manzilCompleted: _manzilDone,
      sabaqAssessment: _sabaqAssessment,
      sabqiAssessment: _sabqiAssessment,
      manzilAssessment: _manzilAssessment,
      sabaqPage: reviewOnly ? null : plan?.sabaqPage,
      sabqiPages: reviewOnly ? [] : plan?.sabqiPages ?? [],
      manzilPages: plan?.manzilPages ?? [],
      repCount: _totalSessionReps,
    );

    // The account changed while the summary was open: nothing is left to save.
    if (plan == null) return record;

    // Save the session and — when the outbox is wired — enqueue the
    // session fact in the SAME SQLite transaction (roadmap §8 Phase 4a):
    // a crash can't separate "user saw it saved" from "it will sync".
    final fact = await _buildSessionFact(record, plan, db);
    if (_outbox != null) {
      await _outbox.saveSessionRecordAndEnqueue(
        record,
        fact,
        uid: _auth.isSignedIn ? _auth.uid : null,
        into: db,
      );
    } else {
      await db.saveSessionRecord(record);
    }
    // The next person may be a child, whose device counts nothing.
    if (db.isInUse) _usageCounts?.sessionFinished();

    // ── Save page progress with status promotion ──
    // Sabaq pages → learning (new memorization)
    if (sabaqDone) {
      for (int i = 0; i < coveredPages.length; i++) {
        final page = coveredPages[i];
        final isLastPage = i == coveredPages.length - 1;
        // Check if this page already exists (to increment reviewCount)
        final existing = await db.getAllPageProgress(plan.profileId);
        final prev = existing[page];
        await db.savePageProgress(
          PageProgress(
            pageNumber: page,
            profileId: plan.profileId,
            status: PageStatus.learning,
            lastReviewedAt: DateTime.now().toUtc(),
            reviewCount: (prev?.reviewCount ?? 0) + 1,
            lastVerseLearned: isLastPage ? lastVerseLearned : null,
            totalVersesOnPage: isLastPage ? totalVersesOnPage : null,
          ),
        );
      }
    }

    // Sabqi pages → reviewing (short-term review promotes from learning)
    if (sabqiDone) {
      final existing = await db.getAllPageProgress(plan.profileId);
      for (final page in plan.sabqiPages) {
        final prev = existing[page];
        await db.savePageProgress(
          PageProgress(
            pageNumber: page,
            profileId: plan.profileId,
            status: PageStatus.reviewing,
            lastReviewedAt: DateTime.now().toUtc(),
            reviewCount: (prev?.reviewCount ?? 0) + 1,
          ),
        );
      }
    }

    // Manzil pages → memorized (if Strong) or reviewing (if weaker)
    if (manzilDone) {
      final isStrong = manzilAssessment == SelfAssessment.strong;
      final existing = await db.getAllPageProgress(plan.profileId);
      for (final page in plan.manzilPages) {
        final prev = existing[page];
        final newStatus = isStrong
            ? PageStatus.memorized
            : PageStatus.reviewing;
        await db.savePageProgress(
          PageProgress(
            pageNumber: page,
            profileId: plan.profileId,
            status: newStatus,
            lastReviewedAt: DateTime.now().toUtc(),
            reviewCount: (prev?.reviewCount ?? 0) + 1,
            memorizedAt: isStrong ? DateTime.now().toUtc() : prev?.memorizedAt,
          ),
        );
      }
    }

    // Record as an active day
    await db.recordActiveDay(plan.profileId);

    // Generate flashcards from the pages just practiced
    try {
      final gen = CardGenerationService(db);
      final count = await gen.generateCards(plan.profileId);
      if (count > 0) {
        AppLogger.info(
          'Session',
          'Generated $count flashcards after session completion',
        );
      }
    } catch (e) {
      AppLogger.info(
        'Session',
        'Flashcard generation after session failed: $e',
      );
    }

    // ── Legacy cloud sync (fire-and-forget) ──
    // Gated by the server-served writePath flag (§8 Phase 4b task 4):
    // "legacy" users keep the direct-Firestore mirror alongside the fact
    // enqueued above; "facts" users rely on the outbox alone.
    if (_auth.isSignedIn &&
        !(_writePathStore?.isFactsUser(_auth.uid) ?? false)) {
      final profileId = plan.profileId;
      final streak = await db.getStreak(profileId);
      final allProgress = await db.getAllPageProgress(profileId);
      // Asked after the last wait. The merge of the next sign-in pushes the
      // session of an account that is no longer the one in use.
      final uid = _auth.uid;
      if (uid != null && db.isInUse) {
        unawaited(_sync.syncSession(uid, record));
        unawaited(_sync.syncStreak(uid, profileId, streak));
        // Sync all progress pages involved
        for (final page in coveredPages) {
          final p = allProgress[page];
          if (p != null) {
            unawaited(_sync.syncProgress(uid, p));
          }
        }
      }
    }

    _safeNotify();
    return record;
  }

  /// Builds the §5 session fact for [record] from live session state —
  /// including `actualPagesCovered` / verse carry-over fields the persisted
  /// [SessionRecord] cannot hold, and the client-local `date` +
  /// `tzOffsetMinutes` that drive plan keying and streak derivation.
  Future<SessionFact> _buildSessionFact(
    SessionRecord record,
    DailyPlan plan,
    HifzDatabaseService db,
  ) async {
    final now = DateTime.now();
    // Read before the wait below, which [clearSession] can fall into.
    final actualPagesCovered = _actualPagesCovered;
    final lastVerseLearned = _lastVerseLearned;
    final totalVersesOnPage = _totalVersesOnPage;
    // Plan revision = completed-session count at plan generation time (§5);
    // the session being recorded is not saved yet, so today's stored count
    // IS the revision of the plan this session ran against.
    int planRevision = 0;
    try {
      planRevision = (await db.getSessionCountForDate(
        plan.profileId,
        now,
      )).clamp(0, FactBounds.maxRevision);
    } catch (e) {
      AppLogger.warn('Session', 'Plan revision lookup failed: $e');
    }
    return SessionFact(
      id: record.id,
      coreVersion: hifzCoreVersion,
      profileId: plan.profileId,
      date:
          '${now.year.toString().padLeft(4, '0')}-'
          '${now.month.toString().padLeft(2, '0')}-'
          '${now.day.toString().padLeft(2, '0')}',
      tzOffsetMinutes: now.timeZoneOffset.inMinutes.clamp(
        FactBounds.minTzOffsetMinutes,
        FactBounds.maxTzOffsetMinutes,
      ),
      durationMinutes: record.durationMinutes.clamp(
        0,
        FactBounds.maxDurationMinutes,
      ),
      repCount: record.repCount.clamp(0, FactBounds.maxRepCount),
      sabaq: SabaqOutcome(
        completed: record.sabaqCompleted,
        assessment: record.sabaqAssessment,
        page: record.sabaqPage,
      ),
      sabqi: PhaseOutcome(
        completed: record.sabqiCompleted,
        assessment: record.sabqiAssessment,
        pages: record.sabqiPages,
      ),
      manzil: PhaseOutcome(
        completed: record.manzilCompleted,
        assessment: record.manzilAssessment,
        pages: plan.manzilPages,
      ),
      // Raw coverage — the server applies the same "empty → [sabaq.page]"
      // fallback completeSession itself uses.
      actualPagesCovered: actualPagesCovered,
      lastVerseLearned: lastVerseLearned,
      totalVersesOnPage: totalVersesOnPage,
      planId: plan.id,
      planRevision: planRevision,
      planOrigin: PlanOrigin.client,
      recordedAtUtc: record.date.toUtc(),
    );
  }

  /// Clear session state (on exit without completing).
  void clearSession() {
    _isActive = false;
    _isPaused = false;
    _plan = null;
    _setElapsedSeconds(0);
    _targetSeconds = 0;
    _repCount = 0;
    _totalSessionReps = 0;
    _showingAssessment = false;
    _showingCoverageDialog = false;
    _isSpotlightActive = false;
    _actualPagesCovered = [];
    _lastVerseLearned = null;
    _totalVersesOnPage = null;
    _recipes = {};
    _currentStepIndex = 0;
    _stepRepCount = 0;
    notifyListeners();
  }

  void _setElapsedSeconds(int value) {
    _elapsedSeconds = value;
    _elapsedSecondsNotifier.value = value;
  }

  @override
  void dispose() {
    _disposed = true;
    _db.file.removeListener(clearSession);
    _elapsedSecondsNotifier.dispose();
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_disposed) {
      super.notifyListeners();
    }
  }
}
