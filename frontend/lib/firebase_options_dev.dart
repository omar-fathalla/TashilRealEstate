import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;

/// Firebase options for the Tashil Aqar dev project (`tashil-aqar-dev`), used by builds made
/// with `--dart-define=FIREBASE_ENV=dev` (see [AppFirebaseOptions]).
///
/// Web and Android (TAQ-252). iOS and desktop have no app in the dev project, so they fail with an
/// [UnsupportedError] instead of silently using prod.
///
/// The API keys are public Firebase client keys, but they are not kept in the repo; pass them at
/// build time:
///
/// ```bash
/// flutter build web --dart-define=FIREBASE_ENV=dev --dart-define=DEV_FIREBASE_WEB_API_KEY=KEY
/// tool/build_android_dev.sh   # Android: fetches the dev config and passes DEV_FIREBASE_ANDROID_API_KEY
/// ```
class DevFirebaseOptions {
  DevFirebaseOptions._();

  static const String webApiKeyDefine = 'DEV_FIREBASE_WEB_API_KEY';
  static const String _webApiKey = String.fromEnvironment(webApiKeyDefine);

  /// TAQ-252: the Android dev app (`com.tashil.aqar.dev`, the `dev` product flavor).
  static const String androidApiKeyDefine = 'DEV_FIREBASE_ANDROID_API_KEY';
  static const String _androidApiKey = String.fromEnvironment(androidApiKeyDefine);
  static const String androidAppId = '1:169661829655:android:03dad92a24d52b2a4c4252';
  static const String androidPackageName = 'com.tashil.aqar.dev';

  static FirebaseOptions get currentPlatform => forPlatform(
        isWeb: kIsWeb,
        webApiKey: _webApiKey,
        platform: defaultTargetPlatform,
        androidApiKey: _androidApiKey,
      );

  static FirebaseOptions forPlatform({
    required bool isWeb,
    required String webApiKey,
    TargetPlatform? platform,
    String androidApiKey = '',
  }) {
    if (isWeb) {
      final key = webApiKey.trim();
      if (key.isEmpty) {
        throw StateError(
          'FIREBASE_ENV=dev needs the dev web API key. Build with '
          '--dart-define=$webApiKeyDefine=<key> (see docs/DEV_ENVIRONMENT.md).',
        );
      }
      return web(key);
    }
    if (platform == TargetPlatform.android) {
      final key = androidApiKey.trim();
      if (key.isEmpty) {
        throw StateError(
          'FIREBASE_ENV=dev on Android needs the dev Android API key. Build with '
          'tool/build_android_dev.sh, which passes --dart-define=$androidApiKeyDefine '
          '(see docs/DEV_ENVIRONMENT.md).',
        );
      }
      return android(key);
    }
    throw UnsupportedError(
      'FIREBASE_ENV=dev is configured for web and Android only. Register an app for '
      '${platform?.name ?? 'this platform'} in tashil-aqar-dev and add its options to '
      'firebase_options_dev.dart first.',
    );
  }

  static FirebaseOptions web(String apiKey) => FirebaseOptions(
        apiKey: apiKey,
        appId: '1:169661829655:web:0251892e514a30e54c4252',
        messagingSenderId: '169661829655',
        projectId: 'tashil-aqar-dev',
        authDomain: 'tashil-aqar-dev.firebaseapp.com',
        storageBucket: 'tashil-aqar-dev.firebasestorage.app',
      );

  static FirebaseOptions android(String apiKey) => FirebaseOptions(
        apiKey: apiKey,
        appId: androidAppId,
        messagingSenderId: '169661829655',
        projectId: 'tashil-aqar-dev',
        storageBucket: 'tashil-aqar-dev.firebasestorage.app',
      );
}
