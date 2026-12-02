import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/services/valuation_quota.dart';
import 'package:tashil_real_estate/features/smart_valuation/smart_valuation_dialog.dart';

final _now = DateTime.utc(2026, 12, 1, 9, 0);

Map<String, Object> _server(int remaining, {int limit = 15}) =>
    {'feature': 'valuation', 'limit': limit, 'used': limit - remaining, 'remaining': remaining, 'day': '2026-12-01'};

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 20));

Widget _app(String lang) => MaterialApp(
      locale: Locale(lang),
      supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const Scaffold(body: SmartValuationDialog()),
    );

String _pillText(WidgetTester tester) {
  final pill = find.byKey(const ValueKey('valuationQuotaPill'));
  return tester.widget<Text>(find.descendant(of: pill, matching: find.byType(Text))).data!;
}

void main() {
  final quota = ValuationQuota.instance;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ValuationQuota.clock = () => _now;
    ValuationQuota.ownerForTesting = 'owner-1';
    ValuationQuota.statusOverride = null;
    quota.resetForTesting();
  });

  tearDown(() {
    ValuationQuota.clock = DateTime.now;
    ValuationQuota.ownerForTesting = null;
    ValuationQuota.statusOverride = null;
    quota.resetForTesting();
  });

  group('TAQ-328 the visitor count is the server\'s, never a leftover or a local default', () {
    test('owner used up -> logout -> visitor sees 3 from aiQuotaStatus', () async {
      quota.markExhausted(details: {'limit': 15});
      await _settle();
      expect(quota.knownExhausted, isTrue);
      await ValuationQuota.clearCache(); // signOut
      ValuationQuota.ownerForTesting = '';
      final answer = Completer<Object?>();
      var statusCalls = 0;
      ValuationQuota.statusOverride = () {
        statusCalls++;
        return answer.future;
      };
      final opening = quota.refresh();
      expect(quota.state.value.remaining, isNull, reason: 'before the server answers: unknown, not 0 and not 3');
      expect(quota.knownExhausted, isFalse);
      answer.complete(_server(3, limit: 3));
      await opening;
      expect(statusCalls, 1);
      expect(quota.state.value.remaining, 3);
      expect(quota.state.value.limit, 3);
      expect(quota.state.value.live, isTrue);
    });

    test('owner -> tenant without an app restart: the tenant gets their own server count', () async {
      ValuationQuota.statusOverride = () async => _server(2);
      await quota.refresh();
      expect(quota.state.value.remaining, 2);
      // A slow owner answer still in flight when the tenant signs in must not land on the tenant.
      final ownerAnswer = Completer<Object?>();
      ValuationQuota.statusOverride = () => ownerAnswer.future;
      final ownerRefresh = quota.refresh();
      await ValuationQuota.clearCache();
      ValuationQuota.ownerForTesting = 'tenant-1';
      ValuationQuota.statusOverride = () async => _server(11);
      await quota.refresh();
      expect(quota.state.value.remaining, 11);
      ownerAnswer.complete(_server(0));
      await ownerRefresh;
      await _settle();
      expect(quota.state.value.remaining, 11, reason: 'the owner\'s late 0 is dropped');
      expect(quota.knownExhausted, isFalse);
      // Same check without a logout in between (auth changed under the app).
      final late = Completer<Object?>();
      ValuationQuota.statusOverride = () => late.future;
      final tenantRefresh = quota.refresh();
      ValuationQuota.ownerForTesting = 'tenant-2';
      ValuationQuota.statusOverride = () async => _server(15);
      await quota.refresh();
      late.complete(_server(1));
      await tenantRefresh;
      expect(quota.state.value.remaining, 15);
    });

    test('a visitor with a fresh IP bucket is unaffected by the owner\'s uid count', () async {
      quota.markExhausted(details: {'limit': 15}); // owner-1 used 15 of 15 (cached on this device)
      await _settle();
      ValuationQuota.ownerForTesting = ''; // signed out without the app clearing anything
      expect(quota.knownExhausted, isFalse, reason: 'the owner\'s 0 is not the visitor\'s');
      ValuationQuota.statusOverride = () async => throw Exception('offline');
      await quota.refresh();
      expect(quota.state.value.remaining, isNull, reason: 'unknown, never the owner\'s 0');
      ValuationQuota.statusOverride = () async => _server(3, limit: 3);
      await quota.refresh();
      expect(quota.state.value.remaining, 3);
    });

    test('status fails: the last server value for this account today, else unknown; never 0 by default', () async {
      ValuationQuota.ownerForTesting = '';
      ValuationQuota.statusOverride = () async => throw Exception('offline');
      await quota.refresh();
      expect(quota.state.value.remaining, isNull);
      ValuationQuota.statusOverride = () async => _server(2, limit: 3);
      await quota.refresh();
      await _settle();
      quota.resetForTesting(); // app restart
      ValuationQuota.statusOverride = () async => throw Exception('offline');
      await quota.refresh();
      expect(quota.state.value.remaining, 2);
      expect(quota.state.value.live, isFalse);
      quota.resetForTesting();
      expect(quota.state.value.remaining, isNull, reason: 'no local default count');
    });
  });

  group('TAQ-328 pill', () {
    for (final lang in ['ar', 'en', 'hi']) {
      testWidgets('$lang: visitor after an exhausted owner shows 3, and "unknown" when the server is unreachable',
          (tester) async {
        tester.view.physicalSize = const Size(1200, 1600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        LocaleController.currentLocale.value = Locale(lang);
        addTearDown(() => LocaleController.currentLocale.value = const Locale('ar'));
        await tester.runAsync(() async {
          quota.markExhausted(details: {'limit': 15});
          await _settle();
          await ValuationQuota.clearCache();
        });
        ValuationQuota.ownerForTesting = '';
        ValuationQuota.statusOverride = () async => throw Exception('offline');
        await tester.pumpWidget(_app(lang));
        await tester.pumpAndSettle();
        final loc = AppLocalizations.of(tester.element(find.byType(SmartValuationDialog)));
        expect(loc.tr('valuationQuotaUnknown'), isNot(contains('valuationQuotaUnknown')));
        expect(_pillText(tester), loc.tr('valuationQuotaUnknown'));
        expect(_pillText(tester), isNot(startsWith('0')));
        await tester.pumpWidget(const SizedBox());
        ValuationQuota.statusOverride = () async => _server(3, limit: 3);
        await tester.pumpWidget(_app(lang));
        await tester.pumpAndSettle();
        expect(_pillText(tester), '3 ${loc.tr('evaluationsLeftToday')}');
      });
    }
  });
}
