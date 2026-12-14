import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:tashil_real_estate/core/services/callable_error.dart';
import 'package:tashil_real_estate/core/services/firebase_auth_service.dart';
import 'package:tashil_real_estate/core/services/native_google_sign_in.dart';
import 'package:tashil_real_estate/core/services/session_guard.dart';

/// How the signed-in user proves who they are before the account is deleted (TAQ-347).
enum DeleteAccountMethod { password, google, apple, other }

/// Why a deletion did not happen. Each value has its own message in the dialog.
enum DeleteAccountFailure {
  wrongPassword,
  cancelled,
  recentLogin,
  protectedAccount,
  openLeases,
  activeMandates,
  agencyAdmin,
  network,
  // TAQ-526: the Google picker returned another account than the signed-in one.
  googleAccountMismatch,
  // TAQ-526: the device cannot show the Google picker (no Google Play services).
  googleUnavailable,
  generic,
}

class DeleteAccountException implements Exception {
  final DeleteAccountFailure failure;
  const DeleteAccountException(this.failure);

  @override
  String toString() => 'DeleteAccountException($failure)';
}

/// Maps a failed `deleteMyAccount` call (or a failed re-authentication) to a [DeleteAccountFailure].
DeleteAccountFailure failureFor(Object error) {
  if (error is DeleteAccountException) return error.failure;
  if (error is FirebaseAuthException) {
    switch (error.code) {
      case 'wrong-password':
      case 'invalid-credential':
      case 'invalid-login-credentials':
      case 'INVALID_LOGIN_CREDENTIALS':
        return DeleteAccountFailure.wrongPassword;
      case 'popup-closed-by-user':
      case 'cancelled-popup-request':
      case 'canceled':
      case 'cancelled':
      case 'web-context-canceled':
        return DeleteAccountFailure.cancelled;
      case 'network-request-failed':
        return DeleteAccountFailure.network;
      case 'requires-recent-login':
        return DeleteAccountFailure.recentLogin;
      case 'user-mismatch':
        return DeleteAccountFailure.googleAccountMismatch;
      case NativeGoogleSignIn.googleUnavailableCode:
        return DeleteAccountFailure.googleUnavailable;
      default:
        return DeleteAccountFailure.generic;
    }
  }
  if (error is FirebaseFunctionsException) {
    switch (describeCallableError(error).reason) {
      case 'recent_login_required':
        return DeleteAccountFailure.recentLogin;
      case 'account_protected':
        return DeleteAccountFailure.protectedAccount;
      case 'open_leases':
        return DeleteAccountFailure.openLeases;
      case 'active_mandates':
        return DeleteAccountFailure.activeMandates;
      case 'agency_admin':
        return DeleteAccountFailure.agencyAdmin;
    }
    if (error.code == 'unavailable' || error.code == 'deadline-exceeded') return DeleteAccountFailure.network;
  }
  return DeleteAccountFailure.generic;
}

/// What the delete-account UI needs from Firebase. Tests pass a fake.
abstract class AccountDeletionBackend {
  /// A signed-in, non-anonymous user exists.
  bool get canDelete;

  DeleteAccountMethod get method;

  /// Re-authenticates, refreshes the ID token, calls `deleteMyAccount`, then signs out locally.
  /// Throws [DeleteAccountException].
  Future<void> deleteAccount({String? password});
}

class FirebaseAccountDeletionBackend implements AccountDeletionBackend {
  const FirebaseAccountDeletionBackend();

  User? get _user => FirebaseAuthService().currentUser;

  @override
  bool get canDelete {
    final user = _user;
    return user != null && !user.isAnonymous;
  }

  @override
  DeleteAccountMethod get method {
    final ids = _user?.providerData.map((p) => p.providerId).toSet() ?? const <String>{};
    if (ids.contains('password')) return DeleteAccountMethod.password;
    if (ids.contains('google.com')) return DeleteAccountMethod.google;
    if (ids.contains('apple.com')) return DeleteAccountMethod.apple;
    return DeleteAccountMethod.other;
  }

  Future<void> _reauthenticate(User user, String? password) async {
    switch (method) {
      case DeleteAccountMethod.password:
        final email = user.email;
        if (email == null || password == null || password.isEmpty) {
          throw const DeleteAccountException(DeleteAccountFailure.wrongPassword);
        }
        await user.reauthenticateWithCredential(EmailAuthProvider.credential(email: email, password: password));
      case DeleteAccountMethod.google:
        if (NativeGoogleSignIn.isSupported()) {
          // TAQ-526: the same native picker as sign-in, so no browser page is needed here either.
          final credential = await FirebaseAuthService().nativeGoogleSignIn.credential();
          if (credential == null) throw FirebaseAuthException(code: 'canceled');
          await user.reauthenticateWithCredential(credential);
          break;
        }
        final provider = GoogleAuthProvider()..setCustomParameters({'prompt': 'select_account'});
        await (kIsWeb ? user.reauthenticateWithPopup(provider) : user.reauthenticateWithProvider(provider));
      case DeleteAccountMethod.apple:
        final provider = OAuthProvider('apple.com');
        await (kIsWeb ? user.reauthenticateWithPopup(provider) : user.reauthenticateWithProvider(provider));
      case DeleteAccountMethod.other:
        // Phone sign-in has no re-authentication here: the server insists on a sign-in from the
        // last 5 minutes and the user is told to sign in again if theirs is older.
        break;
    }
  }

  @override
  Future<void> deleteAccount({String? password}) async {
    final user = _user;
    if (user == null || user.isAnonymous) throw const DeleteAccountException(DeleteAccountFailure.generic);
    try {
      await _reauthenticate(user, password);
      // The server checks `auth_time` in the ID token, so fetch the one the re-authentication made.
      await user.getIdToken(true);
      final callable = FirebaseFunctions.instanceFor(region: 'us-central1').httpsCallable('deleteMyAccount');
      // A revoked token is refreshed once and the call repeated; the server refuses before it acts.
      await SessionGuard.instance.run(() => callable.call<dynamic>({'confirm': true}));
    } catch (error) {
      throw DeleteAccountException(failureFor(error));
    }
    // The account is gone on the server; drop the local session. A failure here changes nothing.
    try {
      await FirebaseAuthService().signOut();
    } catch (_) {}
  }
}
