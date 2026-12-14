import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// TAQ-257: the Android launcher shows a real app name (not `tashil_real_estate`), and the dev flavor
/// is named differently from prod. TAQ-513 (Mohamed, 14 Dec 2026): the app name is "Tashil Aqar" in
/// every language, so there is no Arabic app_name override.
void main() {
  String appName(String path) {
    final xml = File(path).readAsStringSync();
    return RegExp(r'<string name="app_name">([^<]+)</string>').firstMatch(xml)!.group(1)!;
  }

  test('the manifest label comes from the app_name resource', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('android:label="@string/app_name"'));
    expect(manifest, isNot(contains('tashil_real_estate')));
  });

  test('prod is Tashil Aqar and dev is Tashil Aqar Dev', () {
    expect(appName('android/app/src/main/res/values/strings.xml'), 'Tashil Aqar');
    expect(appName('android/app/src/dev/res/values/strings.xml'), 'Tashil Aqar Dev');
  });

  test('TAQ-513: no localized app_name override (the name stays English on Arabic devices)', () {
    for (final flavor in ['main', 'dev', 'prod']) {
      final res = Directory('android/app/src/' + flavor + '/res');
      if (!res.existsSync()) continue;
      for (final file in res.listSync(recursive: true).whereType<File>()) {
        final parent = file.parent.path.replaceAll(r'\', '/').split('/').last;
        if (parent == 'values' || !parent.startsWith('values')) continue;
        expect(file.readAsStringSync(), isNot(contains('name="app_name"')), reason: file.path);
      }
    }
  });

  test('TAQ-513: the iOS app name is Tashil Aqar', () {
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    for (final key in ['CFBundleDisplayName', 'CFBundleName']) {
      expect(RegExp('<key>' + key + r'</key>\s*<string>Tashil Aqar</string>').hasMatch(plist), isTrue, reason: key);
    }
    expect(plist, isNot(contains('تسهيل عقار')));
  });
}
