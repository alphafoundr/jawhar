import 'dart:convert';

import 'package:jawhar/models/bookmark_collection.dart';
import 'package:jawhar/models/bookmark_model.dart';
import 'package:jawhar/models/werd_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The one rule for joining the settings on this device with the account's
/// copy in `users/{uid}/meta/settings`. Every sign-in goes through it.
///
/// Nothing on the device is lost. Bookmarks and collections become the union
/// of both sides. Any other value on the device stays, and the cloud fills
/// what is missing. Running it again changes nothing.
///
/// An item deleted here stays deleted, unless the account has an edit that is
/// newer than the deletion ([noteDeleted]).
///
/// It reads and writes without waiting, so no edit can land in between.
/// [pushedAt] is when the cloud copy was written.
void mergeCloudSettings(
  SharedPreferences prefs,
  Map<String, dynamic> cloud, {
  DateTime? pushedAt,
}) {
  _mergeList<Bookmark>(
    prefs,
    'bookmarks',
    cloud['bookmarks'],
    decode: Bookmark.fromJson,
    encode: (b) => b.toJson(),
    id: (b) => b.id,
    changedAt: (b) => b.updatedAt ?? b.createdAt,
    fill: (local, other) => local.copyWith(
      collectionId: local.collectionId ?? other.collectionId,
      note: local.note ?? other.note,
      colorIndex: local.customColor == null
          ? local.colorIndex ?? other.colorIndex
          : null,
      customColor: local.colorIndex == null
          ? local.customColor ?? other.customColor
          : null,
      updatedAt: local.updatedAt,
    ),
  );
  _mergeList<BookmarkCollection>(
    prefs,
    'bookmark_collections',
    cloud['bookmarkCollections'],
    decode: BookmarkCollection.fromJson,
    encode: (c) => c.toJson(),
    id: (c) => c.id,
    changedAt: (c) => c.updatedAt ?? c.createdAt,
    fill: (local, _) => local,
  );

  // A werd has no edit date, so a cloud werd is never provably newer.
  final werd = cloud['werdConfig'];
  if (WerdConfig.decode(prefs.getString('werd_config')) == null &&
      werd is String &&
      WerdConfig.decode(werd) != null) {
    prefs.setString('werd_config', werd);
  }

  _mergeLastRead(prefs, cloud, pushedAt);

  // Hafs was the default that older versions did not store. After the first
  // open, no stored riwaya means that the person reads Hafs here.
  final readsHere =
      prefs.containsKey('user_rewaya') ||
      (prefs.getBool('onboarding_complete') ?? false);
  final riwaya = cloud['rewaya'];
  if (!readsHere && riwaya is int) prefs.setInt('user_rewaya', riwaya);

  final mode = cloud['readingMode'];
  if (!prefs.containsKey('reading_mode') && mode is String) {
    prefs.setString('reading_mode', mode);
  }
  final lock = cloud['centerLock'];
  if (!prefs.containsKey('center_lock_enabled') && lock is bool) {
    prefs.setBool('center_lock_enabled', lock);
  }
  final speed = cloud['autoScrollSpeed'];
  if (!prefs.containsKey('auto_scroll_speed') && speed is num) {
    prefs.setDouble('auto_scroll_speed', speed.toDouble());
  }
  // Last, because the riwaya above depends on it.
  if (cloud['onboardingComplete'] == true) {
    prefs.setBool('onboarding_complete', true);
  }
}

const _listsWithDeletions = ['bookmarks', 'bookmark_collections'];
String _deletedKey(String list) => 'deleted.$list';

/// Remembers that the item [id] of the stored list [list] was deleted now.
void noteDeleted(
  SharedPreferences prefs,
  String list,
  String id, {
  DateTime? at,
}) {
  final deleted = _deletedIn(prefs, list);
  deleted[id] = (at ?? DateTime.now()).millisecondsSinceEpoch;
  prefs.setString(_deletedKey(list), jsonEncode(deleted));
}

Map<String, int> _deletedIn(SharedPreferences prefs, String list) {
  final raw = prefs.getString(_deletedKey(list));
  if (raw == null) return {};
  try {
    return (jsonDecode(raw) as Map<String, dynamic>).cast<String, int>();
  } catch (_) {
    return {};
  }
}

/// The remembered deletions of every list, to pass to [forgetDeletions] once a
/// push that was built at the same moment succeeded.
Map<String, Map<String, int>> pendingDeletions(SharedPreferences prefs) => {
  for (final list in _listsWithDeletions) list: _deletedIn(prefs, list),
};

/// Drops the deletions that the account now has. One made during the push has
/// a date that [sent] does not hold, and stays.
void forgetDeletions(
  SharedPreferences prefs,
  Map<String, Map<String, int>> sent,
) {
  for (final MapEntry(key: list, value: ids) in sent.entries) {
    if (ids.isEmpty) continue;
    final left = _deletedIn(prefs, list)
      ..removeWhere((id, at) => ids[id] == at);
    if (left.isEmpty) {
      prefs.remove(_deletedKey(list));
    } else {
      prefs.setString(_deletedKey(list), jsonEncode(left));
    }
  }
}

/// What this device stores, for `users/{uid}/meta/settings`.
///
/// A value the device does not have is left out, so that a merging write
/// cannot clear the account's copy.
Map<String, dynamic> settingsForCloud(SharedPreferences prefs) {
  final page = prefs.getInt('last_read_page');
  final dateIsKnown = !(prefs.getBool('last_read_date_estimated') ?? false);
  return {
    'rewaya': ?prefs.getInt('user_rewaya'),
    'readingMode': ?prefs.getString('reading_mode'),
    'centerLock': ?prefs.getBool('center_lock_enabled'),
    'autoScrollSpeed': ?prefs.getDouble('auto_scroll_speed'),
    'bookmarks': ?prefs.getString('bookmarks'),
    'bookmarkCollections': ?prefs.getString('bookmark_collections'),
    'werdConfig': ?prefs.getString('werd_config'),
    if (prefs.getBool('onboarding_complete') ?? false)
      'onboardingComplete': true,
    // One position: its parts travel together, empty ones included.
    if (page != null) ...{
      'lastReadPage': page,
      'lastReadSurah': prefs.getString('last_read_surah'),
      'lastReadVerseKey': prefs.getString('last_read_verse_key'),
      'lastReadAt': dateIsKnown ? prefs.getInt('last_read_timestamp') : null,
    },
  };
}

void _mergeLastRead(
  SharedPreferences prefs,
  Map<String, dynamic> cloud,
  DateTime? pushedAt,
) {
  final page = cloud['lastReadPage'];
  if (page is! int) return;
  final cloudAt = cloud['lastReadAt'];
  if (prefs.containsKey('last_read_page')) {
    final localAt = prefs.getInt('last_read_timestamp');
    final cloudIsNewer =
        cloudAt is int && localAt != null && cloudAt > localAt;
    if (!cloudIsNewer) return;
  }

  final surah = cloud['lastReadSurah'];
  final verse = cloud['lastReadVerseKey'];
  prefs.setInt('last_read_page', page);
  prefs.setString('last_read_surah', surah is String ? surah : '');
  if (verse is String) {
    prefs.setString('last_read_verse_key', verse);
  } else {
    prefs.remove('last_read_verse_key');
  }
  // Older versions did not send the reading date. The push date is good
  // enough to show, but must not be used later to prove which side is newer.
  prefs.setInt(
    'last_read_timestamp',
    cloudAt is int
        ? cloudAt
        : (pushedAt ?? DateTime.now()).millisecondsSinceEpoch,
  );
  prefs.setBool('last_read_date_estimated', cloudAt is! int);
  prefs.setBool('has_reading_history', true);
}

void _mergeList<T>(
  SharedPreferences prefs,
  String key,
  Object? cloudJson, {
  required T Function(Map<String, dynamic> json) decode,
  required Map<String, dynamic> Function(T item) encode,
  required String Function(T item) id,
  required DateTime Function(T item) changedAt,
  required T Function(T local, T other) fill,
}) {
  final cloud = _readList(cloudJson, decode);
  if (cloud.isEmpty) return;

  final merged = {
    for (final item in _readList(prefs.getString(key), decode)) id(item): item,
  };
  final deleted = _deletedIn(prefs, key);
  for (final other in cloud) {
    final local = merged[id(other)];
    final deletedAt = deleted[id(other)];
    if (local == null &&
        deletedAt != null &&
        changedAt(other).millisecondsSinceEpoch <= deletedAt) {
      continue;
    }
    if (local == null || changedAt(other).isAfter(changedAt(local))) {
      merged[id(other)] = other;
    } else if (changedAt(other).isAtSameMomentAs(changedAt(local))) {
      merged[id(other)] = fill(local, other);
    }
  }
  prefs.setString(key, jsonEncode(merged.values.map(encode).toList()));
}

/// Reads entry by entry, so one damaged entry does not hide the others.
List<T> _readList<T>(
  Object? json,
  T Function(Map<String, dynamic> json) decode,
) {
  if (json is! String || json.isEmpty) return [];
  final items = <T>[];
  try {
    for (final entry in jsonDecode(json) as List<dynamic>) {
      try {
        items.add(decode(entry as Map<String, dynamic>));
      } catch (_) {
        continue;
      }
    }
  } catch (_) {
    return items;
  }
  return items;
}
