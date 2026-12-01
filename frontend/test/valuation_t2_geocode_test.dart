import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/services/app_check_service.dart';
import 'package:tashil_real_estate/core/services/gemini_ai_service.dart';
import 'package:tashil_real_estate/core/services/gemini_gateway.dart';
import 'package:tashil_real_estate/core/services/location/location_geocoding_service.dart';
import 'package:tashil_real_estate/core/services/valuation_quota.dart';
import 'package:tashil_real_estate/core/services/valuation_timing.dart';
import 'package:tashil_real_estate/features/smart_valuation/smart_valuation_dialog.dart';

// TAQ-342 T2: the service owns the address check: skipped for a picked area, otherwise one
// Nominatim lookup capped at 2 s, once per tap; the 28 s budget and totalMs start at the tap.
const _typed = 'Degla Maadi';

Future<dynamic> _run({bool picked = false, Stopwatch? sinceTap}) => GeminiAiService().estimateRentalValue(
      countryCode: 'EG',
      cityOrArea: _typed,
      areaPicked: picked,
      sinceTap: sinceTap,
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

/// An HTTP client that records requests, answers after [delay] (or never), and notes close().
class _FakeClient extends http.BaseClient {
  _FakeClient(this.requests, {this.delay});
  final List<http.BaseRequest> requests;
  final Duration? delay;
  static const body = '[{"display_name":"دجلة، المعادي، القاهرة"}]';
  bool closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request);
    if (delay == null) await Completer<void>().future; // never answers
    await Future<void>.delayed(delay!);
    return http.StreamedResponse(Stream.value(utf8.encode(body)), 200);
  }

  @override
  void close() => closed = true;
}

Widget _app(Widget home) => MaterialApp(
      locale: const Locale('ar'),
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
  final calls = <Map<dynamic, dynamic>>[];
  final logs = <String>[];
  final requests = <http.BaseRequest>[];
  var originalDebugPrint = debugPrint;
  var geocodes = 0;

  setUp(() {
    originalDebugPrint = debugPrint; // the test binding's own printer
    SharedPreferences.setMockInitialValues({});
    calls.clear();
    logs.clear();
    requests.clear();
    geocodes = 0;
    debugPrint = (String? message, {int? wrapWidth}) => logs.add(message ?? '');
    ValuationQuota.clock = () => DateTime.utc(2026, 12, 1, 18);
    ValuationQuota.ownerForTesting = 'tenant-1';
    ValuationQuota.statusOverride = () async => _server(15);
    GeminiAiService.geocodeOverride = (address, country) async {
      geocodes++;
      return null;
    };
    AppCheckService.tokenFetcherForTesting = () async => 'token';
    LocationGeocodingService().clearLookupCacheForTesting();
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
    LocationGeocodingService.clientFactoryForTesting = null;
    AppCheckService.tokenFetcherForTesting = null;
    GeminiAiService().resetPendingForTesting();
    quota.resetForTesting();
  });

  test('a hanging geocode gives up at 2 s and the run still finishes; the 28 s cap includes it', () async {
    GeminiAiService.geocodeOverride = (address, country) => Completer<String?>().future;
    GeminiGateway.callOverride = (payload) async => _usable();
    final result = await _run();
    final t = GeminiAiService.lastTiming!;
    expect(result.isOfflineEstimate, isFalse);
    expect(t.geocode, GeocodeOutcome.timeout);
    expect(t.geocodeMs, inInclusiveRange(1900, 2600));
    final first = GeminiAiService.lastFirstCallTimeout!;
    expect(first, lessThanOrEqualTo(const Duration(seconds: 26, milliseconds: 100)));
    expect(first, greaterThan(const Duration(seconds: 25)));
  });

  test('geocode once per tap: the automatic retry reuses it', () async {
    GeminiGateway.callOverride = (payload) async {
      calls.add(payload);
      if (calls.length == 1) throw _invalidOutput();
      return _usable();
    };
    expect((await _run()).isOfflineEstimate, isFalse);
    expect(calls.length, 2);
    expect(calls[1]['requestId'], calls[0]['requestId']);
    expect(geocodes, 1);
    expect(GeminiAiService.lastTiming!.geocode, GeocodeOutcome.ok);
  });

  test('the 12 s retry check uses the tap clock, geocode included', () async {
    GeminiAiService.valuationTimeout = const Duration(seconds: 14);
    GeminiAiService.geocodeOverride = (address, country) async {
      geocodes++;
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      return null;
    };
    GeminiGateway.callOverride = (payload) async {
      calls.add(payload);
      throw _invalidOutput();
    };
    expect((await _run()).isOfflineEstimate, isTrue);
    expect(calls.length, 1, reason: '14 s - 1.5 s geocode - 1 s pause < 12 s');
    expect(geocodes, 1);
  });

  test('totalMs is measured from the tap', () async {
    GeminiGateway.callOverride = (payload) async => _usable();
    final tap = Stopwatch()..start();
    await Future<void>.delayed(const Duration(milliseconds: 400));
    await _run(picked: true, sinceTap: tap);
    final atResult = tap.elapsedMilliseconds;
    final t = GeminiAiService.lastTiming!;
    expect(t.totalMs, greaterThanOrEqualTo(400));
    expect((atResult - t.totalMs).abs(), lessThan(150));
    final line = logs.singleWhere((l) => l.startsWith('valuation timing '));
    final fields = jsonDecode(line.substring('valuation timing '.length)) as Map<String, dynamic>;
    expect(fields.keys.toSet(), {
      'country', 'geocode', 'geocodeMs', 'appCheck', 'appCheckMs', 'calls', 'status', 'sendMs', 'totalMs', 'outcome',
      'reason',
    });
    expect(fields['geocode'], 'skipped');
    expect(line, isNot(contains(_typed)));
  });

  test('lookupOnce: policy headers, one call per text, abandoned at the timeout, late answer ignored', () async {
    final service = LocationGeocodingService();
    final clients = <_FakeClient>[];
    LocationGeocodingService.clientFactoryForTesting = () {
      final c = _FakeClient(requests, delay: clients.isEmpty ? const Duration(milliseconds: 500) : Duration.zero);
      clients.add(c);
      return c;
    };
    await expectLater(service.lookupOnce(_typed, countryCode: 'EG', timeout: const Duration(milliseconds: 200)),
        throwsA(isA<TimeoutException>()));
    expect(clients.single.closed, isTrue, reason: 'the request is abandoned');
    await Future<void>.delayed(const Duration(milliseconds: 500)); // the late answer arrives and is dropped
    expect(await service.lookupOnce(_typed, countryCode: 'EG'), 'دجلة، المعادي، القاهرة');
    expect(requests.length, 2, reason: 'the late answer was not kept');
    expect(await service.lookupOnce(_typed, countryCode: 'EG'), 'دجلة، المعادي، القاهرة');
    expect(requests.length, 2, reason: 'the same text is not looked up again');
    final r = requests.last;
    expect(r.url.host, 'nominatim.openstreetmap.org');
    expect(r.headers['User-Agent'], startsWith('TashilAqar/'));
    expect(r.headers['Referer'], isNotEmpty);
  });

  testWidgets('an area picked from the suggestions skips the geocode, with no network call', (tester) async {
    GeminiAiService.geocodeOverride = null; // the real lookup path
    LocationGeocodingService.clientFactoryForTesting = () => _FakeClient(requests, delay: Duration.zero);
    GeminiGateway.callOverride = (payload) async => _usable();
    await tester.pumpWidget(_app(const SmartValuationDialog()));
    await tester.pumpAndSettle();
    final loc = AppLocalizations.of(tester.element(find.byType(SmartValuationDialog)));
    // Type something first, then pick a suggested area: the pick wins.
    await tester.enterText(find.byType(TextField).first, _typed);
    await tester.pump();
    final chip = find.descendant(of: find.byKey(const ValueKey('popularAreasWrap')), matching: find.byType(InkWell)).first;
    await tester.ensureVisible(chip);
    await tester.tap(chip);
    await tester.pump();
    final button = find.text(loc.tr('calculateFairRent'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    for (var i = 0; i < 40 && find.text(loc.tr('evaluateAnotherUnit')).evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text(loc.tr('evaluateAnotherUnit')), findsOneWidget);
    expect(GeminiAiService.lastTiming!.geocode, GeocodeOutcome.skipped);
    expect(requests, isEmpty);
    debugPrint = originalDebugPrint; // back before the widget-test invariant check
    await tester.pumpWidget(const SizedBox());
  });

  test('source: no dialog-side geocode, no fixed delay, no Gemini geocode in the valuation path', () {
    final dialog = File('lib/features/smart_valuation/smart_valuation_dialog.dart').readAsStringSync();
    final service = File('lib/core/services/gemini_ai_service.dart').readAsStringSync();
    expect(dialog, isNot(contains('milliseconds: 600')));
    expect(dialog, isNot(contains('verifyAndCorrectAddress')));
    expect(service, isNot(contains('verifyAndCorrectAddress')));
    expect(service, isNot(contains('GeminiFeature.geocoding')));
  });
}
