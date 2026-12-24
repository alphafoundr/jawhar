// Signing in must never lose what is on the device: bookmarks, collections,
// werd, reading position, riwaya, or a profile the person used.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hifz_core/hifz_core.dart';
import 'package:jawhar/models/bookmark_collection.dart';
import 'package:jawhar/models/bookmark_model.dart';
import 'package:jawhar/models/werd_models.dart';
import 'package:jawhar/services/cloud_settings.dart';
import 'package:jawhar/services/first_open_flow.dart';
import 'package:jawhar/services/hifz_database_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Bookmark _bookmark(
  String id, {
  String? note,
  String? collection,
  int? edited,
}) => Bookmark(
  id: id,
  type: BookmarkType.page,
  pageNumber: 5,
  surahName: 'Al-Baqarah',
  createdAt: DateTime.fromMillisecondsSinceEpoch(1000),
  note: note,
  collectionId: collection,
  updatedAt: edited == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(edited),
);

String _collections(List<String> ids) => BookmarkCollection.encodeList([
  for (final id in ids)
    BookmarkCollection(
      id: id,
      name: id,
      createdAt: DateTime.fromMillisecondsSinceEpoch(1000),
    ),
]);

String _werd(int pages) => WerdConfig(
  mode: WerdMode.dailyPages,
  startPage: 1,
  endPage: 604,
  pagesPerDay: pages,
  lastResetDate: DateTime(2026, 12, 22),
).encode();

void main() {
  Future<SharedPreferences> device(Map<String, Object> values) {
    SharedPreferences.setMockInitialValues(values);
    return SharedPreferences.getInstance();
  }

  Map<String, Bookmark> bookmarksIn(SharedPreferences prefs) => {
    for (final b in Bookmark.decodeList(prefs.getString('bookmarks'))) b.id: b,
  };

  group('settings', () {
    test('bookmarks on both sides: all are kept, the newer edit wins, and '
        'without dates the device wins', () async {
      final prefs = await device({
        'bookmarks': Bookmark.encodeList([
          _bookmark('here'),
          _bookmark('undated', note: 'device', collection: 'c-here'),
          _bookmark('filled'),
          _bookmark('edited-there', note: 'old', edited: 2000),
          _bookmark('edited-here', note: 'new', edited: 3000),
        ]),
        'bookmark_collections': _collections(['c-here']),
      });

      mergeCloudSettings(prefs, {
        'bookmarks': Bookmark.encodeList([
          _bookmark('undated', note: 'cloud', collection: 'c-there'),
          _bookmark('filled', note: 'cloud'),
          _bookmark('edited-there', note: 'new', edited: 3000),
          _bookmark('edited-here', note: 'old', edited: 2000),
          _bookmark('there', collection: 'c-there'),
        ]),
        'bookmarkCollections': _collections(['c-there']),
      });

      final merged = bookmarksIn(prefs);
      expect(merged.keys, {
        'here',
        'undated',
        'filled',
        'edited-there',
        'edited-here',
        'there',
      });
      expect(merged['undated']!.note, 'device');
      expect(merged['undated']!.collectionId, 'c-here');
      expect(merged['filled']!.note, 'cloud');
      expect(merged['edited-there']!.note, 'new');
      expect(merged['edited-here']!.note, 'new');
      final collections = BookmarkCollection.decodeList(
        prefs.getString('bookmark_collections'),
      );
      expect(collections.map((c) => c.id), ['c-here', 'c-there']);
    });

    test('device only: everything stays and goes to the cloud', () async {
      final prefs = await device({
        'bookmarks': Bookmark.encodeList([_bookmark('here')]),
        'werd_config': _werd(4),
        'last_read_page': 12,
        'last_read_surah': 'Al-Baqarah',
        'last_read_timestamp': 5000,
        'user_rewaya': 1,
      });

      mergeCloudSettings(prefs, {
        'werdConfig': _werd(20),
        'lastReadPage': 300,
        'lastReadAt': 4000,
        'rewaya': 2,
      });

      expect(bookmarksIn(prefs).keys, ['here']);
      final push = settingsForCloud(prefs);
      expect(push['bookmarks'], prefs.getString('bookmarks'));
      expect(push['werdConfig'], _werd(4));
      expect(push['lastReadPage'], 12);
      expect(push['rewaya'], 1);
    });

    test('cloud only: it fills the device, and a push from an empty device '
        'cannot clear the account', () async {
      final prefs = await device({});
      expect(settingsForCloud(prefs), isEmpty);

      mergeCloudSettings(prefs, {
        'bookmarks': Bookmark.encodeList([_bookmark('there')]),
        'werdConfig': _werd(20),
        'lastReadPage': 300,
        'rewaya': 2,
      });

      expect(bookmarksIn(prefs).keys, ['there']);
      expect(prefs.getString('werd_config'), _werd(20));
      expect(prefs.getInt('last_read_page'), 300);
      expect(prefs.getInt('user_rewaya'), 2);
      // The reading date is a guess, so it must not count as proof later.
      expect(settingsForCloud(prefs)['lastReadAt'], isNull);
    });

    test('a cloud reading position with a later date replaces the older one',
        () async {
      final prefs = await device({
        'last_read_page': 12,
        'last_read_surah': 'Al-Baqarah',
        'last_read_timestamp': 5000,
      });
      mergeCloudSettings(prefs, {'lastReadPage': 300, 'lastReadAt': 6000});
      expect(prefs.getInt('last_read_page'), 300);
    });

    test('running it again changes nothing', () async {
      final prefs = await device({
        'bookmarks': Bookmark.encodeList([_bookmark('both'), _bookmark('b')]),
      });
      final cloud = {
        'bookmarks': Bookmark.encodeList([
          _bookmark('both', note: 'cloud'),
          _bookmark('there'),
        ]),
        'lastReadPage': 300,
      };

      // Stopped before the push: the same cloud copy comes again.
      mergeCloudSettings(prefs, cloud);
      final first = settingsForCloud(prefs);
      mergeCloudSettings(prefs, cloud);
      expect(settingsForCloud(prefs), first);
      // Pushed: the cloud now holds the merged copy.
      mergeCloudSettings(prefs, first);
      expect(settingsForCloud(prefs), first);
    });
  });

  group('profiles', () {
    late Directory tempDir;
    late HifzDatabaseService db;
    final starter = MemoryProfile(
      id: 'starter',
      name: 'Friend',
      createdAt: DateTime(2026, 12, 22),
      startDate: DateTime(2026, 12, 22),
    );

    setUp(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      tempDir = Directory.systemTemp.createTempSync('cloud_merge_test_');
      await databaseFactory.setDatabasesPath(tempDir.path);
      db = HifzDatabaseService();
      await db.createProfile(starter);
    });

    tearDown(() async {
      await db.close();
      tempDir.deleteSync(recursive: true);
    });

    test('a stored starter still reads as untouched, and an edit or a use '
        'shows', () async {
      final stored = (await db.getActiveProfile())!;
      expect(starterFingerprint(stored), starterFingerprint(starter));
      expect(
        starterFingerprint(stored.copyWith(name: 'Test Person')),
        isNot(starterFingerprint(starter)),
      );

      expect(await db.hasUse('starter'), isFalse);
      await db.savePageProgress(
        const PageProgress(pageNumber: 582, profileId: 'starter'),
      );
      expect(await db.hasUse('starter'), isTrue);
    });

    test('the cloud profile becomes active with its streak, the other row '
        'stays, and a second run is harmless', () async {
      final cloud = starter.copyWith(id: 'cloud', name: 'Invented');
      for (var run = 0; run < 2; run++) {
        await db.restoreProfile(
          cloud,
          activate: true,
          streak: const StreakData(totalActiveDays: 9),
        );
      }

      expect((await db.getActiveProfile())!.id, 'cloud');
      expect((await db.getStreak('cloud')).totalActiveDays, 9);
      expect(await db.getAllProfiles(), hasLength(2));
    });
  });
}
