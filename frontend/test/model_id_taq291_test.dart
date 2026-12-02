import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/services/gemini_gateway.dart';

void main() {
  test('TAQ-291: only a plain model id is kept from the server response', () {
    GeminiGateway.servedModel.value = null;
    GeminiGateway.recordServedModel('https://generativelanguage.googleapis.com/v1beta');
    GeminiGateway.recordServedModel('AIzaFakeKeyValue123');
    GeminiGateway.recordServedModel({'model': 'x'});
    expect(GeminiGateway.servedModel.value, isNull);
    GeminiGateway.recordServedModel('gemini-3.5-flash');
    expect(GeminiGateway.servedModel.value, 'gemini-3.5-flash');
  });

  test('TAQ-291: l10n strings no longer name a hard-coded model version', () {
    for (final lang in ['ar', 'en', 'hi']) {
      final loc = AppLocalizations(Locale(lang));
      for (final key in ['geminiTranscribingAudio', 'transcribingStep2', 'voiceTranscriptionCompleted', 'geminiBrokerBadge', 'geminiBrokerThinking']) {
        expect(loc.tr(key), isNot(contains('3.8')), reason: '$lang $key');
      }
    }
  });
}

