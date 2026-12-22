import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:jawhar/models/hifz_models.dart';
import 'package:jawhar/utils/app_logger.dart';
import 'package:jawhar/utils/id_generator.dart';

/// Steps of the first open, in order.
enum FirstOpenStep { language, riwaya, plan, signIn, done }

/// The optional plan step. Anything left out keeps the starter value.
class FirstOpenPlan {
  final int dailyMinutes;
  final int startingPage;

  /// 0 is Monday, 6 is Sunday.
  final List<int> activeDays;

  const FirstOpenPlan({
    this.dailyMinutes = 15,
    this.startingPage = 582,
    this.activeDays = const [0, 1, 2, 3, 4, 5, 6],
  });
}

/// First-open logic, without a screen: language, riwaya, an optional plan and
/// an optional sign-in last.
///
/// Every step can be skipped. A person who skips all of them gets the device
/// language, Hafs and a gentle starter plan, so Today has something to do. No
/// step needs a network. Only a person who signed in waits for the cloud, for
/// at most [cloudWait].
class FirstOpenFlow extends ChangeNotifier {
  static const int hafs = 1;
  static const int warsh = 2;

  /// Applies and stores the language ('en' or 'ar').
  final void Function(String languageCode) applyLanguage;

  /// Applies and stores the riwaya ([hafs] or [warsh]).
  final void Function(int riwaya) applyRiwaya;

  /// Whether this device has any memorisation profile.
  final Future<bool> Function() hasProfile;
  final Future<void> Function(MemoryProfile profile) createProfile;

  /// Completes with true when the account's cloud data is on this device, or
  /// when the account has none. Completes with false when that is not known.
  final Future<bool> Function() waitForCloud;

  /// Stores that the first open is over.
  final void Function() markComplete;

  /// Name of the starter profile when the account gives none.
  final String Function(String languageCode) starterName;
  final DateTime Function() now;
  final Duration cloudWait;

  FirstOpenFlow({
    required String deviceLanguage,
    required this.applyLanguage,
    required this.applyRiwaya,
    required this.hasProfile,
    required this.createProfile,
    required this.waitForCloud,
    required this.markComplete,
    required this.starterName,
    this.now = DateTime.now,
    this.cloudWait = const Duration(seconds: 10),
  }) : _language = deviceLanguage == 'ar' ? 'ar' : 'en';

  FirstOpenStep _step = FirstOpenStep.language;
  String _language;
  int _riwaya = hafs;
  bool _riwayaChosen = false;
  FirstOpenPlan? _plan;
  Future<void>? _finishing;
  bool _disposed = false;

  FirstOpenStep get step => _step;
  String get language => _language;
  int get riwaya => _riwaya;
  FirstOpenPlan? get plan => _plan;
  bool get isFinishing => _finishing != null && _step != FirstOpenStep.done;

  void chooseLanguage(String code) {
    if (_finishing != null) return;
    _language = code == 'ar' ? 'ar' : 'en';
    _notify();
  }

  void chooseRiwaya(int value) {
    if (_finishing != null) return;
    _riwaya = value == warsh ? warsh : hafs;
    _riwayaChosen = true;
    _notify();
  }

  void choosePlan(FirstOpenPlan? value) {
    if (_finishing != null) return;
    _plan = value;
    _notify();
  }

  /// Keeps the current choice and moves on. The sign-in step ends with
  /// [finish], so this does nothing there.
  void next() {
    if (_finishing != null) return;
    switch (_step) {
      case FirstOpenStep.language:
        applyLanguage(_language);
        _step = FirstOpenStep.riwaya;
      case FirstOpenStep.riwaya:
        _riwayaChosen = true;
        applyRiwaya(_riwaya);
        _step = FirstOpenStep.plan;
      case FirstOpenStep.plan:
        _step = FirstOpenStep.signIn;
      case FirstOpenStep.signIn:
      case FirstOpenStep.done:
        return;
    }
    _notify();
  }

  void back() {
    if (_finishing != null) return;
    if (_step == FirstOpenStep.language || _step == FirstOpenStep.done) return;
    _step = FirstOpenStep.values[_step.index - 1];
    _notify();
  }

  /// Ends the first open from any step. A second call joins the first one.
  ///
  /// It never fails: a person must always be able to enter the app.
  Future<void> finish({bool signedIn = false, String? accountName}) =>
      // The microtask lets `_finishing` be set before any listener runs.
      _finishing ??= Future.microtask(
        () => _finish(signedIn: signedIn, accountName: accountName),
      );

  Future<void> _finish({required bool signedIn, String? accountName}) async {
    _notify();
    applyLanguage(_language);
    // A riwaya nobody touched must not hide the one the account has.
    if (_riwayaChosen || !signedIn) applyRiwaya(_riwaya);

    try {
      // Someone who returns on a new phone has a profile in the cloud. A
      // starter profile created before it arrives would hide it, because the
      // merge matches profiles by id. When the cloud does not answer, create
      // nothing: the sync brings the profile later.
      final mayCreate = !signedIn || await _cloudAnswered();
      if (mayCreate && !await hasProfile()) {
        await createProfile(_starterProfile(accountName));
      }
    } catch (e) {
      AppLogger.warn('FirstOpen', 'starter profile not created: $e');
    }

    markComplete();
    _step = FirstOpenStep.done;
    _notify();
  }

  Future<bool> _cloudAnswered() =>
      waitForCloud().timeout(cloudWait, onTimeout: () => false);

  MemoryProfile _starterProfile(String? accountName) {
    final chosen = _plan ?? const FirstOpenPlan();
    final days = chosen.activeDays.where((d) => d >= 0 && d <= 6).toSet();
    final name = accountName?.trim() ?? '';
    final isWarsh = _riwaya == warsh;
    final today = now();
    return MemoryProfile(
      id: IdGenerator.uuidV4(),
      name: name.isEmpty ? starterName(_language) : name,
      createdAt: today,
      startDate: today,
      dailyTimeMinutes: chosen.dailyMinutes.clamp(5, 180),
      startingPage: chosen.startingPage.clamp(1, 604),
      activeDays: days.isEmpty
          ? const [0, 1, 2, 3, 4, 5, 6]
          : (days.toList()..sort()),
      pacePreference: PacePreference.gentle,
      // The default reciter must recite the chosen riwaya. Same ids as the
      // startup defaults in main.dart.
      defaultReciterId: isWarsh ? 16 : 7,
      defaultReciterSource: isWarsh
          ? ReciterSource.mp3Quran
          : ReciterSource.quranDotCom,
    );
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// A profile as text, to tell later whether the person changed it. Which
/// profile is active is not part of it.
String starterFingerprint(MemoryProfile profile) =>
    jsonEncode(profile.toMap()..remove('isActive'));
