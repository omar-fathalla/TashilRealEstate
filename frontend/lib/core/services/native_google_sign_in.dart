import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

/// TAQ-526: the Google tokens a native account picker returns.
class GoogleTokens {
  const GoogleTokens({required this.idToken, this.accessToken});
  final String idToken;
  final String? accessToken;
}

/// Where the Google tokens come from. The plugin is behind this seam so tests can fake it.
abstract class GoogleTokenSource {
  /// Shows the account picker. Returns null when the user closes it.
  Future<GoogleTokens?> fetch();

  /// Forgets the chosen account, so the picker shows again next time.
  Future<void> signOut();
}

/// TAQ-526: Google sign-in through the Android account picker (Credential Manager), with no browser.
///
/// The old flow (`signInWithProvider`) opens Chrome on `https://PROJECT.firebaseapp.com/__/auth/handler`.
/// Networks that reset firebaseapp.com (seen in the UAE and Egypt) left the user on ERR_CONNECTION_RESET.
/// Here the picker is native and the tokens go straight to Firebase with `signInWithCredential`, so
/// nothing but Google's and Firebase's APIs is needed.
///
/// The web client ID the ID token is issued for is read per flavor from the Firebase config: the
/// google-services plugin turns `oauth_client` (type 3) of src/FLAVOR/google-services.json into the
/// `default_web_client_id` resource, which google_sign_in picks up by itself. `--dart-define=
/// GOOGLE_SERVER_CLIENT_ID=...` overrides it. Client IDs are not secrets.
class NativeGoogleSignIn {
  const NativeGoogleSignIn({GoogleTokenSource? source}) : _source = source;

  final GoogleTokenSource? _source;

  GoogleTokenSource get _tokens => _source ?? PluginGoogleTokenSource.instance;

  /// The FirebaseAuthException code for a device that cannot show the Google picker.
  static const String googleUnavailableCode = 'google-sign-in-unavailable';

  /// Android only. iOS needs the reversed client ID URL scheme in Info.plist, which is not set up
  /// (iOS is on hold), so it keeps the provider flow. Web keeps its popup.
  static bool isSupported({bool? isWeb, TargetPlatform? platform}) =>
      !(isWeb ?? kIsWeb) && (platform ?? defaultTargetPlatform) == TargetPlatform.android;

  /// TAQ-536: the sign-out that [signOutQuietly] started and that has not finished yet. TAQ-532 stopped
  /// awaiting it in the app's sign-out (it can take up to [signOutWait]), so a fresh sign-in started
  /// within that time must not overlap it: the sign-out could clear the account the user just picked.
  static Future<void>? _pendingSignOut;

  /// How long a sign-out, and a sign-in waiting for one, may take. A test can shorten it.
  @visibleForTesting
  static Duration signOutWait = const Duration(seconds: 3);

  /// Whether a Google sign-out is still running (tests).
  @visibleForTesting
  static bool get signOutPending => _pendingSignOut != null;

  /// The Firebase credential for the account the user picks, or null when the user cancels.
  Future<OAuthCredential?> credential() async {
    // TAQ-536: a sign-out still running from the last sign-out finishes (or times out) first.
    final pending = _pendingSignOut;
    if (pending != null) {
      try {
        await pending.timeout(signOutWait);
      } catch (_) {}
    }
    final GoogleTokens? tokens;
    try {
      tokens = await _tokens.fetch();
    } on GoogleSignInException catch (e) {
      switch (e.code) {
        case GoogleSignInExceptionCode.canceled:
        case GoogleSignInExceptionCode.interrupted:
          return null;
        case GoogleSignInExceptionCode.clientConfigurationError:
          // Our side: no server client ID (the project's Google provider or config is missing).
          throw FirebaseAuthException(code: 'google-sign-in-not-configured', message: e.description);
        case GoogleSignInExceptionCode.providerConfigurationError:
        case GoogleSignInExceptionCode.uiUnavailable:
          // The device side: no Google Play services / Credential Manager provider (e.g. Huawei),
          // or no screen to show the picker on. There is deliberately no fallback to the provider
          // flow, which would bring back the firebaseapp.com page this change removes; the user
          // gets a translated message pointing to email or phone sign-in instead.
          throw FirebaseAuthException(code: googleUnavailableCode, message: e.description);
        case GoogleSignInExceptionCode.userMismatch:
        case GoogleSignInExceptionCode.unknownError:
          throw FirebaseAuthException(code: 'google-sign-in-failed', message: e.description);
      }
    }
    if (tokens == null) return null;
    return GoogleAuthProvider.credential(idToken: tokens.idToken, accessToken: tokens.accessToken);
  }

  /// Clears the picker's remembered account. Never throws: a failure here must not block sign-out.
  Future<void> signOutQuietly() {
    final run = _signOutNow();
    _pendingSignOut = run;
    // Only the latest sign-out clears the marker; [run] never throws, so this adds no unhandled error.
    run.whenComplete(() {
      if (identical(_pendingSignOut, run)) _pendingSignOut = null;
    });
    return run;
  }

  Future<void> _signOutNow() async {
    try {
      await _tokens.signOut().timeout(signOutWait);
    } catch (e) {
      debugPrint('Google account sign-out failed: ${e.runtimeType}');
    }
  }
}

class PluginGoogleTokenSource implements GoogleTokenSource {
  PluginGoogleTokenSource._();
  static final PluginGoogleTokenSource instance = PluginGoogleTokenSource._();

  /// Optional override; normally empty and the flavor's google-services.json decides.
  static const String serverClientIdOverride = String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');

  /// The scopes Firebase needs to read the profile. They are included in the ID token.
  static const List<String> scopes = <String>['email', 'profile'];

  Future<void>? _initialized;

  Future<void> _ensureInitialized() {
    return _initialized ??= GoogleSignIn.instance
        .initialize(serverClientId: serverClientIdOverride.isEmpty ? null : serverClientIdOverride)
        .catchError((Object e) {
      // Try again next time instead of keeping a failed initialization.
      _initialized = null;
      throw e;
    });
  }

  @override
  Future<GoogleTokens?> fetch() async {
    await _ensureInitialized();
    final account = await GoogleSignIn.instance.authenticate(scopeHint: scopes);
    final idToken = account.authentication.idToken;
    if (idToken == null || idToken.isEmpty) {
      throw const GoogleSignInException(
        code: GoogleSignInExceptionCode.unknownError,
        description: 'Google returned no ID token.',
      );
    }
    String? accessToken;
    try {
      // Without user interaction only: Firebase does not need the access token, the ID token is enough.
      accessToken = (await account.authorizationClient.authorizationForScopes(scopes))?.accessToken;
    } catch (_) {
      accessToken = null;
    }
    return GoogleTokens(idToken: idToken, accessToken: accessToken);
  }

  @override
  Future<void> signOut() async {
    await _ensureInitialized();
    await GoogleSignIn.instance.signOut();
  }
}
