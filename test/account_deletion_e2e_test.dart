// Account deletion from the app to Firestore: the app's client over real HTTP,
// the real API handler, and the Firestore emulator. Invented accounts only.
//
// Run with:
//   functions/node_modules/.bin/firebase emulators:exec --only firestore \
//     --project demo-jawhar-account-e2e \
//     "flutter test --dart-define-from-file=.env \
//        test/account_deletion_e2e_test.dart"
//
// Without the emulator the suite is SKIPPED, not silently green.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hifz_core/hifz_core.dart';
import 'package:jawhar/services/account_api.dart';
import 'package:jawhar/services/account_deletion.dart';
import 'package:jawhar/services/hifz_database_service.dart';
import 'package:jawhar/services/outbox_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/account_server.dart';

void main() {
  final emulator = Platform.environment['FIRESTORE_EMULATOR_HOST'] ?? '';

  group('account deletion, app to Firestore', () {
    late AccountServer server;
    late Directory tempDir;
    late HifzDatabaseService db;
    late OutboxService outbox;
    late String uid;
    late String other;
    late bool signedOut;

    List<String> docsOf(String id) => [
      'users/$id',
      'users/$id/progress/582',
      'users/$id/meta/settings',
      // The Firestore rules hide these two from the app.
      'users/$id/facts/f1',
      'users/$id/profiles/p2/progress/5',
    ];

    setUp(() async {
      // flutter_test replaces HTTP with a client that answers 400.
      HttpOverrides.global = null;
      final stamp = DateTime.now().microsecondsSinceEpoch;
      uid = 'invented-$stamp';
      other = 'invented-other-$stamp';
      server = await AccountServer.start({'token-$uid': uid});
      for (final path in [...docsOf(uid), ...docsOf(other)]) {
        await server.write(path, {'id': 'p1'});
      }

      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      tempDir = Directory.systemTemp.createTempSync('account_e2e_');
      await databaseFactory.setDatabasesPath(tempDir.path);
      db = HifzDatabaseService();
      outbox = OutboxService(db);
      signedOut = false;
      await db.createProfile(
        MemoryProfile(
          id: 'p1',
          name: 'Invented',
          createdAt: DateTime(2026),
          startDate: DateTime(2026),
        ),
      );
      await outbox.enqueue(
        ReviewFact(
          id: IdGenerator.uuidV4(),
          coreVersion: hifzCoreVersion,
          cardId: 'card-1',
          rating: FlashcardRating.ok,
          reviewedAtUtc: DateTime.utc(2026, 12, 22),
          tzOffsetMinutes: 60,
        ),
        uid: uid,
      );
    });

    tearDown(() async {
      await server.stop();
      outbox.dispose();
      await db.close();
      tempDir.deleteSync(recursive: true);
    });

    AccountDeletion deletion() => AccountDeletion(
      deleteOnServer: AccountApi(
        apiBaseUrl: server.baseUrl,
        idTokenProvider: ({bool forceRefresh = false}) async => 'token-$uid',
      ).deleteAccount,
      revokeApple: () async {},
      pauseSync: () async {},
      resumeSync: () {},
      forgetAccount: outbox.clearForUid,
      deleteLogin: () async => fail('the server deletes the login'),
      signOut: () async => signedOut = true,
      eraseDevice: db.eraseUserData,
    );

    test('removes every cloud document of this account only, and keeps the '
        'device data', () async {
      final result = await deletion().run(uid);

      expect(result.status, AccountDeletionStatus.deleted);
      expect(server.deletedLogins, [uid]);
      expect(signedOut, isTrue);
      for (final path in docsOf(uid)) {
        expect(await server.exists(path), isFalse, reason: path);
      }
      for (final path in docsOf(other)) {
        expect(await server.exists(path), isTrue, reason: path);
      }
      expect((await db.getActiveProfile())?.id, 'p1');
      expect(await outbox.pendingForUid(uid), isEmpty);
    });

    test('erases the device too when the person asks', () async {
      await deletion().run(uid, eraseDevice: true);
      expect(await db.getAllProfiles(), isEmpty);
    });

    test('server out of reach: the account, the queue and the device stay',
        () async {
      await server.stopHttp();
      final result = await deletion().run(uid, eraseDevice: true);

      expect(result.status, AccountDeletionStatus.notDeleted);
      expect(signedOut, isFalse);
      for (final path in docsOf(uid)) {
        expect(await server.exists(path), isTrue, reason: path);
      }
      expect((await db.getActiveProfile())?.id, 'p1');
      expect(await outbox.pendingForUid(uid), hasLength(1));
    });
  }, skip: emulator.isEmpty ? 'FIRESTORE_EMULATOR_HOST not set' : false);
}
