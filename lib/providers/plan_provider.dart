import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:hifz_core/hifz_core.dart'
    show
        AiRecipeCheck,
        FactBounds,
        IdGenerator,
        PlanGeneratedFact,
        PlanGenerator,
        hifzCoreVersion;
import 'package:jawhar/models/hifz_models.dart';
import 'package:jawhar/models/session_recipe_models.dart';
import 'package:jawhar/services/ai_plan_service.dart';
import 'package:jawhar/services/ai_plan_validator.dart';
import 'package:jawhar/services/auth_service.dart';
import 'package:jawhar/services/cloud_sync_service.dart';
import 'package:jawhar/services/hifz_database_service.dart';
import 'package:jawhar/services/outbox_service.dart';
import 'package:jawhar/services/plan_generation_service.dart';
import 'package:jawhar/services/write_path_store.dart';
import 'package:jawhar/utils/app_logger.dart';

/// AI plan generation progress states.
enum AiProgress { idle, analyzing, generating, validating, done, fallback }

/// Manages today's daily plan state.
/// Tries AI plan generation first, falls back to deterministic.
class PlanProvider extends ChangeNotifier {
  final HifzDatabaseService _db;
  final AIPlanService? _aiService;
  final AuthService _auth;
  final CloudSyncService _sync;
  final OutboxService? _outbox;
  final WritePathStore? _writePathStore;
  final Duration? _aiWait;

  DailyPlan? _todayPlan;
  bool _isLoading = false;
  bool _hasError = false;
  bool _isRestDay = false;
  int _todaySessionCount = 0;
  List<SessionRecipe> _todayRecipes = [];
  bool _isAiGenerated = false;
  String? _aiReasoning;
  AiProgress _aiProgress = AiProgress.idle;

  int _planGen = 0;
  bool _disposed = false;

  /// [aiWait] is the longest time to wait for an AI plan before the plan made
  /// on the device is used. Null waits as long as the request itself.
  PlanProvider(
    this._db,
    this._auth,
    this._sync, {
    AIPlanService? aiPlanService,
    OutboxService? outbox,
    WritePathStore? writePathStore,
    Duration? aiWait,
  }) : _aiService = aiPlanService,
       _aiWait = aiWait,
       _outbox = outbox,
       _writePathStore = writePathStore {
    _db.file.addListener(_onAccountChanged);
  }

  /// Another account took over the device: the plan in memory, and one that is
  /// still loading, belong to the previous person.
  void _onAccountChanged() {
    _planGen++;
    _isLoading = false;
    _hasError = false;
    _isRestDay = false;
    clearPlan();
  }

  bool _isCurrent(int generation) => !_disposed && generation == _planGen;

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  // ── Getters ──

  DailyPlan? get todayPlan => _todayPlan;
  bool get isLoading => _isLoading;
  bool get hasPlan => _todayPlan != null;
  bool get hasError => _hasError;
  bool get isRestDay => _isRestDay;
  int get todaySessionCount => _todaySessionCount;
  bool get isPlanCompleted => _todayPlan?.isCompleted ?? false;
  List<SessionRecipe> get todayRecipes => _todayRecipes;
  bool get isAiGenerated => _isAiGenerated;
  String? get aiReasoning => _aiReasoning;
  AiProgress get aiProgress => _aiProgress;

  /// Check if today is a rest day for the given profile.
  /// Days are 0=Monday, 1=Tuesday, ..., 6=Sunday.
  static bool isTodayRestDay(MemoryProfile profile) {
    if (profile.activeDays.length >= 7) return false; // All days active
    final today = DateTime.now().weekday - 1; // DateTime: 1=Mon → 0-indexed
    return !profile.activeDays.contains(today);
  }

  /// Check if a specific date is a rest day.
  static bool isDateRestDay(DateTime date, List<int> activeDays) {
    if (activeDays.length >= 7) return false;
    final dayIndex = date.weekday - 1; // 0=Mon..6=Sun
    return !activeDays.contains(dayIndex);
  }

  // ── Load or generate today's plan ──

  /// Load existing plan for today, or generate a new one.
  /// If today is a rest day, no plan is generated.
  Future<void> loadOrGeneratePlan(
    MemoryProfile profile, {
    bool forceRegenerate = false,
  }) async {
    final gen = ++_planGen;
    final db = _db.pinned();
    _isLoading = true;
    _hasError = false;
    if (!_isCurrent(gen)) return;
    _safeNotify();

    // Check rest day
    _isRestDay = isTodayRestDay(profile);
    if (_isRestDay && !forceRegenerate) {
      _todayPlan = null;
      _isLoading = false;
      if (_isCurrent(gen)) _safeNotify();
      return;
    }

    try {
      // Try AI plan generation first
      bool aiSuccess = false;
      if (_aiService != null && !forceRegenerate) {
        try {
          aiSuccess = await _tryAIPlanGeneration(profile, gen, db);
          if (!_isCurrent(gen)) return;
          if (!aiSuccess) {
            _aiProgress = AiProgress.fallback;
            _safeNotify();
          }
        } catch (e) {
          AppLogger.info('Plan', 'AI plan generation failed, falling back: $e');
          if (!_isCurrent(gen)) return;
          _aiProgress = AiProgress.fallback;
          _safeNotify();
        }
      }

      // Fallback to deterministic if AI didn't work
      if (!aiSuccess) {
        // Detect whether this call actually generates a NEW plan (vs
        // returning today's stored one) — only new local generations are
        // offline plan claims (§7.4).
        DailyPlan? existingBefore;
        if (!forceRegenerate) {
          existingBefore = await db.getTodayPlan(profile.id);
          if (!_isCurrent(gen)) return;
        }
        final plan = await PlanGenerationService(
          db,
        ).generateTodayPlan(profile, forceRegenerate: forceRegenerate);
        if (!_isCurrent(gen)) return;
        _todayPlan = plan;
        _isAiGenerated = false;
        _aiReasoning = null;
        _todayRecipes = [];
        if (_todayPlan != null && (forceRegenerate || existingBefore == null)) {
          unawaited(_enqueuePlanClaim(_todayPlan!, db));
        }
      }

      // If plan exists, load any stored recipes — or generate defaults
      if (_todayPlan != null && _todayRecipes.isEmpty) {
        try {
          final recipes = await db.getRecipesForPlan(_todayPlan!.id);
          if (!_isCurrent(gen)) return;
          _todayRecipes = recipes;
        } catch (e) {
          AppLogger.info('Plan', '[AI] Recipe DB load failed: $e');
        }
        if (!_isCurrent(gen)) return;

        // No stored recipes? Generate and save defaults.
        if (_todayRecipes.isEmpty) {
          _todayRecipes = PlanGenerationService.generateDefaultRecipes(
            _todayPlan!,
          );
          try {
            await db.saveRecipes(_todayRecipes);
          } catch (e) {
            AppLogger.info('Plan', '[AI] Recipe DB save failed: $e');
          }
          if (!_isCurrent(gen)) return;
        }
      }

      // Count how many sessions were done today
      final sessionCount = await db.getSessionCountForDate(
        profile.id,
        DateTime.now(),
      );
      if (!_isCurrent(gen)) return;
      _todaySessionCount = sessionCount;
    } catch (e) {
      AppLogger.info('Plan', 'Plan generation error: $e');
      if (!_isCurrent(gen)) return;
      _hasError = true;
    }

    if (!_isCurrent(gen)) return;
    _isLoading = false;
    _safeNotify();
  }

  /// Force-regenerate today's plan (after completing a session).
  /// This ensures the next sabaq page is assigned.
  Future<void> regeneratePlan(MemoryProfile profile) async {
    _todaySessionCount++;
    await loadOrGeneratePlan(profile, forceRegenerate: true);

    // Legacy cloud sync (fire-and-forget) — skipped for "facts" users,
    // whose plan claims travel through the outbox instead.
    if (_auth.isSignedIn &&
        _todayPlan != null &&
        !(_writePathStore?.isFactsUser(_auth.uid) ?? false)) {
      unawaited(_sync.syncPlan(_auth.uid!, _todayPlan!));
    }
  }

  /// Enqueues an offline plan claim (§7.4): client-generated plans carry
  /// `revision` = completed-session count at generation time; the server
  /// reconciles highest-revision-wins per (profileId, date).
  Future<void> _enqueuePlanClaim(DailyPlan plan, HifzDatabaseService db) async {
    final outbox = _outbox;
    if (outbox == null) return;
    try {
      final revision = (await db.getSessionCountForDate(
        plan.profileId,
        DateTime.now(),
      )).clamp(0, FactBounds.maxRevision);
      final date = plan.date;
      final fact = PlanGeneratedFact(
        id: IdGenerator.uuidV4(),
        coreVersion: hifzCoreVersion,
        profileId: plan.profileId,
        date:
            '${date.year.toString().padLeft(4, '0')}-'
            '${date.month.toString().padLeft(2, '0')}-'
            '${date.day.toString().padLeft(2, '0')}',
        revision: revision,
        plan: plan,
      );
      await outbox.enqueue(
        fact,
        uid: _auth.isSignedIn ? _auth.uid : null,
        into: db,
      );
    } catch (e) {
      AppLogger.warn('Plan', 'Plan claim enqueue failed: $e');
    }
  }

  /// Generate a fresh extra session plan (CE-2).
  /// Called when the user wants to do more after completing today's plan.
  Future<void> generateExtraSession(MemoryProfile profile) async {
    final generation = ++_planGen;
    final db = _db.pinned();
    _isLoading = true;
    _safeNotify();

    try {
      // Force-create a new plan from current progress
      final plan = await PlanGenerationService(
        db,
      ).generateTodayPlan(profile, forceRegenerate: true);
      if (!_isCurrent(generation)) return;
      _todayPlan = plan;
      // Mark it as not completed (it's a fresh session)
      if (_todayPlan != null) {
        _todayPlan = _todayPlan!.copyWith(isCompleted: false);
        await db.updateDailyPlan(_todayPlan!);
        if (!_isCurrent(generation)) return;
        unawaited(_enqueuePlanClaim(_todayPlan!, db));
      }
    } catch (e) {
      AppLogger.info('Plan', 'Extra session generation error: $e');
    }

    if (_isCurrent(generation)) {
      _isLoading = false;
      _safeNotify();
    }
  }

  // ── Plan modifications ──

  /// Mark a phase as done offline ("I already did this").
  Future<void> markPhaseOffline(SessionPhase phase) async {
    if (_todayPlan == null) return;

    switch (phase) {
      case SessionPhase.sabaq:
        _todayPlan = _todayPlan!.copyWith(sabaqDoneOffline: true);
        break;
      case SessionPhase.sabqi:
        _todayPlan = _todayPlan!.copyWith(sabqiDoneOffline: true);
        break;
      case SessionPhase.manzil:
        _todayPlan = _todayPlan!.copyWith(manzilDoneOffline: true);
        break;
      case SessionPhase.flashcards:
        break; // Not applicable yet
    }

    await _db.updateDailyPlan(_todayPlan!);
    notifyListeners();
  }

  /// Mark the plan as fully completed.
  Future<void> completePlan() async {
    if (_todayPlan == null) return;
    _todayPlan = _todayPlan!.copyWith(isCompleted: true);
    await _db.updateDailyPlan(_todayPlan!);
    notifyListeners();
  }

  /// Override the plan with custom content.
  Future<void> overridePlan(DailyPlan newPlan) async {
    _todayPlan = newPlan;
    await _db.updateDailyPlan(newPlan);
    notifyListeners();
  }

  /// Clear the plan (e.g., on profile switch).
  void clearPlan() {
    _todayPlan = null;
    _todaySessionCount = 0;
    _todayRecipes = [];
    _isAiGenerated = false;
    _aiReasoning = null;
    _aiProgress = AiProgress.idle;
    notifyListeners();
  }

  // ── AI Plan Generation ──

  /// Try to generate a plan using AI. Returns true if successful.
  Future<bool> _tryAIPlanGeneration(
    MemoryProfile profile,
    int generation,
    HifzDatabaseService db,
  ) async {
    // Check if plan already exists for today
    final existing = await db.getTodayPlan(profile.id);
    if (!_isCurrent(generation)) return false;
    if (existing != null) {
      _todayPlan = existing;
      _isAiGenerated = existing.isAiGenerated;
      _aiReasoning = existing.aiReasoning;
      _aiProgress = AiProgress.done;
      return true;
    }

    // Step 1: Analyzing progress
    _aiProgress = AiProgress.analyzing;
    _safeNotify();

    // Build progress snapshot for AI context
    final allProgress = await db.getAllPageProgress(profile.id);
    if (!_isCurrent(generation)) return false;
    final sessions = await db.getSessionHistory(profile.id, limit: 10);
    if (!_isCurrent(generation)) return false;
    final recentSessions = sessions
        .map(
          (s) => {
            'date': s.date.toIso8601String(),
            'durationMinutes': s.durationMinutes,
            'sabaqCompleted': s.sabaqCompleted,
            'sabaqPage': s.sabaqPage,
            'sabaqAssessment': s.sabaqAssessment?.name,
            'repCount': s.repCount,
          },
        )
        .toList();

    final strongCount = allProgress.values
        .where((p) => p.status == PageStatus.memorized)
        .length;

    final progressSnapshot = {
      'totalPagesMemorized': allProgress.length,
      'strongPages': strongCount,
      'currentSabaqPage': profile.startingPage + allProgress.length,
    };

    // Step 2: Generating plan via AI
    _aiProgress = AiProgress.generating;
    _safeNotify();

    // Call AI
    final request = _aiService!.generatePlan(
      profile: profile,
      progressSnapshot: progressSnapshot,
      recentSessions: recentSessions,
    );
    final wait = _aiWait;
    final rawResult = await (wait == null ? request : request.timeout(wait));
    if (!_isCurrent(generation)) return false;

    // Step 3: Validating result
    _aiProgress = AiProgress.validating;
    _safeNotify();

    // Validate
    final validated = AIPlanValidator.validate(rawResult);
    final planData = validated['plan'] as Map<String, dynamic>;
    final sabaq = planData['sabaq'] as Map<String, dynamic>;
    final sabqi = planData['sabqi'] as Map<String, dynamic>? ?? {};
    final manzil = planData['manzil'] as Map<String, dynamic>? ?? {};
    final sabaqPage = sabaq['page'] as int? ?? profile.startingPage;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final planId = '${profile.id}_${today.toIso8601String()}';

    // The AI sees only counts, so its review pages are guesses. The review
    // comes from what the person has learned, as in the plan without AI.
    final rotationJuz = await db.getRotationJuz(profile.id);
    if (!_isCurrent(generation)) return false;
    final review = PlanGenerator.generate(
      profile: profile,
      progress: allProgress,
      rotationJuz: rotationJuz,
      now: now,
    );
    final sabqiPages = review.sabqiPages;
    final manzilPages = [
      for (final page in review.manzilPages)
        if (page != sabaqPage) page,
    ];
    final aiReasoning = validated['reasoning'] as String? ?? '';
    final reasoning =
        AiRecipeCheck.namesOnly(aiReasoning, [
          sabaqPage,
          ...sabqiPages,
          ...manzilPages,
        ])
        ? aiReasoning
        : '';
    final hasSabqiContent = sabqiPages.isNotEmpty;
    final hasManzilContent = manzilPages.isNotEmpty;

    // ── Smart time redistribution (mirrors deterministic logic) ──
    // Always use the full daily budget. AI suggestions are hints,
    // but the total must equal profile.dailyTimeMinutes.
    int sabaqTargetMin, sabqiTargetMin, manzilTargetMin;

    if (!hasSabqiContent && !hasManzilContent) {
      // Sabaq only → full daily budget
      sabaqTargetMin = profile.dailyTimeMinutes;
      sabqiTargetMin = 0;
      manzilTargetMin = 0;
    } else if (hasSabqiContent && !hasManzilContent) {
      // Sabaq + sabqi → 60/40 split
      sabaqTargetMin = (profile.dailyTimeMinutes * 0.60).round();
      sabqiTargetMin = profile.dailyTimeMinutes - sabaqTargetMin;
      manzilTargetMin = 0;
    } else if (!hasSabqiContent && hasManzilContent) {
      // Sabaq + manzil → 65/35 split
      sabaqTargetMin = (profile.dailyTimeMinutes * 0.65).round();
      manzilTargetMin = profile.dailyTimeMinutes - sabaqTargetMin;
      sabqiTargetMin = 0;
    } else {
      // All three phases → use AI suggestions if they add up right
      final aiTotal =
          (sabaq['targetMinutes'] as int? ?? 15) +
          (sabqi['targetMinutes'] as int? ?? 10) +
          (manzil['targetMinutes'] as int? ?? 10);
      if (aiTotal == profile.dailyTimeMinutes) {
        sabaqTargetMin = sabaq['targetMinutes'] as int? ?? 15;
        sabqiTargetMin = sabqi['targetMinutes'] as int? ?? 10;
        manzilTargetMin = manzil['targetMinutes'] as int? ?? 10;
      } else {
        // Fallback: standard 45/30/25 split
        sabaqTargetMin = (profile.dailyTimeMinutes * 0.45).round();
        sabqiTargetMin = (profile.dailyTimeMinutes * 0.30).round();
        manzilTargetMin =
            profile.dailyTimeMinutes - sabaqTargetMin - sabqiTargetMin;
      }
    }

    final plan = DailyPlan(
      id: planId,
      profileId: profile.id,
      date: today,
      sabaqPage: sabaqPage,
      sabaqLineStart: sabaq['lineStart'] as int? ?? 1,
      sabaqLineEnd: sabaq['lineEnd'] as int? ?? 15,
      sabaqRepetitionTarget: sabaq['repetitionTarget'] as int? ?? 10,
      sabaqTargetMinutes: sabaqTargetMin,
      sabqiPages: sabqiPages,
      sabqiTargetMinutes: sabqiTargetMin,
      manzilPages: manzilPages,
      manzilJuz: manzilPages.isEmpty ? 0 : review.manzilJuz,
      manzilTargetMinutes: manzilTargetMin,
      isAiGenerated: true,
      aiReasoning: reasoning,
      // Empty phases auto-skip via DailyPlan.isSabqiDone / isManzilDone —
      // the *DoneOffline flags are never set at generation time anymore.
    );

    // Save plan
    await db.saveDailyPlan(plan);
    if (!_isCurrent(generation)) return false;
    unawaited(_enqueuePlanClaim(plan, db));

    // Keep each AI recipe that fits the assigned pages. The default recipe
    // takes the place of the others.
    final aiRecipes = validated['recipes'] as Map<String, dynamic>? ?? {};
    final written = {
      'sabaq': [sabaqPage],
      'sabqi': (sabqi['pages'] as List<dynamic>?)?.cast<int>() ?? const <int>[],
      'manzil':
          (manzil['pages'] as List<dynamic>?)?.cast<int>() ?? const <int>[],
    };
    final assigned = {
      'sabaq': [sabaqPage],
      'sabqi': sabqiPages,
      'manzil': manzilPages,
    };
    _todayRecipes = [
      for (final fallback in PlanGenerationService.generateDefaultRecipes(plan))
        if (aiRecipes[fallback.phase] case final Map<String, dynamic> recipe
            when AiRecipeCheck.fits(
              recipe,
              assigned: assigned[fallback.phase]!,
              written: written[fallback.phase]!,
            ))
          SessionRecipe.fromAIResponse(
            planId: planId,
            phase: fallback.phase,
            recipeMap: recipe,
          )
        else
          fallback,
    ];
    try {
      await db.saveRecipes(_todayRecipes);
      if (!_isCurrent(generation)) return false;
    } catch (e) {
      AppLogger.info('Plan', '[AI] AI recipe save failed: $e');
    }

    _todayPlan = plan;
    _isAiGenerated = true;
    _aiReasoning = reasoning;
    _aiProgress = AiProgress.done;
    return true;
  }

  @override
  void dispose() {
    _disposed = true;
    _db.file.removeListener(_onAccountChanged);
    _planGen++;
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_disposed) {
      super.notifyListeners();
    }
  }
}
