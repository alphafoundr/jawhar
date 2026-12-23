// Usage counts against the FIRESTORE EMULATOR:
//
//   firebase emulators:exec --only firestore --project quran-app-e5e86 \
//     "cd server/api && dart test test/usage_counts_firestore_test.dart"
//
// Without the emulator the suite is SKIPPED, not silently green.

import 'dart:convert';
import 'dart:io';

import 'package:firebase_admin_sdk/firebase_admin_sdk.dart';
import 'package:hifz_core/hifz_core.dart';
import 'package:jawhar_api/config.dart';
import 'package:jawhar_api/gateway/firestore_gateway.dart';
import 'package:jawhar_api/handlers/usage_counts.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

import 'support/test_app.dart';

const _config = Config(
  gitSha: 'abc1234',
  modelId: 'm',
  projectId: 'p',
  port: 8080,
  usageCountsEnabled: true,
  adminUids: [testUid],
);

void main() {
  final emulatorHost = Platform.environment['FIRESTORE_EMULATOR_HOST'];
  final skip = (emulatorHost == null || emulatorHost.isEmpty)
      ? 'FIRESTORE_EMULATOR_HOST not set'
      : null;

  group('usage counts (emulator)', () {
    late FirebaseApp app;
    late FirestoreGateway gateway;
    late DateTime now;
    // Day totals are shared by all installs, so each test gets its own year.
    var year = 2030;

    setUpAll(() {
      app = FirebaseApp.initializeApp(
        options: const AppOptions(projectId: 'demo-jawhar-usage-test'),
      );
      gateway = FirestoreGateway(app.firestore());
    });
    tearDownAll(() => app.close());
    setUp(() => now = DateTime.utc(year++, 6, 20, 12));

    Handler handler() => buildTestHandler(
          config: _config,
          gateway: gateway,
          nowUtc: () => now,
        );

    UsageEvent event(UsageEventName name, {int daysAgo = 0}) => UsageEvent(
          id: IdGenerator.uuidV4(),
          name: name,
          day: UsageDay.of(now.subtract(Duration(days: daysAgo))),
        );

    Future<int> send(
      Handler h,
      String installId,
      List<UsageEvent> events,
    ) async {
      final response = await h(Request(
        'POST',
        Uri.parse('http://localhost/v1/events'),
        // Sent on purpose: the server must not read it.
        headers: {'authorization': 'Bearer $testToken'},
        body: jsonEncode(
          UsageBatch(installId: installId, events: events).toJson(),
        ),
      ));
      final text = await response.readAsString();
      expect(response.statusCode, 200, reason: text);
      return (jsonDecode(text) as Map<String, dynamic>)['counted'] as int;
    }

    Future<Map<String, dynamic>> report(Handler h, {int days = 30}) async {
      final response = await h(Request(
        'GET',
        Uri.parse('http://localhost/v1/admin/usage?days=$days'),
        headers: {'authorization': 'Bearer $testToken'},
      ));
      final text = await response.readAsString();
      expect(response.statusCode, 200, reason: text);
      return jsonDecode(text) as Map<String, dynamic>;
    }

    Map<String, dynamic> lastDay(Map<String, dynamic> report) =>
        (report['days'] as List<dynamic>).last as Map<String, dynamic>;

    test('two installs are counted, a resend is not', () async {
      final h = handler();
      final a = IdGenerator.uuidV4();
      final batch = [
        event(UsageEventName.appInstalled),
        event(UsageEventName.appActive),
        event(UsageEventName.sessionStarted),
        event(UsageEventName.sessionFinished),
        event(UsageEventName.sessionStarted),
      ];
      expect(await send(h, a, batch), 5);
      expect(await send(h, a, batch), 0);
      // New ids, but the same install on the same day.
      expect(
        await send(h, a, [
          event(UsageEventName.appInstalled),
          event(UsageEventName.appActive),
        ]),
        0,
      );
      expect(
        await send(h, IdGenerator.uuidV4(), [event(UsageEventName.appActive)]),
        1,
      );

      final result = await report(h, days: 2);
      expect(result['enabled'], isTrue);
      expect(result['days'], hasLength(2));
      expect(lastDay(result), {
        'day': UsageDay.of(now),
        'activeInstalls': 2,
        'sessionsStarted': 2,
        'sessionsFinished': 1,
        'installs': 1,
        'installsReachedFirstSession': 1,
      });
      expect(result['totals'], {
        'sessionsStarted': 2,
        'sessionsFinished': 1,
        'installs': 1,
        'installsReachedFirstSession': 1,
      });
    });

    test('a first session days later is credited to the install day, once; '
        'an install that was never announced is not credited', () async {
      final h = handler();
      final install = IdGenerator.uuidV4();
      await send(h, install, [event(UsageEventName.appInstalled, daysAgo: 3)]);
      await send(h, install, [event(UsageEventName.sessionStarted)]);
      await send(h, install, [event(UsageEventName.sessionStarted)]);
      await send(h, IdGenerator.uuidV4(), [
        event(UsageEventName.sessionStarted),
      ]);

      final days = (await report(h, days: 4))['days'] as List<dynamic>;
      Object? at(int index, String field) =>
          (days[index] as Map<String, dynamic>)[field];
      expect(at(0, 'installs'), 1);
      expect(at(0, 'installsReachedFirstSession'), 1);
      expect(at(3, 'installsReachedFirstSession'), 0);
      expect(at(3, 'sessionsStarted'), 3);
    });

    test('a stored event holds four fields and no account', () async {
      final install = IdGenerator.uuidV4();
      await send(handler(), install, [event(UsageEventName.appActive)]);
      final stored = await gateway.query(
        UsagePaths.events,
        whereEquals: {'installId': install},
      );
      expect(stored, hasLength(1));
      expect(
        stored.single.data.keys,
        unorderedEquals(['installId', 'name', 'day', 'expiresAt']),
      );
      expect(stored.toString(), isNot(contains(testUid)));
      final total = await gateway.getDoc(UsagePaths.dayDoc(UsageDay.of(now)));
      expect(total, {'day': UsageDay.of(now), 'activeInstalls': 1});
    });

    test('days outside the window are skipped and do not block the batch',
        () async {
      expect(
        await send(handler(), IdGenerator.uuidV4(), [
          event(UsageEventName.sessionStarted, daysAgo: 15),
          event(UsageEventName.sessionStarted, daysAgo: 14),
          event(UsageEventName.sessionStarted, daysAgo: -1),
          event(UsageEventName.sessionStarted, daysAgo: -2),
        ]),
        2,
      );
    });

    test('raw events are deleted after 30 days and the totals stay', () async {
      final h = handler();
      final install = IdGenerator.uuidV4();
      await send(h, install, [event(UsageEventName.appActive)]);
      final day = UsageDay.of(now);
      Future<int> raw() async => (await gateway.query(
            UsagePaths.events,
            whereEquals: {'installId': install},
          ))
              .length;

      now = now.add(const Duration(days: 29));
      await report(h);
      expect(await raw(), 1);

      now = now.add(const Duration(days: 2));
      await report(h);
      expect(await raw(), 0);
      expect(
        (await gateway.getDoc(UsagePaths.dayDoc(day)))!['activeInstalls'],
        1,
      );
    });
  }, skip: skip);
}
