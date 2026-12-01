import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tashil_real_estate/core/services/gemini_ai_service.dart';
import 'package:tashil_real_estate/core/services/gemini_gateway.dart';
import 'package:tashil_real_estate/core/services/valuation_quota.dart';

// TAQ-342: an Egypt (or UAE) valuation counts only with a usable AI answer.
Future<dynamic> _egypt() => GeminiAiService().estimateRentalValue(
      countryCode: 'EG',
      cityOrArea: 'التجمع الخامس، القاهرة الجديدة',
      propertyType: 'apartment',
      areaSqm: 150,
      bedrooms: 3,
      bathrooms: 2,
      finishingType: 'super_lux',
      isFurnished: false,
      specialAmenities: const [],
      langCode: 'ar',
    );

Future<dynamic> _uae() => GeminiAiService().estimateRentalValue(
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

final _now = DateTime.utc(2026, 12, 1, 17, 0);

Map<String, Object> _server(int remaining) =>
    {'feature': 'valuation', 'limit': 15, 'used': 15 - remaining, 'remaining': remaining, 'day': '2026-12-01'};

String _json(String currency, num rent) => jsonEncode({
      'currency': currency,
      'estimatedRent': rent,
      'minRent': rent * 0.9,
      'maxRent': rent * 1.12,
      'pricePerSqm': rent / 150,
      'confidenceScore': 70,
      'marketDemand': 'high',
      'marketAnalysis': 'x',
      'comparableUnits': [],
      'optimizationTips': [],
      'searchQueries': [],
    });

Map<String, Object?> _reply(List<Map<String, Object?>> parts, {String finishReason = 'STOP', int remaining = 14}) => {
      'candidates': [
        {
          'content': {'parts': parts},
          'finishReason': finishReason,
        }
      ],
      'quota': _server(remaining),
    };

FirebaseFunctionsException _invalidOutput() => FirebaseFunctionsException(
      code: 'unavailable',
      message: 'The AI answer could not be used. You were not charged.',
      details: {'reason': 'invalid_output'},
    );

void main() {
  final quota = ValuationQuota.instance;
  final calls = <Map<dynamic, dynamic>>[];
  var statusCalls = 0;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    calls.clear();
    statusCalls = 0;
    ValuationQuota.clock = () => _now;
    ValuationQuota.ownerForTesting = 'tenant-1';
    ValuationQuota.statusOverride = () async {
      statusCalls++;
      return _server(15);
    };
    GeminiGateway.callOverride = null;
    GeminiAiService().resetPendingForTesting();
    quota.resetForTesting();
    await quota.refresh();
    statusCalls = 0;
  });

  tearDown(() {
    ValuationQuota.clock = DateTime.now;
    ValuationQuota.ownerForTesting = null;
    ValuationQuota.statusOverride = null;
    GeminiGateway.callOverride = null;
    GeminiAiService.valuationTimeout = const Duration(seconds: 20);
    GeminiAiService().resetPendingForTesting();
    quota.resetForTesting();
  });

  test('Egypt: the request carries the country, asks for the currency and allows 4096 tokens', () async {
    GeminiGateway.callOverride = (payload) async {
      calls.add(payload);
      return _reply([
        {'text': _json('EGP', 32500)}
      ]);
    };
    final result = await _egypt();
    expect(result.isOfflineEstimate, isFalse);
    expect(result.estimatedRent, 32500);
    final payload = calls.single;
    expect(payload['context'], {'country': 'EG'});
    final request = payload['request'] as Map;
    expect(request['generationConfig']['maxOutputTokens'], 4096);
    expect(request['contents'][0]['parts'][0]['text'], contains('"currency": "EGP"'));
    expect(quota.state.value.remaining, 14, reason: 'a usable answer applies the server count');
  });

  test('Egypt: a cut-off 200 answer is not used: offline estimate, server count not taken from it', () async {
    GeminiGateway.callOverride = (payload) async {
      calls.add(payload);
      return _reply([
        {'text': _json('EGP', 32500).substring(0, 30)}
      ], finishReason: 'MAX_TOKENS', remaining: 13);
    };
    final result = await _egypt();
    expect(result.isOfflineEstimate, isTrue);
    expect(quota.state.value.remaining, 15, reason: 'the unusable answer\'s count is not applied');
    expect(quota.state.value.live, isFalse);
    expect(statusCalls, 1, reason: 'the true count is asked for again');
  });

  test('Egypt: invalid_output is retried once with the same key, then the offline estimate; a re-ask keeps the key',
      () async {
    GeminiGateway.callOverride = (payload) async {
      calls.add(payload);
      throw _invalidOutput();
    };
    final result = await _egypt();
    expect(result.isOfflineEstimate, isTrue);
    expect(calls.length, 2, reason: 'at most one automatic retry');
    expect(calls[1]['requestId'], calls[0]['requestId']);
    expect(quota.state.value.remaining, 15);

    GeminiGateway.callOverride = (payload) async {
      calls.add(payload);
      return _reply([
        {'text': _json('EGP', 32500)}
      ]);
    };
    final again = await _egypt();
    expect(again.isOfflineEstimate, isFalse);
    expect(calls.length, 3);
    expect(calls[2]['requestId'], calls[0]['requestId'], reason: 'a manual re-ask reuses the run key');
    expect(quota.state.value.remaining, 14);
    await _egypt();
    expect(calls[3]['requestId'], isNot(calls[0]['requestId']), reason: 'after a usable answer, a new run');
  });

  test('Egypt: zero rent or the wrong currency is unusable', () async {
    for (final text in [_json('EGP', 0), _json('AED', 32500), '{"estimatedRent": 32500}', 'about 32,500 EGP']) {
      GeminiAiService().resetPendingForTesting();
      GeminiGateway.callOverride = (payload) async => _reply([
            {'text': text}
          ]);
      expect((await _egypt()).isOfflineEstimate, isTrue, reason: text);
    }
    expect(quota.state.value.remaining, 15);
  });

  test('UAE: the answer must be in AED; JSON split over parts (thoughts skipped) is used', () async {
    GeminiGateway.callOverride = (payload) async {
      calls.add(payload);
      final text = _json('AED', 9000);
      return _reply([
        {'text': 'thinking about Dubai', 'thought': true},
        {'text': text.substring(0, 12)},
        {'text': text.substring(12)},
      ]);
    };
    final result = await _uae();
    expect(result.isOfflineEstimate, isFalse);
    expect(calls.single['context'], {'country': 'AE'});
    expect(quota.state.value.remaining, 14);
  });

  test('a fast failure followed by invalid_output: still one automatic retry in total', () async {
    GeminiGateway.callOverride = (payload) async {
      calls.add(payload);
      if (calls.length == 1) throw StateError('connection reset');
      throw _invalidOutput();
    };
    expect((await _egypt()).isOfflineEstimate, isTrue);
    expect(calls.length, 2);
  });
}
