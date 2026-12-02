import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'country_controller.dart';
import 'locale_controller.dart';

/// TAQ-256: the language and country picked in Settings survive an app restart.
///
/// [restore] runs once before `runApp`: it applies the saved choice and then saves every later
/// change. Storage errors never block start-up; the app falls back to the defaults (ar / EG).
class AppPreferences {
  AppPreferences._();

  static const String languageKey = 'tashil.language';
  static const String countryKey = 'tashil.country';

  static SharedPreferences? _prefs;

  static Future<void> restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _prefs = prefs;
      final lang = prefs.getString(languageKey);
      if (lang != null) LocaleController.setLanguage(lang);
      final country = prefs.getString(countryKey);
      if (country != null) CountryController.setCountry(country);
    } catch (e) {
      debugPrint('AppPreferences: restore skipped ($e)');
      return;
    }
    LocaleController.currentLocale.removeListener(_saveLanguage);
    CountryController.currentCountry.removeListener(_saveCountry);
    LocaleController.currentLocale.addListener(_saveLanguage);
    CountryController.currentCountry.addListener(_saveCountry);
  }

  static void _saveLanguage() {
    _prefs?.setString(languageKey, LocaleController.languageCode);
  }

  static void _saveCountry() {
    _prefs?.setString(countryKey, CountryController.countryCode);
  }

  @visibleForTesting
  static void debugReset() {
    LocaleController.currentLocale.removeListener(_saveLanguage);
    CountryController.currentCountry.removeListener(_saveCountry);
    _prefs = null;
  }
}
