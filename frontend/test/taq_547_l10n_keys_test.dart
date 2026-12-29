import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';

// TAQ-547: `tr` returns the key itself when a text is missing, so a forgotten entry reaches the
// screen as e.g. "fillAllFieldsValidation" and nothing fails.
void main() {
  const languages = ['ar', 'en', 'hi'];

  /// Every key written as a literal inside a `tr(...)` call, including `tr(x ? 'a' : 'b')`.
  Map<String, String> usedKeys() {
    final call = RegExp(r'\btr\(([^()]*)\)');
    final whole = RegExp(r"^\s*'([^'$]+)'\s*,?\s*$");
    final branch = RegExp(r"(?:\?|:|\?\?)\s*'([^'$]+)'");
    final used = <String, String>{};
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      for (final m in call.allMatches(file.readAsStringSync())) {
        final argument = m.group(1)!;
        final literal = whole.firstMatch(argument);
        final keys = literal != null ? [literal.group(1)!] : branch.allMatches(argument).map((b) => b.group(1)!);
        for (final key in keys) {
          used.putIfAbsent(key, () => file.path);
        }
      }
    }
    return used;
  }

  test('every text the app asks for exists in AR, EN and HI', () {
    final used = usedKeys();
    expect(used.length, greaterThan(1000), reason: 'the scan must really find the calls');
    for (final language in languages) {
      final defined = AppLocalizations.keysFor(language);
      final missing = {for (final e in used.entries) if (!defined.contains(e.key)) e.key: e.value};
      expect(missing, isEmpty, reason: language);
    }
  });

  test('the three languages define the same keys', () {
    final english = AppLocalizations.keysFor('en');
    expect(english, isNotEmpty);
    for (final language in languages) {
      expect(AppLocalizations.keysFor(language).difference(english), isEmpty, reason: '$language only');
      expect(english.difference(AppLocalizations.keysFor(language)), isEmpty, reason: 'missing in $language');
    }
  });

  test('the sign-in messages are sentences, not keys', () {
    for (final language in languages) {
      final loc = AppLocalizations(Locale(language));
      for (final key in ['fillAllFieldsValidation', 'enterPhoneValidation', 'otpCodeSentSuccess']) {
        expect(loc.tr(key), isNot(key), reason: '$language $key');
        expect(loc.tr(key), contains(' '), reason: '$language $key');
      }
    }
  });
}
