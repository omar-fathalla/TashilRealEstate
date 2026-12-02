import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// TAQ-331: the model-switch button is gone (TAQ-300/326); its dictionary key must not come back.
void main() {
  test('no l10n or app file contains switchAiModelsBtn', () {
    const key = 'switchAiModelsBtn';
    final hits = <String>[];
    for (final root in ['lib', 'assets', 'web']) {
      final dir = Directory(root);
      if (!dir.existsSync()) continue;
      for (final f in dir.listSync(recursive: true).whereType<File>()) {
        if (!RegExp(r'\.(dart|arb|json|js|html)$').hasMatch(f.path)) continue;
        if (f.readAsStringSync().contains(key)) hits.add(f.path);
      }
    }
    expect(hits, isEmpty);
    // The AR/EN/HI tables are in app_localizations.dart; make sure the scan covered them.
    expect(File('lib/core/localization/app_localizations.dart').existsSync(), isTrue);
  });
}
