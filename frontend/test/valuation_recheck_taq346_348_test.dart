import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/services/app_check_service.dart';
import 'package:tashil_real_estate/core/services/gemini_ai_service.dart';
import 'package:tashil_real_estate/core/services/gemini_gateway.dart';
import 'package:tashil_real_estate/core/services/valuation_quota.dart';
import 'package:tashil_real_estate/features/smart_valuation/smart_valuation_dialog.dart';

Map<String, Object> _server(int remaining) =>
    {'feature': 'valuation', 'limit': 15, 'used': 15 - remaining, 'remaining': remaining, 'day': '2026-12-01'};

Widget _app(Widget home, {String lang = 'ar'}) => MaterialApp(
      locale: Locale(lang),
      supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(body: home),
    );

void main() {
  final quota = ValuationQuota.instance;
  var online = true;
  var calls = 0;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    online = true;
    calls = 0;
    ValuationQuota.clock = () => DateTime.utc(2026, 12, 1, 18);
    ValuationQuota.ownerForTesting = 'tenant-1';
    ValuationQuota.statusOverride = () async {
      calls++;
      if (!online) throw StateError('offline');
      return _server(9);
    };
    GeminiAiService.geocodeOverride = (address, country) async => null;
    AppCheckService.tokenFetcherForTesting = () async => 'token';
    GeminiAiService().resetPendingForTesting();
    quota.resetForTesting();
  });

  tearDown(() {
    ValuationQuota.clock = DateTime.now;
    ValuationQuota.ownerForTesting = null;
    ValuationQuota.statusOverride = null;
    GeminiGateway.callOverride = null;
    GeminiAiService.geocodeOverride = null;
    AppCheckService.tokenFetcherForTesting = null;
    GeminiAiService().resetPendingForTesting();
    quota.resetForTesting();
  });

  Future<void> seconds(WidgetTester tester, int n) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
  }

  group('TAQ-346 recheck', () {
    testWidgets('the marker clears within a few seconds of the connection coming back', (tester) async {
      await tester.pumpWidget(_app(const SmartValuationDialog()));
      await tester.pump();
      expect(quota.state.value.live, isTrue);
      online = false;
      quota.markOffline(); // a valuation just fell back offline
      await seconds(tester, 9);
      expect(quota.state.value.live, isFalse);
      online = true; // network back after ~9 s
      var waited = 0;
      while (!quota.state.value.live && waited < 30) {
        await seconds(tester, 1);
        waited++;
      }
      expect(quota.state.value.live, isTrue);
      expect(waited, lessThanOrEqualTo(6), reason: 'was 26-32 s with a fixed 20 s timer');
    });

    testWidgets('while last known the rate stays well under 20 calls a minute', (tester) async {
      await tester.pumpWidget(_app(const SmartValuationDialog()));
      await tester.pump();
      online = false;
      quota.markOffline();
      final before = calls;
      await seconds(tester, 60);
      final perMinute = calls - before;
      expect(perMinute, lessThanOrEqualTo(6));
      expect(perMinute, greaterThanOrEqualTo(3));
      final next = calls;
      await seconds(tester, 60);
      expect(calls - next, lessThanOrEqualTo(3), reason: 'then every 20 s');
    });

    testWidgets('rechecks stop in the background and when the dialog closes', (tester) async {
      await tester.pumpWidget(_app(const SmartValuationDialog()));
      await tester.pump();
      online = false;
      quota.markOffline();
      for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      final background = calls;
      await seconds(tester, 60);
      expect(calls, background, reason: 'no calls in the background');
      for (final state in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      expect(calls, background + 1, reason: 'one check on return');
      await tester.pumpWidget(_app(const SizedBox()));
      final closed = calls;
      await seconds(tester, 60);
      expect(calls, closed, reason: 'no calls after the dialog closed');
    });
  });

  group('TAQ-348 new valuation header', () {
    for (final lang in ['ar', 'en', 'hi']) {
      testWidgets('$lang: after an offline estimate, «evaluate another unit» shows the normal header', (tester) async {
        tester.view.physicalSize = const Size(1200, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        LocaleController.currentLocale.value = Locale(lang);
        addTearDown(() => LocaleController.currentLocale.value = const Locale('ar'));
        GeminiGateway.callOverride = (payload) async => throw StateError('offline');
        await tester.pumpWidget(_app(const SmartValuationDialog(), lang: lang));
        await tester.pump();
        final loc = AppLocalizations.of(tester.element(find.byType(SmartValuationDialog)));
        final button = find.text(loc.tr('calculateFairRent'));
        await tester.ensureVisible(button);
        await tester.pump();
        await tester.tap(button);
        for (var i = 0; i < 40 && find.text(loc.tr('evaluateAnotherUnit')).evaluate().isEmpty; i++) {
          await tester.pump(const Duration(milliseconds: 500));
        }
        expect(find.text(loc.tr('valuationOfflineEngine')), findsOneWidget);
        final again = find.text(loc.tr('evaluateAnotherUnit'));
        await tester.ensureVisible(again);
        await tester.pump();
        await tester.tap(again);
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text(loc.tr('valuationOfflineEngine')), findsNothing);
        expect(find.text(loc.tr('geminiFlashEngine')), findsWidgets);
        await tester.pumpWidget(const SizedBox());
        await seconds(tester, 30);
      });
    }
  });
}
