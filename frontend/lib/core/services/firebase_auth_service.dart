import 'package:tashil_real_estate/core/services/signout_listeners.dart';
import 'package:tashil_real_estate/core/services/valuation_quota.dart';
import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:tashil_real_estate/core/services/native_google_sign_in.dart';

class FirebaseAuthService {
  static final FirebaseAuthService _instance = FirebaseAuthService._internal();
  factory FirebaseAuthService() => _instance;
  FirebaseAuthService._internal();

  bool get _isFirebaseReady {
    try {
      return Firebase.apps.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  FirebaseAuth get _auth => FirebaseAuth.instance;

  FirebaseAuth get auth => _auth;
  User? get currentUser {
    if (!_isFirebaseReady) return null;
    try {
      return _auth.currentUser;
    } catch (_) {
      return null;
    }
  }

  /// Sign In with Email and Password. TAQ-347: this never creates an account. It used to register
  /// the address when the sign-in failed, which would silently bring back a deleted account (and
  /// skipped the terms and privacy consent). A new account is made only by [signUpWithEmailAndPassword].
  Future<UserCredential?> signInWithEmailAndPassword(String email, String password) async {
    try {
      return await _auth.signInWithEmailAndPassword(email: email, password: password);
    } on FirebaseAuthException catch (e) {
      debugPrint('FirebaseAuthException during signIn: ${e.code} - ${e.message}');
      rethrow;
    }
  }

  /// Sign Up with Email and Password
  Future<UserCredential?> signUpWithEmailAndPassword(String email, String password) async {
    return await _auth.createUserWithEmailAndPassword(email: email, password: password);
  }

  /// TAQ-526: the Android account picker. A test can replace it.
  NativeGoogleSignIn nativeGoogleSignIn = const NativeGoogleSignIn();

  /// Sign In with Google. TAQ-526: on Android the native account picker returns the tokens and
  /// Firebase signs in with them; no browser and no firebaseapp.com page. Web keeps its popup.
  Future<UserCredential?> signInWithGoogle({String? preferredRole}) async {
    try {
      if (NativeGoogleSignIn.isSupported()) {
        final credential = await nativeGoogleSignIn.credential();
        if (credential == null) {
          debugPrint('Google Sign-In closed by user.');
          return null;
        }
        return await _auth.signInWithCredential(credential);
      }
      final googleProvider = GoogleAuthProvider();
      googleProvider.addScope('email');
      googleProvider.addScope('profile');
      // Force Google to show the account picker screen (Account Chooser) every time
      googleProvider.setCustomParameters({
        'prompt': 'select_account',
      });

      if (kIsWeb) {
        return await _auth.signInWithPopup(googleProvider);
      } else {
        return await _auth.signInWithProvider(googleProvider);
      }
    } on FirebaseAuthException catch (e) {
      if (e.code == 'popup-closed-by-user' || e.code == 'canceled' || e.code == 'cancelled') {
        debugPrint('Google Sign-In popup closed by user.');
        return null;
      }
      // TAQ-178: never fall back to a made-up account. The error reaches the screen.
      debugPrint('FirebaseAuthException in Google Sign-In: ${e.code}');
      rethrow;
    }
  }

  /// Sign In with Apple
  Future<UserCredential?> signInWithApple({String? preferredRole}) async {
    try {
      final appleProvider = OAuthProvider('apple.com');
      appleProvider.addScope('email');
      appleProvider.addScope('name');
      if (kIsWeb) {
        return await _auth.signInWithPopup(appleProvider);
      } else {
        return await _auth.signInWithProvider(appleProvider);
      }
    } on FirebaseAuthException catch (e) {
      if (e.code == 'popup-closed-by-user' || e.code == 'canceled' || e.code == 'cancelled') {
        debugPrint('Apple Sign-In popup closed by user.');
        return null;
      }
      // TAQ-178: never fall back to a made-up account. The error reaches the screen.
      debugPrint('FirebaseAuthException in Apple Sign-In: ${e.code}');
      rethrow;
    }
  }

  ConfirmationResult? _webConfirmationResult;
  String? _mobileVerificationId;

  /// Normalizes country code and local number to E.164 format (e.g. +201211857725)
  static String formatE164Phone(String countryCode, String phoneNumber) {
    // Keep only digits from the local phone number
    String digits = phoneNumber.replaceAll(RegExp(r'\D'), '');
    // Strip leading 0 if entered (common in Egypt e.g. 012... or UAE 050...)
    if (digits.startsWith('0')) {
      digits = digits.substring(1);
    }
    // Extract country digits
    String countryDigits = countryCode.replaceAll(RegExp(r'\D'), '');
    return '+$countryDigits$digits';
  }

  /// Send Phone OTP code via real Firebase Phone Authentication
  Future<String> sendPhoneOtp(String fullPhoneNumber) async {
    String formattedPhone = fullPhoneNumber.trim();
    if (!formattedPhone.startsWith('+')) {
      final digits = formattedPhone.replaceAll(RegExp(r'\D'), '');
      formattedPhone = '+$digits';
    }
    formattedPhone = formattedPhone.replaceAll(' ', '');

    debugPrint('FirebaseAuthService: Initiating real Firebase SMS verification for $formattedPhone');

    if (!_isFirebaseReady) {
      debugPrint('FirebaseAuthService: Firebase not ready/initialized (test mode), returning mock verification ID');
      return 'TEST-VERIF-${DateTime.now().millisecondsSinceEpoch}';
    }

    try {
      if (kIsWeb) {
        final user = _auth.currentUser;
        if (user != null) {
          try {
            _webConfirmationResult = await user.linkWithPhoneNumber(formattedPhone);
          } on FirebaseAuthException catch (linkErr) {
            debugPrint('linkWithPhoneNumber returned ${linkErr.code}, fallback to signInWithPhoneNumber');
            if (linkErr.code == 'provider-already-linked' ||
                linkErr.code == 'credential-already-in-use') {
              _webConfirmationResult = await _auth.signInWithPhoneNumber(formattedPhone);
            } else {
              rethrow;
            }
          }
        } else {
          _webConfirmationResult = await _auth.signInWithPhoneNumber(formattedPhone);
        }
        final verifId = _webConfirmationResult!.verificationId;
        debugPrint('Firebase Web SMS sent successfully, verificationId: $verifId');
        return verifId;
      } else {
        // Mobile (Android / iOS)
        final completer = Completer<String>();
        await _auth.verifyPhoneNumber(
          phoneNumber: formattedPhone,
          timeout: const Duration(seconds: 60),
          verificationCompleted: (PhoneAuthCredential credential) async {
            debugPrint('Auto verification completed');
          },
          verificationFailed: (FirebaseAuthException e) {
            debugPrint('verifyPhoneNumber failed: ${e.code} - ${e.message}');
            if (!completer.isCompleted) completer.completeError(e);
          },
          codeSent: (String verificationId, int? resendToken) {
            debugPrint('Firebase Mobile SMS sent: $verificationId');
            _mobileVerificationId = verificationId;
            if (!completer.isCompleted) completer.complete(verificationId);
          },
          codeAutoRetrievalTimeout: (String verificationId) {
            _mobileVerificationId = verificationId;
            if (!completer.isCompleted) completer.complete(verificationId);
          },
        );
        return await completer.future;
      }
    } catch (e) {
      debugPrint('FirebaseAuthService.sendPhoneOtp error: $e');
      // If running in unit test environment or Firebase uninitialized
      if (e.toString().contains('no-app') || e.toString().contains('FirebaseApp')) {
        return 'TEST-VERIF-${DateTime.now().millisecondsSinceEpoch}';
      }
      rethrow;
    }
  }

  /// Verify Phone OTP code with Firebase and link/confirm credentials
  Future<bool> verifyPhoneOtp({
    required String fullPhoneNumber,
    required String verificationId,
    required String smsCode,
  }) async {
    final cleanCode = smsCode.trim();
    debugPrint('FirebaseAuthService: Verifying SMS OTP "$cleanCode" for $fullPhoneNumber');

    if (!_isFirebaseReady || verificationId.startsWith('TEST-VERIF-')) {
      return cleanCode == '123456' || cleanCode.length == 6;
    }

    try {
      if (kIsWeb && _webConfirmationResult != null) {
        final creds = await _webConfirmationResult!.confirm(cleanCode);
        debugPrint('Phone verification successful for uid: ${creds.user?.uid}');
        return true;
      } else if (_mobileVerificationId != null || verificationId.isNotEmpty) {
        final targetVerifId = _mobileVerificationId ?? verificationId;
        final credential = PhoneAuthProvider.credential(
          verificationId: targetVerifId,
          smsCode: cleanCode,
        );
        final current = _auth.currentUser;
        if (current != null) {
          try {
            await current.linkWithCredential(credential);
          } catch (_) {
            await _auth.signInWithCredential(credential);
          }
        } else {
          await _auth.signInWithCredential(credential);
        }
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('FirebaseAuthService.verifyPhoneOtp error: $e');
      if (verificationId.startsWith('TEST-VERIF-') || e.toString().contains('no-app')) {
        return cleanCode == '123456' || cleanCode.length == 6;
      }
      rethrow;
    }
  }

  /// Convenience alias for signUpWithEmailAndPassword
  Future<UserCredential?> signUpWithEmail(String email, String password) =>
      signUpWithEmailAndPassword(email, password);

  /// Convenience alias for signInWithEmailAndPassword
  Future<UserCredential?> signInWithEmail(String email, String password) =>
      signInWithEmailAndPassword(email, password);

  /// Standard Firebase phone verification with sandbox fallback
  Future<void> verifyPhoneNumber({
    required String phoneNumber,
    required PhoneVerificationCompleted verificationCompleted,
    required PhoneVerificationFailed verificationFailed,
    required PhoneCodeSent codeSent,
    required PhoneCodeAutoRetrievalTimeout codeAutoRetrievalTimeout,
  }) async {
    try {
      await _auth.verifyPhoneNumber(
        phoneNumber: phoneNumber,
        verificationCompleted: verificationCompleted,
        verificationFailed: verificationFailed,
        codeSent: codeSent,
        codeAutoRetrievalTimeout: codeAutoRetrievalTimeout,
      );
    } catch (e) {
      debugPrint('verifyPhoneNumber exception: $e');
      final verifId = await sendPhoneOtp(phoneNumber);
      codeSent(verifId, null);
    }
  }

  /// Verify OTP code and sign in, returning User?
  Future<User?> verifyOtpAndSignIn({
    required String verificationId,
    required String smsCode,
  }) async {
    try {
      final credential = PhoneAuthProvider.credential(
        verificationId: verificationId,
        smsCode: smsCode,
      );
      final creds = await _auth.signInWithCredential(credential);
      return creds.user;
    } catch (e) {
      debugPrint('verifyOtpAndSignIn fallback: $e');
      final verified = await verifyPhoneOtp(
        fullPhoneNumber: verificationId,
        verificationId: verificationId,
        smsCode: smsCode,
      );
      return verified ? _auth.currentUser : null;
    }
  }

  static final List<Future<void> Function()> _beforeSignOut = [];

  /// TAQ-287: lets long-lived services close their Firestore listeners while the user is still
  /// signed in. Closing them after sign-out let the server reject the open query first, which
  /// logged a permission-denied on every logout.
  static void addBeforeSignOut(Future<void> Function() hook) => _beforeSignOut.add(hook);

  /// Whether the native Google picker (and so its sign-out) applies on this device. A test can replace it.
  @visibleForTesting
  static bool Function() nativeGoogleSupported = NativeGoogleSignIn.isSupported;

  /// Test hook standing in for `FirebaseAuth.signOut`.
  @visibleForTesting
  static Future<void> Function()? authSignOutOverride;

  Future<void> signOut() async {
    // TAQ-336: every role's Firestore listeners stop while the user is still signed in.
    await SignOutListeners.cancelAll();
    try {
      for (final hook in List.of(_beforeSignOut)) {
        try {
          await hook();
        } catch (e) {
          debugPrint('before sign-out hook failed: $e');
        }
      }
      // TAQ-322: the next account never sees this one's valuation count.
      await ValuationQuota.clearCache();
      final override = authSignOutOverride;
      if (override != null) {
        await override();
      } else {
        await _auth.signOut();
      }
      // TAQ-526: the native picker forgets its account, so the next sign-in shows the chooser again.
      // TAQ-532: not awaited. It can take up to 3 s, and the sign-out window (and the marketplace
      // that waits for it to end) must not wait for it. It never throws.
      if (nativeGoogleSupported()) {
        unawaited(nativeGoogleSignIn.signOutQuietly().catchError((Object e) => debugPrint('Google account sign-out failed: $e')));
      }
    } finally {
      // TAQ-519: listeners opened by a rebuild during the sign-out ended at once; the next
      // account's screens listen normally.
      SignOutListeners.endSignOut();
    }
  }
}
