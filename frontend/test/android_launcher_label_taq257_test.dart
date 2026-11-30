import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// TAQ-257: the Android launcher shows a real app name (not `tashil_real_estate`), localised for
/// Arabic, and the dev flavor is named differently from prod.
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

  test('prod and dev names, English and Arabic', () {
    expect(appName('android/app/src/main/res/values/strings.xml'), 'Tashil Aqar');
    expect(appName('android/app/src/main/res/values-ar/strings.xml'), 'تسهيل عقار');
    expect(appName('android/app/src/dev/res/values/strings.xml'), 'Tashil Aqar Dev');
    expect(appName('android/app/src/dev/res/values-ar/strings.xml'), 'تسهيل عقار Dev');
  });
}
