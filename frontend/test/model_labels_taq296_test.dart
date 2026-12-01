import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/services/gemini_gateway.dart';
import 'package:tashil_real_estate/core/widgets/active_ai_model_text.dart';

final _modelName = RegExp(r'Imagen|Gemini \d|Gemini (Flash|Pro|Vision|Live)|Gen \d|जेमिनी (फ्लैश|प्रो)');

void main() {
  group('TAQ-296 one model id, no marketing labels', () {
    test('no AR/EN/HI string names a model version or a simulated engine', () {
      const keys = [
        'geminiFlashEngine', 'geminiAnalyzingTitle', 'analyzingGeminiTitle', 'voiceBrokerThinking', 'bookedViaGeminiLive',
        'generatingVirtualStageProgress', 'afterStagingAi', 'geminiAggregatingFinancialMetrics', 'visionMaintenanceSubtitle',
        'geminiTranscribingAudio', 'transcribingStep2', 'voiceTranscriptionCompleted', 'geminiBrokerBadge', 'geminiBrokerThinking',
      ];
      for (final lang in ['ar', 'en', 'hi']) {
        final loc = AppLocalizations(Locale(lang));
        for (final k in keys) {
          expect(_modelName.hasMatch(loc.tr(k)), isFalse, reason: '$lang $k: ${loc.tr(k)}');
        }
      }
    });

    test('simulated features say Demo (simulated) in AR, EN and HI', () {
      expect(AppLocalizations(const Locale('en')).tr('demoSimulated'), 'Demo (simulated)');
      expect(AppLocalizations(const Locale('ar')).tr('demoSimulated'), 'عرض تجريبي (محاكاة)');
      expect(AppLocalizations(const Locale('hi')).tr('demoSimulated'), 'डेमो (सिम्युलेटेड)');
      for (final lang in ['ar', 'en', 'hi']) {
        final loc = AppLocalizations(Locale(lang));
        expect(loc.tr('visionMaintenanceSubtitle'), contains(loc.tr('demoSimulated').split(' ').first));
      }
    });

    testWidgets('every model label shows the same served id once the gateway records one', (tester) async {
      GeminiGateway.servedModel.value = null;
      for (final lang in ['ar', 'en', 'hi']) {
        LocaleController.currentLocale.value = Locale(lang);
        await tester.pumpWidget(MaterialApp(
          key: ValueKey(lang),
          home: const Scaffold(body: Column(children: [ActiveAiModelText(), ActiveAiModelText()])),
        ));
        await tester.pump();
        expect(find.text(AppLocalizations(Locale(lang)).tr('serverConfiguredModel')), findsNWidgets(2));
      }
      GeminiGateway.recordServedModel('gemini-3.6-flash');
      await tester.pump();
      expect(find.text('gemini-3.6-flash'), findsNWidgets(2));
      GeminiGateway.servedModel.value = null;
      LocaleController.currentLocale.value = const Locale('ar');
    });
  });
}
