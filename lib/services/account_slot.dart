import 'package:jawhar/services/cloud_store.dart';
import 'package:jawhar/services/device_account.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The account has no profile yet, so only a profile may be written.
class EmptySlotException implements Exception {
  const EmptySlotException();
}

/// The device changed to another account while a sync was running.
class AccountChangedException implements Exception {
  const AccountChangedException();
}

/// The owner of the account's slot is not known and the server did not answer.
class SlotUnknownException implements Exception {
  final Object cause;
  const SlotUnknownException(this.cause);

  @override
  String toString() => 'cloud slot owner unknown: $cause';
}

/// The only way to write to an account in Firestore.
///
/// An account has one profile document and one document per page. They belong
/// to the profile whose id is in `users/{uid}`, or to the first one pushed
/// when there is none. A write for any other profile is refused here, because
/// it would replace the owner's data. That profile stays on the device.
///
/// It also refuses a write for an account that does not own the data on this
/// device ([DeviceAccount.holds]).
class AccountSlot {
  final CloudStore _store;
  final DeviceAccount _account;
  final SharedPreferences _prefs;

  /// Called when an account's owner becomes known or changes.
  final void Function() onOwnerChanged;

  /// Owners confirmed since the app started. Null means an empty slot.
  final Map<String, String?> _confirmed = {};
  final Map<String, Future<Map<String, dynamic>?>> _asking = {};

  AccountSlot(
    this._store,
    this._account,
    this._prefs, {
    required this.onOwnerChanged,
  });

  static String root(String uid) => 'users/$uid';
  static String ownerKey(String uid) => 'sync.slotOwner.$uid';

  /// The profile that owns the account's slot, as far as this device knows.
  String? ownerOf(String uid) => _prefs.getString(ownerKey(uid));

  /// Reads the profile document from the server and notes its owner.
  Future<Map<String, dynamic>?> refresh(String uid) =>
      _asking[uid] ??= _ask(uid).whenComplete(() {
        _asking.remove(uid);
      });

  Future<Map<String, dynamic>?> _ask(String uid) async {
    final doc = await _store.read(root(uid), fromServer: true);
    final id = doc?['id'];
    _confirm(uid, id is String && id.isNotEmpty ? id : null);
    return doc;
  }

  /// Asks the server once per app start. Offline, the last known owner counts.
  Future<String?> resolve(String uid) async {
    if (!_confirmed.containsKey(uid)) {
      try {
        await refresh(uid);
      } catch (e) {
        final known = ownerOf(uid);
        if (known == null) throw SlotUnknownException(e);
        return known;
      }
    }
    return _confirmed[uid];
  }

  void _confirm(String uid, String? profileId) {
    _confirmed[uid] = profileId;
    if (ownerOf(uid) == profileId) return;
    if (profileId == null) {
      _prefs.remove(ownerKey(uid));
    } else {
      _prefs.setString(ownerKey(uid), profileId);
    }
    onOwnerChanged();
  }

  /// Writes data of [profileId] to [path], relative to the account. An empty
  /// path is the profile document, which takes an empty slot.
  ///
  /// Returns false when the slot belongs to another profile.
  Future<bool> write(
    String uid,
    String profileId,
    String path,
    Map<String, dynamic> data, {
    String stamp = 'updatedAt',
    bool merge = false,
  }) async {
    final resolved = await resolve(uid);
    if (!_account.holds(uid)) throw const AccountChangedException();
    // Another write may have taken an empty slot during the wait.
    final owner = _confirmed[uid] ?? resolved;
    final takes = owner == null;
    if (takes) {
      if (path.isNotEmpty) throw const EmptySlotException();
      _confirm(uid, profileId);
    } else if (owner != profileId) {
      return false;
    }
    try {
      await _store.write(
        path.isEmpty ? root(uid) : '${root(uid)}/$path',
        data,
        stamp: stamp,
        merge: merge,
      );
    } catch (_) {
      // Not taken after all. The next write asks the server again.
      if (takes) {
        _confirm(uid, null);
        _confirmed.remove(uid);
      }
      rethrow;
    }
    return true;
  }

  /// Writes the settings, which belong to the account and not to a profile.
  /// [build] runs in the same step as the check, so it cannot read the
  /// settings of the next account.
  Future<void> writeSettings(
    String uid,
    Map<String, dynamic> Function() build,
  ) async {
    if (!_account.holds(uid)) throw const AccountChangedException();
    await _store.write(
      '${root(uid)}/meta/settings',
      build(),
      stamp: 'updatedAt',
      merge: true,
    );
  }
}
