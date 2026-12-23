import 'dart:convert';

import 'package:hifz_core/hifz_core.dart';
import 'package:shelf/shelf.dart';

import '../config.dart';
import '../gateway/firestore_gateway.dart';
import '../middleware/body_limit.dart';
import '../middleware/rate_limit.dart';
import '../observability/sentry.dart';
import 'admin.dart';

/// Firestore layout of the usage counts. Neither collection sits under
/// `users/`, and neither holds a uid.
abstract final class UsagePaths {
  /// Raw events. Kept [UsageLimits.rawRetentionDays], to count a resend once
  /// and to match a first session to its install.
  static const String events = 'usage_events';

  /// Totals per day. They hold no install number and stay.
  static String dayDoc(String day) => 'usage_days/$day';

  /// One document per thing that can be counted once: an install, an install
  /// on a day, a session event.
  static String eventDoc(String installId, UsageEvent event) {
    final key = switch (event.name) {
      UsageEventName.appInstalled => 'installed',
      UsageEventName.appActive => 'active_${event.day}',
      UsageEventName.sessionStarted ||
      UsageEventName.sessionFinished => event.id,
    };
    return '$events/${installId}_$key';
  }

  static String installDoc(String installId) =>
      '$events/${installId}_installed';
}

/// Field names of a `usage_days` document and of the admin response.
const String _activeInstalls = 'activeInstalls';
const String _sessionsStarted = 'sessionsStarted';
const String _sessionsFinished = 'sessionsFinished';
const String _installs = 'installs';
const String _installsWithFirstSession = 'installsReachedFirstSession';

const List<String> _dayFields = [
  _activeInstalls,
  _sessionsStarted,
  _sessionsFinished,
  _installs,
  _installsWithFirstSession,
];

/// `POST /v1/events`: public, because counts must work signed out and must
/// not be linkable to an account. An `Authorization` header is never read.
///
/// Order of the guards: off-switch, then rate limits, then body limit, then
/// parsing. While `Config.usageCountsEnabled` is false every request gets a
/// 403 and nothing is read or written.
///
/// Rate limits: one bucket per network address and one for the whole
/// instance, which caps what a flood from many addresses can write. The
/// address stays in memory. It is never stored or logged here.
Handler usageEventsHandler({
  required FirestoreGateway gateway,
  required Config config,
  DateTime Function()? nowUtc,
  TokenBucketRateLimiter? perAddress,
  TokenBucketRateLimiter? perInstance,
}) {
  final now = nowUtc ?? _utcNow;
  final addressLimiter =
      perAddress ?? TokenBucketRateLimiter(capacity: 30, refillPerMinute: 30);
  final instanceLimiter =
      perInstance ??
      TokenBucketRateLimiter(capacity: 300, refillPerMinute: 300);
  final accept = const Pipeline()
      .addMiddleware(bodySizeLimit(maxBytes: UsageLimits.maxBodyBytes))
      .addHandler(_acceptEvents(gateway, now));

  return (Request request) {
    if (!config.usageCountsEnabled) {
      return _error(403, 'usage-counts-off', 'Usage counts are turned off.');
    }
    if (!addressLimiter.allow(_clientAddress(request)) ||
        !instanceLimiter.allow('instance')) {
      return _error(
        429,
        'rate-limited',
        'Too many requests. Retry later.',
        retryable: true,
      );
    }
    return accept(request);
  };
}

Handler _acceptEvents(FirestoreGateway gateway, DateTime Function() now) {
  DateTime? lastPurge;
  return (Request request) async {
    final UsageBatch batch;
    try {
      final parsed = jsonDecode(await request.readAsString());
      if (parsed is! Map<String, dynamic>) {
        throw const FormatException('Request body must be a JSON object');
      }
      batch = UsageBatch.fromJson(parsed);
    } on FormatException {
      // No detail: a parser message can quote the offending value.
      return _error(400, 'invalid-argument', 'Invalid usage batch.');
    }

    final at = now();
    final counted = await _count(gateway, batch, at);

    if (lastPurge == null ||
        at.difference(lastPurge!) >= const Duration(hours: 1)) {
      lastPurge = at;
      await _purgeExpired(gateway, at);
    }
    return _json({'counted': counted});
  };
}

/// Counts each event once. Returns how many were new.
///
/// Events outside the accepted days are skipped, not refused, so one stale
/// event does not block its batch.
Future<int> _count(
  FirestoreGateway gateway,
  UsageBatch batch,
  DateTime at,
) async {
  final events = batch.events.where((event) {
    final age = UsageDay.age(event.day, at);
    // One day ahead: east of UTC the device is already on tomorrow.
    return age >= -1 && age <= UsageLimits.maxAgeDays;
  }).toList();
  if (events.isEmpty) return 0;

  final expiresAt = at.add(const Duration(days: UsageLimits.rawRetentionDays));
  final installPath = UsagePaths.installDoc(batch.installId);

  return gateway.runTransaction((tx) async {
    // Everything below is rebuilt when the transaction retries.
    final fresh = <String, Map<String, dynamic>>{};
    final totals = <String, Map<String, int>>{};
    void add(String day, String field) {
      final counts = totals.putIfAbsent(day, () => {});
      counts[field] = (counts[field] ?? 0) + 1;
    }

    // Reads first, as Firestore requires.
    for (final event in events) {
      final path = UsagePaths.eventDoc(batch.installId, event);
      if (fresh.containsKey(path) || await tx.get(path) != null) continue;
      fresh[path] = {
        'installId': batch.installId,
        'name': event.name.wire,
        'day': event.day,
        'expiresAt': expiresAt,
      };
      add(event.day, switch (event.name) {
        UsageEventName.appInstalled => _installs,
        UsageEventName.appActive => _activeInstalls,
        UsageEventName.sessionStarted => _sessionsStarted,
        UsageEventName.sessionFinished => _sessionsFinished,
      });
    }

    // First session: credited to the day of the install, so a day's rate
    // compares the same installs. An install whose raw event has expired is
    // no longer matched, which makes the rate "within 30 days of install".
    var markInstall = false;
    if (fresh.values.any(
      (e) => e['name'] == UsageEventName.sessionStarted.wire,
    )) {
      final install = fresh[installPath] ?? await tx.get(installPath);
      if (install != null && install['reachedFirstSession'] != true) {
        add(install['day'] as String, _installsWithFirstSession);
        markInstall = true;
      }
    }

    for (final entry in fresh.entries) {
      tx.set(entry.key, {
        ...entry.value,
        if (markInstall && entry.key == installPath) 'reachedFirstSession': true,
      });
    }
    if (markInstall && !fresh.containsKey(installPath)) {
      tx.set(installPath, {'reachedFirstSession': true}, merge: true);
    }
    for (final entry in totals.entries) {
      tx.increment(
        UsagePaths.dayDoc(entry.key),
        entry.value,
        fields: {'day': entry.key},
      );
    }
    return fresh.length;
  });
}

/// Deletes raw events past their retention. Failing here never fails the
/// caller: the next run retries.
Future<void> _purgeExpired(FirestoreGateway gateway, DateTime at) async {
  try {
    const page = 400;
    for (var i = 0; i < 5; i++) {
      final deleted = await gateway.deleteOlderThan(
        UsagePaths.events,
        'expiresAt',
        at,
        limit: page,
      );
      if (deleted < page) return;
    }
  } on Object catch (error, stackTrace) {
    await reportError(error, stackTrace);
  }
}

const int _defaultDays = 30;
const int _maxDays = 90;

/// `GET /v1/admin/usage?days=30` (authenticated ADMIN): totals per day, newest
/// last, and their sums. Active installs have no sum, because one install is
/// active on many days.
///
/// It also purges expired raw events, so retention holds after counts are
/// turned off.
Handler adminUsageHandler({
  required FirestoreGateway gateway,
  required Config config,
  DateTime Function()? nowUtc,
}) {
  final now = nowUtc ?? _utcNow;
  return (Request request) async {
    final denied = denyNonAdmin(config, request);
    if (denied != null) return denied;

    final rawDays = request.url.queryParameters['days'];
    final days = rawDays == null ? _defaultDays : int.tryParse(rawDays);
    if (days == null || days < 1 || days > _maxDays) {
      return _error(
        400,
        'invalid-argument',
        '"days" must be from 1 to $_maxDays.',
      );
    }

    final at = now();
    await _purgeExpired(gateway, at);

    final dates = [
      for (var back = days - 1; back >= 0; back--)
        UsageDay.of(DateTime.utc(at.year, at.month, at.day - back)),
    ];
    final docs = await Future.wait([
      for (final date in dates) gateway.getDoc(UsagePaths.dayDoc(date)),
    ]);
    int read(Map<String, dynamic>? doc, String field) =>
        (doc?[field] as num?)?.toInt() ?? 0;

    return _json({
      'enabled': config.usageCountsEnabled,
      'days': [
        for (final (i, date) in dates.indexed)
          {
            'day': date,
            for (final field in _dayFields) field: read(docs[i], field),
          },
      ],
      'totals': {
        for (final field in _dayFields)
          if (field != _activeInstalls)
            field: docs.fold<int>(0, (sum, doc) => sum + read(doc, field)),
      },
    });
  };
}

/// The caller's network address. Google's frontend appends the real one last,
/// so earlier entries, which a client can forge, are ignored.
String _clientAddress(Request request) =>
    (request.headers['x-forwarded-for'] ?? 'unknown').split(',').last.trim();

DateTime _utcNow() => DateTime.now().toUtc();

Response _json(Map<String, Object?> body) => Response.ok(
      jsonEncode(body),
      headers: const {'content-type': 'application/json'},
    );

Response _error(
  int status,
  String code,
  String message, {
  bool retryable = false,
}) =>
    Response(
      status,
      body: jsonEncode({
        'error': {'code': code, 'message': message, 'retryable': retryable},
      }),
      headers: const {'content-type': 'application/json'},
    );
