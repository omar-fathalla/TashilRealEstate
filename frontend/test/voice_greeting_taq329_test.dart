import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/services/gemini_gateway.dart';
import 'package:tashil_real_estate/core/services/valuation_quota.dart';
import 'package:tashil_real_estate/features/public_marketplace/models/property_item.dart';
import 'package:tashil_real_estate/features/voice_broker/models/voice_broker_message.dart';
import 'package:tashil_real_estate/features/voice_broker/services/gemini_live_voice_broker_service.dart';
import 'package:tashil_real_estate/features/voice_broker/widgets/gemini_voice_broker_dialog.dart';

const _listing = PropertyItem(
  id: 'p1',
  titles: {'ar': 'شقة المارينا', 'en': 'Marina Flat', 'hi': 'मरीना फ्लैट'},
  descriptions: {},
  propertyTypeCode: 'apartment',
  locations: {},
  cityCode: 'dubai',
  pricePerMonth: 9000,
  bedrooms: 2,
  bathrooms: 2,
  areaSqM: 120,
  imageUrls: [],
  amenitiesMap: {},
  agencyNames: {},
  countryCode: 'AE',
  currencyCode: 'AED',
);

void main() {
  final quota = ValuationQuota.instance;
  var gatewayCalls = 0;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    gatewayCalls = 0;
    GeminiGateway.callOverride = (payload) async {
      gatewayCalls++;
      throw Exception('no AI in this test');
    };
    ValuationQuota.ownerForTesting = 'owner-1';
    ValuationQuota.statusOverride = () async =>
        {'feature': 'valuation', 'limit': 15, 'used': 3, 'remaining': 12, 'day': ValuationQuota.utcDay(DateTime.now())};
    quota.resetForTesting();
  });

  tearDown(() {
    GeminiGateway.callOverride = null;
    ValuationQuota.ownerForTesting = null;
    ValuationQuota.statusOverride = null;
    quota.resetForTesting();
  });

  group('TAQ-329 greeting', () {
    final service = GeminiLiveVoiceBrokerService();
    for (final dialect in VoiceBrokerDialect.values) {
      test('$dialect: uses only the listing title, price and area', () {
        final msg = service.greeting(property: _listing, dialect: dialect);
        final lang = dialect == VoiceBrokerDialect.english ? 'en' : dialect == VoiceBrokerDialect.hindi ? 'hi' : 'ar';
        expect(msg.sender, MessageSender.broker);
        expect(msg.text, contains(_listing.getTitle(lang)));
        expect(msg.text, contains('120'));
        expect(msg.text, contains('9'));
        // Nothing the listing doesn't say (the old AI/fallback greeting invented finishes and views).
        for (final invented in ['فاخر', 'إطلالة', 'بإطلالة', 'luxury', 'view', 'BHK', 'बीएचके']) {
          expect(msg.text, isNot(contains(invented)));
        }
      });
    }

    test('no AiQuotaManager in the voice broker', () {
      for (final path in [
        'lib/features/voice_broker/services/gemini_live_voice_broker_service.dart',
        'lib/features/voice_broker/widgets/gemini_voice_broker_dialog.dart',
      ]) {
        expect(File(path).readAsStringSync().contains('AiQuotaManager'), isFalse, reason: path);
      }
    });
  });

  for (final lang in ['ar', 'en', 'hi']) {
    testWidgets('$lang: opening makes 0 gateway calls and the valuation count does not change', (tester) async {
      tester.view.physicalSize = const Size(1200, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      LocaleController.currentLocale.value = Locale(lang);
      addTearDown(() => LocaleController.currentLocale.value = const Locale('ar'));
      await tester.runAsync(quota.refresh);
      expect(quota.state.value.remaining, 12);
      final before = quota.state.value;
      gatewayCalls = 0;

      await tester.pumpWidget(MaterialApp(
        locale: Locale(lang),
        supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const Scaffold(body: GeminiVoiceBrokerDialog(property: _listing)),
      ));
      await tester.pump(const Duration(seconds: 1));
      final loc = AppLocalizations.of(tester.element(find.byType(GeminiVoiceBrokerDialog)));
      expect(gatewayCalls, 0);
      expect(find.textContaining(_listing.getTitle(lang)), findsWidgets);
      expect(find.byTooltip('${loc.tr('talkToVoiceBroker')} · ${loc.tr('demoSimulated')}'), findsOneWidget,
          reason: 'the Demo (simulated) label stays');
      expect(quota.state.value, before);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
      expect(gatewayCalls, 0);
      expect(quota.state.value, before);
    });
  }
}
