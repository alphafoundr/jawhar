import 'package:jawhar/services/cloud_store.dart';

/// Firestore as a map of paths, shared by the accounts of a test.
class FakeCloudStore implements CloudStore {
  final Map<String, Map<String, dynamic>> docs = {};

  /// Every call in order: `read`, `readAll` or `write`, and the path.
  final List<String> calls = [];

  /// A call whose path contains this text fails, as it does offline.
  String? failing;

  /// Runs at the start of each call.
  Future<void> Function(String call)? before;

  Future<void> _note(String kind, String path) async {
    final call = '$kind $path';
    calls.add(call);
    await before?.call(call);
    if (failing case final part? when path.contains(part)) {
      throw StateError('unavailable: $path');
    }
  }

  @override
  Future<Map<String, dynamic>?> read(
    String path, {
    bool fromServer = false,
  }) async {
    await _note('read', path);
    final doc = docs[path];
    return doc == null ? null : {...doc};
  }

  @override
  Future<Map<String, Map<String, dynamic>>> readAll(String path) async {
    await _note('readAll', path);
    return {
      for (final MapEntry(:key, :value) in docs.entries)
        if (key.startsWith('$path/')) key.substring(path.length + 1): {...value},
    };
  }

  @override
  Future<void> write(
    String path,
    Map<String, dynamic> data, {
    required String stamp,
    bool merge = false,
  }) async {
    await _note('write', path);
    docs[path] = {
      if (merge) ...?docs[path],
      ...data,
      stamp: DateTime(2026, 12, 22),
    };
  }

  /// Everything stored for one account, as text.
  String contentOf(String uid) => {
    for (final MapEntry(:key, :value) in docs.entries)
      if (key == 'users/$uid' || key.startsWith('users/$uid/')) key: value,
  }.toString();
}
