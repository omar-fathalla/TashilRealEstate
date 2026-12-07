import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/services/media/listing_photo_uploader.dart';
import 'package:tashil_real_estate/core/utils/property_ids.dart';

/// TAQ-406: an offline edit of a saved listing must not say the listing "stays hidden".
void main() {
  test('create keeps the hidden message, edit has its own', () {
    expect(propertySaveErrorKey(const ListingSaveOfflineException(), creating: true), 'listingSaveOfflineError');
    expect(propertySaveErrorKey(const ListingSaveOfflineException(), creating: false), 'listingSaveOfflineEditError');
  });

  test('the edit message exists in ar, en and hi and never says hidden', () {
    for (final code in ['ar', 'en', 'hi']) {
      final loc = AppLocalizations(Locale(code));
      final text = loc.tr('listingSaveOfflineEditError');
      expect(text, isNot('listingSaveOfflineEditError'), reason: code);
      expect(text, isNot(equals(loc.tr('listingSaveOfflineError'))), reason: code);
    }
    expect(AppLocalizations(const Locale('en')).tr('listingSaveOfflineEditError').toLowerCase(), isNot(contains('hidden')));
    expect(AppLocalizations(const Locale('ar')).tr('listingSaveOfflineEditError'), isNot(contains('مخفي')));
    expect(AppLocalizations(const Locale('hi')).tr('listingSaveOfflineEditError'), isNot(contains('छिप')));
  });
}
