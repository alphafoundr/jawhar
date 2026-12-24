import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:jawhar/services/hifz_database_service.dart';
import 'package:jawhar/services/local_storage_service.dart';
import 'package:jawhar/utils/app_logger.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whose data is on this device, and where everyone else's is kept.
///
/// Each account has its own database file with the same tables. Its bookmarks,
/// werd, reading position and settings live in the preferences while it is in
/// use, and as one text under [_asideKey] while another account is.
///
/// - The first account that signs in takes what was made before it.
/// - After a sign-out the data still belongs to that account.
/// - Another account sets it aside and gets its own data, or an empty start.
///   Nothing is deleted, and the first account finds everything again.
///
/// A switch happens in one step without waits, so no edit can land on the
/// wrong side. The order of the writes makes it safe to stop anywhere: the
/// preferences are copied before the one write that changes the owner, and
/// [open] repeats what comes after it. The step also changes
/// [HifzDatabaseService.file], where the providers drop the rows they hold.
class DeviceAccount extends ChangeNotifier {
  static const _stateKey = 'account.state';
  static const _nobody = 'nobody:';
  static String _asideKey(String owner) => 'account.aside.$owner';

  /// Set from a sign-in until the first merge with the account succeeds.
  static String mergePendingKey(String uid) => 'sync.mergePending.$uid';

  final SharedPreferences _prefs;
  final HifzDatabaseService _db;

  /// Waits for a running upload. Without it, the upload could remove its sent
  /// rows from the next account's queue.
  Future<void> Function()? pauseUploads;
  void Function()? resumeUploads;

  /// A uid, or [_nobody] and the file for data without an account.
  String _owner = '$_nobody${HifzDatabaseService.firstFile}';

  /// Database file of every owner, the current one included.
  Map<String, String> _files = {
    '$_nobody${HifzDatabaseService.firstFile}': HifzDatabaseService.firstFile,
  };

  /// While a switch is unfinished: whose preferences must come back.
  String? _restoring;

  /// Accounts that used this device before this class existed.
  Set<String> _earlier = {};
  String? _signedIn;
  Future<void> _queue = Future.value();
  bool _disposed = false;

  DeviceAccount(this._prefs, this._db);

  /// The database file in use. It changes only when another account takes over.
  String get databaseFile => _files[_owner]!;

  /// Whether the data on this device belongs to [uid].
  bool holds(String uid) => _owner == uid && _restoring == null;

  /// The signed-in account once its data is in place, otherwise null.
  String? get readyUid {
    final uid = _signedIn;
    return uid != null && holds(uid) ? uid : null;
  }

  bool isMergePending(String uid) =>
      _prefs.getBool(mergePendingKey(uid)) ?? false;

  Future<void> setMergePending(String uid, bool pending) => pending
      ? _prefs.setBool(mergePendingKey(uid), true)
      : _prefs.remove(mergePendingKey(uid));

  /// Reads the state, finishes a switch that was interrupted and opens the
  /// owner's database. Call it before anything reads the database.
  Future<void> open() async {
    _load();
    await _db.prepare(databaseFile);
    _db.use(databaseFile);
    if (_restoring == null) return;
    await Future.wait(_restore());
    if (!_owner.startsWith(_nobody)) await setMergePending(_owner, true);
  }

  void _load() {
    final raw = _prefs.getString(_stateKey);
    if (raw != null) {
      final state = jsonDecode(raw) as Map<String, dynamic>;
      _owner = state['owner'] as String;
      _files = (state['files'] as Map<String, dynamic>).cast<String, String>();
      _restoring = state['restoring'] as String?;
      return;
    }
    // An earlier version left this marker for each account that synced here.
    // With several, the data is already shared and nobody can take it apart.
    const marker = 'sync.backfillDone.';
    _earlier = {
      for (final key in _prefs.getKeys())
        if (key.startsWith(marker)) key.substring(marker.length),
    };
    if (_earlier.isNotEmpty) {
      _owner = _earlier.first;
      _files = {_owner: HifzDatabaseService.firstFile};
    }
  }

  Future<bool> _save() => _prefs.setString(
    _stateKey,
    jsonEncode({
      'owner': _owner,
      'files': _files,
      'restoring': ?_restoring,
    }),
  );

  /// Follows the sign-in state in [auth].
  void follow(Listenable auth, String? Function() uidOf) {
    void check() {
      final uid = uidOf();
      if (_disposed || uid == _signedIn) return;
      _signedIn = uid;
      notifyListeners();
      if (uid != null) {
        unawaited(
          claim(uid).catchError((Object e) {
            AppLogger.warn('Account', 'data of the account not opened: $e');
          }),
        );
      }
    }

    auth.addListener(check);
    // Someone who is signed in at the first start of this version owns the
    // data, also when nothing was ever sent from here.
    final uid = uidOf();
    if (uid != null && !_prefs.containsKey(_stateKey)) _earlier.add(uid);
    check();
  }

  /// Notes a new sign-in, which is not the same as a restart with someone
  /// signed in. Until the first merge, no push may replace the account's data.
  void noteSignIn(String uid) {
    unawaited(setMergePending(uid, true));
    notifyListeners();
  }

  /// Puts the data of [uid] in place. Completes at once when it already is.
  Future<void> claim(String uid) {
    _signedIn = uid;
    final step = _queue.then((_) => _claim(uid));
    _queue = step.catchError((Object _) {});
    return step;
  }

  Future<void> _claim(String uid) async {
    if (_signedIn != uid) return;
    final saved = _prefs.containsKey(_stateKey);
    if (_owner == uid && saved) return;

    if (!saved && _earlier.contains(uid)) {
      await _take(uid);
    } else if (_owner.startsWith(_nobody) && !_files.containsKey(uid)) {
      unawaited(setMergePending(uid, true));
      await _take(uid);
    } else {
      await _switchTo(uid);
    }
  }

  /// The data in place becomes the data of [uid].
  Future<void> _take(String uid) async {
    final file = databaseFile;
    _files.remove(_owner);
    _files[uid] = file;
    _owner = uid;
    final saved = _save();
    notifyListeners();
    await saved;
  }

  Future<void> _switchTo(String uid) async {
    // Data left without an account goes to the next one that has none here.
    final from = _files.containsKey(uid)
        ? uid
        : _files.keys
              .where((o) => o != _owner && o.startsWith(_nobody))
              .firstOrNull;
    final file = from == null ? _newFile() : _files[from]!;
    await _db.prepare(file);
    await pauseUploads?.call();
    try {
      if (_signedIn != uid) return;
      // The step below removes these values, so the copy must be stored first.
      // On Windows and Linux a failed write returns false and does not throw.
      if (!await _setAside()) {
        throw StateError('the data of the previous account was not set aside');
      }
      if (_signedIn != uid) return;

      // No waits from here to the end of the switch. The second copy takes in
      // what was edited during the first.
      final writes = <Future<void>>[_setAside()];
      if (from != null) _files.remove(from);
      _files[uid] = file;
      _owner = uid;
      _restoring = from ?? uid;
      writes.add(_save());
      writes.addAll(_restore());
      _db.use(file);
      writes.add(setMergePending(uid, true));
      AppLogger.info('Account', 'the device changed to another account');
      notifyListeners();
      await Future.wait(writes);
    } finally {
      resumeUploads?.call();
    }
  }

  Future<bool> _setAside() =>
      _prefs.setString(_asideKey(_owner), jsonEncode(_accountValues()));

  Map<String, Object?> _accountValues() => {
    for (final key in _prefs.getKeys())
      if (LocalStorageService.belongsToAccount(key)) key: _prefs.get(key),
  };

  /// Replaces the preferences in use with the ones kept for [_restoring].
  List<Future<void>> _restore() {
    final asideKey = _asideKey(_restoring!);
    final aside = _prefs.getString(asideKey);
    final values = aside == null
        ? const <String, dynamic>{}
        : jsonDecode(aside) as Map<String, dynamic>;
    final writes = <Future<void>>[
      for (final key in _accountValues().keys)
        if (!values.containsKey(key)) _prefs.remove(key),
      for (final MapEntry(:key, :value) in values.entries)
        switch (value) {
          final bool v => _prefs.setBool(key, v),
          final int v => _prefs.setInt(key, v),
          final double v => _prefs.setDouble(key, v),
          final String v => _prefs.setString(key, v),
          final List<dynamic> v => _prefs.setStringList(key, v.cast<String>()),
          _ => Future.value(),
        },
    ];
    _restoring = null;
    writes
      ..add(_save())
      ..add(_prefs.remove(asideKey));
    return writes;
  }

  String _newFile() {
    for (var n = 2; ; n++) {
      final name = 'hifz_data_$n.db';
      if (!_files.containsValue(name)) return name;
    }
  }

  /// The account is gone, and the person kept the data. It belongs to nobody
  /// until someone signs in. Call it after the sign-out.
  Future<void> release(String uid) async {
    if (_owner != uid) return;
    final file = databaseFile;
    _files.remove(uid);
    _owner = '$_nobody$file';
    _files[_owner] = file;
    final saved = _save();
    notifyListeners();
    await saved;
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
