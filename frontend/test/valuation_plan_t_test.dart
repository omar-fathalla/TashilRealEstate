import 'dart:async';
import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tashil_real_estate/core/services/app_check_service.dart';
import 'package:tashil_real_estate/core/services/gemini_ai_service.dart';
import 'package:tashil_real_estate/core/services/gemini_gateway.dart';
import 'package:tashil_real_estate/core/services/valuation_quota.dart';
import 'package:tashil_real_estate/core/services/valuation_timing.dart';

// TAQ-342 Plan T: 28 s timeout, retry only with >= 12 s left, geocode skipped or capped at 2 s,
// App Check warmed for at most 1 s, timing log with sizes and enums only.
const _address = 'التجمع الخامس، القاهرة الجديدة';
const _verified = 'شارع التسعين، 30.0284, 31.4913';

Future<dynamic> _egypt({String? verified}) => GeminiAiService().estimateRentalValue(
      countryCode: 'EG',
      cityOrArea: _address,
      verifiedAddress: verified,
      propertyType: 'apartment',
      areaSqm: 150,
      bedrooms: 3,
      bathrooms: 2,
      finishingType: 'super_lux',
      isFurnished: false,
      specialAmenities: const [],
      langCode: 'ar',
    );

Map<String, Object> _server(int remaining) =>
    {'feature': 'valuation', 'limit': 15, 'used': 15 - remaining, 'remaining': remaining, 'day': '2026-12-01'};

Map<String, Object?> _usable() => {
      'candidates': [
        {
          'content': {
            'parts': [
              {'text': jsonEncode({'currency': 'EGP', 'estimatedRent': 32500, 'comparableUnits': [], 'optimizationTips': []})}
            ]
          },
          'finishReason': 'STOP',
        }
      ],
      'quota': _server(14),
    };

FirebaseFunctionsException _invalidOutput() =>
    FirebaseFunctionsException(code: 'unavailable', message: 'x', details: {'reason': 'invalid_output'});

void main() {
  final quota = ValuationQuota.instance;
  final calls = <Map<dynamic, dynamic>>[];
  final logs = <String>[];
  final originalDebugPrint = debugPrint;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    calls.clear();
    logs.clear();
    debugPrint = (String? message, {int? wrapWidth}) => logs.add(message ?? '');
    ValuationQuota.clock = () => DateTime.utc(2026, 12, 1, 18);
    ValuationQuota.ownerForTesting = 'tenant-1';
    ValuationQuota.statusOverride = () async => _server(15);
    GeminiAiService.geocodeOverride = (address, country) async => null;
    AppCheckService.tokenFetcherForTesting = () async => 'token';
    GeminiAiService().resetPendingForTesting();
    quota.resetForTesting();
  });

  tearDown(() {
    debugPrint = originalDebugPrint;
    ValuationQuota.clock = DateTime.now;
    ValuationQuota.ownerForTesting = null;
    ValuationQuota.statusOverride = null;
    GeminiGateway.callOverride = null;
    GeminiAiService.geocodeOverride = null;
    GeminiAiService.valuationTimeout = const Duration(seconds: 28);
    AppCheckService.tokenFetcherForTesting = null;
    GeminiAiService().resetPendingForTesting();
    quota.resetForTesting();
  });

  test('timeout 28 s; the one retry needs at least 12 s left', () {
    expect(GeminiAiService.valuationTimeout, const Duration(seconds: 28));
    expect(GeminiAiService.minRetryBudget, const Duration(seconds: 12));
  });

  test('invalid_output with less than 12 s left: no retry, offline estimate', () async {
    GeminiAiService.valuationTimeout = const Duration(seconds: 13); // 13 - 1 s pause = 12 s minus elapsed
    GeminiGateway.callOverride = (payload) async {
      calls.add(payload);
      throw _invalidOutput();
    };
    expect((await _egypt()).isOfflineEstimate, isTrue);
    expect(calls.length, 1);
    expect(GeminiAiService.lastTiming!.reason, ValuationEndReason.invalidOutput);
  });

  test('invalid_output with enough time left: one retry with the same key', () async {
    GeminiGateway.callOverride = (payload) async {
      calls.add(payload);
      if (calls.length == 1) throw _invalidOutput();
      return _usable();
    };
    expect((await _egypt()).isOfflineEstimate, isFalse);
    expect(calls.length, 2);
    expect(calls[1]['requestId'], calls[0]['requestId']);
    expect(GeminiAiService.lastTiming!.calls, 2);
  });

  test('a verified address skips the geocode', () async {
    var geocodes = 0;
    GeminiAiService.geocodeOverride = (address, country) async {
      geocodes++;
      return null;
    };
    GeminiGateway.callOverride = (payload) async => _usable();
    await _egypt(verified: _verified);
    expect(geocodes, 0);
    expect(GeminiAiService.lastTiming!.geocode, GeocodeOutcome.skipped);
  });

  test('a slow geocode is cut at 2 s and the valuation still runs', () async {
    GeminiAiService.geocodeOverride = (address, country) => Completer<String?>().future;
    GeminiGateway.callOverride = (payload) async => _usable();
    final watch = Stopwatch()..start();
    expect((await _egypt()).isOfflineEstimate, isFalse);
    expect(watch.elapsed, lessThan(const Duration(milliseconds: 3500)));
    expect(GeminiAiService.lastTiming!.geocode, GeocodeOutcome.timeout);
  });

  test('App Check prefetch waits at most about 1 s, then the call is sent without waiting', () async {
    AppCheckService.tokenFetcherForTesting = () => Completer<String?>().future;
    GeminiAiService.geocodeOverride = (address, country) async => null;
    final started = Stopwatch()..start();
    final result = await AppCheckService().prefetch();
    expect(result, AppCheckPrefetch.timeout);
    expect(started.elapsed, lessThan(const Duration(milliseconds: 1300)));
    GeminiGateway.callOverride = (payload) async {
      calls.add(payload);
      return _usable();
    };
    final watch = Stopwatch()..start();
    expect((await _egypt(verified: _verified)).isOfflineEstimate, isFalse);
    expect(calls.length, 1);
    expect(watch.elapsed, lessThan(const Duration(milliseconds: 1500)));
    expect(GeminiAiService.lastTiming!.appCheck, AppCheckPrefetch.timeout);
  });

  test('the timing log has sizes and enums only: no address, coordinates or token', () async {
    GeminiGateway.callOverride = (payload) async => _usable();
    await _egypt(verified: _verified);
    GeminiGateway.callOverride = (payload) async => throw _invalidOutput();
    GeminiAiService().resetPendingForTesting();
    await _egypt();
    final lines = logs.where((l) => l.startsWith('valuation timing ')).toList();
    expect(lines.length, 2);
    for (final line in lines) {
      final fields = jsonDecode(line.substring('valuation timing '.length)) as Map<String, dynamic>;
      expect(fields.keys.toSet(), {
        'country', 'geocode', 'geocodeMs', 'appCheck', 'appCheckMs', 'calls', 'status', 'sendMs', 'totalMs', 'outcome', 'reason'
      });
      for (final value in fields.values) {
        expect(value is int || (value is String && RegExp(r'^[A-Za-z]{1,16}$').hasMatch(value)), isTrue, reason: '$value');
      }
      for (final secret in ['التجمع', 'التسعين', '30.0284', '31.4913', 'token']) {
        expect(line.contains(secret), isFalse, reason: secret);
      }
    }
  });

  test('the debug provider is used only with a build token and the dev project', () {
    expect(AppCheckService.androidProvider(debug: false), isA<AndroidPlayIntegrityProvider>());
    const dev = 'dev-project-under-test';
    expect(AppCheckService.androidProvider(debug: false, debugToken: 'x', debugProject: dev, projectId: dev),
        isA<AndroidDebugProvider>());
    expect(AppCheckService.androidProvider(debug: false, debugToken: 'x', debugProject: dev, projectId: 'some-other-project'),
        isA<AndroidPlayIntegrityProvider>());
    expect(AppCheckService.androidProvider(debug: false, debugToken: 'x', projectId: ''),
        isA<AndroidPlayIntegrityProvider>(), reason: 'no project given, no debug provider');
    expect(AppCheckService.androidProvider(debug: false, debugProject: dev, projectId: dev),
        isA<AndroidPlayIntegrityProvider>());
    expect(AppCheckService.buildDebugToken, isEmpty, reason: 'tests and CI builds carry no token');
    expect(AppCheckService.buildDebugProject, isEmpty);
  });
}
