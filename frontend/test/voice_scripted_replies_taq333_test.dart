import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/services/gemini_gateway.dart';
import 'package:tashil_real_estate/core/utils/currency_formatter.dart';
import 'package:tashil_real_estate/features/public_marketplace/models/property_item.dart';
import 'package:tashil_real_estate/features/voice_broker/services/gemini_live_voice_broker_service.dart';

PropertyItem _listing(String id,
        {Map<String, String> titles = const {},
        Map<String, String> locations = const {},
        Map<String, List<String>> amenities = const {},
        Map<String, String> agency = const {},
        double price = 9000,
        String currency = 'AED'}) =>
    PropertyItem(
      id: id,
      titles: titles,
      descriptions: const {'en': 'Luxury finish, sea view, 5 minutes to the metro', 'ar': 'تشطيب فاخر وإطلالة بحرية'},
      propertyTypeCode: 'apartment',
      locations: locations,
      cityCode: 'dubai',
      pricePerMonth: price,
      bedrooms: 3,
      bathrooms: 2,
      areaSqM: 140,
      imageUrls: const [],
      amenitiesMap: amenities,
      agencyNames: agency,
      countryCode: currency == 'AED' ? 'AE' : 'EG',
      currencyCode: currency,
    );

final _full = _listing(
  'full',
  titles: const {'ar': 'شقة المارينا', 'en': 'Marina Flat', 'hi': 'मरीना फ्लैट'},
  locations: const {'ar': 'دبي مارينا', 'en': 'Dubai Marina', 'hi': 'दुबई मरीना'},
  amenities: const {'ar': ['مسبح', 'موقف سيارات'], 'en': ['Pool', 'Parking'], 'hi': ['पूल', 'पार्किंग']},
  agency: const {'ar': 'وكالة النخبة', 'en': 'Elite Agency', 'hi': 'एलीट एजेंसी'},
);
final _bare = _listing('bare', price: 12000, currency: 'EGP');

String _lang(VoiceBrokerDialect d) => d == VoiceBrokerDialect.english ? 'en' : d == VoiceBrokerDialect.hindi ? 'hi' : 'ar';

/// Every word a reply may use: its fixed template words plus the listing's own data.
Set<String> _allowed(PropertyItem p, VoiceBrokerDialect d) {
  final lang = _lang(d);
  const template = '''
لحجز معاينة لإعلان اطلب من صفحة الإعلان أو تواصل مع لتحديد الميعاد الموعد المالك الوكيل
الموقع حسب الإعلان المزايا المذكورة المسافات للمترو المدارس المولات مش غير موجودة في اسأل احجز معاينة
السعر شهرياً طريقة الدفع شيكات تأمين تقسيط أقساط
To view this listing request a viewing on the listing page or contact to agree a time the owner agent
Location on the listing Listed features Distances metro schools malls are not in please ask book
The listed price is per month Payment terms cheques deposit instalments
इस लिस्टिंग को देखने के लिए पेज पर विजिट का अनुरोध करें या समय तय करने से संपर्क मालिक एजेंट
में स्थान सूचीबद्ध सुविधाएँ मेट्रो स्कूल मॉल की दूरी नहीं है कृपया पूछें बुक
कीमत प्रति माह भुगतान शर्तें चेक जमा किश्तें हैं
أقدر أقولك أخبرك اللي باللي مكتوب بس لأي تفاصيل تانية ثانية
I can only share what states for anything else
मैं केवल वही बता सकता हूँ जो लिखा बाकी जानकारी
''';
  final words = <String>{...template.split(RegExp(r'\s+'))};
  final data = [
    p.getTitle(lang),
    p.getLocation(lang),
    ...(p.amenitiesMap[lang] ?? const []),
    p.agencyNames[lang] ?? '',
    CurrencyFormatter.formatAmount(p.pricePerMonth, langCode: lang),
    lang == 'ar' ? (p.currencyCode == 'AED' ? 'درهم' : 'جنيه') : p.currencyCode,
  ].join(' ');
  words.addAll(_words(data));
  return words.where((w) => w.isNotEmpty).toSet();
}

List<String> _words(String text) =>
    text.split(RegExp(r'[\s.,:;،؛()«»"।]+')).where((w) => w.isNotEmpty).toList();

void main() {
  final service = GeminiLiveVoiceBrokerService();
  tearDown(() {
    GeminiGateway.callOverride = null;
    service.stopSpeaking();
  });

  const asks = {'viewing': 'I want to book a viewing', 'facilities': 'is the metro close?', 'payment': 'what is the price?'};

  void expectOnlyListingData(String text, PropertyItem p, VoiceBrokerDialect d, String why) {
    final allowed = _allowed(p, d);
    final extra = _words(text).where((w) => !allowed.contains(w)).toList();
    expect(extra, isEmpty, reason: '$why: words outside the template and listing data: $extra\n$text');
    for (final invented in ['فاخر', 'إطلالة', 'Luxury', 'sea view', 'minutes', 'دقايق', 'WhatsApp', 'الواتساب', 'غداً', '5:00', '4 شيكات', 'Choueifat', 'Marina Mall', '3 ']) {
      expect(text.contains(invented), isFalse, reason: '$why: $invented');
    }
  }

  for (final dialect in VoiceBrokerDialect.values) {
    for (final p in [_full, _bare]) {
      test('TAQ-333 $dialect ${p.id}: scripted viewing/facilities/payment replies use only listing data', () async {
        GeminiGateway.callOverride = (payload) async => throw Exception('offline');
        for (final ask in asks.entries) {
          final reply = await service.processUserSpeech(
              userSpeechText: ask.value, property: p, dialect: dialect, conversationHistory: const []);
          expectOnlyListingData(reply.text, p, dialect, ask.key);
          expect(reply.appointmentData, isNull, reason: 'no made-up booking');
          expect(reply.facilitiesData, isNull, reason: 'no made-up facilities');
          expect(reply.affordabilityData, isNull, reason: 'no made-up payment plan');
        }
        final lang = _lang(dialect);
        final facilities = GeminiLiveVoiceBrokerService.facilitiesReply(p, dialect);
        if (p == _full) {
          expect(facilities, contains(p.getLocation(lang)));
          for (final a in p.amenitiesMap[lang]!) {
            expect(facilities, contains(a));
          }
          expect(GeminiLiveVoiceBrokerService.viewingReply(p, dialect), contains(p.agencyNames[lang]!));
        }
      });

      test('TAQ-333 $dialect ${p.id}: AI tool calls get the same data-only replies', () async {
        for (final fn in ['book_viewing_appointment', 'inquire_nearby_facilities', 'calculate_affordability', 'other']) {
          GeminiGateway.callOverride = (payload) async => jsonDecode(jsonEncode({
                'candidates': [
                  {
                    'content': {
                      'parts': [
                        {
                          'functionCall': {'name': fn, 'args': {'client_name': '', 'down_payment': 1}}
                        }
                      ]
                    }
                  }
                ]
              }));
          final reply = await service.processUserSpeech(
              userSpeechText: 'hello', property: p, dialect: dialect, conversationHistory: const []);
          expectOnlyListingData(reply.text, p, dialect, fn);
          expect([reply.appointmentData, reply.facilitiesData, reply.affordabilityData], [null, null, null]);
        }
      });
    }
  }
}
