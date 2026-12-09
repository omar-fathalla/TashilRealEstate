import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/services/gemini_gateway.dart';
import 'package:tashil_real_estate/features/fast_onboarding/services/gemini_onboarding_service.dart';
import 'package:tashil_real_estate/features/legal_ai_advisor/models/legal_advisor_model.dart';
import 'package:tashil_real_estate/features/legal_ai_advisor/services/ai_legal_advisor_service.dart';

/// TAQ-409: the legal audit waits 40 s (TAQ-427; it was 30 s, before that 10 s) and tells the server its deadline, so a grounded
/// audit that takes 10-12 s is delivered, and a call the app gives up on is refunded by the server.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => GeminiGateway.callOverride = null);

  Object? aiAnswer() => {
        'candidates': [
          {
            'content': {
              'parts': [
                {'text': jsonEncode({'riskLevel': 'compliant', 'legalValidityScore': 0.9})}
              ]
            }
          }
        ],
      };

  test('the timeouts are 40 s for the legal audit and 15 s for the voice fill', () {
    expect(AiLegalAdvisorService.legalAuditTimeout, const Duration(seconds: 40));
    expect(GeminiOnboardingService.voiceFillTimeout, const Duration(seconds: 15));
  });

  test('the legal audit tells the server how long it waits', () async {
    Map<String, dynamic>? sent;
    GeminiGateway.callOverride = (payload) async {
      sent = Map<String, dynamic>.from(payload);
      return aiAnswer();
    };
    await AiLegalAdvisorService().auditAndRefineClause(clauseDraft: 'تركيب كاميرات مراقبة', countryCode: 'EG');
    expect(sent?['feature'], 'legal_advisor');
    expect(sent?['deadlineMs'], 40000);
  });

  testWidgets('an answer after 12 s is the AI result, not the offline one', (tester) async {
    GeminiGateway.callOverride = (payload) => Future<Object?>.delayed(const Duration(seconds: 12), aiAnswer);
    LegalClauseAuditResult? result;
    AiLegalAdvisorService()
        .auditAndRefineClause(clauseDraft: 'تركيب كاميرات مراقبة', countryCode: 'EG')
        .then((r) => result = r);
    await tester.pump(const Duration(seconds: 11));
    expect(result, isNull, reason: 'still waiting at 11 s (it gave up at 10 s before)');
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(result, isNotNull);
    expect(result!.isOffline, isFalse);
  });

  testWidgets('no answer: the offline result comes at 40 s, not before', (tester) async {
    GeminiGateway.callOverride = (payload) => Completer<Object?>().future;
    LegalClauseAuditResult? result;
    AiLegalAdvisorService()
        .auditAndRefineClause(clauseDraft: 'تركيب كاميرات مراقبة', countryCode: 'EG')
        .then((r) => result = r);
    await tester.pump(const Duration(seconds: 39));
    expect(result, isNull);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(result, isNotNull);
    expect(result!.isOffline, isTrue);
  });

  test('the wait hint exists in ar, en and hi', () {
    for (final code in ['ar', 'en', 'hi']) {
      final text = AppLocalizations(Locale(code)).tr('legalAuditWaitHint');
      expect(text, isNot('legalAuditWaitHint'), reason: code);
      expect(text, contains('40'), reason: code);
      expect(text, isNot(contains('30')), reason: code);
    }
  });
}
