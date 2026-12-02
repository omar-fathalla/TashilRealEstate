import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tashil_real_estate/core/services/crash_reporting_service.dart';
import 'package:tashil_real_estate/core/services/gemini_gateway.dart';
import 'package:tashil_real_estate/core/services/location/location_geocoding_service.dart';

// TAQ-370: a failed lookup never puts the typed address (or lat/lon) in a log line, and never
// sends it to crash reporting (Telemetry_Crashes) or as an uncaught (non-fatal) error.
const _secret = 'Zqxw Secret Lane 77';

void main() {
  final logs = <String>[];
  final uncaught = <Object>[];
  final telemetry = <Map<String, dynamic>>[];
  late DebugPrintCallback originalDebugPrint;

  setUp(() {
    logs.clear();
    uncaught.clear();
    telemetry.clear();
    originalDebugPrint = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) => logs.add(message ?? '');
    CrashReportingService().resetSession();
    CrashReportingService().recentErrors.value = [];
    CrashReportingService().writeOverride = (id, data) async => telemetry.add(data);
    CrashReportingService().uidOverride = () => null;
  });

  tearDown(() {
    debugPrint = originalDebugPrint;
    GeminiGateway.callOverride = null;
    CrashReportingService().writeOverride = null;
    CrashReportingService().uidOverride = null;
  });

  // Nominatim fails with an http error that carries the request URI, as on the device.
  http.Client failingClient() => MockClient((request) async => throw http.ClientException('Connection failed', request.url));

  Future<T> guarded<T>(Future<T> Function() body) {
    final done = Completer<T>();
    runZonedGuarded(() async {
      done.complete(await http.runWithClient(body, failingClient));
    }, (error, stack) {
      uncaught.add(error);
      if (!done.isCompleted) done.completeError(error, stack);
    });
    return done.future;
  }

  void expectNothingLeaked(List<String> secrets) {
    for (final line in logs) {
      for (final secret in secrets) {
        expect(line, isNot(contains(secret)), reason: 'log line: $line');
      }
      expect(line, isNot(contains('q=')));
      expect(line, isNot(contains('nominatim')));
    }
    expect(uncaught, isEmpty, reason: 'no uncaught (non-fatal) error');
    expect(CrashReportingService().recentErrors.value, isEmpty, reason: 'nothing recorded for crash reporting');
    expect(telemetry, isEmpty, reason: 'nothing written to Telemetry_Crashes');
  }

  test('searchLocation: Nominatim and Gemini fail; the logs hold only a tag and the error type', () async {
    // The Gemini answer is not JSON and quotes the address, so jsonDecode's FormatException holds it.
    GeminiGateway.callOverride = (payload) async => {
          'candidates': [
            {
              'content': {
                'parts': [
                  {'text': 'not json: $_secret'}
                ]
              }
            }
          ]
        };
    final result = await guarded(() => LocationGeocodingService().searchLocation(_secret, countryCode: 'EG'));
    expect(result, isNull);
    expect(logs.any((l) => l.startsWith('Geocoding search failed (')), isTrue, reason: logs.join('\n'));
    expect(logs.any((l) => l.startsWith('Gemini geocoding failed (')), isTrue, reason: logs.join('\n'));
    expectNothingLeaked([_secret, Uri.encodeComponent(_secret), 'Zqxw']);
  });

  test('reverseGeocode: the coordinates in the failed URI are not logged', () async {
    final result = await guarded(() => LocationGeocodingService().reverseGeocode(30.123456, 31.654321));
    expect(result, isNull);
    expect(logs, contains('Reverse geocoding failed (ClientException)'));
    expectNothingLeaked(['30.123456', '31.654321']);
  });

  test('source: no location log interpolates the error, the query or coordinates; no crash reporting', () {
    final leaky = RegExp(r'\$\{?(e|error|err|query|clean|uri|url|lat|lng|lon|addressQuery)\b(?!\.runtimeType)');
    final hits = <String>[];
    final files = Directory('lib/core/services/location').listSync().whereType<File>().where((f) => f.path.endsWith('.dart'));
    for (final file in files) {
      final lines = const LineSplitter().convert(file.readAsStringSync());
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (line.contains('debugPrint(') && leaky.hasMatch(line)) hits.add('${file.path}:${i + 1}: ${line.trim()}');
        if (RegExp(r'CrashReportingService|recordError|Crashlytics').hasMatch(line)) hits.add('${file.path}:${i + 1}: ${line.trim()}');
      }
    }
    expect(files, isNotEmpty);
    expect(hits, isEmpty, reason: hits.join('\n'));
  });
}
