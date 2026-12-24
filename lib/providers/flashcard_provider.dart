import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:hifz_core/hifz_core.dart'
    show ClientComputedSrs, FactBounds, ReviewFact, hifzCoreVersion;
import 'package:jawhar/models/flashcard_models.dart';
import 'package:jawhar/services/auth_service.dart';
import 'package:jawhar/services/cloud_sync_service.dart';
import 'package:jawhar/services/hifz_database_service.dart';
import 'package:jawhar/services/mushaf_text.dart';
import 'package:jawhar/services/outbox_service.dart';
import 'package:jawhar/services/srs_engine.dart';
import 'package:jawhar/services/card_generation_service.dart';
import 'package:jawhar/services/write_path_store.dart';
import 'package:jawhar/utils/app_logger.dart';
import 'package:jawhar/utils/id_generator.dart';

/// State management for flashcard review sessions.
class FlashcardProvider extends ChangeNotifier {
  final HifzDatabaseService _db;
  final AuthService _auth;
  final CloudSyncService _sync;
  final OutboxService? _outbox;
  final WritePathStore? _writePathStore;

  List<Flashcard> _dueCards = [];
  int _currentIndex = 0;
  bool _isLoading = false;
  bool _isRevealed = false;
  bool _isSandbox = false;

  // Session stats
  int _reviewedCount = 0;
  int _strongCount = 0;
  int _okCount = 0;
  int _weakCount = 0;
  int _forgotCount = 0;

  // Dashboard stats
  Map<String, int> _stats = {'total': 0, 'due': 0};
  Map<String, dynamic> _accuracy = {'total': 0, 'correct': 0, 'accuracy': 0};
  bool _lastWeakWasMutashabihat = false;

  // Per-type stats: {FlashcardType.index: {total: X, due: Y}}
  Map<int, Map<String, int>> _statsByType = {};

  FlashcardProvider(
    this._db,
    this._auth,
    this._sync, {
    OutboxService? outbox,
    WritePathStore? writePathStore,
  }) : _outbox = outbox,
       _writePathStore = writePathStore {
    _db.file.addListener(clear);
  }

  /// Raised when another account takes over the device. Work that began before
  /// it must not touch the state after it.
  int _accountGen = 0;

  /// Forgets the cards in memory. Runs when another account takes over the
  /// device, and after the device was erased.
  void clear() {
    _accountGen++;
    _dueCards = [];
    _currentIndex = 0;
    _isLoading = false;
    _isRevealed = false;
    _isSandbox = false;
    _lastWeakWasMutashabihat = false;
    _stats = {'total': 0, 'due': 0};
    _accuracy = {'total': 0, 'correct': 0, 'accuracy': 0};
    _statsByType = {};
    _resetSessionStats();
    _safeNotify();
  }

  bool _disposed = false;

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _db.file.removeListener(clear);
    super.dispose();
  }

  // ── Getters ──

  List<Flashcard> get dueCards => _dueCards;
  int get currentIndex => _currentIndex;
  Flashcard? get currentCard =>
      _currentIndex < _dueCards.length ? _dueCards[_currentIndex] : null;
  bool get isLoading => _isLoading;
  bool get isRevealed => _isRevealed;
  bool get isSandbox => _isSandbox;
  bool get hasCards => _dueCards.isNotEmpty;
  bool get isSessionComplete => _currentIndex >= _dueCards.length;
  int get remainingCards => (_dueCards.length - _currentIndex).clamp(0, 999);

  int get reviewedCount => _reviewedCount;
  int get strongCount => _strongCount;
  int get okCount => _okCount;
  int get weakCount => _weakCount;
  int get forgotCount => _forgotCount;

  int get totalCards => _stats['total'] ?? 0;
  int get dueCardCount => _stats['due'] ?? 0;
  int get accuracyPercent => _accuracy['accuracy'] as int? ?? 0;
  bool get lastWeakWasMutashabihat => _lastWeakWasMutashabihat;
  void clearMutashabihatFlag() {
    _lastWeakWasMutashabihat = false;
    _safeNotify();
  }

  /// Get due count for a specific card type.
  int getDueCountForType(FlashcardType type) {
    return _statsByType[type.index]?['due'] ?? 0;
  }

  /// Get total count for a specific card type.
  int getTotalForType(FlashcardType type) {
    return _statsByType[type.index]?['total'] ?? 0;
  }

  // ── Actions ──

  /// Load due cards for a profile and optionally generate new ones.
  Future<void> loadDueCards(String profileId, {bool generate = true}) async {
    final account = _accountGen;
    final db = _db.pinned();
    _isLoading = true;
    _safeNotify();

    try {
      if (generate) {
        // Auto-clean old page-format cards (migration from page-based to verse-based)
        await _cleanOldFormatCards(profileId, db);

        AppLogger.info(
          'Flashcard',
          '[FlashcardProvider] Generating cards for $profileId...',
        );
        final gen = CardGenerationService(db);
        final count = await gen.generateCards(profileId);
        AppLogger.info(
          'Flashcard',
          '[FlashcardProvider] Generated $count new cards',
        );
      }

      final dueCards = await db.getDueFlashcards(profileId);
      if (account != _accountGen) return;
      _dueCards = _answerable(dueCards);
      AppLogger.info(
        'Flashcard',
        '[FlashcardProvider] Due cards loaded: ${_dueCards.length}',
      );
      _currentIndex = 0;
      _isRevealed = false;
      _isSandbox = false;
      _resetSessionStats();

      // Load dashboard stats + per-type stats
      await _loadStats(profileId, db, account);
      AppLogger.info('Flashcard', '[FlashcardProvider] Stats: $_stats');
    } catch (e, stack) {
      AppLogger.info(
        'Flashcard',
        '[FlashcardProvider] ERROR loading flashcards: $e',
      );
      AppLogger.info('Flashcard', '[FlashcardProvider] Stack: $stack');
      if (account == _accountGen) _dueCards = [];
    } finally {
      _endLoading(account);
    }
  }

  Future<void> _loadStats(
    String profileId,
    HifzDatabaseService db,
    int account,
  ) async {
    final stats = {...await db.getFlashcardStats(profileId)};
    final accuracy = await db.getFlashcardAccuracy(profileId);
    final byType = await db.getFlashcardStatsByType(profileId);
    if (MushafText.isWarsh) {
      // The due counts must agree with the cards that the review shows.
      final due = await db.getDueFlashcards(
        profileId,
        limit: stats['due'] ?? 0,
      );
      for (final card in due) {
        if (CardGenerationService.isAnswerable(card)) continue;
        stats['due'] = stats['due']! - 1;
        final counts = byType[card.type.index];
        if (counts != null) counts['due'] = (counts['due'] ?? 1) - 1;
      }
    }
    if (account != _accountGen) return;
    _stats = stats;
    _accuracy = accuracy;
    _statsByType = byType;
  }

  void _endLoading(int account) {
    if (account != _accountGen) return;
    _isLoading = false;
    _safeNotify();
  }

  /// Load due cards filtered by type for the review screen.
  /// type = null means mixed (all types).
  Future<void> loadDueCardsByType(String profileId, FlashcardType? type) async {
    final account = _accountGen;
    _isLoading = true;
    _safeNotify();

    try {
      final dueCards = await _db.pinned().getDueFlashcardsByType(
        profileId,
        type,
      );
      if (account != _accountGen) return;
      _dueCards = _answerable(dueCards);
      AppLogger.info(
        'Flashcard',
        '[FlashcardProvider] Loaded ${_dueCards.length} cards for type: ${type?.name ?? "mixed"}',
      );
      _currentIndex = 0;
      _isRevealed = false;
      _isSandbox = false;
      _resetSessionStats();
    } catch (e) {
      AppLogger.info(
        'Flashcard',
        '[FlashcardProvider] ERROR loading by type: $e',
      );
      if (account == _accountGen) _dueCards = [];
    } finally {
      _endLoading(account);
    }
  }

  /// Load playful cards for sandbox mode (no DB saves, just random practice).
  Future<void> loadPlayfulCards(String profileId, FlashcardType? type) async {
    final account = _accountGen;
    _isLoading = true;
    _safeNotify();

    try {
      final gen = CardGenerationService(_db.pinned());
      final cards = await gen.generatePlayfulCards(profileId, type, count: 10);
      if (account != _accountGen) return;
      _dueCards = cards;
      AppLogger.info(
        'Flashcard',
        '[FlashcardProvider] Loaded ${_dueCards.length} playful cards for type: ${type?.name ?? "mixed"}',
      );
      _currentIndex = 0;
      _isRevealed = false;
      _isSandbox = true;
      _resetSessionStats();
    } catch (e) {
      AppLogger.info(
        'Flashcard',
        '[FlashcardProvider] ERROR loading playful cards: $e',
      );
      if (account == _accountGen) _dueCards = [];
    } finally {
      _endLoading(account);
    }
  }

  /// Remove old page-based flashcards (verseKey starts with 'page:').
  Future<void> _cleanOldFormatCards(
    String profileId,
    HifzDatabaseService service,
  ) async {
    try {
      final db = await service.database;
      final result = await db.delete(
        'flashcards',
        where: "profile_id = ? AND verse_key LIKE 'page:%'",
        whereArgs: [profileId],
      );
      if (result > 0) {
        AppLogger.info(
          'Flashcard',
          '[FlashcardProvider] Cleaned $result old page-format cards',
        );
      }
    } catch (e) {
      AppLogger.info(
        'Flashcard',
        '[FlashcardProvider] Clean old cards error: $e',
      );
    }
  }

  /// Force-clear all flashcards and regenerate from scratch.
  Future<void> forceRegenerate(String profileId) async {
    final account = _accountGen;
    _isLoading = true;
    _safeNotify();

    try {
      AppLogger.info(
        'Flashcard',
        '[FlashcardProvider] Force regenerating — clearing old cards',
      );
      await _db.deleteFlashcardsForProfile(profileId);
      if (account != _accountGen) return;
      await loadDueCards(profileId, generate: true);
    } catch (e) {
      AppLogger.info(
        'Flashcard',
        '[FlashcardProvider] Force regenerate error: $e',
      );
      _endLoading(account);
    }
  }

  /// Refresh just the dashboard stats (without loading cards).
  Future<void> refreshStats(String profileId) async {
    await _loadStats(profileId, _db.pinned(), _accountGen);
    _safeNotify();
  }

  /// Leave out the cards that make no sense in the chosen rewaya. They stay
  /// stored, with their review history.
  static List<Flashcard> _answerable(List<Flashcard> cards) =>
      cards.where(CardGenerationService.isAnswerable).toList();

  /// Reveal the current card's answer.
  void reveal() {
    _isRevealed = true;
    _safeNotify();
  }

  /// Rate the current card and advance to the next one.
  Future<void> rate(FlashcardRating rating) async {
    if (currentCard == null) return;
    final account = _accountGen;
    final db = _db.pinned();

    final updated = SrsEngine.processReview(currentCard!, rating);

    if (!_isSandbox) {
      // Save review event — the EVENT syncs, not the computed state (§7.5)
      final review = FlashcardReview(
        id: IdGenerator.uuidV4(),
        cardId: currentCard!.id,
        rating: rating,
        reviewedAt: DateTime.now().toUtc(),
      );

      if (_outbox != null) {
        // SRS state + review event + review fact in ONE transaction.
        final fact = ReviewFact(
          id: review.id,
          coreVersion: hifzCoreVersion,
          cardId: review.cardId,
          rating: rating,
          reviewedAtUtc: review.reviewedAt,
          tzOffsetMinutes: DateTime.now().timeZoneOffset.inMinutes.clamp(
            FactBounds.minTzOffsetMinutes,
            FactBounds.maxTzOffsetMinutes,
          ),
          // Advisory telemetry only; the server's fold is canonical.
          clientComputed: ClientComputedSrs(
            interval: updated.interval,
            easeFactor: updated.easeFactor,
          ),
        );
        await _outbox.saveReviewAndEnqueue(
          updated,
          review,
          fact,
          uid: _auth.isSignedIn ? _auth.uid : null,
          into: db,
        );
      } else {
        await db.updateFlashcard(updated);
        await db.saveFlashcardReview(review);
      }
      // The review is stored with the person who gave it. The rest is about
      // the account in use.
      if (account != _accountGen) return;

      // Legacy cloud sync (fire-and-forget) — skipped for "facts" users.
      if (_auth.isSignedIn &&
          !(_writePathStore?.isFactsUser(_auth.uid) ?? false)) {
        unawaited(_sync.syncFlashcard(_auth.uid!, updated));
        unawaited(
          _sync.syncFlashcardReview(_auth.uid!, updated.profileId, review),
        );
      }
    }

    // Update session stats
    _reviewedCount++;
    switch (rating) {
      case FlashcardRating.strong:
        _strongCount++;
        break;
      case FlashcardRating.ok:
        _okCount++;
        break;
      case FlashcardRating.weak:
        _weakCount++;
        break;
      case FlashcardRating.forgot:
        _forgotCount++;
        break;
    }

    // Advance
    _currentIndex++;
    _isRevealed = false;

    // Integration trigger: check if weak/forgot card is a mutashabihat verse
    if (!_isSandbox &&
        (rating == FlashcardRating.weak || rating == FlashcardRating.forgot)) {
      _checkMutashabihatForVerse(updated.verseKey);
    } else {
      _lastWeakWasMutashabihat = false;
    }

    _safeNotify();
  }

  /// Check if a verse key has associated mutashabihat groups.
  Future<void> _checkMutashabihatForVerse(String verseKey) async {
    final account = _accountGen;
    try {
      final groups = await _db.getMutashabihatForVerse(verseKey);
      if (account != _accountGen) return;
      _lastWeakWasMutashabihat = groups.isNotEmpty;
      _safeNotify();
    } catch (e) {
      AppLogger.info(
        'Flashcard',
        '[Flashcard] Mutashabihat check failed for $verseKey: $e',
      );
      _lastWeakWasMutashabihat = false;
    }
  }

  /// Skip the current card (don't change SRS state).
  void skip() {
    _currentIndex++;
    _isRevealed = false;
    _safeNotify();
  }

  /// Reset session stats.
  void _resetSessionStats() {
    _reviewedCount = 0;
    _strongCount = 0;
    _okCount = 0;
    _weakCount = 0;
    _forgotCount = 0;
  }

  /// Estimated time for due cards.
  int get estimatedMinutes => SrsEngine.estimateMinutes(_dueCards.length);
}
