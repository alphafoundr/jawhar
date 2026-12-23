import 'package:jawhar/services/account_api.dart';
import 'package:jawhar/utils/app_logger.dart';

enum AccountDeletionStatus {
  /// The cloud data and the login are gone.
  deleted,

  /// The server did not confirm the deletion. The account still exists and
  /// the person can try again. The server resumes where it stopped.
  notDeleted,

  /// The cloud data is gone but the login is not. Signing in and deleting
  /// again finishes it.
  loginRemains,
}

class AccountDeletionResult {
  final AccountDeletionStatus status;

  /// True when the person asked to erase this device and that step failed.
  final bool deviceEraseFailed;

  const AccountDeletionResult(this.status, {this.deviceEraseFailed = false});
}

/// Deletes the signed-in person's account through `DELETE /v1/me`.
///
/// Only the server can delete everything: the Firestore rules hide some
/// documents from the client. So a deletion counts only when the server
/// confirms it, and there is no client-side fallback that would remove the
/// login and leave data behind it that nobody can reach again.
///
/// Data on the device stays unless [run] is called with `eraseDevice: true`.
class AccountDeletion {
  final Future<AccountDeleteOutcome?> Function() deleteOnServer;

  /// Revokes the Sign in with Apple grant (App Store Guideline 5.1.1(v)).
  /// It needs the login, so it runs before the server call.
  final Future<void> Function() revokeApple;

  /// Stops uploads. One that lands after the deletion would create documents
  /// under a login that no longer exists.
  final Future<void> Function() pauseSync;
  final void Function() resumeSync;

  /// Drops the account's queued uploads and its sync settings.
  final Future<void> Function(String uid) forgetAccount;

  /// Deletes the login from the client, when the server left it in place.
  final Future<void> Function() deleteLogin;
  final Future<void> Function() signOut;
  final Future<void> Function() eraseDevice;

  const AccountDeletion({
    required this.deleteOnServer,
    required this.revokeApple,
    required this.pauseSync,
    required this.resumeSync,
    required this.forgetAccount,
    required this.deleteLogin,
    required this.signOut,
    required this.eraseDevice,
  });

  Future<AccountDeletionResult> run(
    String uid, {
    bool eraseDevice = false,
  }) async {
    await pauseSync();
    await _try('Apple revocation', revokeApple);

    AccountDeleteOutcome? outcome;
    try {
      outcome = await deleteOnServer();
    } catch (e) {
      AppLogger.warn('Account', 'server deletion failed: $e');
    }
    if (outcome == null || !outcome.deleted) {
      // Queued uploads were not touched, so nothing the person did is lost.
      resumeSync();
      return const AccountDeletionResult(AccountDeletionStatus.notDeleted);
    }

    final loginDeleted =
        outcome.authUserDeleted || await _try('login deletion', deleteLogin);
    await _try('queue clean-up', () => forgetAccount(uid));
    // Before the device is erased, so that no sync can see an empty device.
    await _try('sign-out', signOut);
    final erased =
        !eraseDevice || await _try('device erase', this.eraseDevice);

    return AccountDeletionResult(
      loginDeleted
          ? AccountDeletionStatus.deleted
          : AccountDeletionStatus.loginRemains,
      deviceEraseFailed: !erased,
    );
  }

  Future<bool> _try(String step, Future<void> Function() action) async {
    try {
      await action();
      return true;
    } catch (e) {
      AppLogger.warn('Account', '$step failed: $e');
      return false;
    }
  }
}
