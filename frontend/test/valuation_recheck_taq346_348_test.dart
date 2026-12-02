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
  final callTimes = <DateTime>[];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    online = true;
    calls = 0;
    callTimes.clear();
    ValuationQuota.clock = () => DateTime.utc(2026, 12, 1, 18);
    ValuationQuota.ownerForTesting = 'tenant-1';
    ValuationQuota.statusOverride = () async {
      calls++;
      callTimes.add(SmartValuationDialog.now());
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
    SmartValuationDialog.now = DateTime.now;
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

  // TAQ-361: the recheck cap runs on the tester's fake clock.
  Future<void> open(WidgetTester tester) async {
    SmartValuationDialog.now = () => tester.binding.clock.now();
    await tester.pumpWidget(_app(const SmartValuationDialog()));
    await tester.pump();
  }

  int maxInAnyMinute(List<DateTime> times) {
    var most = 0;
    for (final start in times) {
      final n = times.where((t) => !t.isBefore(start) && t.difference(start) < const Duration(minutes: 1)).length;
      if (n > most) most = n;
    }
    return most;
  }

  group('TAQ-346/361 recheck', () {
    testWidgets('the marker clears within a few seconds of the connection coming back', (tester) async {
      await open(tester);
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

    testWidgets('TAQ-361: back online 49 s after the offline result, the marker clears within 10 s', (tester) async {
      await open(tester);
      online = false;
      quota.markOffline();
      await seconds(tester, 49); // retest 11 row L1: the 2/4/8 s backoff was used up by now
      expect(quota.state.value.live, isFalse);
      online = true;
      var waited = 0;
      while (!quota.state.value.live && waited < 30) {
        await seconds(tester, 1);
        waited++;
      }
      expect(quota.state.value.live, isTrue);
      expect(waited, lessThanOrEqualTo(10), reason: 'was 20.5-26.3 s in retest 11');
    });

    testWidgets('TAQ-361: while still offline, never more than 10 rechecks in any minute', (tester) async {
      await open(tester);
      online = false;
      quota.markOffline();
      final from = callTimes.length;
      await seconds(tester, 180);
      final offline = callTimes.sublist(from);
      expect(maxInAnyMinute(offline), lessThanOrEqualTo(SmartValuationDialog.maxRechecksPerMinute));
      expect(offline.length, greaterThanOrEqualTo(24), reason: 'keeps checking every ~6 s while last known');
      expect(quota.state.value.live, isFalse);
    });

    testWidgets('TAQ-361: back-and-forth to the background cannot push past the 10-a-minute cap', (tester) async {
      await open(tester);
      online = false;
      quota.markOffline();
      for (var i = 0; i < 60; i++) {
        for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
        await tester.pump(const Duration(milliseconds: 500));
        for (final state in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(maxInAnyMinute(callTimes), lessThanOrEqualTo(SmartValuationDialog.maxRechecksPerMinute));
    });

    testWidgets('TAQ-361: a slow offline check (4 s timeout) keeps the cadence and the cap', (tester) async {
      ValuationQuota.statusOverride = () async {
        calls++;
        callTimes.add(SmartValuationDialog.now());
        if (!online) {
          await Future<void>.delayed(const Duration(seconds: 5));
          throw StateError('offline');
        }
        return _server(9);
      };
      await open(tester);
      online = false;
      quota.markOffline();
      await seconds(tester, 120);
      expect(maxInAnyMinute(callTimes), lessThanOrEqualTo(SmartValuationDialog.maxRechecksPerMinute));
      online = true;
      var waited = 0;
      while (!quota.state.value.live && waited < 30) {
        await seconds(tester, 1);
        waited++;
      }
      expect(waited, lessThanOrEqualTo(10));
    });

    testWidgets('live: every 20 s, so at most 3 calls a minute', (tester) async {
      await open(tester);
      online = false;
      quota.markOffline();
      await seconds(tester, 60);
      online = true;
      await seconds(tester, 10); // back to live
      expect(quota.state.value.live, isTrue);
      final next = calls;
      await seconds(tester, 60);
      expect(calls - next, lessThanOrEqualTo(3), reason: 'every 20 s once live');
      expect(calls - next, greaterThanOrEqualTo(2));
    });

    testWidgets('rechecks stop in the background and when the dialog closes', (tester) async {
      await open(tester);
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
