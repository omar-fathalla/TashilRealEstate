import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// TAQ-523: the app ships the Tashil Aqar brand icon (not the Flutter default) on Android (both
/// flavors share main/res), iOS and web, and the web display name is "Tashil Aqar".
void main() {
  test('Android: adaptive icon with background, foreground and monochrome layers', () {
    final xml = File('android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml').readAsStringSync();
    expect(xml, contains('<adaptive-icon'));
    expect(xml, contains('@color/ic_launcher_background'));
    expect(xml, contains('@drawable/ic_launcher_foreground'));
    expect(xml, contains('<monochrome>'));
    final colors = File('android/app/src/main/res/values/colors.xml').readAsStringSync();
    expect(colors.toLowerCase(), contains('#36618e'));
    for (final d in ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
      expect(File('android/app/src/main/res/mipmap-$d/ic_launcher.png').existsSync(), isTrue, reason: d);
      expect(File('android/app/src/main/res/drawable-$d/ic_launcher_foreground.png').existsSync(), isTrue, reason: d);
    }
  });

  test('iOS: 1024 marketing icon is present', () {
    expect(File('ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png').existsSync(), isTrue);
  });

  test('Web: manifest and index.html use the Tashil Aqar name, never the package name', () {
    final manifest = File('web/manifest.json').readAsStringSync();
    final index = File('web/index.html').readAsStringSync();
    expect(manifest, contains('"name": "Tashil Aqar"'));
    expect(manifest, isNot(contains('tashil_real_estate')));
    expect(index, contains('<title>Tashil Aqar</title>'));
    expect(index, isNot(contains('tashil_real_estate')));
  });
}
