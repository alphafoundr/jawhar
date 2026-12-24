import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:hifz_core/hifz_core.dart'
    show
        AgeGroup,
        IdGenerator,
        MemoryProfile,
        UsageBatch,
        UsageDay,
        UsageEvent,
        UsageEventName,
        UsageLimits;
import 'package:http/http.dart' as http;
import 'package:jawhar/config/api_config.dart';
import 'package:jawhar/utils/app_logger.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Records usage counts: the four events of [UsageEventName] and nothing else.
///
/// It does nothing at all unless the build turns it on ([kUsageCounts]) and
/// the person has not opted out: no file, no install number, no request.
///
/// While the active profile is a child's (under 13) it records nothing and
/// sends nothing, not even what was queued before. No profile yet, or a
/// profile without a known age, is counted.
///
/// Events go to a file on the device first and are sent when the app starts,
/// comes back to the foreground or records something. Offline they wait, at
/// most [maxQueued] of them for at most [UsageLimits.maxAgeDays] days. Every
/// public call returns at once and never throws, so the app never waits on
/// this.
///
/// Requests carry no account token and no App Check token, so the server
/// cannot tell who sent them.
///
/// The install number lives in its own file and not in `hifz_data.db`,
/// because Android backs the database up and would bring the number back after
/// a reinstall. `android/app/src/main/res/xml/` excludes this file from
/// backups, and the Windows uninstaller deletes it.
class UsageCountsService extends ChangeNotifier with WidgetsBindingObserver {
  UsageCountsService(
    this._prefs, {
    required Future<MemoryProfile?> Function() activeProfile,
    bool enabled = kUsageCounts,
    String apiBaseUrl = kJawharApiBaseUrl,
    http.Client Function() createClient = http.Client.new,
    Future<Directory> Function() directory = getApplicationSupportDirectory,
    DateTime Function() now = DateTime.now,
    Duration requestTimeout = const Duration(seconds: 10),
  }) : _enabled = enabled && !kIsWeb && apiBaseUrl.isNotEmpty,
       _eventsUri = Uri.parse('$apiBaseUrl/v1/events'),
       _activeProfile = activeProfile,
       _createClient = createClient,
       _directory = directory,
       _now = now,
       _requestTimeout = requestTimeout,
       _optedOut = _prefs.getBool(_optOutKey) ?? false;

  static const String fileName = 'usage_counts.json';
  static const int maxQueued = 200;

  /// Age at which the install number is replaced. The French regulator accepts
  /// an opt-out for audience counts only when the number lives at most 13
  /// months (`docs/privacy/usage-counts.md`).
  static const int numberMaxAgeDays = 365;

  static const String _optOutKey = 'usage_counts_opt_out';

  /// Set once this device has had an install number, so that opting out and in
  /// again is not counted as a new install.
  static const String _seenKey = 'usage_counts_seen';

  final SharedPreferences _prefs;
  final bool _enabled;
  final Uri _eventsUri;
  final Future<MemoryProfile?> Function() _activeProfile;
  final http.Client Function() _createClient;
  final Future<Directory> Function() _directory;
  final DateTime Function() _now;
  final Duration _requestTimeout;

  bool _optedOut;
  bool _isNewInstall = false;
  bool _observing = false;
  bool _sending = false;

  /// File work runs one step at a time through this chain.
  Future<void> _fileWork = Future.value();
  Future<void> _lastWork = Future.value();

  /// Whether the settings screen should show the switch at all.
  bool get isAvailable => _enabled;

  bool get optedOut => _optedOut;

  bool get _active => _enabled && !_optedOut;

  /// Reads the profile each time, because it can change between two events.
  /// When the read fails the caller skips the count.
  Future<bool> _isChildActive() async {
    final profile = await _activeProfile();
    if (profile == null) return false;
    // The stored age group is not updated on birthdays, so it only decides
    // for older profiles that have no birthday.
    return profile.age < 13 ||
        (profile.birthday == null && profile.ageGroup == AgeGroup.child);
  }

  /// Call once at app start.
  void start({required bool isNewInstall}) {
    if (!_enabled) return;
    if (_optedOut) {
      // The app may have been killed between the choice and the delete.
      unawaited(_deleteFile());
    }
    _isNewInstall = isNewInstall;
    if (!_observing) {
      _observing = true;
      WidgetsBinding.instance.addObserver(this);
    }
    _record(null);
  }

  void sessionStarted() => _record(UsageEventName.sessionStarted);
  void sessionFinished() => _record(UsageEventName.sessionFinished);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _record(null);
  }

  /// Opting out stops recording and sending at once, then deletes the install
  /// number and everything queued. Nothing is sent to announce it. A request
  /// already on its way cannot be called back. Opting back in starts with a
  /// new number.
  Future<void> setOptedOut(bool value) async {
    if (value == _optedOut) return;
    _optedOut = value;
    notifyListeners();
    await _prefs.setBool(_optOutKey, value);
    if (value) {
      await _deleteFile();
    } else {
      _record(null);
    }
  }

  /// Deletes the install number and everything queued, for the person who
  /// erases this device. The choice to opt out stays. If the app counts on, it
  /// makes a new number and does not announce a new install.
  ///
  /// Also when counts are off, because an earlier build may have left the
  /// file. Unlike the other calls it throws when it fails.
  Future<void> erase() async {
    if (kIsWeb) return;
    await _onFile(_removeFile);
  }

  /// Completes when the work started so far is done, sending included.
  @visibleForTesting
  Future<void> get settled async {
    Future<void> seen;
    do {
      seen = _lastWork;
      await seen;
    } while (!identical(seen, _lastWork));
  }

  @override
  void dispose() {
    if (_observing) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Queues [name] when given, marks the day active, then sends the queue.
  void _record(UsageEventName? name) {
    if (!_active) return;
    final day = UsageDay.of(_now());
    final work = _queueAndSend(name, day);
    _lastWork = Future.wait([_lastWork, work]);
    unawaited(_lastWork);
  }

  Future<void> _queueAndSend(UsageEventName? name, String day) async {
    try {
      if (await _isChildActive()) return;
      await _onFile(() => _queue(name, day));
      await _send();
    } catch (e) {
      // A lost count is fine. A disturbed session is not.
      AppLogger.warn('UsageCounts', 'Skipped: ${e.runtimeType}');
    }
  }

  Future<void> _queue(UsageEventName? name, String day) async {
    if (!_active) return; // opted out while this waited
    var state = await _load();
    final names = <UsageEventName>[];
    if (state == null) {
      state = _UsageState(installId: IdGenerator.uuidV4(), createdDay: day);
      if (_isNewInstall && !(_prefs.getBool(_seenKey) ?? false)) {
        names.add(UsageEventName.appInstalled);
      }
      await _prefs.setBool(_seenKey, true);
    } else if (UsageDay.age(state.createdDay, _now()) > numberMaxAgeDays) {
      state = _UsageState(
        installId: IdGenerator.uuidV4(),
        createdDay: day,
        lastActiveDay: state.lastActiveDay,
        queue: state.queue,
      );
    }
    if (state.lastActiveDay != day) {
      state.lastActiveDay = day;
      names.add(UsageEventName.appActive);
    }
    if (name != null) names.add(name);

    final today = _now();
    final before = state.queue.length;
    state.queue.removeWhere(
      (e) => UsageDay.age(e.day, today) > UsageLimits.maxAgeDays,
    );
    if (names.isEmpty && state.queue.length == before) return;
    for (final n in names) {
      if (state.queue.length >= maxQueued) break;
      state.queue.add(
        UsageEvent(id: IdGenerator.uuidV4(), name: n, day: day),
      );
    }
    await _save(state);
  }

  Future<void> _send() async {
    if (_sending) return; // the running loop picks up what was just queued
    _sending = true;
    try {
      while (_active) {
        final state = await _onFile(_load);
        if (state == null || state.queue.isEmpty) return;
        final batch = UsageBatch(
          installId: state.installId,
          events: state.queue.take(UsageLimits.maxEventsPerBatch).toList(),
        );
        if (await _isChildActive()) return;
        // No await between this check and the request.
        if (!_active) return;
        if (!await _post(batch)) return;
        await _onFile(() => _forget(batch));
      }
    } finally {
      _sending = false;
    }
  }

  /// True when the batch is finished with: counted, or refused for good.
  /// False means try again later.
  Future<bool> _post(UsageBatch batch) async {
    final client = _createClient();
    try {
      final response = await client
          .post(
            _eventsUri,
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode(batch.toJson()),
          )
          .timeout(_requestTimeout);
      final status = response.statusCode;
      return status != 429 && status < 500;
    } on Exception {
      return false; // offline or too slow
    } finally {
      client.close();
    }
  }

  Future<void> _forget(UsageBatch batch) async {
    if (!_active) return; // the file is gone, do not write it again
    final state = await _load();
    if (state == null || state.installId != batch.installId) return;
    final done = {for (final event in batch.events) event.id};
    state.queue.removeWhere((event) => done.contains(event.id));
    await _save(state);
  }

  // ── File ──

  Future<T> _onFile<T>(Future<T> Function() step) {
    final result = _fileWork.then((_) => step());
    _fileWork = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  Future<File> _file() async =>
      File('${(await _directory()).path}${Platform.pathSeparator}$fileName');

  Future<_UsageState?> _load() async {
    final file = await _file();
    if (!await file.exists()) return null;
    try {
      return _UsageState.fromJson(
        jsonDecode(await file.readAsString()) as Map<String, dynamic>,
      );
    } catch (_) {
      return null; // damaged file: start over with a new number
    }
  }

  Future<void> _save(_UsageState state) async {
    await (await _file()).writeAsString(
      jsonEncode(state.toJson()),
      flush: true,
    );
  }

  Future<void> _removeFile() async {
    final file = await _file();
    if (await file.exists()) await file.delete();
  }

  Future<void> _deleteFile() async {
    try {
      await _onFile(_removeFile);
    } catch (e) {
      // [start] tries again. Nothing is sent meanwhile.
      AppLogger.warn('UsageCounts', 'Delete failed: ${e.runtimeType}');
    }
  }
}

class _UsageState {
  _UsageState({
    required this.installId,
    required this.createdDay,
    this.lastActiveDay,
    List<UsageEvent>? queue,
  }) : queue = queue ?? [];

  factory _UsageState.fromJson(Map<String, dynamic> json) => _UsageState(
    installId: json['installId'] as String,
    createdDay: json['createdDay'] as String,
    lastActiveDay: json['lastActiveDay'] as String?,
    queue: [
      for (final event in json['queue'] as List)
        UsageEvent.fromJson(event as Map<String, dynamic>),
    ],
  );

  final String installId;
  final String createdDay;
  String? lastActiveDay;
  final List<UsageEvent> queue;

  Map<String, dynamic> toJson() => {
    'installId': installId,
    'createdDay': createdDay,
    'lastActiveDay': lastActiveDay,
    'queue': [for (final event in queue) event.toJson()],
  };
}
