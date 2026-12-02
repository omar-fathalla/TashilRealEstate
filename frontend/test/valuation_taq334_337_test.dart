import 'dart:async';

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

Future<dynamic> _estimate({int area = 100}) => GeminiAiService().estimateRentalValue(
      countryCode: 'AE',
      cityOrArea: 'Dubai Marina',
      propertyType: 'apartment',
      areaSqm: area,
      bedrooms: 2,
      bathrooms: 2,
      finishingType: 'standard',
      isFurnished: false,
      specialAmenities: const [],
      langCode: 'en',
    );

final _now = DateTime.utc(2026, 12, 1, 9, 0);

Map<String, Object> _server(int remaining) =>
    {'feature': 'valuation', 'limit': 15, 'used': 15 - remaining, 'remaining': remaining, 'day': '2026-12-01'};

const _answer = {
  'candidates': [
    {
      'content': {
        'parts': [
          {
            'text': '{"currency": "AED", "estimatedRent": 9000, "minRent": 8000, "maxRent": 10000, "pricePerSqm": 90, '
                '"confidenceScore": 80, "marketDemand": "high", "marketAnalysis": "x", "comparableUnits": [], '
                '"optimizationTips": [], "searchQueries": []}'
          }
        ]
      }
    }
  ],
};

void main() {
  final quota = ValuationQuota.instance;
  final keys = <Object?>[];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    keys.clear();
    ValuationQuota.clock = () => _now;
    ValuationQuota.ownerForTesting = 'tenant-1';
    ValuationQuota.statusOverride = () async => _server(15);
    GeminiGateway.callOverride = null;
    GeminiAiService().resetPendingForTesting();
    quota.resetForTesting();
  });

  tearDown(() {
    ValuationQuota.clock = DateTime.now;
    ValuationQuota.ownerForTesting = null;
    ValuationQuota.statusOverride = null;
    GeminiGateway.callOverride = null;
    GeminiAiService.valuationTimeout = const Duration(seconds: 28);
    GeminiAiService().resetPendingForTesting();
    quota.resetForTesting();
  });

  group('TAQ-334', () {
    test('the valuation timeout is 28 s (server max + ~10 s)', () {
      expect(GeminiAiService.valuationTimeout, const Duration(seconds: 28));
    });

    test('no answer: the fallback comes within the timeout, the count is marked last known and refreshed at once',
        () async {
      await quota.refresh();
      expect([quota.state.value.remaining, quota.state.value.live], [15, true]);
      GeminiAiService.valuationTimeout = const Duration(milliseconds: 300);
      GeminiGateway.callOverride = (payload) => Completer<Object?>().future; // the answer never arrives
      final status = Completer<Object?>();
      var statusCalls = 0;
      ValuationQuota.statusOverride = () {
        statusCalls++;
        return status.future;
      };
      final watch = Stopwatch()..start();
      final result = await _estimate();
      watch.stop();
      expect(result.isOfflineEstimate, isTrue);
      expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
      expect(quota.state.value.live, isFalse, reason: '(last known) marker');
      expect(quota.state.value.remaining, 15);
      expect(statusCalls, 1, reason: 'refreshed right away');
      status.complete(_server(13)); // back online: the server counted the answered run
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect([quota.state.value.remaining, quota.state.value.live], [13, true]);
    });

    test('a fast failure is retried once with the same key', () async {
      GeminiGateway.callOverride = (payload) async {
        keys.add(payload['requestId']);
        if (keys.length == 1) throw StateError('connection reset');
        return {..._answer, 'quota': _server(14)};
      };
      final result = await _estimate();
      expect(result.isOfflineEstimate, isFalse);
      expect(keys.length, 2);
      expect(keys[0], isA<String>());
      expect((keys[0] as String).length, greaterThanOrEqualTo(16));
      expect(keys[1], keys[0], reason: 'the retry reuses the key, so the server counts it once');
      expect(quota.state.value.remaining, 14);
    });

    test('asking the same valuation again after no answer reuses the key; a new valuation gets a new key',
        () async {
      GeminiAiService.valuationTimeout = const Duration(milliseconds: 200);
      GeminiGateway.callOverride = (payload) {
        keys.add(payload['requestId']);
        return Completer<Object?>().future;
      };
      expect((await _estimate()).isOfflineEstimate, isTrue);
      GeminiGateway.callOverride = (payload) async {
        keys.add(payload['requestId']);
        return {..._answer, 'quota': _server(14)};
      };
      expect((await _estimate()).isOfflineEstimate, isFalse);
      expect(keys[1], keys[0], reason: 'the server hands back the stored answer for this key');
      await _estimate();
      expect(keys[2], isNot(keys[0]), reason: 'after an answer, the next run is a new valuation');
      await _estimate(area: 120);
      expect(keys[3], isNot(keys[2]));
    });
  });

  group('TAQ-337 limit notice is in view', () {
    for (final lang in ['hi', 'ar', 'en']) {
      testWidgets('$lang: on a phone the used-up notice scrolls into view', (tester) async {
        tester.view.physicalSize = const Size(900, 480);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        LocaleController.currentLocale.value = Locale(lang);
        addTearDown(() => LocaleController.currentLocale.value = const Locale('ar'));
        ValuationQuota.statusOverride = () async => _server(0);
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
        // The user filled the form and is at its bottom when the limit is hit.
        await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -3000));
        await tester.pumpAndSettle();
        final button = find.text(loc.tr('calculateFairRent'));
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pumpAndSettle();
        final notice = find.byKey(const ValueKey('valuationQuotaNotice'));
        expect(notice, findsOneWidget);
        final rect = tester.getRect(notice);
        expect(rect.top, greaterThanOrEqualTo(0));
        expect(rect.bottom, lessThanOrEqualTo(480));
      });
    }
  });
}
