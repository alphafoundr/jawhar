import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sentry_flutter/sentry_flutter.dart' show Sentry, SentryLevel;
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:jawhar/services/apple_sign_in.dart';
import 'package:jawhar/services/desktop_google_auth.dart';
import 'package:jawhar/utils/app_logger.dart';

/// Authentication service — Google and Apple Sign-In via Firebase Auth.
///
/// Uses `google_sign_in` plugin on mobile/web where it's natively supported.
/// Uses a loopback OAuth flow with PKCE on Windows/macOS/Linux, which opens
/// the system browser for Google consent and catches the redirect on localhost.
/// Sign in with Apple is offered on iOS/macOS only (App Store Guideline 4.8).
///
/// Does NOT force sign-in; the app works fully offline without auth.
class AuthService extends ChangeNotifier {
  /// Whether Sign in with Apple is available on this platform.
  /// Native-only (iOS/macOS); web and Android would need an Apple
  /// Services ID, which we don't configure.
  static bool get supportsAppleSignIn =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final GoogleSignIn _googleSignIn = GoogleSignIn();

  User? _user;
  bool _isLoading = false;
  String? _error;
  bool _appleNotFinished = false;
  StreamSubscription<User?>? _authStateSubscription;

  /// Current Firebase user (null if signed out).
  User? get user => _user;

  /// Whether a sign-in/sign-out operation is in progress.
  bool get isLoading => _isLoading;

  /// Whether the user is signed in.
  bool get isSignedIn => _user != null;

  /// The Firebase UID (null if not signed in).
  String? get uid => _user?.uid;

  /// User display name.
  String? get displayName => _user?.displayName;

  /// User email.
  String? get email => _user?.email;

  /// User photo URL.
  String? get photoUrl => _user?.photoURL;

  /// Last error message.
  String? get error => _error;

  /// True when the last sign-in ended because Apple closed its sheet without
  /// a credential. See [AppleSignInStatus.notFinished].
  bool get appleNotFinished => _appleNotFinished;

  /// Whether we're on a desktop platform (Windows/macOS/Linux).
  bool get _isDesktop =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.linux);

  /// Called with the uid after each new sign-in, not when the app restarts
  /// with someone signed in.
  void Function(String uid)? onSignedIn;

  void _noteSignIn(User? user) {
    if (user != null) onSignedIn?.call(user.uid);
  }

  /// Initialize — listen for auth state changes and resolve web redirects.
  void init() {
    _user = _auth.currentUser;
    _authStateSubscription ??= _auth.authStateChanges().listen(
      _onAuthStateChanged,
    );

    if (kIsWeb) {
      // Must call getRedirectResult on web to finalize the signInWithRedirect flow
      // when the user returns to the app from the Google login page.
      Future(() async {
        try {
          final result = await _auth.getRedirectResult();
          _noteSignIn(result.user);
        } catch (e) {
          AppLogger.info('Auth', '[AUTH] Redirect result error: $e');
        }
      });
    }
  }

  @override
  void dispose() {
    unawaited(_authStateSubscription?.cancel());
    _authStateSubscription = null;
    super.dispose();
  }

  void _onAuthStateChanged(User? user) {
    _user = user;
    notifyListeners();
    if (user != null) {
      AppLogger.info('Auth', '[AUTH] Signed in: ${user.email} (${user.uid})');
    } else {
      AppLogger.info('Auth', '[AUTH] Signed out');
    }
  }

  /// Sign in with Google.
  ///
  /// On mobile/web: uses the `google_sign_in` plugin (native OAuth flow).
  /// On desktop: uses a loopback OAuth flow with PKCE (opens browser).
  ///
  /// Returns true if sign-in was successful, false if cancelled or failed.
  Future<bool> signInWithGoogle() async {
    _isLoading = true;
    _error = null;
    _appleNotFinished = false;
    notifyListeners();

    try {
      if (_isDesktop) {
        return await _signInDesktop();
      } else {
        return await _signInMobile();
      }
    } on FirebaseAuthException catch (e) {
      AppLogger.info('Auth', '[AUTH] Firebase error: ${e.code} - ${e.message}');
      _error = e.message ?? 'Sign-in failed';
      _isLoading = false;
      notifyListeners();
      return false;
    } catch (e) {
      AppLogger.info('Auth', '[AUTH] Sign-in error: $e');
      _error = 'Sign-in failed: $e';
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  /// Desktop: Loopback OAuth flow — opens browser, catches redirect on localhost.
  Future<bool> _signInDesktop() async {
    final tokens = await DesktopGoogleAuth.signIn();

    if (tokens == null) {
      _error = null; // User cancelled, not an error
      _isLoading = false;
      notifyListeners();
      return false;
    }

    // Use the tokens to create a Firebase credential
    final credential = GoogleAuthProvider.credential(
      idToken: tokens['idToken'],
      accessToken: tokens['accessToken'],
    );

    final signedIn = await _auth.signInWithCredential(credential);
    _noteSignIn(signedIn.user);

    _isLoading = false;
    notifyListeners();
    return true;
  }

  /// Mobile/Web: Native Google Sign-In via the google_sign_in plugin, or Firebase Auth Redirect for Web.
  Future<bool> _signInMobile() async {
    if (kIsWeb) {
      // Web: Use Firebase Auth's built-in Google provider with redirect.
      // We use redirect instead of popup because the required Cross-Origin-Opener-Policy
      // for the SQLite WASM database completely blocks cross-origin popups.
      try {
        final provider = GoogleAuthProvider();
        await _auth.signInWithRedirect(provider);
        // The page will redirect to Google. Hang the future so the UI shows
        // a loading spinner until the browser actually navigates away,
        // preventing a false 'Sign-in failed' red toast from flashing.
        await Future.delayed(const Duration(seconds: 10));
        return true;
      } catch (e) {
        AppLogger.info('Auth', '[AUTH] Web redirect error: $e');
        return false;
      }
    }

    // Mobile: Use native google_sign_in plugin
    final googleUser = await _googleSignIn.signIn();
    if (googleUser == null) {
      // User cancelled
      _isLoading = false;
      notifyListeners();
      return false;
    }

    final googleAuth = await googleUser.authentication;
    final credential = GoogleAuthProvider.credential(
      accessToken: googleAuth.accessToken,
      idToken: googleAuth.idToken,
    );

    final signedIn = await _auth.signInWithCredential(credential);
    _noteSignIn(signedIn.user);

    _isLoading = false;
    notifyListeners();
    return true;
  }

  /// Sign in with Apple (iOS/macOS only). The steps are in [AppleSignIn].
  ///
  /// Returns true if sign-in was successful. Otherwise [appleNotFinished] or
  /// [error] says why.
  Future<bool> signInWithApple() async {
    _isLoading = true;
    _error = null;
    _appleNotFinished = false;
    notifyListeners();

    final result = await AppleSignIn(
      requestCredential: (hashedNonce) => SignInWithApple.getAppleIDCredential(
        scopes: [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
        nonce: hashedNonce,
      ),
      signInToFirebase: ({required idToken, required rawNonce}) async {
        final credential = OAuthProvider(
          'apple.com',
        ).credential(idToken: idToken, rawNonce: rawNonce);
        final signedIn = await _auth.signInWithCredential(credential);
        _noteSignIn(signedIn.user);
        return signedIn.user?.displayName;
      },
      saveName: (name) async {
        await _auth.currentUser?.updateDisplayName(name);
        await _auth.currentUser?.reload();
        _user = _auth.currentUser;
      },
      report: _reportAppleSignIn,
    ).run();

    _appleNotFinished = result.status == AppleSignInStatus.notFinished;
    if (result.status == AppleSignInStatus.failed) _error = 'Sign-in failed';
    _isLoading = false;
    notifyListeners();
    return result.status == AppleSignInStatus.signedIn;
  }

  /// Sends the error code and the time Apple took, and nothing about the
  /// person. A failure on Apple's side and a tap on Cancel share one code, so
  /// the elapsed time is the only hint that separates them.
  void _reportAppleSignIn(AppleSignInResult result, Duration elapsed) {
    AppLogger.warn(
      'Auth',
      '[AUTH] Apple sign-in ${result.status.name}: ${result.code} '
          'after ${elapsed.inMilliseconds} ms',
    );
    unawaited(
      Sentry.captureMessage(
        'Apple sign-in ${result.status.name}',
        level: SentryLevel.warning,
        withScope: (scope) {
          scope.setTag('apple.code', result.code ?? 'none');
          scope.setContexts('apple_sign_in', {
            'elapsed_ms': elapsed.inMilliseconds,
          });
        },
      ),
    );
  }

  /// Sign out from both Firebase and Google.
  Future<void> signOut() async {
    _isLoading = true;
    notifyListeners();

    try {
      if (!_isDesktop) {
        try {
          await _googleSignIn.signOut();
        } catch (e) {
          // It must not keep the person signed in to Firebase.
          AppLogger.info('Auth', '[AUTH] Google sign-out error: $e');
        }
      }
      await _auth.signOut();
    } catch (e) {
      AppLogger.info('Auth', '[AUTH] Sign-out error: $e');
    }

    _isLoading = false;
    notifyListeners();
  }

  /// Deletes the Firebase login from the client. Throws when Firebase refuses,
  /// for example because the last sign-in is too old.
  Future<void> deleteLogin() async => _auth.currentUser?.delete();

  /// App Store Guideline 5.1.1(v): apps must revoke Sign in with Apple
  /// tokens when the user deletes their account. Apple shows its sheet again,
  /// because the revocation needs a fresh authorization code. Throws on
  /// failure. Does nothing for an account without Apple.
  Future<void> revokeAppleAccess() async {
    final hasApple =
        _user?.providerData.any((p) => p.providerId == 'apple.com') ?? false;
    if (!hasApple || !supportsAppleSignIn) return;

    final credential = await SignInWithApple.getAppleIDCredential(scopes: []);
    await _auth.revokeTokenWithAuthorizationCode(credential.authorizationCode);
  }
}
