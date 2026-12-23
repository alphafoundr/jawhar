// First open: a person who skips everything must land on a Today with work in
// it, without a network, and a returning person must never get a starter
// profile that hides their cloud data.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hifz_core/hifz_core.dart';
import 'package:jawhar/services/first_open_flow.dart';

void main() {
  late List<MemoryProfile> profiles;
  late List<String> applied;
  late int completed;
  late int cloudCalls;

  setUp(() {
    profiles = [];
    applied = [];
    completed = 0;
    cloudCalls = 0;
  });

  FirstOpenFlow flow({
    String deviceLanguage = 'en',
    Future<bool> Function()? cloud,
    Future<void> Function(MemoryProfile)? create,
  }) => FirstOpenFlow(
    deviceLanguage: deviceLanguage,
    applyLanguage: (code) => applied.add(code),
    applyRiwaya: (riwaya) => applied.add('riwaya $riwaya'),
    hasProfile: () async => profiles.isNotEmpty,
    createProfile: create ?? (profile) async => profiles.add(profile),
    waitForCloud: () {
      cloudCalls++;
      return (cloud ?? () async => true)();
    },
    markComplete: () => completed++,
    starterName: (code) => code == 'ar' ? 'صديقي' : 'Friend',
    now: () => DateTime(2026, 12, 22, 9),
    cloudWait: const Duration(milliseconds: 20),
  );

  test('skipping everything gives a profile whose Today has work, without '
      'asking the cloud', () async {
    final f = flow(deviceLanguage: 'fr');
    await f.finish();

    expect(f.step, FirstOpenStep.done);
    expect(applied, ['en', 'riwaya 1']);
    expect(completed, 1);
    expect(cloudCalls, 0);
    final profile = profiles.single;
    expect(profile.name, 'Friend');
    expect(profile.isActive, isTrue);

    final today = PlanGenerator.generate(
      profile: profile,
      progress: const {},
      rotationJuz: const [],
      now: DateTime(2026, 12, 22, 9),
    );
    expect(today.sabaqPage, 582);
    expect(today.sabaqTargetMinutes, 15);
  });

  test('goes through language, riwaya, plan and sign-in, and uses the '
      'choices', () async {
    final f = flow();
    f
      ..chooseLanguage('ar')
      ..next()
      ..chooseRiwaya(FirstOpenFlow.warsh)
      ..next()
      ..back();
    expect(f.step, FirstOpenStep.riwaya);
    f
      ..next()
      ..choosePlan(
        const FirstOpenPlan(
          dailyMinutes: 1000,
          startingPage: 0,
          activeDays: [6, 2, 9],
        ),
      )
      ..next()
      ..next();
    expect(f.step, FirstOpenStep.signIn);
    await f.finish();

    final profile = profiles.single;
    expect(profile.name, 'صديقي');
    expect(profile.dailyTimeMinutes, 180);
    expect(profile.startingPage, 1);
    expect(profile.activeDays, [2, 6]);
    expect(profile.defaultReciterId, 16);
    expect(profile.defaultReciterSource, ReciterSource.mp3Quran);
  });

  test('signed in, and the cloud profile arrives: it stays the only one',
      () async {
    final cloudProfile = MemoryProfile(
      id: 'cloud',
      name: 'Invented',
      createdAt: DateTime(2026),
      startDate: DateTime(2026),
    );
    await flow(
      cloud: () async {
        profiles.add(cloudProfile);
        return true;
      },
    ).finish(signedIn: true);

    expect(profiles, [cloudProfile]);
  });

  test('signed in with a new account: the starter takes the account name',
      () async {
    await flow().finish(signedIn: true, accountName: ' Test Person ');
    expect(profiles.single.name, 'Test Person');
  });

  test('signed in, and the cloud fails or does not answer: no starter, and the '
      'app still opens', () async {
    for (final cloud in <Future<bool> Function()>[
      () async => false,
      () => Future<bool>.error(StateError('offline')),
      () => Completer<bool>().future,
    ]) {
      final f = flow(cloud: cloud);
      await f.finish(signedIn: true);
      expect(f.step, FirstOpenStep.done);
      expect(profiles, isEmpty);
    }
    expect(completed, 3);
  });

  test('a profile that cannot be saved does not trap the person', () async {
    final f = flow(create: (_) async => throw StateError('disk full'));
    await f.finish();
    expect(f.step, FirstOpenStep.done);
    expect(completed, 1);
  });

  test('two taps create one profile, and an existing profile is kept',
      () async {
    final f = flow();
    await Future.wait([f.finish(), f.finish()]);
    expect(profiles, hasLength(1));

    await flow().finish();
    expect(profiles, hasLength(1));
  });
}
