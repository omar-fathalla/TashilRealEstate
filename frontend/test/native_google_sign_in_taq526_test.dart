import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart' show Locale;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/services/native_google_sign_in.dart';
import 'package:tashil_real_estate/features/account/account_deletion_service.dart';
import 'package:tashil_real_estate/features/account/delete_account_dialog.dart';
import 'package:tashil_real_estate/features/auth/auth_error_messages.dart';

/// TAQ-526: Google sign-in on Android uses the native account picker, not the firebaseapp.com page.
class _FakeSource implements GoogleTokenSource {
  _FakeSource({this.tokens, this.error, this.signOutError});
  final GoogleTokens? tokens;
  final Object? error;
  final Object? signOutError;
  int signOuts = 0;

  @override
  Future<GoogleTokens?> fetch() async {
    if (error != null) throw error!;
    return tokens;
  }

  @override
  Future<void> signOut() async {
    signOuts++;
    if (signOutError != null) throw signOutError!;
  }
}

GoogleSignInException _gse(GoogleSignInExceptionCode code) =>
    GoogleSignInException(code: code, description: 'test');

void main() {
  group('NativeGoogleSignIn.isSupported', () {
    test('only Android outside the browser uses the native picker', () {
      expect(NativeGoogleSignIn.isSupported(isWeb: false, platform: TargetPlatform.android), isTrue);
      expect(NativeGoogleSignIn.isSupported(isWeb: true, platform: TargetPlatform.android), isFalse);
      expect(NativeGoogleSignIn.isSupported(isWeb: true, platform: TargetPlatform.iOS), isFalse);
      expect(NativeGoogleSignIn.isSupported(isWeb: false, platform: TargetPlatform.iOS), isFalse);
      expect(NativeGoogleSignIn.isSupported(isWeb: false, platform: TargetPlatform.windows), isFalse);
    });
  });

  group('NativeGoogleSignIn.credential', () {
    test('turns the picker tokens into a Google credential for signInWithCredential', () async {
      final signIn = NativeGoogleSignIn(
        source: _FakeSource(tokens: const GoogleTokens(idToken: 'id-token', accessToken: 'access-token')),
      );
      final credential = await signIn.credential();
      expect(credential, isNotNull);
      expect(credential!.providerId, 'google.com');
      expect(credential.signInMethod, 'google.com');
      expect(credential.idToken, 'id-token');
      expect(credential.accessToken, 'access-token');
    });

    test('works with the ID token alone', () async {
      final signIn = NativeGoogleSignIn(source: _FakeSource(tokens: const GoogleTokens(idToken: 'id-token')));
      final credential = await signIn.credential();
      expect(credential!.idToken, 'id-token');
      expect(credential.accessToken, isNull);
    });

    test('returns null when the user closes the picker', () async {
      expect(await NativeGoogleSignIn(source: _FakeSource()).credential(), isNull);
      for (final code in [GoogleSignInExceptionCode.canceled, GoogleSignInExceptionCode.interrupted]) {
        expect(await NativeGoogleSignIn(source: _FakeSource(error: _gse(code))).credential(), isNull);
      }
    });

    test('a missing server client ID is reported with its own code', () async {
      await expectLater(
        NativeGoogleSignIn(source: _FakeSource(error: _gse(GoogleSignInExceptionCode.clientConfigurationError)))
            .credential(),
        throwsA(isA<FirebaseAuthException>().having((e) => e.code, 'code', 'google-sign-in-not-configured')),
      );
    });

    test('no Google Play services (Credential Manager unsupported) or no UI: unavailable, no redirect fallback',
        () async {
      for (final code in [
        GoogleSignInExceptionCode.providerConfigurationError,
        GoogleSignInExceptionCode.uiUnavailable,
      ]) {
        await expectLater(
          NativeGoogleSignIn(source: _FakeSource(error: _gse(code))).credential(),
          throwsA(isA<FirebaseAuthException>()
              .having((e) => e.code, 'code', NativeGoogleSignIn.googleUnavailableCode)),
        );
      }
    });

    test('any other failure reaches the screen as a FirebaseAuthException, never a made-up account', () async {
      for (final code in [
        GoogleSignInExceptionCode.unknownError,
        GoogleSignInExceptionCode.userMismatch,
      ]) {
        await expectLater(
          NativeGoogleSignIn(source: _FakeSource(error: _gse(code))).credential(),
          throwsA(isA<FirebaseAuthException>().having((e) => e.code, 'code', 'google-sign-in-failed')),
        );
      }
    });
  });

  group('NativeGoogleSignIn.signOutQuietly', () {
    test('clears the picker account', () async {
      final source = _FakeSource();
      await NativeGoogleSignIn(source: source).signOutQuietly();
      expect(source.signOuts, 1);
    });

    test('a failure never blocks sign-out', () async {
      final source = _FakeSource(signOutError: StateError('plugin missing'));
      await NativeGoogleSignIn(source: source).signOutQuietly();
      expect(source.signOuts, 1);
    });
  });

  group('localized messages (AR, EN, HI)', () {
    final noPlay = FirebaseAuthException(code: NativeGoogleSignIn.googleUnavailableCode);
    final mismatch = FirebaseAuthException(code: 'user-mismatch');

    test('no Play services: sign-in shows its own message, not the generic one', () {
      for (final lang in ['ar', 'en', 'hi']) {
        final loc = AppLocalizations(Locale(lang));
        final message = authErrorMessage(loc, noPlay);
        expect(message, isNot(startsWith('authError')), reason: '$lang: key not translated');
        expect(message, isNot(loc.tr('authErrorGeneric')), reason: lang);
        expect(message, contains('Google'), reason: lang);
      }
    });

    test('delete re-auth with another Google account asks for the same account', () {
      expect(failureFor(mismatch), DeleteAccountFailure.googleAccountMismatch);
      final key = deleteAccountFailureKey(DeleteAccountFailure.googleAccountMismatch);
      expect(key, 'deleteAccountErrGoogleMismatch');
      for (final lang in ['ar', 'en', 'hi']) {
        final loc = AppLocalizations(Locale(lang));
        final message = loc.tr(key);
        expect(message, isNot(key), reason: '$lang: key not translated');
        expect(message, isNot(loc.tr('deleteAccountErrGeneric')), reason: lang);
        expect(message, contains('Google'), reason: lang);
      }
    });

    test('delete re-auth without Play services has its own message', () {
      expect(failureFor(noPlay), DeleteAccountFailure.googleUnavailable);
      final key = deleteAccountFailureKey(DeleteAccountFailure.googleUnavailable);
      for (final lang in ['ar', 'en', 'hi']) {
        final loc = AppLocalizations(Locale(lang));
        expect(loc.tr(key), isNot(key), reason: lang);
        expect(loc.tr(key), contains('support@sw-point.com'), reason: lang);
      }
    });
  });

  group('wiring (source guards)', () {
    final auth = File('lib/core/services/firebase_auth_service.dart').readAsStringSync();
    final deletion = File('lib/features/account/account_deletion_service.dart').readAsStringSync();

    test('sign-in tries the native credential before any provider redirect', () {
      final body = auth.substring(auth.indexOf('Future<UserCredential?> signInWithGoogle'));
      final native = body.indexOf('nativeGoogleSignIn.credential()');
      final withCredential = body.indexOf('signInWithCredential(credential)');
      final popup = body.indexOf('signInWithPopup(googleProvider)');
      final redirect = body.indexOf('signInWithProvider(googleProvider)');
      expect(native, greaterThan(-1));
      expect(withCredential, greaterThan(native));
      expect(native, lessThan(popup), reason: 'native is chosen before the web popup branch');
      expect(native, lessThan(redirect));
    });

    test('delete-account re-authentication also avoids the browser on Android', () {
      expect(deletion, contains('nativeGoogleSignIn.credential()'));
      expect(deletion, contains('reauthenticateWithCredential(credential)'));
    });

    test('no client ID or key is hard-coded in the helper', () {
      final helper = File('lib/core/services/native_google_sign_in.dart').readAsStringSync();
      expect(helper, isNot(contains('.apps.googleusercontent.com')));
      expect(helper, isNot(contains('AIza')));
    });
  });
}
