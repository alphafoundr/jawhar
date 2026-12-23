import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jawhar/services/hifz_database_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// One row for every table of version 8.
const Map<String, Map<String, Object?>> _version8Rows = {
  'profiles': {
    'id': 'p1',
    'name': 'Test',
    'createdAt': '2026-01-01T00:00:00.000',
    'startDate': '2026-01-01T00:00:00.000',
    'isActive': 1,
    'startingPage': 562,
  },
  'page_progress': {
    'pageNumber': 562,
    'profileId': 'p1',
    'status': 1,
    'lastReviewedAt': '2026-12-20T18:00:00.000Z',
    'reviewCount': 3,
    'lastVerseLearned': 7,
    'totalVersesOnPage': 12,
  },
  'session_history': {
    'id': 's1',
    'profileId': 'p1',
    'date': '2026-12-20T18:00:00.000Z',
    'durationMinutes': 22,
    'sabaqCompleted': 1,
    'sabaqAssessment': 1,
    'sabaqPage': 562,
    'sabqiPages': '560,561',
    'repCount': 14,
  },
  'daily_plans': {
    'id': 'p1_2026-12-20T00:00:00.000',
    'profileId': 'p1',
    'date': '2026-12-20T00:00:00.000',
    'sabaqPage': 562,
    'isCompleted': 1,
    'sabaqStartVerse': 4,
  },
  'streak_data': {
    'profileId': 'p1',
    'totalActiveDays': 41,
    'lastActiveDate': '2026-12-20T00:00:00.000',
  },
  'manzil_rotation': {'profileId': 'p1', 'juzNumber': 30, 'currentDay': 2},
  'sync_outbox': {
    'uid': null,
    'kind': 'session',
    'entity_id': 's1',
    'payload': '{"kept":true}',
    'created_at': '2026-12-20T18:00:00.000Z',
  },
  'flashcards': {
    'id': 'p1_nv_67_1',
    'type': 0,
    'profile_id': 'p1',
    'verse_key': '67:1',
    'interval': 6.25,
    'ease_factor': 2.6,
    'due_date': '2026-12-26T00:00:00.000',
    'review_count': 2,
  },
  'flashcard_reviews': {
    'id': 'r1',
    'card_id': 'p1_nv_67_1',
    'rating': 0,
    'reviewed_at': '2026-12-20T18:00:00.000Z',
  },
  'mutashabihat_groups': {
    'group_id': 'g1',
    'source_verse_key': '67:1',
    'user_status': 1,
  },
  'session_recipes': {
    'id': 'rec1',
    'planId': 'p1_2026-12-20T00:00:00.000',
    'phase': 'sabaq',
  },
};

Future<Map<String, List<Map<String, Object?>>>> _allRows(Database db) async {
  final tables = await db.rawQuery(
    "SELECT name FROM sqlite_master WHERE type = 'table' "
    "AND name NOT LIKE 'sqlite_%'",
  );
  return {
    for (final table in tables)
      table['name'] as String: await db.query(table['name'] as String),
  };
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test('a version 8 user keeps every row', () async {
    final dir = Directory.systemTemp.createTempSync('migration_test_');
    addTearDown(() => dir.deleteSync(recursive: true));
    await databaseFactory.setDatabasesPath(dir.path);

    final schema = File('test/fixtures/hifz_data_v8.sql').readAsStringSync();
    final old = await databaseFactory.openDatabase(
      '${dir.path}/hifz_data.db',
      options: OpenDatabaseOptions(
        version: 8,
        onCreate: (db, _) async {
          for (final statement in schema.split(
            RegExp(r'^;\s*$', multiLine: true),
          )) {
            if (statement.trim().isNotEmpty) await db.execute(statement);
          }
        },
      ),
    );
    for (final MapEntry(key: table, value: row) in _version8Rows.entries) {
      await old.insert(table, row);
    }
    final before = await _allRows(old);
    expect(before.keys, unorderedEquals(_version8Rows.keys));
    await old.close();

    final service = HifzDatabaseService();
    addTearDown(service.close);
    final db = await service.database;

    expect(await db.getVersion(), greaterThanOrEqualTo(9));
    final after = await _allRows(db);
    for (final table in before.keys) {
      expect(after[table], before[table], reason: table);
    }
    expect(after['daily_sessions'], isEmpty);
  });
}
