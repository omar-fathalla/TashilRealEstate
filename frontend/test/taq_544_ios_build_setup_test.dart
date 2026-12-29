import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// TAQ-544: `flutter build ios` stopped before compiling, because pubspec.yaml sets a default flavor
/// (for Android) and the Xcode project had no scheme with that name. CI does not build iOS, so these
/// checks catch the same drift on every PR.
void main() {
  const schemes = 'ios/Runner.xcodeproj/xcshareddata/xcschemes';

  String defaultFlavor() => RegExp(r'^\s+default-flavor:\s*(\S+)', multiLine: true)
      .firstMatch(File('pubspec.yaml').readAsStringSync())!
      .group(1)!;

  test('the default flavor has a shared Xcode scheme that builds the app', () {
    final scheme = File('$schemes/${defaultFlavor()}.xcscheme');
    expect(scheme.existsSync(), isTrue, reason: '${scheme.path} is missing');

    final xml = scheme.readAsStringSync();
    expect(xml, contains('BuildableName = "Runner.app"'));
    String configurationOf(String action) =>
        RegExp('<$action\\s+buildConfiguration = "([^"]+)"').firstMatch(xml)!.group(1)!;
    expect(configurationOf('LaunchAction'), 'Debug');
    expect(configurationOf('ProfileAction'), 'Profile');
    expect(configurationOf('ArchiveAction'), 'Release');
  });

  test('there is no dev scheme until tashil-aqar-dev has an iOS app', () {
    // Without its own Firebase app, a build named dev would carry the prod GoogleService-Info.plist.
    final dev = File('$schemes/dev.xcscheme').existsSync();
    final options = File('lib/firebase_options_dev.dart').readAsStringSync();
    expect(dev && !options.contains('TargetPlatform.iOS'), isFalse);
  });

  test('Podfile.lock lists every iOS plugin the app uses', () {
    // Written by `flutter pub get`, so it always matches pubspec.lock.
    final resolved = jsonDecode(File('.flutter-plugins-dependencies').readAsStringSync()) as Map<String, dynamic>;
    final plugins = ((resolved['plugins'] as Map<String, dynamic>)['ios'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .where((plugin) => plugin['native_build'] as bool? ?? true)
        .map((plugin) => plugin['name'] as String)
        .toSet();
    expect(plugins, contains('firebase_core'));

    final lock = File('ios/Podfile.lock').readAsStringSync();
    final locked = RegExp(r'^  - (\S+) \(from `\.symlinks/plugins/', multiLine: true)
        .allMatches(lock)
        .map((match) => match.group(1)!)
        .toSet();
    expect(
      plugins.difference(locked),
      isEmpty,
      reason: 'ios/Podfile.lock is out of date: run `pod install` in frontend/ios and commit it',
    );
  });
}
