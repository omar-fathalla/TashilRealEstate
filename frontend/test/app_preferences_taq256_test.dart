import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tashil_real_estate/core/localization/app_preferences.dart';
import 'package:tashil_real_estate/core/localization/country_controller.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';

/// TAQ-256: language and country are saved and restored across restarts.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    AppPreferences.debugReset();
    LocaleController.setLocale(const Locale('ar'));
    CountryController.setCountry('EG');
  });

  test('first launch keeps the defaults (ar / EG)', () async {
    SharedPreferences.setMockInitialValues({});
    await AppPreferences.restore();
    expect(LocaleController.languageCode, 'ar');
    expect(CountryController.countryCode, 'EG');
  });

  test('a saved choice is applied on start', () async {
    SharedPreferences.setMockInitialValues({AppPreferences.languageKey: 'en', AppPreferences.countryKey: 'AE'});
    await AppPreferences.restore();
    expect(LocaleController.languageCode, 'en');
    expect(CountryController.countryCode, 'AE');
  });

  test('changes made in Settings are saved for the next launch', () async {
    SharedPreferences.setMockInitialValues({});
    await AppPreferences.restore();
    LocaleController.setLanguage('hi');
    CountryController.setCountry('AE');
    await Future<void>.delayed(Duration.zero);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(AppPreferences.languageKey), 'hi');
    expect(prefs.getString(AppPreferences.countryKey), 'AE');

    // "Restart": reset the in-memory state, then restore again.
    AppPreferences.debugReset();
    LocaleController.setLocale(const Locale('ar'));
    CountryController.setCountry('EG');
    await AppPreferences.restore();
    expect(LocaleController.languageCode, 'hi');
    expect(CountryController.countryCode, 'AE');
  });

  test('a corrupt saved value is ignored', () async {
    SharedPreferences.setMockInitialValues({AppPreferences.languageKey: 'xx', AppPreferences.countryKey: 'US'});
    await AppPreferences.restore();
    expect(LocaleController.languageCode, 'ar');
    expect(CountryController.countryCode, 'EG');
  });
}
