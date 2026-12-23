// Sign in with Apple steps: what the app does with each answer from Apple and
// Firebase. The App Store review of build 28 stopped on Apple's own "Sign Up
// Not Completed" alert, which reaches the app as `canceled`.

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jawhar/services/apple_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart'
    show
        AuthorizationCredentialAppleID,
        AuthorizationErrorCode,
        SignInWithAppleAuthorizationException;

AuthorizationCredentialAppleID _credential({
  String? identityToken = 'apple-token',
  String? givenName = 'Test',
  String? familyName = 'Person',
}) => AuthorizationCredentialAppleID(
  userIdentifier: 'apple-user',
  givenName: givenName,
  familyName: familyName,
  authorizationCode: 'code',
  email: null,
  identityToken: identityToken,
  state: null,
);

void main() {
  late List<AppleSignInResult> reports;
  late List<String> savedNames;
  String? hashedNonce;
  String? firebaseNonce;

  setUp(() {
    reports = [];
    savedNames = [];
    hashedNonce = null;
    firebaseNonce = null;
  });

  AppleSignIn flow({
    AuthorizationCredentialAppleID Function()? apple,
    String? Function()? firebase,
    void Function()? onSaveName,
  }) => AppleSignIn(
    requestCredential: (nonce) async {
      hashedNonce = nonce;
      return (apple ?? _credential)();
    },
    signInToFirebase: ({required idToken, required rawNonce}) async {
      firebaseNonce = rawNonce;
      return firebase?.call();
    },
    saveName: (name) async {
      onSaveName?.call();
      savedNames.add(name);
    },
    report: (result, _) => reports.add(result),
  );

  test('success: Apple gets the hash of the nonce Firebase gets, and the name '
      'is saved', () async {
    final result = await flow().run();

    expect(result.status, AppleSignInStatus.signedIn);
    expect(hashedNonce, sha256.convert(utf8.encode(firebaseNonce!)).toString());
    expect(savedNames, ['Test Person']);
    expect(reports, isEmpty);
  });

  test('an account that has a name keeps it', () async {
    await flow(firebase: () => 'Existing').run();
    expect(savedNames, isEmpty);
  });

  test('a name that cannot be saved does not undo the sign-in', () async {
    final result = await flow(onSaveName: () => throw StateError('no')).run();
    expect(result.status, AppleSignInStatus.signedIn);
  });

  test('Apple closing its sheet is "not finished", is reported, and never '
      'reaches Firebase', () async {
    final result = await flow(
      apple: () => throw const SignInWithAppleAuthorizationException(
        code: AuthorizationErrorCode.canceled,
        message: 'error 1001',
      ),
    ).run();

    expect(result.status, AppleSignInStatus.notFinished);
    expect(reports.single.code, 'canceled');
    expect(firebaseNonce, isNull);
  });

  test('a credential without a token and a Firebase refusal are failures with '
      'a code', () async {
    final noToken = await flow(
      apple: () => _credential(identityToken: null),
    ).run();
    final refused = await flow(
      firebase: () => throw FirebaseAuthException(code: 'invalid-credential'),
    ).run();

    expect(noToken.status, AppleSignInStatus.failed);
    expect(refused.status, AppleSignInStatus.failed);
    expect(reports.map((r) => r.code), [
      'no-identity-token',
      'firebase-invalid-credential',
    ]);
  });
}
