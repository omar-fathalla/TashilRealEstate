import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/services/gemini_ai_service.dart';
import 'package:tashil_real_estate/features/smart_valuation/valuation_text.dart';

final _arabic = RegExp(r'[\u0600-\u06FF]');

Future<dynamic> _estimate(String lang) => GeminiAiService().estimateRentalValue(
      countryCode: 'AE',
      cityOrArea: 'Business Bay',
      propertyType: 'apartment',
      areaSqm: 90,
      bedrooms: 1,
      bathrooms: 1,
      finishingType: 'standard',
      isFurnished: false,
      specialAmenities: const [],
      langCode: lang,
    );

void main() {
  group('TAQ-289 valuation language', () {
    test('units are correct in both languages', () {
      expect(AppLocalizations(const Locale('ar')).tr('sqm'), 'م²');
      expect(AppLocalizations(const Locale('en')).tr('sqm'), 'sqm');
    });

    test('EN screen never shows Arabic comp text; AR keeps it', () {
      expect(ValuationText.inLanguage('الخليج التجاري، دبي', 'en', fallback: 'Illustrative'), 'Illustrative');
      expect(ValuationText.inLanguage('Business Bay', 'en'), 'Business Bay');
      expect(ValuationText.inLanguage('الخليج التجاري، دبي', 'ar'), 'الخليج التجاري، دبي');
      expect(ValuationText.inLanguage('Business Bay', 'ar'), 'Business Bay');
    });

    test('EN offline estimate has no Arabic text', () async {
      final v = await _estimate('en');
      expect(_arabic.hasMatch(v.marketAnalysis), isFalse);
      for (final tip in v.optimizationTips) {
        expect(_arabic.hasMatch(tip), isFalse, reason: tip);
      }
    });

    test('AR offline estimate is Arabic (regression)', () async {
      final v = await _estimate('ar');
      expect(_arabic.hasMatch(v.marketAnalysis), isTrue);
      expect(RegExp(r'\b(the|and|rent|market|Indicative)\b', caseSensitive: false).hasMatch(v.marketAnalysis), isFalse);
      for (final tip in v.optimizationTips) {
        expect(_arabic.hasMatch(tip), isTrue, reason: tip);
      }
    });
  });
}
