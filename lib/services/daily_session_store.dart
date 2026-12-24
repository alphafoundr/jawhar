import 'dart:convert';

import 'package:hifz_core/hifz_core.dart';
import 'package:sqflite/sqflite.dart';
import 'package:jawhar/services/hifz_database_service.dart';
import 'package:jawhar/services/outbox_service.dart';
import 'package:jawhar/utils/app_logger.dart';

/// What recording a session changed on the device.
typedef RecordedSession = ({
  SessionRecord record,
  List<PageProgress> pages,
  StreakData streak,
});

/// What was finished on one day. [sessions] holds the states behind the
/// records that the four-step session wrote.
typedef FinishedToday = ({
  List<SessionRecord> records,
  List<DailySession> sessions,
});

/// Keeps four-step sessions in SQLite and turns a finished one into history,
/// progress and an outbox fact.
class DailySessionStore {
  static const String _table = 'daily_sessions';
  static const String _active = 'active';
  static const String _recorded = 'recorded';
  static const String _closed = 'closed';
  static const String _unreadable = 'unreadable';

  final HifzDatabaseService _db;
  final OutboxService _outbox;

  /// Give it a [HifzDatabaseService.pinned] database, so that a session ends
  /// in the file of the person who did it.
  DailySessionStore(this._db, this._outbox);

  /// The profile's unfinished session, or null.
  Future<DailySession?> loadActive(String profileId) async {
    final db = await _db.database;
    final rows = await db.query(
      _table,
      where: 'profileId = ? AND status = ?',
      whereArgs: [profileId, _active],
      orderBy: 'updatedAt DESC',
    );
    for (final row in rows) {
      final session = _decode(row);
      if (session != null) return session;
      // Kept, so that a newer app can still read it.
      await db.update(
        _table,
        {'status': _unreadable},
        where: 'id = ?',
        whereArgs: [row['id']],
      );
    }
    return null;
  }

  DailySession? _decode(Map<String, Object?> row) {
    try {
      return DailySession.fromJson(
        jsonDecode(row['state'] as String) as Map<String, dynamic>,
      );
    } catch (e) {
      AppLogger.warn('Session', 'Unreadable session ${row['id']}: $e');
      return null;
    }
  }

  Future<void> save(DailySession session) async =>
      _write(await _db.database, session, _active);

  Future<void> _write(DatabaseExecutor db, DailySession s, String status) =>
      db.insert(_table, {
        'id': s.id,
        'profileId': s.profileId,
        'date': s.date,
        'status': status,
        'state': jsonEncode(s.toJson()),
        'updatedAt': s.lastActiveAtUtc.toIso8601String(),
      }, conflictAlgorithm: ConflictAlgorithm.replace);

  /// Whether a session already completed the stored plan.
  Future<bool> isPlanCompleted(String planId) async {
    final db = await _db.database;
    final rows = await db.query(
      'daily_plans',
      columns: ['isCompleted'],
      where: 'id = ?',
      whereArgs: [planId],
    );
    return rows.isNotEmpty && rows.first['isCompleted'] == 1;
  }

  /// Ends a session that has nothing to record.
  Future<void> close(DailySession session) async =>
      _write(await _db.database, session, _closed);

  /// Records [session]: history, page progress, active day, plan completion
  /// and the outbox fact, all in one transaction. The rules for progress and
  /// active days are the ones the server runs on the same fact.
  Future<RecordedSession> record(DailySession session, {String? uid}) async {
    final fact = SessionOutcome.factFor(
      session,
      recordedAt: session.lastActiveAtUtc,
    );
    final record = SessionOutcome.recordFor(fact);
    final pages = <PageProgress>[];
    var streak = const StreakData();

    await _outbox.saveSessionRecordAndEnqueue(
      record,
      fact,
      uid: uid,
      into: _db,
      alongside: (txn) async {
        final byProfile = [session.profileId];
        final rows = await txn.query(
          'page_progress',
          where: 'profileId = ?',
          whereArgs: byProfile,
        );
        final before = {
          for (final page in rows.map(PageProgress.fromMap))
            page.pageNumber: page,
        };
        final after = ProgressDerivation.applySessionFact(
          prior: before,
          fact: fact,
        );
        for (final page in after.values) {
          if (identical(page, before[page.pageNumber])) continue;
          pages.add(page);
          await txn.insert(
            'page_progress',
            page.toMap(),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }

        final streakRows = await txn.query(
          'streak_data',
          where: 'profileId = ?',
          whereArgs: byProfile,
        );
        final lastDay = streakRows.firstOrNull?['lastActiveDate'] as String?;
        streak = StreakDerivation.fold(
          prior: StreakData(
            totalActiveDays:
                streakRows.firstOrNull?['totalActiveDays'] as int? ?? 0,
            lastActiveDate: lastDay == null ? null : DateTime.tryParse(lastDay),
          ),
          sessions: [fact],
        );
        await txn.insert('streak_data', {
          'profileId': session.profileId,
          'totalActiveDays': streak.totalActiveDays,
          'lastActiveDate': streak.lastActiveDate?.toIso8601String(),
        }, conflictAlgorithm: ConflictAlgorithm.replace);

        await txn.update(
          'daily_plans',
          {'isCompleted': 1},
          where: 'id = ?',
          whereArgs: [session.plan.id],
        );
        await _write(txn, session, _recorded);
      },
    );
    return (record: record, pages: pages, streak: streak);
  }

  /// Saves a card's rating together with the session that moved past it, so a
  /// restart can neither ask the card again nor lose the rating.
  Future<({Flashcard card, FlashcardReview review})> rateCard(
    DailySession next,
    Flashcard card,
    FlashcardRating rating, {
    required DateTime now,
    String? uid,
  }) async {
    final updated = SrsEngine.processReview(card, rating, clock: () => now);
    final review = FlashcardReview(
      id: IdGenerator.uuidV4(),
      cardId: card.id,
      rating: rating,
      reviewedAt: now.toUtc(),
    );
    await _outbox.saveReviewAndEnqueue(
      updated,
      review,
      ReviewFact(
        id: review.id,
        coreVersion: hifzCoreVersion,
        cardId: card.id,
        rating: rating,
        reviewedAtUtc: review.reviewedAt,
        tzOffsetMinutes: next.tzOffsetMinutes,
        clientComputed: ClientComputedSrs(
          interval: updated.interval,
          easeFactor: updated.easeFactor,
        ),
      ),
      uid: uid,
      into: _db,
      alongside: (txn) => _write(txn, next, _active),
    );
    return (card: updated, review: review);
  }

  /// Saves what the person said about a similar-verses group together with
  /// the session that moved past it.
  Future<void> answerSimilarVerses(
    DailySession next,
    String groupId,
    MutashabihatStatus result,
  ) async {
    final db = await _db.database;
    await db.transaction((txn) async {
      await txn.update(
        'mutashabihat_groups',
        {'user_status': result.index},
        where: 'group_id = ?',
        whereArgs: [groupId],
      );
      await _write(txn, next, _active);
    });
  }

  /// What the profile finished on the local day of [now], in this engine and
  /// in the older session screen.
  Future<FinishedToday> finishedOn(String profileId, DateTime now) async {
    final today = SessionEngine.localDate(now);
    final db = await _db.database;
    final rows = await db.query(
      _table,
      where: 'profileId = ? AND status = ?',
      whereArgs: [profileId, _recorded],
      orderBy: 'updatedAt DESC',
      limit: 20,
    );
    // A session that ran past midnight belongs to the day it started.
    final dates = {for (final row in rows) row['id']: row['date'] as String};
    final history = await _db.getSessionHistory(profileId, limit: 20);
    return (
      records: [
        for (final record in history)
          if ((dates[record.id] ??
                  SessionEngine.localDate(record.date.toLocal())) ==
              today)
            record,
      ],
      sessions: [
        for (final row in rows)
          if (row['date'] == today) ?_decode(row),
      ],
    );
  }
}
