import 'package:cloud_firestore/cloud_firestore.dart';

/// Reads documents by path. Dates come back as [DateTime].
abstract interface class CloudReader {
  /// The document, or null when it does not exist. With [fromServer] it never
  /// answers from the cache, where "not found" may only mean "not seen yet".
  Future<Map<String, dynamic>?> read(String path, {bool fromServer = false});

  /// The documents of a collection, by id.
  Future<Map<String, Map<String, dynamic>>> readAll(String path);
}

/// The Firestore calls of the sync, so that tests can run it without Firebase.
///
/// Only `AccountSlot` may hold a [CloudStore]. Everything else gets a
/// [CloudReader], so a new push cannot skip the slot's check.
abstract interface class CloudStore implements CloudReader {
  /// Writes a document and sets the field [stamp] to the server's time.
  Future<void> write(
    String path,
    Map<String, dynamic> data, {
    required String stamp,
    bool merge = false,
  });
}

class FirestoreCloudStore implements CloudStore {
  FirebaseFirestore get _firestore => FirebaseFirestore.instance;

  @override
  Future<Map<String, dynamic>?> read(
    String path, {
    bool fromServer = false,
  }) async {
    final doc = await _firestore
        .doc(path)
        .get(
          GetOptions(
            source: fromServer ? Source.server : Source.serverAndCache,
          ),
        );
    final data = doc.data();
    return data == null ? null : _withDates(data);
  }

  @override
  Future<Map<String, Map<String, dynamic>>> readAll(String path) async {
    final snap = await _firestore.collection(path).get();
    return {for (final doc in snap.docs) doc.id: _withDates(doc.data())};
  }

  @override
  Future<void> write(
    String path,
    Map<String, dynamic> data, {
    required String stamp,
    bool merge = false,
  }) => _firestore.doc(path).set({
    ...data,
    stamp: FieldValue.serverTimestamp(),
  }, SetOptions(merge: merge));

  Map<String, dynamic> _withDates(Map<String, dynamic> data) => {
    for (final MapEntry(:key, :value) in data.entries)
      key: value is Timestamp ? value.toDate() : value,
  };
}
