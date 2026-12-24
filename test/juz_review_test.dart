// A review of one juz saves the pages that were rated and nothing else. A
// mistake here overwrites the page a real person is learning.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hifz_core/hifz_core.dart';
import 'package:jawhar/providers/session_provider.dart';
import 'package:jawhar/services/auth_service.dart';
import 'package:jawhar/services/cloud_sync_service.dart';
import 'package:jawhar/services/hifz_database_service.dart';
import 'package:jawhar/services/outbox_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _SignedOut extends ChangeNotifier implements AuthService {
  @override
  String? get uid => null;

  @override
  bool get isSignedIn => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoSync extends Fake implements CloudSyncService {}

void main() {
  test('a juz review leaves the page being learned and today\'s plan as they '
      'were, on the device and in the synced fact', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = Directory.systemTemp.createTempSync('juz_review_test_');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = HifzDatabaseService();
    final outbox = OutboxService(db);
    final session = SessionProvider(
      db,
      _SignedOut(),
      _NoSync(),
      outbox: outbox,
    );
    addTearDown(() async {
      session.dispose();
      outbox.dispose();
      await db.close();
      dir.deleteSync(recursive: true);
    });

    const profileId = 'p1';
    await db.createProfile(
      MemoryProfile(
        id: profileId,
        name: 'Test',
        createdAt: DateTime(2026),
        startDate: DateTime(2026),
      ),
    );
    for (final page in [22, 25]) {
      await db.savePageProgress(
        PageProgress(
          pageNumber: page,
          profileId: profileId,
          status: PageStatus.memorized,
          memorizedAt: DateTime.utc(2026, 3),
          reviewCount: 4,
        ),
      );
    }
    await db.savePageProgress(
      PageProgress(
        pageNumber: 26,
        profileId: profileId,
        status: PageStatus.learning,
        lastReviewedAt: DateTime.utc(2026, 12, 20),
        reviewCount: 1,
        lastVerseLearned: 3,
        totalVersesOnPage: 9,
      ),
    );
    final today = DateTime.now();
    final plan = DailyPlan(
      id: '${profileId}_today',
      profileId: profileId,
      date: DateTime(today.year, today.month, today.day),
      sabaqPage: 26,
      sabqiPages: const [26],
      manzilPages: const [25, 22],
    );
    await db.saveDailyPlan(plan);
    final before = await db.getAllPageProgress(profileId);

    // The worst plan a caller could pass: it still names today's new page.
    session
      ..startSession(plan, reviewOnly: true)
      ..submitAssessment(SelfAssessment.needsWork);
    expect(session.isSessionComplete, isTrue);
    final record = await session.completeSession();

    final after = await db.getAllPageProgress(profileId);
    expect(after[26]!.toMap(), before[26]!.toMap());
    expect(after[22]!.status, PageStatus.reviewing);
    expect(after[25]!.status, PageStatus.reviewing);
    expect(after.keys, unorderedEquals([22, 25, 26]));
    expect((await db.getTodayPlan(profileId))!.isCompleted, isFalse);
    expect((await db.getSessionHistory(profileId)).single.sabaqPage, isNull);

    final queued = await (await db.database).query(
      'sync_outbox',
      where: 'entity_id = ?',
      whereArgs: [record.id],
    );
    final fact = SessionFact.fromJson(
      jsonDecode(queued.single['payload'] as String) as Map<String, dynamic>,
    );
    // What the server makes of it.
    final onServer = ProgressDerivation.applySessionFact(
      prior: before,
      fact: fact,
    );
    expect(onServer[26]!.toMap(), before[26]!.toMap());
    expect(onServer[22]!.status, PageStatus.reviewing);
    expect(onServer.keys, unorderedEquals([22, 25, 26]));
  });
}
