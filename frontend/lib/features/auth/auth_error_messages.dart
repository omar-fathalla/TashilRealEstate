import 'package:firebase_auth/firebase_auth.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';

/// TAQ-364: the message shown when signing in, signing up or verifying a code fails. It is
/// always a translated sentence, never `e.toString()` (which showed «[firebase_auth/...]» text in
/// the Arabic UI). A wrong password, an unknown email and a deleted account get the same message,
/// so the screen never tells whether an account exists. Unknown errors get a generic message.
String authErrorMessage(AppLocalizations loc, Object error) {
  final code = error is FirebaseAuthException ? error.code : '';
  switch (code) {
    case 'invalid-credential':
    case 'wrong-password':
    case 'user-not-found':
    case 'invalid-login-credentials':
    case 'INVALID_LOGIN_CREDENTIALS':
      return loc.tr('authErrorInvalidCredentials');
    case 'network-request-failed':
      return loc.tr('authErrorNetwork');
    case 'too-many-requests':
      return loc.tr('authErrorTooManyRequests');
    case 'user-disabled':
      return loc.tr('authErrorUserDisabled');
    case 'invalid-email':
      return loc.tr('authErrorInvalidEmail');
    case 'email-already-in-use':
      return loc.tr('authErrorEmailInUse');
    case 'weak-password':
      return loc.tr('authErrorWeakPassword');
    case 'invalid-verification-code':
    case 'invalid-verification-id':
    case 'session-expired':
    case 'code-expired':
      return loc.tr('authErrorInvalidOtp');
    case 'invalid-phone-number':
      return loc.tr('authErrorInvalidPhone');
    case 'google-sign-in-unavailable': // TAQ-526: no Google Play services on the device
      return loc.tr('authErrorGoogleUnavailable');
    default:
      return loc.tr('authErrorGeneric');
  }
}
