import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/services/gemini_ai_service.dart';
import 'package:tashil_real_estate/core/services/gemini_gateway.dart';
import 'package:tashil_real_estate/core/services/valuation_quota.dart';
import 'package:tashil_real_estate/features/smart_valuation/smart_valuation_dialog.dart';

final _now = DateTime.utc(2026, 12, 1, 9, 0);

Map<String, Object> _server(int remaining) =>
    {'feature': 'valuation', 'limit': 15, 'used': 15 - remaining, 'remaining': remaining, 'day': '2026-12-01'};

String _pillText(WidgetTester tester) {
  final pill = find.byKey(const ValueKey('valuationQuotaPill'));
  return tester.widget<Text>(find.descendant(of: pill, matching: find.byType(Text))).data!;
}

void main() {
  final quota = ValuationQuota.instance;
  var online = true;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    online = true;
    ValuationQuota.clock = () => _now;
    ValuationQuota.ownerForTesting = 'owner-1';
    ValuationQuota.statusOverride = () async => online ? _server(9) : throw Exception('offline');
    GeminiGateway.callOverride = null;
    quota.resetForTesting();
  });

  tearDown(() {
    ValuationQuota.clock = DateTime.now;
    ValuationQuota.ownerForTesting = null;
    ValuationQuota.statusOverride = null;
    GeminiGateway.callOverride = null;
    quota.resetForTesting();
  });

  test('TAQ-330: a failed refresh keeps the number but marks it last known; live only after aiQuotaStatus', () async {
    await quota.refresh();
    expect([quota.state.value.remaining, quota.state.value.live], [9, true]);
    online = false;
    await quota.refresh();
    expect([quota.state.value.remaining, quota.state.value.live], [9, false]);
    online = true;
    await quota.refresh();
    expect([quota.state.value.remaining, quota.state.value.live], [9, true]);
  });

  test('TAQ-330: a valuation that cannot reach the server marks the count last known', () async {
    await quota.refresh();
    online = false; // the device is offline: the valuation and the status check both fail
    GeminiGateway.callOverride = (payload) async => throw Exception('offline');
    final result = await GeminiAiService().estimateRentalValue(
      countryCode: 'AE',
      cityOrArea: 'Dubai Marina',
      propertyType: 'apartment',
      areaSqm: 100,
      bedrooms: 2,
      bathrooms: 2,
      finishingType: 'standard',
      isFurnished: false,
      specialAmenities: const [],
      langCode: 'en',
    );
    expect(result.isOfflineEstimate, isTrue);
    expect([quota.state.value.remaining, quota.state.value.live], [9, false]);
  });

  for (final lang in ['ar', 'en', 'hi']) {
    testWidgets('$lang: online -> offline -> marker -> online -> no marker, with the dialog open', (tester) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      LocaleController.currentLocale.value = Locale(lang);
      addTearDown(() => LocaleController.currentLocale.value = const Locale('ar'));
      await tester.pumpWidget(MaterialApp(
        locale: Locale(lang),
        supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const Scaffold(body: SmartValuationDialog()),
      ));
      await tester.pumpAndSettle();
      final loc = AppLocalizations.of(tester.element(find.byType(SmartValuationDialog)));
      final marker = loc.tr('valuationQuotaLastKnown');
      expect(marker, isNot(contains('valuationQuotaLastKnown')));
      final liveText = '9 ${loc.tr('evaluationsLeftToday')}';
      expect(_pillText(tester), liveText);

      online = false; // connection lost while the dialog is open
      await tester.pump(SmartValuationDialog.quotaRecheckInterval);
      await tester.pump();
      expect(_pillText(tester), '$liveText $marker');

      online = true;
      await tester.pump(SmartValuationDialog.quotaRecheckInterval);
      await tester.pump();
      expect(_pillText(tester), liveText);
      expect(_pillText(tester), isNot(contains(marker)));
    });
  }
}
