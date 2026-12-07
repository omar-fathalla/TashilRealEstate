import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/services/ai_quota_manager.dart';
import 'package:tashil_real_estate/core/services/gemini_gateway.dart';
import 'package:tashil_real_estate/features/fast_onboarding/models/property_onboarding_model.dart';
import 'package:tashil_real_estate/features/fast_onboarding/services/gemini_onboarding_service.dart';
import 'package:tashil_real_estate/features/fast_onboarding/utils/ai_fill_merge.dart';
import 'package:tashil_real_estate/features/fast_onboarding/utils/listing_purpose_text.dart';

// TAQ-362: what an AI fill wrote is not "your value" on the next fill, until you edit it; AI
// titles match the listing's purpose both ways.
FastPropertyDraft _blank() => FastPropertyDraft(
      city: '',
      district: '',
      monthlyRent: 0,
      securityDeposit: 0,
      areaSqm: 0,
      bedrooms: 0,
      bathrooms: 0,
    );

Map<AiFillField, TextEditingController> _controllers() => {for (final f in AiFillField.values) f: TextEditingController()};

AiFillFormValues _values(Map<AiFillField, TextEditingController> c) => AiFillFormValues({for (final e in c.entries) e.key: e.value.text});

/// One AI fill as the screens do it: merge, (no dialog answer), apply, mark.
List<AiFillConflict> _fill(Map<AiFillField, TextEditingController> c, AiFilledFields ai, FastPropertyDraft result, {bool acceptAi = false}) {
  final typed = _values(c);
  final previouslyAi = ai.fields;
  final conflicts = mergeTypedValues(result, typed, aiFilled: previouslyAi);
  var accepted = const <AiFillConflict>[];
  if (acceptAi && conflicts.isNotEmpty) {
    useAiValues(result, conflicts);
    accepted = conflicts;
  }
  ai.applyFromAi(() {
    for (final field in AiFillField.values) {
      c[field]!.text = aiFillValue(result, field);
    }
  }, AiFilledFields.fromAiFill(ai: result, typed: typed, previouslyAi: previouslyAi, accepted: accepted));
  return conflicts;
}

void main() {
  group('AI-filled fields', () {
    test('fill 1 writes title X, fill 2 writes title Y: no conflict, Y is used', () {
      final c = _controllers();
      final ai = AiFilledFields(c);
      expect(_fill(c, ai, _blank()..titleAr = 'شقة للإيجار في سموحة'), isEmpty);
      expect(ai.contains(AiFillField.titleAr), isTrue);
      final second = _blank()..titleAr = 'شقة مفروشة للإيجار';
      expect(_fill(c, ai, second), isEmpty);
      expect(c[AiFillField.titleAr]!.text, 'شقة مفروشة للإيجار');
    });

    test('a later fill without a title keeps the earlier AI title', () {
      final c = _controllers();
      final ai = AiFilledFields(c);
      _fill(c, ai, _blank()..titleEn = 'Flat for rent');
      expect(_fill(c, ai, _blank()), isEmpty);
      expect(c[AiFillField.titleEn]!.text, 'Flat for rent');
      expect(ai.contains(AiFillField.titleEn), isTrue);
    });

    test('after the user edits the AI title, the next fill asks', () {
      final c = _controllers();
      final ai = AiFilledFields(c);
      _fill(c, ai, _blank()..titleAr = 'عنوان أول');
      c[AiFillField.titleAr]!.text = 'عنواني';
      expect(ai.contains(AiFillField.titleAr), isFalse);
      final conflicts = _fill(c, ai, _blank()..titleAr = 'عنوان ثانٍ');
      expect(conflicts.map((x) => x.field), [AiFillField.titleAr]);
      expect(c[AiFillField.titleAr]!.text, 'عنواني', reason: 'kept until "use AI values"');
    });

    test('typing the same text back still makes the field the user\'s', () {
      final c = _controllers();
      final ai = AiFilledFields(c);
      _fill(c, ai, _blank()..titleAr = 'عنوان أول');
      final title = c[AiFillField.titleAr]!;
      title.text = 'عنوان أو'; // backspace
      title.text = 'عنوان أول'; // and the same letter again
      expect(ai.contains(AiFillField.titleAr), isFalse);
      expect(_fill(c, ai, _blank()..titleAr = 'عنوان ثانٍ').map((x) => x.field), [AiFillField.titleAr]);
    });

    test('moving the cursor or focusing is not an edit', () {
      final c = _controllers();
      final ai = AiFilledFields(c);
      _fill(c, ai, _blank()..titleEn = 'Flat for rent');
      c[AiFillField.titleEn]!.selection = const TextSelection.collapsed(offset: 3);
      expect(ai.contains(AiFillField.titleEn), isTrue);
    });

    test('typed rent 52000 vs AI 60000 still asks, while AI-filled titles do not', () {
      final c = _controllers();
      final ai = AiFilledFields(c);
      _fill(c, ai, _blank()..titleAr = 'عنوان أول');
      c[AiFillField.rent]!.text = '52000'; // typed by the user
      final conflicts = _fill(c, ai, _blank()
        ..monthlyRent = 60000
        ..titleAr = 'عنوان ثانٍ');
      expect(conflicts.map((x) => x.field), [AiFillField.rent]);
      expect(c[AiFillField.rent]!.text, '52000');
      expect(c[AiFillField.titleAr]!.text, 'عنوان ثانٍ');
      expect(ai.contains(AiFillField.rent), isFalse);
    });

    test('TAQ-394: a city from the quiet address lookup is not a user value, a typed one still asks', () {
      final c = _controllers();
      final ai = AiFilledFields(c);
      // the quiet lookup after a first voice fill writes city and district as automatic values
      ai.applyFromAi(() {
        c[AiFillField.city]!.text = 'وادي الصفا 6';
        c[AiFillField.district]!.text = 'دبي لاند';
      }, const [AiFillField.city, AiFillField.district]);
      expect(_fill(c, ai, _blank()..city = 'دبي'), isEmpty, reason: 'no "yours vs AI" for a looked-up value');
      expect(c[AiFillField.city]!.text, 'دبي');
      // typed by the user: still protected
      c[AiFillField.district]!.text = 'مارينا';
      expect(_fill(c, ai, _blank()..district = 'JVC').map((x) => x.field), [AiFillField.district]);
    });
    test('TAQ-404: the quiet lookup leaves a typed or kept city alone, but fills an empty or AI-written one', () {
      final c = _controllers();
      final ai = AiFilledFields(c);
      expect(ai.holdsOwnerValue(AiFillField.city), isFalse, reason: 'empty');
      c[AiFillField.city]!.text = 'الشارقة'; // typed, then «الاحتفاظ بقيمي»
      expect(ai.holdsOwnerValue(AiFillField.city), isTrue);
      ai.applyFromAi(() => c[AiFillField.district]!.text = 'مارينا', const [AiFillField.district]);
      expect(ai.holdsOwnerValue(AiFillField.district), isFalse, reason: 'AI-written values may be replaced');
      c[AiFillField.district]!.text = 'JVC'; // the owner edits it
      expect(ai.holdsOwnerValue(AiFillField.district), isTrue);
    });
    test('a conflict the user resolves with "use AI values" becomes AI-filled', () {
      final c = _controllers();
      final ai = AiFilledFields(c);
      c[AiFillField.city]!.text = 'Dubai';
      _fill(c, ai, _blank()..city = 'دبي', acceptAi: true);
      expect(c[AiFillField.city]!.text, 'دبي');
      expect(ai.contains(AiFillField.city), isTrue);
    });

    testWidgets('a TextField edit clears the AI mark', (tester) async {
      final c = _controllers();
      final ai = AiFilledFields(c);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: TextField(controller: c[AiFillField.titleEn]))));
      _fill(c, ai, _blank()..titleEn = 'Flat for rent');
      await tester.enterText(find.byType(TextField), 'Flat for ren');
      await tester.enterText(find.byType(TextField), 'Flat for rent');
      expect(ai.contains(AiFillField.titleEn), isFalse);
    });
  });

  group('listing purpose in titles', () {
    test('a rental title never says for sale', () {
      expect(titleForPurpose('شقة للبيع في التجمع', ListingPurpose.rent), 'شقة للإيجار في التجمع');
      expect(titleForPurpose('Flat For Sale in Dubai Marina', ListingPurpose.rent), 'Flat for rent in Dubai Marina');
      expect(titleForPurpose('दुबई में बिक्री के लिए फ्लैट', ListingPurpose.rent), 'दुबई में किराए के लिए फ्लैट');
      expect(titleForPurpose('شقة للإيجار', ListingPurpose.rent), 'شقة للإيجار');
    });

    test('a sale title never says for rent', () {
      expect(titleForPurpose('فيلا للإيجار', ListingPurpose.sale), 'فيلا للبيع');
      expect(titleForPurpose('فيلا للايجار', ListingPurpose.sale), 'فيلا للبيع');
      expect(titleForPurpose('Villa for rent', ListingPurpose.sale), 'Villa for sale');
      expect(titleForPurpose('दुबई में किराए के लिए विला', ListingPurpose.sale), 'दुबई में बिक्री के लिए विला');
    });

    test('the rule goes both ways', () {
      final rent = listingPurposePromptRule(ListingPurpose.rent);
      expect(rent, contains('FOR RENT'));
      expect(rent, contains('Never write «للبيع»'));
      final sale = listingPurposePromptRule(ListingPurpose.sale);
      expect(sale, contains('FOR SALE'));
      expect(sale, contains('Never write «للإيجار»'));
      expect(platformListingPurpose, ListingPurpose.rent);
    });

    test('both onboarding prompts carry the rule', () {
      final source = File('lib/features/fast_onboarding/services/gemini_onboarding_service.dart').readAsStringSync();
      expect(RegExp(r'listingPurposePromptRule\(platformListingPurpose\)').allMatches(source).length, 2);
    });

    test('the listing parse sends the rule and fixes a «للبيع» title from the model', () async {
      AiQuotaManager.signedInForTesting = true;
      addTearDown(() {
        AiQuotaManager.signedInForTesting = null;
        GeminiGateway.callOverride = null;
      });
      String? prompt;
      GeminiGateway.callOverride = (payload) async {
        prompt = (((payload['request'] as Map)['contents'] as List).first['parts'] as List).first['text'] as String;
        return {
          'candidates': [
            {
              'content': {
                'parts': [
                  {
                    'text': jsonEncode({
                      'section1_location': {'city': 'القاهرة', 'district': 'التجمع الخامس'},
                      'section2_financials': {'monthlyRent': 0},
                      'section3_technical': {'propertyType': 'apartment', 'areaSqm': 150},
                      'section4_amenities': {},
                      'section5_media': {'titleAr': 'شقة للبيع بالتجمع', 'titleEn': 'Apartment for sale', 'titleHi': ''},
                    })
                  }
                ]
              }
            }
          ]
        };
      };
      final draft = await GeminiOnboardingService().parseVoiceTranscriptionToDraft(
        voiceTranscription: 'شقة 150 متر في التجمع الخامس',
        countryCode: 'EG',
      );
      expect(prompt, contains('This listing is FOR RENT'));
      expect(draft.titleAr, 'شقة للإيجار بالتجمع');
      expect(draft.titleEn, 'Apartment for rent');
    });
  });
}
