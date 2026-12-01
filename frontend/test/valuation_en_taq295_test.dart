import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/services/gemini_ai_service.dart';

final _arabic = RegExp(r'[\u0600-\u06FF]');

Future<dynamic> _estimate(String lang, {String? verified}) => GeminiAiService().estimateRentalValue(
      countryCode: 'AE',
      cityOrArea: 'Dubai Marina',
      verifiedAddress: verified,
      propertyType: 'apartment',
      areaSqm: 100,
      bedrooms: 2,
      bathrooms: 2,
      finishingType: 'standard',
      isFurnished: false,
      specialAmenities: const [],
      langCode: lang,
    );

void main() {
  group('TAQ-295 EN valuation', () {
    test('AR and EN offline give the same number for an Arabic stored address', () async {
      final ar = await _estimate('ar', verified: 'دبي مارينا، دبي');
      final en = await _estimate('en', verified: 'دبي مارينا، دبي');
      expect(en.estimatedRent, ar.estimatedRent);
      expect(en.isOfflineEstimate, isTrue);
      expect(en.verifiedAddress, 'Dubai Marina');
      expect(_arabic.hasMatch(en.marketAnalysis), isFalse);
      expect(en.marketAnalysis, isNot(contains('m²')));
      expect(en.marketAnalysis, contains('not market data'));
      expect(ar.marketAnalysis, contains('ليس بيانات سوق'));
    });

    test('every EN area/price label says sqm and the offline notice never claims market data', () {
      for (final lang in ['ar', 'en', 'hi']) {
        final loc = AppLocalizations(Locale(lang));
        if (lang == 'en') {
          for (final k in ['pricePerSqmTitle', 'areaSqm', 'areaSqmFieldLabel', 'sqm']) {
            expect(loc.tr(k), isNot(contains('m²')), reason: k);
          }
        }
        expect(loc.tr('valuationOfflineNotice'), isNot(equals('valuationOfflineNotice')));
      }
      expect(AppLocalizations(const Locale('en')).tr('valuationOfflineNotice'), contains('not market data'));
    });
  });
}
