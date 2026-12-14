import 'dart:async';

import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:tashil_real_estate/core/services/valuation_timing.dart';

/// Centralized Enterprise Firebase App Check Service for Tashil Real Estate.
/// Protects Firestore, Cloud Storage, and Cloud Functions from scraping, abuse, and billing fraud.
class AppCheckService {
  static final AppCheckService _instance = AppCheckService._internal();
  factory AppCheckService() => _instance;
  AppCheckService._internal();

  /// reCAPTCHA Enterprise site key registered for the web app in Firebase App Check, supplied at
  /// build time with `--dart-define=RECAPTCHA_SITE_KEY=...` (see docs/SECURITY_SETUP.md).
  /// The key is public by design, but it lives in build config, not in this repository.
  static const String webSiteKey = String.fromEnvironment('RECAPTCHA_SITE_KEY');

  /// Release web builds without a site key skip App Check instead of attesting with an
  /// invalid key; the server keeps enforcement off (ENFORCE_APP_CHECK) until a key ships.
  static bool shouldActivateOnWeb({required bool debug, required String siteKey}) =>
      debug || siteKey.trim().isNotEmpty;

  /// Web: reCAPTCHA Enterprise in release builds (the Firebase key is an Enterprise key, which a
  /// v3 provider cannot attest with); the debug provider in debug builds.
  static WebProvider webProvider({required bool debug, required String siteKey}) =>
      debug ? WebDebugProvider() : ReCaptchaEnterpriseProvider(siteKey.trim());

  /// Android: Play Integrity in release builds. The build is already ae.tashilaqar.app (TAQ-499), but
  /// it only verifies for installs from Google Play, once the Play App Signing SHA-256 is registered
  /// on the Firebase app; sideloaded and debug builds are not attested (see docs/SECURITY_SETUP.md).
  static AndroidAppCheckProvider androidProvider({
    required bool debug,
    String debugToken = '',
    String debugProject = '',
    String projectId = '',
  }) {
    // TAQ-342: the dev emulator build may carry a registered App Check debug token and the one
    // project it is registered on (local dart-defines, never in the repo). It is only used when
    // the app runs against that project.
    if (debugToken.isNotEmpty && debugProject.isNotEmpty && projectId == debugProject) {
      return AndroidDebugProvider(debugToken: debugToken);
    }
    return debug ? const AndroidDebugProvider() : const AndroidPlayIntegrityProvider();
  }

  /// The project the build-time debug token is registered on (dev only; empty in other builds).
  /// Kept out of the source so the prod bundle carries no dev project id (TAQ-81 guard).
  static const String buildDebugProject = String.fromEnvironment('APP_CHECK_DEBUG_PROJECT');

  /// TAQ-342: App Check debug token for the dev emulator build, from a local file via
  /// `--dart-define-from-file` (outside the repository). Empty in every other build.
  static const String buildDebugToken = String.fromEnvironment('APP_CHECK_DEBUG_TOKEN');

  /// iOS: App Attest, falling back to DeviceCheck on devices without App Attest. DeviceCheck is
  /// not registered in the Firebase console, so those devices stay unverified for now.
  static AppleAppCheckProvider appleProvider({required bool debug}) => debug
      ? const AppleDebugProvider()
      : const AppleAppAttestWithDeviceCheckFallbackProvider();

  /// TAQ-254: the provider this build attests with, named for status screens. A release
  /// Android build uses Play Integrity (never the debug provider); debug builds use the debug
  /// provider on every platform.
  static String providerLabel({
    required bool debug,
    required bool web,
    required TargetPlatform platform,
    String siteKey = '',
  }) {
    if (web) {
      if (!shouldActivateOnWeb(debug: debug, siteKey: siteKey)) return 'Not active (no reCAPTCHA key)';
      return debug ? 'Web Debug Provider' : 'reCAPTCHA Enterprise';
    }
    if (debug) return 'Debug Provider';
    switch (platform) {
      case TargetPlatform.android:
        return 'Play Integrity';
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
        return 'App Attest / DeviceCheck';
      default:
        return 'Not supported';
    }
  }

  String get activeProviderLabel => providerLabel(
        debug: kDebugMode,
        web: kIsWeb,
        platform: defaultTargetPlatform,
        siteKey: webSiteKey,
      );

  /// The last token error, without the token. Null after a successful [getToken].
  String? lastTokenError;

  bool _isActivated = false;

  /// Initializes and activates App Check with appropriate providers per environment
  Future<void> initialize() async {
    if (_isActivated) return;

    if (kIsWeb && !shouldActivateOnWeb(debug: kDebugMode, siteKey: webSiteKey)) {
      debugPrint('ℹ️ App Check not activated on web: no RECAPTCHA_SITE_KEY was provided.');
      _isActivated = true;
      return;
    }

    try {
      await FirebaseAppCheck.instance.activate(
        providerWeb: webProvider(debug: kDebugMode, siteKey: webSiteKey),
        providerAndroid: androidProvider(
          debug: kDebugMode,
          debugToken: buildDebugToken,
          debugProject: buildDebugProject,
          projectId: _projectId(),
        ),
        providerApple: appleProvider(debug: kDebugMode),
      );

      _isActivated = true;
      debugPrint('🛡️ Firebase App Check activated successfully.');
    } catch (e) {
      debugPrint('ℹ️ App Check initialization note (graceful bypass in local dev): $e');
      _isActivated = true;
    }
  }

  static String _projectId() {
    try {
      return Firebase.app().options.projectId;
    } catch (_) {
      return '';
    }
  }

  /// TAQ-342 (Plan T): how long a valuation waits for the App Check token before sending.
  static const Duration prefetchBudget = Duration(seconds: 1);

  /// Test stand-in for the token fetch.
  @visibleForTesting
  static Future<String?> Function()? tokenFetcherForTesting;

  /// TAQ-342 (Plan T): warms the App Check token so the next callable doesn't wait for an
  /// attestation. Waits at most [budget]; if the token isn't ready the call goes ahead anyway.
  /// Never returns or logs the token.
  Future<AppCheckPrefetch> prefetch({Duration budget = prefetchBudget}) async {
    if (kIsWeb && !shouldActivateOnWeb(debug: kDebugMode, siteKey: webSiteKey)) return AppCheckPrefetch.off;
    try {
      final fetch = tokenFetcherForTesting ?? () => FirebaseAppCheck.instance.getToken();
      final token = await fetch().timeout(budget);
      return (token == null || token.isEmpty) ? AppCheckPrefetch.error : AppCheckPrefetch.ready;
    } on TimeoutException {
      return AppCheckPrefetch.timeout;
    } catch (_) {
      return AppCheckPrefetch.error;
    }
  }

  /// Sets token auto refresh
  Future<void> setTokenAutoRefreshEnabled(bool enabled) async {
    try {
      await FirebaseAppCheck.instance.setTokenAutoRefreshEnabled(enabled);
    } catch (e) {
      debugPrint('Error setting App Check token auto refresh: $e');
    }
  }

  /// Gets current App Check attestation token or null in debug/offline
  Future<String?> getToken() async {
    try {
      final token = await FirebaseAppCheck.instance.getToken();
      lastTokenError = (token == null || token.isEmpty) ? 'No token returned' : null;
      return (token == null || token.isEmpty) ? null : token;
    } catch (e) {
      debugPrint('Error getting App Check token: $e');
      lastTokenError = describeTokenError(e);
      return null;
    }
  }

  /// A short, token-free reason for the status card, e.g. "403 Permission denied".
  static String describeTokenError(Object error) {
    final text = error.toString();
    final code = RegExp(r'code:\s*(\d{3})').firstMatch(text)?.group(1);
    if (text.contains('Permission denied')) return '${code ?? '403'} Permission denied';
    if (text.contains('Too many attempts')) return 'Too many attempts';
    if (code != null) return 'HTTP $code';
    return 'Attestation failed';
  }
}
