import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart'
    hide generateNonce;
import 'package:jawhar/utils/app_logger.dart';

enum AppleSignInStatus {
  signedIn,

  /// Apple closed its sheet without giving the app a credential.
  ///
  /// iOS reports a person who taps Cancel and Apple's own "Sign Up Not
  /// Completed" failure with the same code (1001, empty userInfo), so the app
  /// cannot tell them apart. Never tell the person that they cancelled.
  notFinished,

  /// Apple answered, but the credential was unusable or Firebase refused it.
  failed,
}

class AppleSignInResult {
  final AppleSignInStatus status;

  /// Error code for the log. It holds no personal data.
  final String? code;

  const AppleSignInResult(this.status, [this.code]);
}

/// The Sign in with Apple steps, without the plugins, so tests can run them.
class AppleSignIn {
  /// Opens Apple's sheet. Receives the SHA-256 of the raw nonce.
  final Future<AuthorizationCredentialAppleID> Function(String hashedNonce)
  requestCredential;

  /// Signs in to Firebase and returns the name the account already has.
  final Future<String?> Function({
    required String idToken,
    required String rawNonce,
  })
  signInToFirebase;

  final Future<void> Function(String name) saveName;

  /// Records an attempt that did not sign in.
  final void Function(AppleSignInResult result, Duration elapsed) report;

  const AppleSignIn({
    required this.requestCredential,
    required this.signInToFirebase,
    required this.saveName,
    required this.report,
  });

  Future<AppleSignInResult> run() async {
    final watch = Stopwatch()..start();
    final result = await _run();
    if (result.status != AppleSignInStatus.signedIn) {
      report(result, watch.elapsed);
    }
    return result;
  }

  Future<AppleSignInResult> _run() async {
    final AuthorizationCredentialAppleID credential;
    final rawNonce = generateNonce();
    try {
      credential = await requestCredential(
        sha256.convert(utf8.encode(rawNonce)).toString(),
      );
    } on SignInWithAppleAuthorizationException catch (e) {
      return AppleSignInResult(AppleSignInStatus.notFinished, e.code.name);
    } catch (e) {
      return AppleSignInResult(
        AppleSignInStatus.failed,
        'apple-${e.runtimeType}',
      );
    }

    final idToken = credential.identityToken;
    if (idToken == null || idToken.isEmpty) {
      return const AppleSignInResult(
        AppleSignInStatus.failed,
        'no-identity-token',
      );
    }

    final String? existingName;
    try {
      existingName = await signInToFirebase(
        idToken: idToken,
        rawNonce: rawNonce,
      );
    } on FirebaseAuthException catch (e) {
      return AppleSignInResult(
        AppleSignInStatus.failed,
        'firebase-${e.code}',
      );
    } catch (e) {
      return AppleSignInResult(
        AppleSignInStatus.failed,
        'firebase-${e.runtimeType}',
      );
    }

    // Apple gives the name only on the first authorization, and the person may
    // hide it. The account is signed in either way, so nothing here may turn
    // the result into a failure.
    if (existingName == null || existingName.isEmpty) {
      final name = [
        credential.givenName,
        credential.familyName,
      ].whereType<String>().join(' ').trim();
      if (name.isNotEmpty) {
        try {
          await saveName(name);
        } catch (e) {
          AppLogger.warn('Auth', 'Apple name not saved: $e');
        }
      }
    }
    return const AppleSignInResult(AppleSignInStatus.signedIn);
  }

  /// Random nonce that ties Apple's token to this Firebase sign-in.
  static String generateNonce([int length = 32]) {
    const charset =
        '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-._';
    final random = Random.secure();
    return List.generate(
      length,
      (_) => charset[random.nextInt(charset.length)],
    ).join();
  }
}
