import 'dart:io';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:flutter/foundation.dart';
import 'package:jawhar/models/hifz_models.dart';
import 'package:jawhar/models/flashcard_models.dart';
import 'package:jawhar/models/session_recipe_models.dart';
import 'package:jawhar/services/db_factory.dart';
import 'package:jawhar/utils/persisted_data_parser.dart';

/// Central SQLite database service for the Hifz program.
/// Manages profiles, page progress, session history, daily plans,
/// flashcards, and mutashabihat groups.
class HifzDatabaseService {
  /// The file every install starts with. `DeviceAccount` gives each further
  /// account on the device a file of its own.
  static const firstFile = 'hifz_data.db';
  static const _dbVersion = 9;

  final Map<String, Future<Database>> _open;
  final ValueNotifier<String> _file;

  /// The service that [pinned] was called on.
  final HifzDatabaseService? _source;

  HifzDatabaseService()
    : _open = {},
      _file = ValueNotifier(firstFile),
      _source = null;

  HifzDatabaseService._pinned(HifzDatabaseService source)
    : _open = source._open,
      _file = ValueNotifier(source._file.value),
      _source = source;

  /// The file in use. It changes only when another account takes over the
  /// device. Whoever keeps rows in memory listens to it and drops them: the
  /// listeners run inside [use], before any other code can store them.
  ValueListenable<String> get file => _file;

  /// This service, fixed on the file in use now.
  ///
  /// Take it at the start of work that waits between its reads and writes, and
  /// use it to the end. If the account changes meanwhile, the work still ends
  /// in the file of the person who began it.
  HifzDatabaseService pinned() =>
      _source == null ? HifzDatabaseService._pinned(this) : this;

  /// False on a [pinned] service once another account's file is in use.
  bool get isInUse => _source == null || _source._file.value == _file.value;

  /// Get or initialize the database.
  Future<Database> get database => prepare(_file.value);

  /// Opens a file without using it yet. An opened file stays open, so that a
  /// write that began before a switch still ends in its own file.
  Future<Database> prepare(String file) {
    final opened = _open[file];
    if (opened != null) return opened;
    final opening = _openFile(file);
    _open[file] = opening;
    // A failure must not stay, or every later call would fail with it.
    opening.then<void>((_) {}, onError: (Object _) {
      _open.remove(file);
    });
    return opening;
  }

  /// From now on every call works on [file]. [prepare] it first.
  void use(String file) => _file.value = file;

  Future<Database> _openFile(String file) async {
    if (kIsWeb) {
      return webDatabaseFactory.openDatabase(
        file,
        options: OpenDatabaseOptions(
          version: _dbVersion,
          onCreate: _onCreate,
          onUpgrade: _onUpgrade,
        ),
      );
    }

    final dbPath = await _databaseDirectory();
    final path = join(dbPath, file);

    return openDatabase(
      path,
      version: _dbVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  /// Returns a writable directory for the SQLite database.
  ///
  /// On mobile (Android/iOS) we keep using [getDatabasesPath] so existing
  /// databases are not moved. On desktop we prefer the OS application-support
  /// directory because the bundled install directory (e.g. Program Files on
  /// Windows) is read-only for regular users. If the platform binding is not
  /// initialized (e.g. unit tests), we fall back to [getDatabasesPath].
  Future<String> _databaseDirectory() async {
    if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
      try {
        final dir = await getApplicationSupportDirectory();
        final appDir = Directory(join(dir.path, 'Jawhar'));
        if (!appDir.existsSync()) {
          await appDir.create(recursive: true);
        }
        return appDir.path;
      } catch (_) {
        // path_provider requires a bound ServicesBinding; unit tests don't
        // always initialize one. Fall back to the legacy path in that case.
        return getDatabasesPath();
      }
    }
    return getDatabasesPath();
  }

  Future<void> _onCreate(Database db, int version) async {
    // ── Profiles table ──
    await db.execute('''
      CREATE TABLE profiles (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        avatarIndex INTEGER DEFAULT 0,
        createdAt TEXT NOT NULL,
        ageGroup INTEGER DEFAULT 2,
        encodingSpeed INTEGER DEFAULT 1,
        retentionStrength INTEGER DEFAULT 1,
        learningPreference INTEGER DEFAULT 0,
        dailyTimeMinutes INTEGER DEFAULT 30,
        preferredTimeOfDay INTEGER DEFAULT 0,
        goal INTEGER DEFAULT 0,
        goalDetails TEXT DEFAULT '',
        defaultReciterId INTEGER DEFAULT 7,
        defaultReciterSource INTEGER DEFAULT 0,
        startingPage INTEGER DEFAULT 582,
        startDate TEXT NOT NULL,
        isActive INTEGER DEFAULT 0,
        age INTEGER DEFAULT 25,
        activeDays TEXT DEFAULT '0,1,2,3,4,5,6',
        pacePreference INTEGER DEFAULT 1,
        hifzExperience INTEGER DEFAULT 0,
        birthday TEXT
      )
    ''');

    // ── Page progress table ──
    await db.execute('''
      CREATE TABLE page_progress (
        pageNumber INTEGER NOT NULL,
        profileId TEXT NOT NULL,
        status INTEGER DEFAULT 0,
        lastReviewedAt TEXT,
        reviewCount INTEGER DEFAULT 0,
        memorizedAt TEXT,
        lastVerseLearned INTEGER,
        totalVersesOnPage INTEGER,
        PRIMARY KEY (pageNumber, profileId),
        FOREIGN KEY (profileId) REFERENCES profiles(id) ON DELETE CASCADE
      )
    ''');

    // ── Session history table ──
    await db.execute('''
      CREATE TABLE session_history (
        id TEXT PRIMARY KEY,
        profileId TEXT NOT NULL,
        date TEXT NOT NULL,
        durationMinutes INTEGER DEFAULT 0,
        sabaqCompleted INTEGER DEFAULT 0,
        sabqiCompleted INTEGER DEFAULT 0,
        manzilCompleted INTEGER DEFAULT 0,
        sabaqAssessment INTEGER,
        sabqiAssessment INTEGER,
        manzilAssessment INTEGER,
        sabaqPage INTEGER,
        sabqiPages TEXT DEFAULT '',
        manzilPages TEXT DEFAULT '',
        repCount INTEGER DEFAULT 0,
        FOREIGN KEY (profileId) REFERENCES profiles(id) ON DELETE CASCADE
      )
    ''');

    // ── Daily plans table ──
    await db.execute('''
      CREATE TABLE daily_plans (
        id TEXT PRIMARY KEY,
        profileId TEXT NOT NULL,
        date TEXT NOT NULL,
        sabaqPage INTEGER NOT NULL,
        sabaqLineStart INTEGER DEFAULT 1,
        sabaqLineEnd INTEGER DEFAULT 15,
        sabaqTargetMinutes INTEGER DEFAULT 25,
        sabaqRepetitionTarget INTEGER DEFAULT 10,
        sabqiPages TEXT DEFAULT '',
        sabqiTargetMinutes INTEGER DEFAULT 15,
        manzilJuz INTEGER DEFAULT 30,
        manzilPages TEXT DEFAULT '',
        manzilRotationDay INTEGER DEFAULT 1,
        manzilTargetMinutes INTEGER DEFAULT 15,
        sabaqDoneOffline INTEGER DEFAULT 0,
        sabqiDoneOffline INTEGER DEFAULT 0,
        manzilDoneOffline INTEGER DEFAULT 0,
        isCompleted INTEGER DEFAULT 0,
        isAiGenerated INTEGER DEFAULT 0,
        aiReasoning TEXT,
        sabaqStartVerse INTEGER,
        FOREIGN KEY (profileId) REFERENCES profiles(id) ON DELETE CASCADE
      )
    ''');

    // ── Streak tracking table ──
    await db.execute('''
      CREATE TABLE streak_data (
        profileId TEXT PRIMARY KEY,
        totalActiveDays INTEGER DEFAULT 0,
        lastActiveDate TEXT,
        FOREIGN KEY (profileId) REFERENCES profiles(id) ON DELETE CASCADE
      )
    ''');

    // ── Manzil rotation table ──
    await db.execute('''
      CREATE TABLE manzil_rotation (
        profileId TEXT NOT NULL,
        juzNumber INTEGER NOT NULL,
        isInRotation INTEGER DEFAULT 1,
        currentDay INTEGER DEFAULT 0,
        PRIMARY KEY (profileId, juzNumber),
        FOREIGN KEY (profileId) REFERENCES profiles(id) ON DELETE CASCADE
      )
    ''');

    // ── Phase 2: Flashcards table ──
    await _createFlashcardTables(db);

    // ── AI Plan Generation: Session recipes table ──
    await _createSessionRecipesTable(db);

    // ── Sync outbox (cloud-first migration §7.2) ──
    await _createSyncOutboxTable(db);

    // ── Daily session state ──
    await _createDailySessionsTable(db);
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await _createFlashcardTables(db);
    }
    if (oldVersion < 3) {
      // CE-9: Add verse-level tracking columns
      await db.execute(
        'ALTER TABLE page_progress ADD COLUMN lastVerseLearned INTEGER',
      );
      await db.execute(
        'ALTER TABLE page_progress ADD COLUMN totalVersesOnPage INTEGER',
      );
      await db.execute(
        'ALTER TABLE daily_plans ADD COLUMN sabaqStartVerse INTEGER',
      );
    }
    if (oldVersion < 4) {
      // AI Plan Generation: new profile fields
      await db.execute(
        "ALTER TABLE profiles ADD COLUMN age INTEGER DEFAULT 25",
      );
      await db.execute(
        "ALTER TABLE profiles ADD COLUMN activeDays TEXT DEFAULT '0,1,2,3,4,5,6'",
      );
      await db.execute(
        'ALTER TABLE profiles ADD COLUMN pacePreference INTEGER DEFAULT 1',
      );
      await db.execute(
        'ALTER TABLE profiles ADD COLUMN hifzExperience INTEGER DEFAULT 0',
      );
    }
    if (oldVersion < 5) {
      // AI Plan Generation: plan metadata columns
      await db.execute(
        'ALTER TABLE daily_plans ADD COLUMN isAiGenerated INTEGER DEFAULT 0',
      );
      await db.execute('ALTER TABLE daily_plans ADD COLUMN aiReasoning TEXT');
      // Session recipes table
      await _createSessionRecipesTable(db);
    }
    if (oldVersion < 6) {
      // Ensure session_recipes table exists (was missing for some v5 users)
      await _createSessionRecipesTable(db);
    }
    if (oldVersion < 7) {
      // Birthday column for profiles
      await db.execute('ALTER TABLE profiles ADD COLUMN birthday TEXT');
    }
    if (oldVersion < 8) {
      // Cloud-first migration (roadmap §7.2): uid-partitioned sync outbox.
      await _createSyncOutboxTable(db);
    }
    if (oldVersion < 9) {
      await _createDailySessionsTable(db);
    }
  }

  /// Creates the `daily_sessions` table: one row for each four-step session,
  /// saved after every action so that a killed session can continue.
  ///
  /// `state` is `DailySession.toJson()`. `status` is `active`, `recorded`
  /// (it is in session_history and the outbox), `closed` (it ended with
  /// nothing to record) or `unreadable` (written by a newer app).
  Future<void> _createDailySessionsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS daily_sessions (
        id TEXT PRIMARY KEY,
        profileId TEXT NOT NULL,
        date TEXT NOT NULL,
        status TEXT NOT NULL,
        state TEXT NOT NULL,
        updatedAt TEXT NOT NULL,
        FOREIGN KEY (profileId) REFERENCES profiles(id) ON DELETE CASCADE
      )
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_daily_sessions_profile_status
        ON daily_sessions (profileId, status, updatedAt)
    ''');
  }

  /// Creates the `sync_outbox` table (roadmap §7.2).
  ///
  /// `uid` is load-bearing: rows are stamped with the signed-in uid at
  /// enqueue time (NULL while signed out) and only ever drained under that
  /// uid; NULL rows are adopted exactly once by the next sign-in.
  /// `entity_id` is the fact's UUID idempotency key; the UNIQUE(uid,
  /// entity_id) index makes backfill re-enqueues free (INSERT OR IGNORE).
  Future<void> _createSyncOutboxTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sync_outbox (
        seq INTEGER PRIMARY KEY AUTOINCREMENT,
        uid TEXT,
        kind TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        payload TEXT NOT NULL,
        created_at TEXT NOT NULL,
        attempts INTEGER DEFAULT 0,
        status TEXT DEFAULT 'pending',
        last_error TEXT
      )
    ''');
    await db.execute('''
      CREATE UNIQUE INDEX IF NOT EXISTS idx_sync_outbox_uid_entity
        ON sync_outbox (uid, entity_id)
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_sync_outbox_uid_status
        ON sync_outbox (uid, status, seq)
    ''');
  }

  Future<void> _createFlashcardTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS flashcards (
        id TEXT PRIMARY KEY,
        type INTEGER NOT NULL,
        profile_id TEXT NOT NULL,
        verse_key TEXT NOT NULL,
        question_data TEXT DEFAULT '{}',
        answer_data TEXT DEFAULT '{}',
        interval REAL DEFAULT 1.0,
        ease_factor REAL DEFAULT 2.5,
        due_date TEXT NOT NULL,
        last_reviewed_at TEXT,
        review_count INTEGER DEFAULT 0,
        FOREIGN KEY (profile_id) REFERENCES profiles(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS flashcard_reviews (
        id TEXT PRIMARY KEY,
        card_id TEXT NOT NULL,
        rating INTEGER NOT NULL,
        reviewed_at TEXT NOT NULL,
        FOREIGN KEY (card_id) REFERENCES flashcards(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS mutashabihat_groups (
        group_id TEXT PRIMARY KEY,
        source_verse_key TEXT NOT NULL,
        source_text TEXT DEFAULT '',
        similar_verses TEXT DEFAULT '[]',
        unique_words TEXT DEFAULT '{}',
        category INTEGER DEFAULT 0,
        difficulty TEXT DEFAULT 'medium',
        needs_context INTEGER DEFAULT 0,
        user_status INTEGER DEFAULT 0
      )
    ''');
  }

  // ════════════════════════════════════════════
  // PROFILE OPERATIONS
  // ════════════════════════════════════════════

  /// Create a new profile. Deactivates other profiles first.
  Future<void> createProfile(MemoryProfile profile) async {
    final db = await database;
    // Deactivate all other profiles
    await db.update('profiles', {'isActive': 0});
    await db.insert('profiles', profile.toMap());
    // Initialize streak data
    await db.insert('streak_data', {
      'profileId': profile.id,
      'totalActiveDays': 0,
      'lastActiveDate': null,
    });
  }

  /// Get the currently active profile, or null if none.
  Future<MemoryProfile?> getActiveProfile() async {
    final db = await database;
    final results = await db.query(
      'profiles',
      where: 'isActive = ?',
      whereArgs: [1],
      limit: 1,
    );
    if (results.isEmpty) return null;
    return MemoryProfile.fromMap(results.first);
  }

  /// Get all profiles.
  Future<List<MemoryProfile>> getAllProfiles() async {
    final db = await database;
    final results = await db.query('profiles', orderBy: 'createdAt DESC');
    return results.map(MemoryProfile.fromMap).toList();
  }

  /// Switch to a different profile.
  Future<void> switchProfile(String profileId) async {
    final db = await database;
    await db.update('profiles', {'isActive': 0});
    await db.update(
      'profiles',
      {'isActive': 1},
      where: 'id = ?',
      whereArgs: [profileId],
    );
  }

  /// Update a profile.
  Future<void> updateProfile(MemoryProfile profile) async {
    final db = await database;
    await db.update(
      'profiles',
      profile.toMap(),
      where: 'id = ?',
      whereArgs: [profile.id],
    );
  }

  /// Delete a profile and all associated data (cascade).
  Future<void> deleteProfile(String profileId) async {
    final here = pinned();
    await here.resetProgress(profileId);
    final db = await here.database;
    await db.delete('profiles', where: 'id = ?', whereArgs: [profileId]);
    await db.delete(
      'streak_data',
      where: 'profileId = ?',
      whereArgs: [profileId],
    );
    await db.delete(
      'manzil_rotation',
      where: 'profileId = ?',
      whereArgs: [profileId],
    );
  }

  // ════════════════════════════════════════════
  // PAGE PROGRESS
  // ════════════════════════════════════════════

  /// Save or update a page's progress.
  Future<void> savePageProgress(PageProgress progress) async {
    final db = await database;
    await db.insert(
      'page_progress',
      progress.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Get progress for all pages of a profile.
  Future<Map<int, PageProgress>> getAllPageProgress(String profileId) async {
    final db = await database;
    final results = await db.query(
      'page_progress',
      where: 'profileId = ?',
      whereArgs: [profileId],
    );
    final map = <int, PageProgress>{};
    for (final row in results) {
      final p = PageProgress.fromMap(row);
      map[p.pageNumber] = p;
    }
    return map;
  }

  /// Get progress for pages in a specific juz (by page range).
  Future<List<PageProgress>> getProgressForJuz(
    String profileId,
    int juzStartPage,
    int juzEndPage,
  ) async {
    final db = await database;
    final results = await db.query(
      'page_progress',
      where: 'profileId = ? AND pageNumber >= ? AND pageNumber <= ?',
      whereArgs: [profileId, juzStartPage, juzEndPage],
    );
    return results.map(PageProgress.fromMap).toList();
  }

  /// Count pages by status for a profile.
  Future<Map<PageStatus, int>> getPageStatusCounts(String profileId) async {
    final db = await database;
    final results = await db.rawQuery(
      'SELECT status, COUNT(*) as count FROM page_progress WHERE profileId = ? GROUP BY status',
      [profileId],
    );
    final counts = <PageStatus, int>{};
    for (final row in results) {
      final status = PersistedDataParser.enumValue(
        PageStatus.values,
        row['status'],
        fallback: PageStatus.notStarted,
      );
      counts[status] = row['count'] as int;
    }
    return counts;
  }

  // ════════════════════════════════════════════
  // DAILY PLANS
  // ════════════════════════════════════════════

  /// Save a daily plan.
  Future<void> saveDailyPlan(DailyPlan plan) async {
    final db = await database;
    await db.insert(
      'daily_plans',
      plan.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Get today's plan for a profile, if it exists.
  /// Returns the LATEST plan for today (important for regeneration).
  Future<DailyPlan?> getTodayPlan(String profileId) async {
    final db = await database;
    final today = DateTime.now();
    final dateStr = DateTime(
      today.year,
      today.month,
      today.day,
    ).toIso8601String();
    final results = await db.query(
      'daily_plans',
      where: 'profileId = ? AND date = ?',
      whereArgs: [profileId, dateStr],
      orderBy: 'id DESC',
      limit: 1,
    );
    if (results.isEmpty) return null;
    return DailyPlan.fromMap(results.first);
  }

  /// Delete all plans for today (used before regeneration to prevent duplicates).
  Future<void> deleteTodayPlans(String profileId) async {
    final db = await database;
    final today = DateTime.now();
    final dateStr = DateTime(
      today.year,
      today.month,
      today.day,
    ).toIso8601String();
    await db.delete(
      'daily_plans',
      where: 'profileId = ? AND date = ?',
      whereArgs: [profileId, dateStr],
    );
  }

  /// Update an existing plan (e.g., mark offline, override).
  Future<void> updateDailyPlan(DailyPlan plan) async {
    final db = await database;
    await db.update(
      'daily_plans',
      plan.toMap(),
      where: 'id = ?',
      whereArgs: [plan.id],
    );
  }

  // ════════════════════════════════════════════
  // SESSION HISTORY
  // ════════════════════════════════════════════

  /// Save a completed session.
  Future<void> saveSessionRecord(SessionRecord record) async {
    final db = await database;
    await db.insert('session_history', record.toMap());
  }

  /// Get session history for a profile (most recent first).
  Future<List<SessionRecord>> getSessionHistory(
    String profileId, {
    int limit = 30,
  }) async {
    final db = await database;
    final results = await db.query(
      'session_history',
      where: 'profileId = ?',
      whereArgs: [profileId],
      orderBy: 'date DESC',
      limit: limit,
    );
    return results.map(SessionRecord.fromMap).toList();
  }

  /// Get the last session for a profile.
  Future<SessionRecord?> getLastSession(String profileId) async {
    final sessions = await getSessionHistory(profileId, limit: 1);
    return sessions.isNotEmpty ? sessions.first : null;
  }

  /// Count sessions for a given date (CE-2: multi-session tracking).
  Future<int> getSessionCountForDate(String profileId, DateTime date) async {
    final db = await database;
    final dateStart = DateTime(date.year, date.month, date.day);
    final dateEnd = dateStart.add(const Duration(days: 1));
    final results = await db.rawQuery(
      'SELECT COUNT(*) as count FROM session_history WHERE profileId = ? AND date >= ? AND date < ?',
      [profileId, dateStart.toIso8601String(), dateEnd.toIso8601String()],
    );
    return results.isNotEmpty ? (results.first['count'] as int? ?? 0) : 0;
  }

  // ════════════════════════════════════════════
  // STREAK
  // ════════════════════════════════════════════

  /// Get streak data for a profile.
  Future<StreakData> getStreak(String profileId) async {
    final db = await database;
    final results = await db.query(
      'streak_data',
      where: 'profileId = ?',
      whereArgs: [profileId],
      limit: 1,
    );
    if (results.isEmpty) {
      return const StreakData();
    }
    final row = results.first;
    return StreakData(
      totalActiveDays: row['totalActiveDays'] as int? ?? 0,
      lastActiveDate: row['lastActiveDate'] != null
          ? DateTime.tryParse(row['lastActiveDate'] as String)
          : null,
    );
  }

  /// Record today as an active day (increments total, doesn't double-count).
  Future<void> recordActiveDay(String profileId) async {
    final here = pinned();
    final db = await here.database;
    final streak = await here.getStreak(profileId);
    final today = DateTime.now();
    final todayDate = DateTime(today.year, today.month, today.day);

    if (streak.lastActiveDate != null) {
      final lastDate = DateTime(
        streak.lastActiveDate!.year,
        streak.lastActiveDate!.month,
        streak.lastActiveDate!.day,
      );
      if (todayDate.isAtSameMomentAs(lastDate)) return; // Already counted
    }

    await db.insert('streak_data', {
      'profileId': profileId,
      'totalActiveDays': streak.totalActiveDays + 1,
      'lastActiveDate': todayDate.toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Get the number of missed *active* days since last activity.
  /// Only counts days the user was supposed to be active (not rest days).
  Future<int> getMissedDays(
    String profileId, {
    List<int> activeDays = const [0, 1, 2, 3, 4, 5, 6],
  }) async {
    final streak = await getStreak(profileId);
    if (streak.lastActiveDate == null) return 0;
    final today = DateTime.now();
    final todayDate = DateTime(today.year, today.month, today.day);
    final lastDate = DateTime(
      streak.lastActiveDate!.year,
      streak.lastActiveDate!.month,
      streak.lastActiveDate!.day,
    );

    // If all days are active, simple diff. Today is excluded — the user may
    // simply not have studied yet.
    if (activeDays.length >= 7) {
      final missed = todayDate.difference(lastDate).inDays - 1;
      return missed < 0 ? 0 : missed;
    }

    // Count only active days between lastDate and today (exclusive of both)
    int missedActiveDays = 0;
    DateTime d = lastDate.add(const Duration(days: 1));
    while (d.isBefore(todayDate)) {
      final dayIndex = d.weekday - 1; // 0=Mon..6=Sun
      if (activeDays.contains(dayIndex)) {
        missedActiveDays++;
      }
      d = d.add(const Duration(days: 1));
    }
    return missedActiveDays;
  }

  // ════════════════════════════════════════════
  // MANZIL ROTATION
  // ════════════════════════════════════════════

  /// Add a juz to the manzil rotation.
  ///
  /// ⚠ Local-only write. The rotation is server-owned state since Phase 5
  /// (`users/{uid}/meta/manzil_rotation`): any UI mutation path MUST go
  /// through `OutboxService.replaceRotationAndEnqueue` instead, which
  /// updates this table AND enqueues the `rotationChanged` fact in one
  /// transaction. Kept for the local-table plumbing only (no callers
  /// today).
  Future<void> addJuzToRotation(String profileId, int juzNumber) async {
    final db = await database;
    await db.insert('manzil_rotation', {
      'profileId': profileId,
      'juzNumber': juzNumber,
      'isInRotation': 1,
      'currentDay': 0,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Get all juz in the rotation for a profile.
  Future<List<int>> getRotationJuz(String profileId) async {
    final db = await database;
    final results = await db.query(
      'manzil_rotation',
      where: 'profileId = ? AND isInRotation = 1',
      whereArgs: [profileId],
      orderBy: 'juzNumber ASC',
    );
    return results.map((r) => r['juzNumber'] as int).toList();
  }

  /// Remove a juz from the rotation.
  ///
  /// ⚠ Local-only write — see [addJuzToRotation]: UI mutation paths must
  /// use `OutboxService.replaceRotationAndEnqueue` so the edit syncs.
  Future<void> removeJuzFromRotation(String profileId, int juzNumber) async {
    final db = await database;
    await db.update(
      'manzil_rotation',
      {'isInRotation': 0},
      where: 'profileId = ? AND juzNumber = ?',
      whereArgs: [profileId, juzNumber],
    );
  }

  // ════════════════════════════════════════════
  // FLASHCARDS
  // ════════════════════════════════════════════

  /// Save a flashcard (insert or replace).
  Future<void> saveFlashcard(Flashcard card) async {
    final db = await database;
    await db.insert(
      'flashcards',
      card.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Save multiple flashcards in a batch.
  Future<void> saveFlashcardsBatch(List<Flashcard> cards) async {
    final db = await database;
    final batch = db.batch();
    for (final card in cards) {
      batch.insert(
        'flashcards',
        card.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  /// Get all due cards for a profile (due_date <= now), ordered by priority.
  Future<List<Flashcard>> getDueFlashcards(
    String profileId, {
    int limit = 25,
  }) async {
    final db = await database;
    final now = DateTime.now().toIso8601String();
    final results = await db.query(
      'flashcards',
      where: 'profile_id = ? AND due_date <= ?',
      whereArgs: [profileId, now],
      orderBy: 'due_date ASC',
      limit: limit,
    );
    return results.map(Flashcard.fromMap).toList();
  }

  /// All of a profile's cards, due or not.
  Future<List<Flashcard>> getAllFlashcards(String profileId) async {
    final db = await database;
    final results = await db.query(
      'flashcards',
      where: 'profile_id = ?',
      whereArgs: [profileId],
    );
    return results.map(Flashcard.fromMap).toList();
  }

  /// One card, or null when it no longer exists.
  Future<Flashcard?> getFlashcard(String id) async {
    final db = await database;
    final results = await db.query(
      'flashcards',
      where: 'id = ?',
      whereArgs: [id],
    );
    return results.isEmpty ? null : Flashcard.fromMap(results.first);
  }

  /// Get total and due card counts for a profile.
  Future<Map<String, int>> getFlashcardStats(String profileId) async {
    final db = await database;
    final now = DateTime.now().toIso8601String();

    final totalResult = await db.rawQuery(
      'SELECT COUNT(*) as count FROM flashcards WHERE profile_id = ?',
      [profileId],
    );
    final dueResult = await db.rawQuery(
      'SELECT COUNT(*) as count FROM flashcards WHERE profile_id = ? AND due_date <= ?',
      [profileId, now],
    );

    return {
      'total': totalResult.first['count'] as int? ?? 0,
      'due': dueResult.first['count'] as int? ?? 0,
    };
  }

  /// Get due cards filtered by type. If type is null, returns all types (mixed).
  Future<List<Flashcard>> getDueFlashcardsByType(
    String profileId,
    FlashcardType? type, {
    int limit = 25,
  }) async {
    final db = await database;
    final now = DateTime.now().toIso8601String();
    if (type == null) {
      return getDueFlashcards(profileId, limit: limit);
    }
    final results = await db.query(
      'flashcards',
      where: 'profile_id = ? AND due_date <= ? AND type = ?',
      whereArgs: [profileId, now, type.index],
      orderBy: 'due_date ASC',
      limit: limit,
    );
    return results.map(Flashcard.fromMap).toList();
  }

  /// Get per-type due counts for a profile. Returns {FlashcardType: {total, due}}.
  Future<Map<int, Map<String, int>>> getFlashcardStatsByType(
    String profileId,
  ) async {
    final db = await database;
    final now = DateTime.now().toIso8601String();

    final totalByType = await db.rawQuery(
      'SELECT type, COUNT(*) as count FROM flashcards WHERE profile_id = ? GROUP BY type',
      [profileId],
    );
    final dueByType = await db.rawQuery(
      'SELECT type, COUNT(*) as count FROM flashcards WHERE profile_id = ? AND due_date <= ? GROUP BY type',
      [profileId, now],
    );

    final result = <int, Map<String, int>>{};
    for (final row in totalByType) {
      final type = row['type'] as int;
      result[type] = {'total': row['count'] as int? ?? 0, 'due': 0};
    }
    for (final row in dueByType) {
      final type = row['type'] as int;
      result.putIfAbsent(type, () => {'total': 0, 'due': 0});
      result[type]!['due'] = row['count'] as int? ?? 0;
    }
    return result;
  }

  /// Update a flashcard after review (new SRS state).
  Future<void> updateFlashcard(Flashcard card) async {
    final db = await database;
    await db.update(
      'flashcards',
      card.toMap(),
      where: 'id = ?',
      whereArgs: [card.id],
    );
  }

  /// Save a flashcard review event.
  Future<void> saveFlashcardReview(FlashcardReview review) async {
    final db = await database;
    await db.insert('flashcard_reviews', review.toMap());
  }

  /// Get recent review history for analytics.
  Future<List<FlashcardReview>> getRecentReviews(
    String profileId, {
    int limit = 100,
  }) async {
    final db = await database;
    final results = await db.rawQuery(
      '''SELECT fr.* FROM flashcard_reviews fr
         JOIN flashcards f ON fr.card_id = f.id
         WHERE f.profile_id = ?
         ORDER BY fr.reviewed_at DESC LIMIT ?''',
      [profileId, limit],
    );
    return results.map(FlashcardReview.fromMap).toList();
  }

  /// Get accuracy stats (percentage of strong+ok vs total reviews).
  Future<Map<String, dynamic>> getFlashcardAccuracy(String profileId) async {
    final db = await database;
    final results = await db.rawQuery(
      '''SELECT fr.rating, COUNT(*) as count FROM flashcard_reviews fr
         JOIN flashcards f ON fr.card_id = f.id
         WHERE f.profile_id = ?
         GROUP BY fr.rating''',
      [profileId],
    );

    int total = 0;
    int correct = 0;
    for (final row in results) {
      final count = row['count'] as int;
      total += count;
      final rating = PersistedDataParser.enumValue(
        FlashcardRating.values,
        row['rating'],
        fallback: FlashcardRating.strong,
      );
      if (rating == FlashcardRating.strong || rating == FlashcardRating.ok) {
        correct += count;
      }
    }

    return {
      'total': total,
      'correct': correct,
      'accuracy': total > 0 ? (correct / total * 100).round() : 0,
    };
  }

  /// Delete all flashcards for a profile.
  Future<void> deleteFlashcardsForProfile(String profileId) async {
    final db = await database;
    // Delete reviews first (no cascade on sqflite by default)
    await db.rawDelete(
      'DELETE FROM flashcard_reviews WHERE card_id IN (SELECT id FROM flashcards WHERE profile_id = ?)',
      [profileId],
    );
    await db.delete(
      'flashcards',
      where: 'profile_id = ?',
      whereArgs: [profileId],
    );
  }

  /// Check if a flashcard already exists for a given verse + type + profile.
  Future<bool> flashcardExists(
    String profileId,
    String verseKey,
    FlashcardType type,
  ) async {
    final db = await database;
    final results = await db.query(
      'flashcards',
      where: 'profile_id = ? AND verse_key = ? AND type = ?',
      whereArgs: [profileId, verseKey, type.index],
      limit: 1,
    );
    return results.isNotEmpty;
  }

  // ════════════════════════════════════════════
  // MUTASHABIHAT
  // ════════════════════════════════════════════

  /// Import mutashabihat groups in batch (initial dataset load).
  Future<void> importMutashabihatBatch(List<MutashabihatGroup> groups) async {
    final db = await database;
    final batch = db.batch();
    for (final group in groups) {
      batch.insert(
        'mutashabihat_groups',
        group.toMap(),
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
    await batch.commit(noResult: true);
  }

  /// Get all mutashabihat groups.
  Future<List<MutashabihatGroup>> getAllMutashabihat() async {
    final db = await database;
    final results = await db.query(
      'mutashabihat_groups',
      orderBy: 'source_verse_key ASC',
    );
    return results.map(MutashabihatGroup.fromMap).toList();
  }

  /// Get mutashabihat groups by user status.
  Future<List<MutashabihatGroup>> getMutashabihatByStatus(
    MutashabihatStatus status,
  ) async {
    final db = await database;
    final results = await db.query(
      'mutashabihat_groups',
      where: 'user_status = ?',
      whereArgs: [status.index],
    );
    return results.map(MutashabihatGroup.fromMap).toList();
  }

  /// Update a mutashabihat group's user status.
  Future<void> updateMutashabihatStatus(
    String groupId,
    MutashabihatStatus status,
  ) async {
    final db = await database;
    await db.update(
      'mutashabihat_groups',
      {'user_status': status.index},
      where: 'group_id = ?',
      whereArgs: [groupId],
    );
  }

  /// Get total count of imported mutashabihat groups.
  Future<int> getMutashabihatCount() async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM mutashabihat_groups',
    );
    return result.first['count'] as int? ?? 0;
  }

  /// Clear all imported mutashabihat data (for re-import with corrected data).
  Future<void> clearMutashabihat() async {
    final db = await database;
    await db.delete('mutashabihat_groups');
  }

  /// Get mutashabihat groups that involve a specific verse.
  Future<List<MutashabihatGroup>> getMutashabihatForVerse(
    String verseKey,
  ) async {
    final db = await database;
    final results = await db.query(
      'mutashabihat_groups',
      where: 'source_verse_key = ? OR similar_verses LIKE ?',
      whereArgs: [verseKey, '%$verseKey%'],
    );
    return results.map(MutashabihatGroup.fromMap).toList();
  }

  /// Reset all progress for a profile (keeps the profile itself).
  /// Erases: page_progress, session_history, daily_sessions, daily_plans,
  /// flashcards, streak data.
  Future<void> resetProgress(String profileId) async {
    final db = await database;
    await db.delete(
      'page_progress',
      where: 'profileId = ?',
      whereArgs: [profileId],
    );
    await db.delete(
      'session_history',
      where: 'profileId = ?',
      whereArgs: [profileId],
    );
    await db.delete(
      'daily_plans',
      where: 'profileId = ?',
      whereArgs: [profileId],
    );
    await db.delete(
      'daily_sessions',
      where: 'profileId = ?',
      whereArgs: [profileId],
    );
    // flashcard_reviews has no profileId — delete reviews for cards owned by this profile
    await db.rawDelete(
      'DELETE FROM flashcard_reviews WHERE card_id IN (SELECT id FROM flashcards WHERE profile_id = ?)',
      [profileId],
    );
    await db.delete(
      'flashcards',
      where: 'profile_id = ?',
      whereArgs: [profileId],
    );
    // Reset streak
    await db.delete(
      'streak_data',
      where: 'profileId = ?',
      whereArgs: [profileId],
    );
  }

  /// Whether the person did anything under a profile. A daily plan counts only
  /// when a part of it is done, because opening Today creates one. Any row in
  /// a table added later counts.
  Future<bool> hasUse(String profileId) async {
    final db = await database;
    for (final table in await _userTables(db)) {
      if (table == 'profiles') continue;
      final info = await db.rawQuery('PRAGMA table_info($table)');
      final columns = info.map((row) => row['name']).toSet();
      final String owner;
      if (columns.contains('profileId')) {
        owner = 'profileId';
      } else if (columns.contains('profile_id')) {
        owner = 'profile_id';
      } else {
        continue;
      }
      final use = switch (table) {
        'streak_data' => ' AND totalActiveDays > 0',
        // Opening Today makes cards. Only a reviewed one is the person's.
        'flashcards' =>
          ' AND id IN (SELECT card_id FROM flashcard_reviews)',
        'daily_plans' =>
          ' AND (isCompleted = 1 OR sabaqDoneOffline = 1 '
              'OR sabqiDoneOffline = 1 OR manzilDoneOffline = 1)',
        _ => '',
      };
      final rows = await db.query(
        table,
        columns: [owner],
        where: '$owner = ?$use',
        whereArgs: [profileId],
        limit: 1,
      );
      if (rows.isNotEmpty) return true;
    }
    return false;
  }

  /// Adds the account's profile to this device in one transaction. Other
  /// profiles keep their rows, and are switched off when [activate] is true.
  Future<void> restoreProfile(
    MemoryProfile profile, {
    required bool activate,
    StreakData streak = const StreakData(),
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      if (activate) await txn.update('profiles', {'isActive': 0});
      final row = {...profile.toMap(), 'isActive': activate ? 1 : 0};
      final updated = await txn.update(
        'profiles',
        row,
        where: 'id = ?',
        whereArgs: [profile.id],
      );
      if (updated == 0) await txn.insert('profiles', row);
      await txn.insert('streak_data', {
        'profileId': profile.id,
        'totalActiveDays': streak.totalActiveDays,
        'lastActiveDate': streak.lastActiveDate?.toIso8601String(),
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    });
  }

  /// Every table that holds something the person did: all of them except the
  /// bundled mutashabihat list.
  Future<List<String>> _userTables(DatabaseExecutor db) async {
    final rows = await db.query(
      'sqlite_master',
      columns: ['name'],
      where: "type = 'table'",
    );
    return [
      for (final row in rows)
        if (row['name'] case final String name
            when !name.startsWith('sqlite_') &&
                name != 'android_metadata' &&
                name != 'mutashabihat_groups')
          name,
    ];
  }

  /// Erases everything the person did on this device, in one transaction. The
  /// files of other accounts are not touched.
  ///
  /// It empties every table of [_userTables], so a table added later is erased
  /// without a change here. The bundled list carries the person's mastery
  /// marks, which go back to zero.
  Future<void> eraseUserData() async {
    final db = await database;
    await db.transaction((txn) async {
      for (final table in await _userTables(txn)) {
        await txn.delete(table);
      }
      await txn.update('mutashabihat_groups', {'user_status': 0});
    });
  }

  /// Close the database.
  Future<void> close() async {
    final opened = _open.values.toList();
    _open.clear();
    for (final db in opened) {
      await (await db).close();
    }
  }

  // ════════════════════════════════════════════
  // SESSION RECIPES (AI Plan Generation)
  // ════════════════════════════════════════════

  static Future<void> _createSessionRecipesTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS session_recipes (
        id TEXT PRIMARY KEY,
        planId TEXT NOT NULL,
        phase TEXT NOT NULL,
        stepsJson TEXT DEFAULT '[]',
        estimatedMinutes INTEGER DEFAULT 0,
        tipsJson TEXT DEFAULT '[]',
        FOREIGN KEY (planId) REFERENCES daily_plans(id) ON DELETE CASCADE
      )
    ''');
  }

  /// Save recipes for a plan (typically 3: sabaq, sabqi, manzil).
  Future<void> saveRecipes(List<SessionRecipe> recipes) async {
    final db = await database;
    final batch = db.batch();
    for (final recipe in recipes) {
      batch.insert(
        'session_recipes',
        recipe.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  /// Get all recipes for a plan.
  Future<List<SessionRecipe>> getRecipesForPlan(String planId) async {
    final db = await database;
    final results = await db.query(
      'session_recipes',
      where: 'planId = ?',
      whereArgs: [planId],
    );
    return results.map((r) => SessionRecipe.fromMap(r)).toList();
  }

  /// Delete recipes for a plan.
  Future<void> deleteRecipesForPlan(String planId) async {
    final db = await database;
    await db.delete(
      'session_recipes',
      where: 'planId = ?',
      whereArgs: [planId],
    );
  }
}
