// Account deletion: the order of the steps, what survives a failure, and what
// is erased on the device. The end-to-end run against the server and the
// Firestore emulator is in account_deletion_e2e_test.dart.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hifz_core/hifz_core.dart';
import 'package:jawhar/services/account_api.dart';
import 'package:jawhar/services/account_deletion.dart';
import 'package:jawhar/services/hifz_database_service.dart';
import 'package:jawhar/services/local_storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  group('steps', () {
    late List<String> steps;
    setUp(() => steps = []);

    AccountDeletion deletion({
      AccountDeleteOutcome? outcome,
      Set<String> failing = const {},
    }) {
      Future<void> step(String name) async {
        steps.add(name);
        if (failing.contains(name)) throw StateError(name);
      }

      return AccountDeletion(
        deleteOnServer: () async {
          await step('server');
          return outcome;
        },
        revokeApple: () => step('apple'),
        pauseSync: () => step('pause'),
        resumeSync: () => steps.add('resume'),
        forgetAccount: (uid) => step('forget $uid'),
        deleteLogin: () => step('login'),
        signOut: () => step('sign-out'),
        eraseDevice: () => step('erase'),
      );
    }

    const all = AccountDeleteOutcome(deleted: true, authUserDeleted: true);
    const dataOnly = AccountDeleteOutcome(
      deleted: true,
      authUserDeleted: false,
    );

    test('deletes, and keeps the device data by default', () async {
      final result = await deletion(outcome: all).run('u1');

      expect(result.status, AccountDeletionStatus.deleted);
      expect(steps, ['pause', 'apple', 'server', 'forget u1', 'sign-out']);
    });

    test('erases the device last, only when asked', () async {
      final result = await deletion(
        outcome: all,
      ).run('u1', eraseDevice: true);

      expect(result.deviceEraseFailed, isFalse);
      expect(steps.sublist(steps.length - 2), ['sign-out', 'erase']);
    });

    test('no confirmation: the login, the queue and the device stay, and sync '
        'comes back', () async {
      for (final failing in [
        <String>{},
        {'server'},
      ]) {
        steps.clear();
        final result = await deletion(
          failing: failing,
        ).run('u1', eraseDevice: true);

        expect(result.status, AccountDeletionStatus.notDeleted);
        expect(steps, ['pause', 'apple', 'server', 'resume']);
      }
    });

    test('data gone but login left: the client deletes it, or says so',
        () async {
      final done = await deletion(outcome: dataOnly).run('u1');
      expect(done.status, AccountDeletionStatus.deleted);
      expect(steps, contains('login'));

      final left = await deletion(
        outcome: dataOnly,
        failing: {'login'},
      ).run('u1');
      expect(left.status, AccountDeletionStatus.loginRemains);
    });

    test('a failing Apple revocation or device erase does not undo the '
        'deletion', () async {
      final result = await deletion(
        outcome: all,
        failing: {'apple', 'erase'},
      ).run('u1', eraseDevice: true);

      expect(result.status, AccountDeletionStatus.deleted);
      expect(result.deviceEraseFailed, isTrue);
    });
  });

  group('erasing the device', () {
    late Directory tempDir;
    late HifzDatabaseService dbService;

    setUp(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      tempDir = Directory.systemTemp.createTempSync('account_deletion_test_');
      await databaseFactory.setDatabasesPath(tempDir.path);
      dbService = HifzDatabaseService();
    });

    tearDown(() async {
      await dbService.close();
      tempDir.deleteSync(recursive: true);
    });

    test('empties every table and keeps the bundled list, without marks',
        () async {
      final db = await dbService.database;
      await dbService.createProfile(
        MemoryProfile(
          id: 'p1',
          name: 'Invented',
          createdAt: DateTime(2026),
          startDate: DateTime(2026),
        ),
      );
      await dbService.savePageProgress(
        const PageProgress(pageNumber: 582, profileId: 'p1'),
      );
      await db.insert('mutashabihat_groups', {
        'group_id': 'g1',
        'source_verse_key': '2:1',
        'user_status': 2,
      });
      // A table that a later version adds.
      await db.execute('CREATE TABLE added_later (note TEXT)');
      await db.insert('added_later', {'note': 'mine'});

      await dbService.eraseUserData();

      for (final table in [
        'profiles',
        'streak_data',
        'page_progress',
        'added_later',
      ]) {
        expect(await db.query(table), isEmpty, reason: table);
      }
      final groups = await db.query('mutashabihat_groups');
      expect(groups.single['user_status'], 0);
    });

    test('keeps the device settings and removes the rest', () async {
      SharedPreferences.setMockInitialValues({
        'app_locale': 'ar',
        'user_rewaya': 2,
        'onboarding_complete': true,
        'default_reciter_id': 16,
        'notif_enabled': true,
        'reciters_hafs': '[]',
        'usage_counts_opt_out': true,
        'bookmarks': '[]',
        'last_read_page': 12,
        'werd_config': '{}',
        'sync.backfillDone.u1': true,
        'added_later': 'mine',
      });
      final prefs = await SharedPreferences.getInstance();

      await LocalStorageService(prefs).eraseUserData();

      expect(prefs.getKeys(), {
        'app_locale',
        'user_rewaya',
        'onboarding_complete',
        'default_reciter_id',
        'notif_enabled',
        'reciters_hafs',
        'usage_counts_opt_out',
      });
    });
  });
}
