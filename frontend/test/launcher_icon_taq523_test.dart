import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// TAQ-523: the app ships the Tashil Aqar brand icon (not the Flutter default) on Android (both
/// flavors share main/res), iOS and web, and the web display name is "Tashil Aqar".
void main() {
  const densities = ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi'];

  test('Android: adaptive icon with background, foreground and monochrome layers', () {
    final xml = File('android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml').readAsStringSync();
    expect(xml, contains('<adaptive-icon'));
    expect(xml, contains('@color/ic_launcher_background'));
    expect(xml, contains('@drawable/ic_launcher_foreground'));
    expect(xml, contains('<monochrome>'));
    expect(xml, contains('@drawable/ic_launcher_monochrome'));
    final colors = File('android/app/src/main/res/values/colors.xml').readAsStringSync();
    expect(colors.toLowerCase(), contains('#36618e'));
    for (final d in densities) {
      expect(File('android/app/src/main/res/mipmap-$d/ic_launcher.png').existsSync(), isTrue, reason: d);
      expect(File('android/app/src/main/res/drawable-$d/ic_launcher_foreground.png').existsSync(), isTrue, reason: d);
    }
  });

  test('Android: monochrome (themed icon) files exist and are not empty', () {
    for (final d in densities) {
      final f = File('android/app/src/main/res/drawable-$d/ic_launcher_monochrome.png');
      expect(f.existsSync(), isTrue, reason: d);
      expect(f.lengthSync(), greaterThan(100), reason: d);
    }
    expect(File('assets/icon/app_icon_monochrome.png').existsSync(), isTrue);
    expect(File('assets/icon/app_icon_foreground.png').existsSync(), isTrue);
    expect(File('assets/icon/app_icon.png').existsSync(), isTrue);
  });

  test('Android: the manifest uses the launcher icon for the app', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('android:icon="@mipmap/ic_launcher"'));
  });

  test('iOS: every AppIcon Contents.json entry points at an existing file, incl. the 1024 marketing icon', () {
    const dir = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
    final contents = jsonDecode(File('$dir/Contents.json').readAsStringSync()) as Map<String, dynamic>;
    final images = (contents['images'] as List).cast<Map<String, dynamic>>();
    expect(images, isNotEmpty);
    for (final img in images) {
      final name = img['filename'] as String?;
      expect(name, isNotNull, reason: 'entry without filename: $img');
      expect(File('$dir/$name').existsSync(), isTrue, reason: name);
    }
    expect(images.any((i) => i['idiom'] == 'ios-marketing' && i['size'] == '1024x1024'), isTrue);
    expect(File('$dir/Icon-App-1024x1024@1x.png').existsSync(), isTrue);
  });

  test('Web: manifest and index.html use the Tashil Aqar name, never the package name', () {
    final manifest = File('web/manifest.json').readAsStringSync();
    final index = File('web/index.html').readAsStringSync();
    expect(manifest, contains('"name": "Tashil Aqar"'));
    expect(manifest, isNot(contains('tashil_real_estate')));
    expect(index, contains('<title>Tashil Aqar</title>'));
    expect(index, isNot(contains('tashil_real_estate')));
  });

  test('Web: manifest icons all exist, with 192/512 and maskable variants', () {
    final manifest = jsonDecode(File('web/manifest.json').readAsStringSync()) as Map<String, dynamic>;
    final icons = (manifest['icons'] as List).cast<Map<String, dynamic>>();
    for (final i in icons) {
      expect(File('web/${i['src']}').existsSync(), isTrue, reason: '${i['src']}');
    }
    bool has(String size, {required bool maskable}) =>
        icons.any((i) => i['sizes'] == size && (i['purpose'] == 'maskable') == maskable);
    expect(has('192x192', maskable: false), isTrue);
    expect(has('512x512', maskable: false), isTrue);
    expect(has('192x192', maskable: true), isTrue);
    expect(has('512x512', maskable: true), isTrue);
  });

  test('Web: favicon is multi-size (.ico with 16/32/48 plus a 32px png) and linked in index.html', () {
    final ico = File('web/favicon.ico').readAsBytesSync();
    // ICONDIR: reserved=0, type=1 (icon), count; then 16-byte entries whose first byte is the width.
    expect(ico[0], 0);
    expect(ico[2], 1);
    final count = ico[4] | (ico[5] << 8);
    expect(count, greaterThanOrEqualTo(3));
    final widths = <int>{for (var i = 0; i < count; i++) ico[6 + i * 16] == 0 ? 256 : ico[6 + i * 16]};
    expect(widths, containsAll([16, 32, 48]));
    final png = File('web/favicon.png').readAsBytesSync();
    // PNG IHDR width/height live at bytes 16..23 (big endian).
    int be(int o) => (png[o] << 24) | (png[o + 1] << 16) | (png[o + 2] << 8) | png[o + 3];
    expect(be(16), greaterThanOrEqualTo(32));
    expect(be(20), greaterThanOrEqualTo(32));
    final index = File('web/index.html').readAsStringSync();
    expect(index, contains('href="favicon.ico"'));
    expect(index, contains('href="favicon.png"'));
  });
}
