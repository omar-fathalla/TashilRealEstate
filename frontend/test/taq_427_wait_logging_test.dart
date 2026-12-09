// TAQ-427: the app logs how long each AI call took on the phone (feature, status and milliseconds only),
// and the three languages say 40 seconds.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/services/gemini_gateway.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late DebugPrintCallback saved;
  late List<String> lines;
  setUp(() {
    saved = debugPrint;
    lines = [];
    debugPrint = (String? message, {int? wrapWidth}) {
      if (message != null) lines.add(message);
    };
  });
  tearDown(() {
    debugPrint = saved;
    GeminiGateway.callOverride = null;
  });

  test('a delivered answer logs its feature, status, elapsed time and the wait', () async {
    GeminiGateway.callOverride = (payload) async => {'candidates': []};
    await GeminiGateway.generate(
      feature: GeminiFeature.legalAdvisor,
      timeout: const Duration(seconds: 40),
      serverDeadline: const Duration(seconds: 40),
      request: {'contents': 'SECRET-CLAUSE-TEXT'},
    );
    final log = lines.where((l) => l.contains('[TAQ-427]')).toList();
    expect(log, hasLength(1));
    expect(log.single, matches(RegExp(r'^\[TAQ-427\] legal_advisor status=200 elapsed=\d+ms waits=40000ms$')));
    expect(lines.join('\n'), isNot(contains('SECRET-CLAUSE-TEXT')), reason: 'the request is never logged');
  });

  testWidgets('a call nobody answers logs status 504 at the wait', (tester) async {
    GeminiGateway.callOverride = (payload) => Completer<Object?>().future;
    final done = GeminiGateway.generate(
      feature: GeminiFeature.legalAdvisor,
      timeout: const Duration(seconds: 40),
      request: {'contents': 'x'},
    );
    await tester.pump(const Duration(seconds: 41));
    final r = await done;
    debugPrint = saved; // the test framework checks this before tearDown runs
    expect(r.statusCode, 504);
    expect(lines.where((l) => l.contains('[TAQ-427]') && l.contains('status=504') && l.contains('waits=40000ms')), hasLength(1));
  });

  test('the wait hint says 40 seconds in ar, en and hi', () {
    for (final code in ['ar', 'en', 'hi']) {
      final text = AppLocalizations(Locale(code)).tr('legalAuditWaitHint');
      expect(text, contains('40'), reason: code);
    }
  });
}

