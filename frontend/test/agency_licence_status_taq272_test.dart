import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/features/agency_workspace/services/agency_identity.dart';

void main() {
  test('TAQ-272: agency licence status maps to a translated line', () {
    expect(const AgencyIdentity().licenceStatusKey, isNull);
    for (final status in ['unverified', 'pending', 'verified', 'rejected']) {
      final key = AgencyIdentity(licenceStatus: status).licenceStatusKey!;
      for (final lang in ['ar', 'en', 'hi']) {
        expect(AppLocalizations(Locale(lang)).tr(key), isNot(key));
      }
    }
    expect(AppLocalizations(const Locale('ar')).tr(const AgencyIdentity(licenceStatus: 'pending').licenceStatusKey!), contains('قيد المراجعة'));
  });

  test('TAQ-272: tenant confirmation names the owner or the agency', () {
    expect(AppLocalizations(const Locale('ar')).tr('mtSent'), contains('الوكالة'));
    expect(AppLocalizations(const Locale('en')).tr('mtSent'), contains('agency'));
  });
}