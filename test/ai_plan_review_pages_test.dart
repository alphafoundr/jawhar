import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jawhar/models/hifz_models.dart';
import 'package:jawhar/providers/plan_provider.dart';
import 'package:jawhar/services/ai_plan_service.dart';
import 'package:jawhar/services/auth_service.dart';
import 'package:jawhar/services/cloud_sync_service.dart';
import 'package:jawhar/services/hifz_database_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Auth extends Fake implements AuthService {}

class _Sync extends Fake implements CloudSyncService {}

Map<String, dynamic> _recipe(String instruction) => {
  'steps': [
    {'action': 'recite_memory', 'instruction': instruction, 'target': 2},
  ],
  'estimatedMinutes': 10,
  'tips': <String>[],
};

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test('an AI plan reviews only pages the person has learned', () async {
    final dir = Directory.systemTemp.createTempSync('ai_plan_test_');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = HifzDatabaseService();
    addTearDown(() async {
      await db.close();
      dir.deleteSync(recursive: true);
    });

    final profile = MemoryProfile(
      id: 'p1',
      name: 'Test',
      createdAt: DateTime(2026),
      startDate: DateTime(2026),
    );
    await db.createProfile(profile);
    final yesterday = DateTime.now().toUtc().subtract(const Duration(days: 1));
    for (final (page, status) in [
      (582, PageStatus.learning),
      (562, PageStatus.memorized),
    ]) {
      await db.savePageProgress(
        PageProgress(
          pageNumber: page,
          profileId: 'p1',
          status: status,
          lastReviewedAt: yesterday,
        ),
      );
    }

    final plans = PlanProvider(
      db,
      _Auth(),
      _Sync(),
      aiPlanService: AIPlanService(
        useApiV1Ai: false,
        idTokenProvider: () async => 'token',
        callableInvoker: (_) async => {
          'plan': <String, dynamic>{
            'sabaq': <String, dynamic>{
              'page': 583,
              'lineStart': 1,
              'lineEnd': 6,
            },
            'sabqi': <String, dynamic>{
              'pages': [580, 581],
            },
            'manzil': <String, dynamic>{
              'juz': 1,
              'pages': [2, 3],
            },
          },
          'recipes': <String, dynamic>{
            'sabaq': _recipe('Read lines 1 to 6 of page 583.'),
            'sabqi': _recipe('Recite pages 580 and 581.'),
            'manzil': _recipe('Recite at a steady pace.'),
          },
          'reasoning': 'Today you review pages 580 and 581.',
        },
      ),
    );
    addTearDown(plans.dispose);
    await plans.loadOrGeneratePlan(profile);

    final plan = plans.todayPlan!;
    expect(plan.isAiGenerated, isTrue);
    expect((plan.sabaqPage, plan.sabaqLineEnd), (583, 6));
    expect(plan.sabqiPages, [582]);
    expect(plan.manzilJuz, 29);
    expect(plan.manzilPages, [562]);
    expect(plan.estimatedMinutes, profile.dailyTimeMinutes);
    expect(plan.aiReasoning, isEmpty);

    final instructions = {
      for (final recipe in plans.todayRecipes)
        recipe.phase: recipe.steps.map((step) => step.instruction).join(' '),
    };
    expect(instructions['sabaq'], 'Read lines 1 to 6 of page 583.');
    expect(instructions['sabqi'], isNot(contains('580')));
    expect(instructions['manzil'], 'Recite at a steady pace.');
  });
}
