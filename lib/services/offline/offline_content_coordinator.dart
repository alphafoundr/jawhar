import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

import 'package:jawhar/models/hifz_models.dart';
import 'package:jawhar/services/asbab_nuzul_service.dart';
import 'package:jawhar/services/offline/offline_audio_service.dart';
import 'package:jawhar/services/offline/offline_voice.dart';
import 'package:jawhar/utils/app_logger.dart';

/// Downloads what today's session needs while there is Wi-Fi: the audio of the
/// plan's pages, and once the occasions of revelation. The translation and the
/// brief tafsir are in the app bundle already.
///
/// It runs beside the app. Nothing waits for it.
class OfflineContentCoordinator {
  final OfflineAudioService _audio;
  final AsbabNuzulService _occasions;
  final DailyPlan? Function() _plan;
  final OfflineVoice? Function() _voice;
  final Listenable _changes;
  final Duration _delay;

  late final StreamSubscription<List<ConnectivityResult>> _network;
  Timer? _timer;
  String? _lastRequest;
  int _retries = 0;
  bool _disposed = false;

  /// [changes] fires when the plan or the reciter may have changed. It may
  /// fire often: only a different plan or reciter starts a run.
  OfflineContentCoordinator({
    required OfflineAudioService audio,
    required AsbabNuzulService occasions,
    required DailyPlan? Function() plan,
    required OfflineVoice? Function() voice,
    required Listenable changes,
    Stream<List<ConnectivityResult>>? network,
    Duration delay = const Duration(seconds: 3),
  }) : _audio = audio,
       _occasions = occasions,
       _plan = plan,
       _voice = voice,
       _changes = changes,
       _delay = delay {
    _changes.addListener(_onChange);
    _network = (network ?? Connectivity().onConnectivityChanged).listen(
      (_) => refresh(),
      onError: (Object e) =>
          AppLogger.warn('Offline', 'No network updates: $e'),
    );
    refresh();
  }

  /// The pages of a day in the order the session uses them.
  static List<int> pagesOf(DailyPlan plan) => {
    plan.sabaqPage,
    ...plan.sabqiPages,
    ...plan.manzilPages,
  }.where((page) => page >= 1 && page <= 604).toList();

  /// Look again at what is missing.
  void refresh() {
    _retries = 0;
    _schedule(_delay);
  }

  /// Let downloads use mobile data, or stop them from it.
  Future<void> allowMobileData(bool allowed) async {
    await _audio.allowMobileData(allowed);
    refresh();
  }

  void _onChange() {
    final request = _request();
    if (request == _lastRequest) return;
    _lastRequest = request;
    refresh();
  }

  String? _request() {
    final plan = _plan();
    final voice = _voice();
    if (plan == null || voice == null) return null;
    return '${voice.moshafId}|${pagesOf(plan).join(',')}';
  }

  void _schedule(Duration delay) {
    if (_disposed) return;
    _timer?.cancel();
    _timer = Timer(delay, () => unawaited(_run()));
  }

  Future<void> _run() async {
    try {
      if (await _audio.mayDownload) unawaited(_occasions.importIfNeeded());

      final plan = _plan();
      final voice = _voice();
      if (plan == null || voice == null) return;
      final result = await _audio.prepare(voice: voice, pages: pagesOf(plan));
      AppLogger.info('Offline', "Audio of today's pages: ${result.name}");
      if (result == OfflineAudioResult.incomplete && _retries < 3) {
        _retries++;
        _schedule(const Duration(minutes: 5));
      }
    } catch (e) {
      AppLogger.warn('Offline', 'The download run failed: $e');
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _changes.removeListener(_onChange);
    unawaited(_network.cancel());
  }
}
