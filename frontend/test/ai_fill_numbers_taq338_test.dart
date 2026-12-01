// TAQ-338: rent and bedrooms written with Arabic-Indic or Hindi digits, separators, as strings or
// as "studio" count as present, and an AI fill never blanks what the user entered.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tashil_real_estate/core/services/ai_quota_manager.dart';
import 'package:tashil_real_estate/core/services/gemini_gateway.dart';
import 'package:tashil_real_estate/core/utils/listing_numbers.dart';
import 'package:tashil_real_estate/features/fast_onboarding/services/gemini_onboarding_service.dart';

Map<String, Object?> _ai({Object? rent, Object? beds, Object? baths = 2, String type = 'apartment'}) => {
      'candidates': [
        {
          'content': {
            'parts': [
              {
                'text': jsonEncode({
                  'section1_location': {'city': 'Cairo', 'district': 'Maadi'},
                  'section2_financials': {'monthlyRent': rent, 'currency': 'EGP'},
                  'section3_technical': {'propertyType': type, 'areaSqm': '١٤٠', 'bedrooms': beds, 'bathrooms': baths},
                  'section4_amenities': {},
                  'section5_media': {'titleAr': 'شقة', 'titleEn': 'Flat'},
                })
              }
            ]
          }
        }
      ],
    };

void main() {
  final service = GeminiOnboardingService();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AiQuotaManager().resetForTesting();
  });
  tearDown(() => GeminiGateway.callOverride = null);

  group('ListingNumbers', () {
    test('Arabic-Indic and Hindi digits with separators', () {
      expect(ListingNumbers.amount('٤٤٬٠٠٠'), 44000);
      expect(ListingNumbers.amount('४४,०००'), 44000);
      expect(ListingNumbers.amount('44,000 EGP'), 44000);
      expect(ListingNumbers.amount('٤٤٠٠٠٫٥'), 44000.5);
      expect(ListingNumbers.amount(44000), 44000);
      expect(ListingNumbers.amount(''), isNull);
      expect(ListingNumbers.amount(null), isNull);
      expect(ListingNumbers.count('٣'), 3);
      expect(ListingNumbers.count('३ बेडरूम'), 3);
      expect(ListingNumbers.count('2'), 2);
      expect(ListingNumbers.count(3.0), 3);
    });

    test('studio is 0 bedrooms', () {
      for (final s in ['studio', 'Studio', 'استوديو', 'स्टूडियो']) {
        expect(ListingNumbers.count(s), 0, reason: s);
      }
    });
  });

  group('AI fill (JSON)', () {
    final cases = <String, List<Object?>>{
      'numbers': [44000, 3],
      'strings': ['44000', '3'],
      'separators': ['44,000', '3'],
      'Arabic-Indic digits': ['٤٤٬٠٠٠', '٣'],
      'Hindi digits': ['४४,०००', '३'],
    };
    cases.forEach((name, v) {
      test('$name: rent and bedrooms are present', () async {
        GeminiGateway.callOverride = (payload) async => _ai(rent: v[0], beds: v[1], baths: '٢');
        final draft = await service.parseVoiceTranscriptionToDraft(voiceTranscription: 'x', countryCode: 'EG');
        expect(draft.monthlyRent, 44000);
        expect(draft.bedrooms, 3);
        expect(draft.bathrooms, 2);
        expect(draft.areaSqm, 140);
      });
    });

    test('"studio" bedrooms is a studio with 0 bedrooms', () async {
      GeminiGateway.callOverride = (payload) async => _ai(rent: '٩٠٠٠', beds: 'studio', baths: 1);
      final draft = await service.parseVoiceTranscriptionToDraft(voiceTranscription: 'x', countryCode: 'EG');
      expect(draft.propertyType, 'studio');
      expect(draft.bedrooms, 0);
      expect(draft.monthlyRent, 9000);
    });
  });

  group('typed text (missing-field check)', () {
    test('Arabic-Indic digits: rent and bedrooms present', () {
      final d = service.parseVoiceHeuristically('شقة في المعادي القاهرة إيجار ٤٤٬٠٠٠ جنيه مساحة ١٤٠ متر ٣ غرف ٢ حمام', 'EG');
      expect(d.monthlyRent, 44000);
      expect(d.bedrooms, 3);
    });

    test('Hindi digits: rent and bedrooms present', () {
      final d = service.parseVoiceHeuristically('Dubai Marina flat, किराया ४४,००० AED, १४० sqm, ३ बेडरूम, २ बाथरूम', 'AE');
      expect(d.monthlyRent, 44000);
      expect(d.bedrooms, 3);
    });

    test('English with separators', () {
      final d = service.parseVoiceHeuristically('Flat in Dubai Marina, rent 44,000 AED, 140 sqm, 6 bedrooms', 'AE');
      expect(d.monthlyRent, 44000);
      expect(d.bedrooms, 6);
    });
  });
}
