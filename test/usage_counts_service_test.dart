// The privacy promises of the usage counts: nothing leaves the device while
// they are off, after an opt-out or while a child's profile is active, and what
// does leave carries no identity.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hifz_core/hifz_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jawhar/config/api_config.dart';
import 'package:jawhar/services/usage_counts_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory dir;
  late SharedPreferences prefs;
  late DateTime now;
  MemoryProfile? profile;
  late List<http.Request> requests;
  late Future<http.Response> Function(http.Request request) respond;
  final services = <UsageCountsService>[];

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('usage_counts_test');
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    now = DateTime(2026, 12, 22, 9);
    profile = null;
    requests = [];
    respond = (_) async => http.Response('{"counted":1}', 200);
  });

  tearDown(() async {
    for (final service in services) {
      await service.settled;
      service.dispose();
    }
    services.clear();
    await dir.delete(recursive: true);
  });

  UsageCountsService create({bool enabled = true}) {
    final service = UsageCountsService(
      prefs,
      activeProfile: () async => profile,
      enabled: enabled,
      apiBaseUrl: 'https://api.test',
      createClient: () => MockClient((request) {
        requests.add(request);
        return respond(request);
      }),
      directory: () async => dir,
      now: () => now,
    );
    services.add(service);
    return service;
  }

  File file() => File('${dir.path}/${UsageCountsService.fileName}');
  List<UsageBatch> batches() => [
    for (final r in requests)
      UsageBatch.fromJson(jsonDecode(r.body) as Map<String, dynamic>),
  ];
  List<UsageEventName> names() => [
    for (final b in batches())
      for (final e in b.events) e.name,
  ];

  Future<void> useEverything(UsageCountsService service) async {
    service
      ..start(isNewInstall: true)
      ..sessionStarted()
      ..sessionFinished()
      ..didChangeAppLifecycleState(AppLifecycleState.resumed);
    await service.settled;
  }

  test('a build does not record unless it is told to', () {
    expect(kUsageCounts, isFalse);
  });

  test('off: nothing is sent and nothing is written', () async {
    await useEverything(create(enabled: false));
    expect(requests, isEmpty);
    expect(dir.listSync(), isEmpty);
    expect(prefs.getKeys(), isEmpty);
  });

  test('opted out: nothing is sent, the number is deleted, and it stays so '
      'after a restart', () async {
    respond = (_) async => throw const SocketException('offline');
    final service = create();
    await useEverything(service);
    expect(file().existsSync(), isTrue);

    respond = (_) async => http.Response('{}', 200);
    requests.clear();
    await service.setOptedOut(true);
    expect(file().existsSync(), isFalse);
    await useEverything(service);
    await useEverything(create());

    expect(requests, isEmpty);
    expect(dir.listSync(), isEmpty);
  });

  test("a child's profile: nothing is recorded, and what was queued before "
      'is not sent', () async {
    MemoryProfile aged(int years) {
      final today = DateTime.now();
      return MemoryProfile(
        id: 'p$years',
        name: 'Test',
        createdAt: today,
        startDate: today,
        birthday: DateTime(today.year - years, today.month),
      );
    }

    // Queued offline before the child's profile exists.
    respond = (_) async => throw const SocketException('offline');
    final service = create()..start(isNewInstall: true);
    await service.settled;
    final before = file().readAsStringSync();

    respond = (_) async => http.Response('{}', 200);
    requests.clear();
    profile = aged(12);
    await useEverything(service);
    await useEverything(create());
    expect(requests, isEmpty);
    expect(file().readAsStringSync(), before);

    profile = aged(13);
    service.sessionStarted();
    await service.settled;
    expect(names(), [
      UsageEventName.appInstalled,
      UsageEventName.appActive,
      UsageEventName.sessionStarted,
    ]);
  });

  test('opting out while a request is running sends nothing more and does '
      'not write the file again', () async {
    final started = Completer<void>();
    final answer = Completer<http.Response>();
    respond = (_) {
      started.complete();
      return answer.future;
    };
    final service = create()..start(isNewInstall: true);
    await started.future;
    service.sessionStarted();
    await service.setOptedOut(true);
    answer.complete(http.Response('{}', 200));
    await service.settled;

    expect(requests, hasLength(1));
    expect(dir.listSync(), isEmpty);
  });

  test('opting back in uses a new number and is not a new install', () async {
    final service = create();
    await useEverything(service);
    final first = batches().first.installId;
    await service.setOptedOut(true);
    requests.clear();
    await service.setOptedOut(false);
    await service.settled;

    expect(names(), [UsageEventName.appActive]);
    expect(batches().single.installId, isNot(first));
  });

  test('erasing the device deletes the number and the queue, also when counts '
      'are off, and is not a new install', () async {
    respond = (_) async => throw const SocketException('offline');
    final service = create();
    await useEverything(service);
    final first = batches().first.installId;
    await service.erase();
    expect(file().existsSync(), isFalse);

    respond = (_) async => http.Response('{}', 200);
    requests.clear();
    service.sessionStarted();
    await service.settled;
    expect(names(), [UsageEventName.appActive, UsageEventName.sessionStarted]);
    expect(batches().single.installId, isNot(first));

    expect(file().existsSync(), isTrue);
    await create(enabled: false).erase();
    expect(file().existsSync(), isFalse);
  });

  test('a request carries the install number, names and days, and no '
      'credentials', () async {
    await useEverything(create());
    expect(names(), [
      UsageEventName.appInstalled,
      UsageEventName.appActive,
      UsageEventName.sessionStarted,
      UsageEventName.sessionFinished,
    ]);
    for (final request in requests) {
      expect(request.url.toString(), 'https://api.test/v1/events');
      expect(
        request.headers.keys.map((k) => k.toLowerCase()),
        everyElement(isIn(['content-type', 'content-length'])),
      );
    }
    // UsageBatch.fromJson refuses unknown fields, so parsing proves the body.
    expect(batches().map((b) => b.installId).toSet(), hasLength(1));
  });

  test('an install that existed before is not announced as new, and a day '
      'is active once', () async {
    final service = create()..start(isNewInstall: false);
    await service.settled;
    service.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await service.settled;
    expect(names(), [UsageEventName.appActive]);

    now = now.add(const Duration(days: 1));
    service.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await service.settled;
    expect(names(), [UsageEventName.appActive, UsageEventName.appActive]);
  });

  test('the number is replaced after a year, without a new install', () async {
    final service = create()..start(isNewInstall: true);
    await service.settled;
    final first = batches().first.installId;
    requests.clear();
    now = now.add(
      const Duration(days: UsageCountsService.numberMaxAgeDays + 1),
    );
    service.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await service.settled;
    expect(names(), [UsageEventName.appActive]);
    expect(batches().single.installId, isNot(first));
  });

  test('offline: events wait, the queue is bounded, old ones are dropped, '
      'and the rest goes out in batches', () async {
    respond = (_) async => throw const SocketException('offline');
    final service = create()..start(isNewInstall: false);
    await service.settled;
    for (var i = 0; i < UsageCountsService.maxQueued + 10; i++) {
      service.sessionStarted();
    }
    await service.settled;
    List<dynamic> queue() =>
        (jsonDecode(file().readAsStringSync()) as Map<String, dynamic>)['queue']
            as List<dynamic>;
    expect(queue(), hasLength(UsageCountsService.maxQueued));

    respond = (_) async => http.Response('{}', 200);
    requests.clear();
    service.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await service.settled;
    expect(batches().map((b) => b.events.length), [50, 50, 50, 50]);
    expect(queue(), isEmpty);

    respond = (_) async => http.Response('{}', 503);
    service.sessionStarted();
    await service.settled;
    expect(queue(), hasLength(1), reason: 'a server error keeps the event');
    now = now.add(const Duration(days: UsageLimits.maxAgeDays + 1));
    respond = (_) async => http.Response('{}', 403);
    requests.clear();
    service.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await service.settled;
    expect(names(), [UsageEventName.appActive], reason: 'the old one is gone');
    expect(queue(), isEmpty, reason: 'a refusal drops the batch');
  });
}
