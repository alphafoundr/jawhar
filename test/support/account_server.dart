// This file lives here and not under server/, because every push to main that
// touches server/ deploys the API. Its packages belong to the server, a member
// of the same pub workspace.
// ignore_for_file: depend_on_referenced_packages

import 'dart:io';

import 'package:firebase_admin_sdk/firebase_admin_sdk.dart';
import 'package:jawhar_api/gateway/firestore_gateway.dart';
import 'package:jawhar_api/middleware/auth.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

import '../../server/api/test/support/test_app.dart';

/// The real API on a local port, with the Firestore emulator behind it. The
/// app's end-to-end deletion test (`test/account_deletion_e2e_test.dart`)
/// calls it over HTTP. Only invented accounts: the project id starts with
/// `demo-`, which the emulator never links to a real project.
class AccountServer {
  AccountServer._(this._app, this._gateway, this._http, this.deletedLogins)
    : baseUrl = 'http://127.0.0.1:${_http.port}';

  final FirebaseApp _app;
  final FirestoreGateway _gateway;
  final HttpServer _http;

  /// Uids whose login the server deleted.
  final List<String> deletedLogins;

  /// Kept from the start, because a stopped server has no port to read.
  final String baseUrl;

  /// [tokens] maps each accepted bearer token to its uid.
  static Future<AccountServer> start(Map<String, String> tokens) async {
    if (!FirestoreGateway.isUsingEmulator) {
      throw StateError('FIRESTORE_EMULATOR_HOST is not set');
    }
    final app = FirebaseApp.initializeApp(
      options: const AppOptions(projectId: 'demo-jawhar-account-e2e'),
    );
    final gateway = FirestoreGateway(app.firestore());
    final deletedLogins = <String>[];
    final http = await shelf_io.serve(
      buildTestHandler(
        gateway: gateway,
        deleteAuthUser: (uid) async => deletedLogins.add(uid),
        verifiedTokens: {
          for (final MapEntry(key: token, value: uid) in tokens.entries)
            token: VerifiedToken(uid: uid),
        },
      ),
      InternetAddress.loopbackIPv4,
      0,
    );
    return AccountServer._(app, gateway, http, deletedLogins);
  }

  Future<void> write(String path, Map<String, Object?> data) =>
      _gateway.setDoc(path, data);

  Future<bool> exists(String path) async =>
      await _gateway.getDoc(path) != null;

  /// Stops answering, as when the phone loses its connection.
  Future<void> stopHttp() => _http.close(force: true);

  Future<void> stop() async {
    await stopHttp();
    await _app.close();
  }
}
