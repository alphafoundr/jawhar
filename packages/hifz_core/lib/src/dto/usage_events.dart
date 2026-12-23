/// Usage counts on the wire (`POST /v1/events`), shared by the app and the
/// server.
///
/// The list answers three questions and nothing else: how many installs are
/// active a day, how many sessions start and finish, and how many installs
/// reach a first session. The parser refuses every field it does not know, so
/// a name, an account, a page or a verse cannot ride along by accident.
library;

import 'wire_codec.dart';

/// Everything the app can count.
enum UsageEventName {
  /// First start of a new install. Never sent for an install that existed
  /// before counts were turned on, nor after opting out and in again.
  appInstalled('app_installed'),

  /// The app was used on this day. At most one per install and day.
  appActive('app_active'),

  sessionStarted('session_started'),
  sessionFinished('session_finished');

  const UsageEventName(this.wire);
  final String wire;
}

/// Limits both sides apply.
abstract final class UsageLimits {
  static const int maxEventsPerBatch = 50;

  /// Events older than this are dropped, on the device and on the server.
  static const int maxAgeDays = 14;

  /// How long the server keeps a raw event. Must exceed [maxAgeDays], because
  /// the raw event is what stops a resend from counting twice.
  static const int rawRetentionDays = 30;

  /// Largest accepted request body. A full batch is under 8 KB.
  static const int maxBodyBytes = 16 * 1024;
}

/// One counted event. It carries a day and no time of day.
final class UsageEvent {
  /// Random UUID, so a resend counts once.
  final String id;
  final UsageEventName name;

  /// Calendar day on the device, `YYYY-MM-DD`.
  final String day;

  const UsageEvent({required this.id, required this.name, required this.day});

  factory UsageEvent.fromJson(Map<String, dynamic> json) {
    _onlyKeys(json, const {'id', 'name', 'day'});
    final wire = WireCodec.requireString(json, 'name');
    return UsageEvent(
      id: WireCodec.requireUuid(json, 'id'),
      name: UsageEventName.values.firstWhere(
        (n) => n.wire == wire,
        orElse: () => throw const FormatException('Unknown event name'),
      ),
      day: WireCodec.requireLocalDate(json, 'day'),
    );
  }

  Map<String, dynamic> toJson() => {'id': id, 'name': name.wire, 'day': day};
}

/// The request body of `POST /v1/events`.
final class UsageBatch {
  /// Random UUID made on the device. Not linked to an account.
  final String installId;
  final List<UsageEvent> events;

  const UsageBatch({required this.installId, required this.events});

  factory UsageBatch.fromJson(Map<String, dynamic> json) {
    _onlyKeys(json, const {'installId', 'events'});
    final raw = json['events'];
    if (raw is! List ||
        raw.isEmpty ||
        raw.length > UsageLimits.maxEventsPerBatch) {
      throw const FormatException(
        'Invalid "events": expected 1 to ${UsageLimits.maxEventsPerBatch} '
        'events',
      );
    }
    return UsageBatch(
      installId: WireCodec.requireUuid(json, 'installId'),
      events: [
        for (final item in raw)
          if (item is Map<String, dynamic>)
            UsageEvent.fromJson(item)
          else
            throw const FormatException('Invalid event: expected an object'),
      ],
    );
  }

  Map<String, dynamic> toJson() => {
    'installId': installId,
    'events': [for (final event in events) event.toJson()],
  };
}

/// Calendar-day helpers for `YYYY-MM-DD` strings.
abstract final class UsageDay {
  static String of(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  /// Whole days from [day] to the calendar day of [today]. Negative when
  /// [day] is in the future.
  static int age(String day, DateTime today) {
    final then = DateTime.parse(day);
    return DateTime.utc(
      today.year,
      today.month,
      today.day,
    ).difference(DateTime.utc(then.year, then.month, then.day)).inDays;
  }
}

void _onlyKeys(Map<String, dynamic> json, Set<String> allowed) {
  if (json.keys.any((key) => !allowed.contains(key))) {
    // The key is not echoed: it could hold what must not be logged.
    throw const FormatException('Unknown field');
  }
}
