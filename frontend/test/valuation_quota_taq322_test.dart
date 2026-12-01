import 'dart:io';

import 'package:cloud_functions/cloud_functions.dart';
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

Future<dynamic> _estimate() => GeminiAiService().estimateRentalValue(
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

final _now = DateTime.utc(2026, 12, 1, 9, 0);

Map<String, Object> _server(int remaining, {int limit = 15, String day = '2026-12-01'}) =>
    {'feature': 'valuation', 'limit': limit, 'used': limit - remaining, 'remaining': remaining, 'day': day};

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 20));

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

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ValuationQuota.clock = () => _now;
    ValuationQuota.ownerForTesting = 'owner-1';
    ValuationQuota.statusOverride = null;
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

  group('TAQ-322 valuation counter comes from the server', () {
    test('owner: open shows the server remaining, not the 15 limit', () async {
      ValuationQuota.statusOverride = () async => _server(9);
      await quota.refresh();
      expect(quota.state.value.remaining, 9);
      expect(quota.state.value.limit, 15);
      expect(quota.state.value.live, isTrue);
    });

    test('visitor: open shows the server count for the IP bucket (limit 3)', () async {
      ValuationQuota.ownerForTesting = '';
      ValuationQuota.statusOverride = () async => _server(1, limit: 3);
      await quota.refresh();
      expect(quota.state.value.remaining, 1);
      expect(quota.state.value.limit, 3);
      expect(ValuationQuota.visitorLimit, 3);
      expect(ValuationQuota.signedInLimit, 15);
    });

    test('after an app restart the server count is shown again, online or offline', () async {
      ValuationQuota.statusOverride = () async => _server(14);
      await quota.refresh();
      await _settle();
      quota.resetForTesting(); // a fresh process: nothing in memory
      await quota.refresh();
      expect(quota.state.value.remaining, 14);
      quota.resetForTesting();
      ValuationQuota.statusOverride = () async => throw Exception('offline');
      await quota.refresh();
      expect(quota.state.value.remaining, 14, reason: 'the last server value for today, from this device');
      expect(quota.state.value.live, isFalse);
    });

    test('offline with no server value today shows no number (never the limit)', () async {
      ValuationQuota.statusOverride = () async => throw Exception('offline');
      await quota.refresh();
      expect(quota.state.value.remaining, isNull);
      expect(quota.knownExhausted, isFalse);
    });

    test('an answered valuation shows the count the server returned', () async {
      GeminiGateway.callOverride = (payload) async {
        if (payload['feature'] != 'valuation') throw Exception('offline');
        return {..._answer, 'quota': _server(12)};
      };
      final result = await _estimate();
      expect(result.isOfflineEstimate, isFalse);
      expect(quota.state.value.remaining, 12);
    });

    test('an offline run changes nothing', () async {
      ValuationQuota.statusOverride = () async => _server(7);
      await quota.refresh();
      GeminiGateway.callOverride = (payload) async => throw Exception('offline');
      final result = await _estimate();
      expect(result.isOfflineEstimate, isTrue);
      expect(quota.state.value.remaining, 7);
    });

    test('the server refusing the 16th call ends in QuotaExceededException, not an estimate', () async {
      GeminiGateway.callOverride = (payload) async {
        if (payload['feature'] != 'valuation') throw Exception('offline');
        throw FirebaseFunctionsException(
          code: 'resource-exhausted',
          message: 'used up',
          details: {'quota': 'valuation', 'limit': 15, 'remaining': 0, 'retry': 'day'},
        );
      };
      await expectLater(_estimate(), throwsA(isA<QuotaExceededException>()));
      expect(quota.knownExhausted, isTrue);
      expect(quota.state.value.remaining, 0);
    });

    test('a busy AI (429 without quota details) is not shown as a used-up allowance', () async {
      GeminiGateway.callOverride = (payload) async =>
          throw FirebaseFunctionsException(code: 'resource-exhausted', message: 'busy', details: {'retry': 'minute'});
      final result = await _estimate();
      expect(result.isOfflineEstimate, isTrue);
      expect(quota.knownExhausted, isFalse);
    });

    test('switching accounts never carries the count over; logout clears the cache', () async {
      ValuationQuota.statusOverride = () async => _server(4);
      await quota.refresh();
      await _settle();
      ValuationQuota.ownerForTesting = 'owner-2';
      ValuationQuota.statusOverride = () async => throw Exception('offline');
      await quota.refresh();
      expect(quota.state.value.remaining, isNull);
      expect(quota.state.value.limit, 15);
      ValuationQuota.ownerForTesting = '';
      await quota.refresh();
      expect(quota.state.value.remaining, isNull, reason: 'the visitor does not see owner-1 either');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(ValuationQuota.cacheKey), isNotNull);
      await ValuationQuota.clearCache();
      expect(prefs.getString(ValuationQuota.cacheKey), isNull);
      ValuationQuota.ownerForTesting = 'owner-1';
      await quota.refresh();
      expect(quota.state.value.remaining, isNull);
    });

    test('the day rolls over at UTC midnight (02:00 Cairo)', () async {
      ValuationQuota.clock = () => DateTime.utc(2026, 12, 1, 23, 59);
      quota.markExhausted(details: {'limit': 15});
      await _settle();
      expect(quota.knownExhausted, isTrue);
      // 01:30 Cairo on Dec 2 is still Dec 1 UTC: still used up.
      ValuationQuota.clock = () => DateTime.parse('2026-12-02T01:30:00+02:00');
      expect(quota.knownExhausted, isTrue);
      // 02:00:30 Cairo = 00:00:30 UTC: a new day, yesterday's 0 is gone even offline.
      ValuationQuota.clock = () => DateTime.parse('2026-12-02T02:00:30+02:00');
      expect(quota.knownExhausted, isFalse);
      ValuationQuota.statusOverride = () async => throw Exception('offline');
      await quota.refresh();
      expect(quota.state.value.remaining, isNull);
      ValuationQuota.statusOverride = () async => _server(15, day: '2026-12-02');
      await quota.refresh();
      expect(quota.state.value.remaining, 15);
      expect(ValuationQuota.utcDay(DateTime.parse('2026-12-01T23:59:00+02:00')), '2026-12-01');
    });

    test('a server answer for another day is not applied', () async {
      ValuationQuota.statusOverride = () async => _server(2, day: '2026-11-30');
      await quota.refresh();
      expect(quota.state.value.remaining, isNull);
    });

    test('no client code refunds or counts valuations', () {
      final svc = File('lib/core/services/gemini_ai_service.dart').readAsStringSync();
      expect(svc.contains('recordUsage'), isFalse);
      final src = File('lib/core/services/valuation_quota.dart').readAsStringSync();
      expect(RegExp(r'refund|release', caseSensitive: false).hasMatch(src), isFalse);
    });
  });

  group('TAQ-322 used-up message', () {
    for (final lang in ['ar', 'en', 'hi']) {
      testWidgets('$lang: the 16th call shows a clear localized notice, not an error', (tester) async {
        tester.view.physicalSize = const Size(1200, 1600);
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
        final context = tester.element(find.byType(SmartValuationDialog));
        final loc = AppLocalizations.of(context);
        expect(find.textContaining('0 ${loc.tr('evaluationsLeftToday')}'), findsOneWidget);
        final button = find.text(loc.tr('calculateFairRent'));
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('valuationQuotaNotice')), findsOneWidget);
        expect(find.text(loc.tr('quotaExceededMsg')), findsOneWidget);
        expect(loc.tr('quotaExceededMsg'), isNot(contains('quotaExceededMsg')));
        expect(find.byIcon(Icons.error_outline_rounded), findsNothing);
      });
    }
  });
}
