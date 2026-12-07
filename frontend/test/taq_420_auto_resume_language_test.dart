// TAQ-420 (Retest 17 LOW-V): a publish that resumes by itself after the language was changed
// shows its notice, success dialog and error in the app's current language.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';

const _files = [
  'lib/features/fast_onboarding/fast_onboarding_screen.dart',
  'lib/features/fast_onboarding/widgets/fast_property_onboarding_dialog.dart',
];

String _between(String src, String from, String to) {
  final a = src.indexOf(from);
  expect(a, isNonNegative, reason: from);
  final b = src.indexOf(to, a);
  return src.substring(a, b < 0 ? src.length : b);
}

void main() {
  testWidgets('a lookup made after the switch is in the new language', (tester) async {
    LocaleController.setLocale(const Locale('en'));
    addTearDown(() => LocaleController.setLocale(const Locale('ar')));
    late BuildContext ctx;
    await tester.pumpWidget(Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    }));
    final queued = AppLocalizations.of(ctx); // what the failed publish captured
    LocaleController.setLocale(const Locale('ar'));
    final now = AppLocalizations.of(ctx); // what the resume reads now
    for (final key in ['listingAutoResumeNotice', 'propertyPublishedSuccessNotice', 'listingUpdatedSuccessSnackbar', 'myProperties']) {
      expect(now.tr(key), isNot(queued.tr(key)), reason: key);
      expect(RegExp(r'[\u0600-\u06FF]').hasMatch(now.tr(key)), isTrue, reason: key);
    }
  });

  for (final path in _files) {
    test('$path: resume and results read the current language', () {
      final src = File(path).readAsStringSync();
      final resume = _between(src, '_autoResume.arm(() {', '});');
      expect(resume, contains('final now = AppLocalizations.of(context);'));
      expect(resume, contains("now.tr('listingAutoResumeNotice')"));
      expect(resume, contains('_handleSubmit(now, auto: true)'));
      expect(resume, isNot(contains('loc.')));
      // after the save: the success and the error are looked up again
      final after = _between(src, 'await FirestoreService().saveOwnerProperty(', '_autoResume.arm(');
      expect(after, contains('final shown = AppLocalizations.of(context);'));
      expect(RegExp(r'\bloc\.tr\(').hasMatch(after), isFalse, reason: 'no captured language after the save');
      expect(after, contains('shown.tr(propertySaveErrorKey(e, creating: !isEditing))'));
    });
  }
}
