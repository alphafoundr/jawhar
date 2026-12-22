// Guards of the usage counts, without Firestore: every request here must be
// refused before the gateway is touched.

import 'dart:convert';

import 'package:hifz_core/hifz_core.dart';
import 'package:jawhar_api/config.dart';
import 'package:jawhar_api/gateway/firestore_gateway.dart';
import 'package:jawhar_api/handlers/usage_counts.dart';
import 'package:jawhar_api/middleware/rate_limit.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

import 'support/test_app.dart';

/// Throws on any use.
class _UntouchableGateway implements FirestoreGateway {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Firestore was touched: ${invocation.memberName}');
}

const _on = Config(
  gitSha: 'abc1234',
  modelId: 'm',
  projectId: 'p',
  port: 8080,
  usageCountsEnabled: true,
  adminUids: ['someone-else'],
);

Map<String, Object?> _event([Map<String, Object?> extra = const {}]) => {
      'id': IdGenerator.uuidV4(),
      'name': 'app_active',
      'day': '2026-12-22',
      ...extra,
    };

Map<String, Object?> _batch({
  List<Object?>? events,
  Map<String, Object?> extra = const {},
}) =>
    {
      'installId': IdGenerator.uuidV4(),
      'events': events ?? [_event()],
      ...extra,
    };

Request _post(Object? body, {String? address}) => Request(
      'POST',
      Uri.parse('http://localhost/v1/events'),
      headers: {'x-forwarded-for': ?address},
      body: body is String ? body : jsonEncode(body),
    );

void main() {
  test('the switch is off by default and only "true" turns it on', () {
    expect(Config.fromEnvironment(const {}).usageCountsEnabled, isFalse);
    for (final value in ['', '1', 'yes', 'TRUE', 'false']) {
      expect(
        Config.fromEnvironment({'USAGE_COUNTS_ENABLED': value})
            .usageCountsEnabled,
        isFalse,
        reason: 'value "$value"',
      );
    }
    expect(
      Config.fromEnvironment(const {'USAGE_COUNTS_ENABLED': 'true'})
          .usageCountsEnabled,
      isTrue,
    );
  });

  test('off: a valid batch is refused and nothing is stored', () async {
    final handler = buildTestHandler(gateway: _UntouchableGateway());
    final response = await handler(_post(_batch()));
    expect(response.statusCode, 403);
    expect(await response.readAsString(), contains('usage-counts-off'));
  });

  group('on: refused before Firestore', () {
    final refused = <String, Object?>{
      'not JSON': '{',
      'not an object': <Object?>[],
      'no events': _batch(events: []),
      'too many events': _batch(
        events: List.generate(
          UsageLimits.maxEventsPerBatch + 1,
          (_) => _event(),
        ),
      ),
      'install number is not a UUID': _batch(
        extra: {'installId': 'someone@example.com'},
      ),
      'unknown event name': _batch(events: [_event({'name': 'page_opened'})]),
      'a time instead of a day': _batch(
        events: [_event({'day': '2026-12-22T10:00:00Z'})],
      ),
      'an email beside the events': _batch(
        extra: {'email': 'someone@example.com'},
      ),
      'a page inside an event': _batch(events: [_event({'page': 12})]),
    };
    refused.forEach((name, body) {
      test(name, () async {
        final handler =
            buildTestHandler(config: _on, gateway: _UntouchableGateway());
        final response = await handler(_post(body));
        expect(response.statusCode, 400);
        expect(
          await response.readAsString(),
          isNot(contains('example.com')),
          reason: 'a refused value is not echoed',
        );
      });
    });

    test('a body over the limit', () async {
      final handler =
          buildTestHandler(config: _on, gateway: _UntouchableGateway());
      final response =
          await handler(_post('x' * (UsageLimits.maxBodyBytes + 1)));
      expect(response.statusCode, 413);
    });
  });

  group('rate limits', () {
    final frozen = DateTime.utc(2026, 12, 22);
    TokenBucketRateLimiter limiter(int capacity) => TokenBucketRateLimiter(
          capacity: capacity,
          refillPerMinute: 1,
          now: () => frozen,
        );
    Future<int> send(Handler handler, String address) async =>
        (await handler(_post('{', address: address))).statusCode;

    test('per address, and a forged first address does not help', () async {
      final handler = usageEventsHandler(
        gateway: _UntouchableGateway(),
        config: _on,
        perAddress: limiter(2),
      );
      expect(await send(handler, '203.0.113.7'), 400);
      expect(await send(handler, '198.51.100.1, 203.0.113.7'), 400);
      expect(await send(handler, '198.51.100.2, 203.0.113.7'), 429);
      expect(await send(handler, '203.0.113.8'), 400);
    });

    test('for the whole instance', () async {
      final handler = usageEventsHandler(
        gateway: _UntouchableGateway(),
        config: _on,
        perInstance: limiter(2),
      );
      expect(await send(handler, '203.0.113.1'), 400);
      expect(await send(handler, '203.0.113.2'), 400);
      expect(await send(handler, '203.0.113.3'), 429);
    });
  });

  group('GET /v1/admin/usage', () {
    Future<int> status(String query, {String? token, Config? config}) async {
      final handler = buildTestHandler(
        config: config ?? _on,
        gateway: _UntouchableGateway(),
      );
      final response = await handler(
        Request(
          'GET',
          Uri.parse('http://localhost/v1/admin/usage$query'),
          headers: {if (token != null) 'authorization': 'Bearer $token'},
        ),
      );
      return response.statusCode;
    }

    test('refuses a missing token and a signed-in non-admin', () async {
      expect(await status(''), 401);
      expect(await status('', token: testToken), 403);
    });

    test('refuses a range outside 1 to 90 days', () async {
      const admin = Config(
        gitSha: 'abc1234',
        modelId: 'm',
        projectId: 'p',
        port: 8080,
        adminUids: [testUid],
      );
      for (final days in ['0', '91', 'all', '']) {
        expect(
          await status('?days=$days', token: testToken, config: admin),
          400,
          reason: 'days=$days',
        );
      }
    });
  });
}
