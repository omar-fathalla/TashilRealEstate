import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/services/gemini_gateway.dart';
import 'package:tashil_real_estate/core/utils/currency_formatter.dart';
import 'package:tashil_real_estate/features/public_marketplace/models/property_item.dart';
import 'package:tashil_real_estate/features/voice_broker/services/gemini_live_voice_broker_service.dart';

PropertyItem _listing({required String id, required Map<String, String> titles, required double price, required double area,
        int bedrooms = 2, String currency = 'AED', Map<String, String> descriptions = const {}}) =>
    PropertyItem(
      id: id,
      titles: titles,
      descriptions: descriptions,
      propertyTypeCode: 'apartment',
      locations: const {},
      cityCode: 'dubai',
      pricePerMonth: price,
      bedrooms: bedrooms,
      bathrooms: 2,
      areaSqM: area,
      imageUrls: const [],
      amenitiesMap: const {},
      agencyNames: const {},
      countryCode: currency == 'AED' ? 'AE' : 'EG',
      currencyCode: currency,
    );

String _lang(VoiceBrokerDialect d) => d == VoiceBrokerDialect.english ? 'en' : d == VoiceBrokerDialect.hindi ? 'hi' : 'ar';

/// The only words the reply may contain besides the listing's title, area and price.
String _template(VoiceBrokerDialect d, String t, int area, String price, String cur) {
  switch (d) {
    case VoiceBrokerDialect.egyptianArabic:
      return 'حسب الإعلان${t.isEmpty ? '' : ' «$t»'}: المساحة $area م² والسعر $price $cur شهرياً. تحب تسأل عن حاجة تانية؟';
    case VoiceBrokerDialect.emiratiArabic:
      return 'حسب الإعلان${t.isEmpty ? '' : ' «$t»'}: المساحة $area م² والسعر $price $cur شهرياً. تبا تسأل عن شي ثاني؟';
    case VoiceBrokerDialect.english:
      return 'According to the listing${t.isEmpty ? '' : ' "$t"'}: $area m², listed at $price $cur per month. Anything else you would like to ask?';
    case VoiceBrokerDialect.hindi:
      return 'लिस्टिंग के अनुसार${t.isEmpty ? '' : ' "$t"'}: $area वर्ग मीटर, कीमत $price $cur प्रति माह। आप और क्या पूछना चाहेंगे?';
  }
}

void main() {
  final service = GeminiLiveVoiceBrokerService();
  setUp(() => GeminiGateway.callOverride = (payload) async => throw Exception('offline'));
  tearDown(() {
    GeminiGateway.callOverride = null;
    service.stopSpeaking();
  });

  final listings = [
    _listing(id: 'a', titles: const {'ar': 'شقة المارينا', 'en': 'Marina Flat', 'hi': 'मरीना फ्लैट'}, price: 9000, area: 120),
    _listing(
      id: 'b',
      titles: const {'ar': 'فيلا التجمع', 'en': 'Tagamoa Villa', 'hi': 'तगामोआ विला'},
      price: 45000,
      area: 310,
      bedrooms: 5,
      currency: 'EGP',
      descriptions: const {'en': 'Luxury finish with a nice view', 'ar': 'تشطيب فاخر بإطلالة مميزة'},
    ),
    _listing(id: 'c', titles: const {}, price: 3000, area: 55),
  ];

  for (final dialect in VoiceBrokerDialect.values) {
    test('TAQ-332 $dialect: the scripted fallback uses only the listing title, area and price', () async {
      for (final p in listings) {
        final reply = await service.processUserSpeech(
          userSpeechText: 'hello',
          property: p,
          dialect: dialect,
          conversationHistory: const [],
        );
        final lang = _lang(dialect);
        final cur = lang == 'ar' ? (p.currencyCode == 'AED' ? 'درهم' : 'جنيه') : p.currencyCode;
        final expected = _template(
            dialect, p.getTitle(lang).trim(), p.areaSqM.toInt(), CurrencyFormatter.formatAmount(p.pricePerMonth, langCode: lang), cur);
        expect(reply.text, expected, reason: '${p.id}: nothing beyond the listing data and the fixed template');
        for (final invented in ['فاخر', 'إطلالة', 'luxury', 'Luxury', 'view', 'BHK', 'बीएचके', 'bedrooms']) {
          expect(reply.text.contains(invented), isFalse, reason: '${p.id}: $invented');
        }
      }
    });
  }
}
