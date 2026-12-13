// TAQ-435 (Retest 19 LOW-Z): the legal advisor shows the model and grounding chips only for a
// result. A dialog with no result (first open or reopened) must not show a previous run's chips.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/country_controller.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/services/gemini_gateway.dart';
import 'package:tashil_real_estate/core/widgets/active_ai_model_text.dart';
import 'package:tashil_real_estate/features/legal_ai_advisor/widgets/ai_legal_clause_advisor_dialog.dart';

Widget _app(Widget child, Locale locale) => MaterialApp(
      locale: locale,
      supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    CountryController.setCountry('EG');
    LocaleController.currentLocale.value = const Locale('ar');
  });
  tearDown(() => GeminiGateway.servedModel.value = null);

  for (final code in ['ar', 'en', 'hi']) {
    testWidgets('$code: a reopened dialog with no result shows no chips, even after an earlier AI answer', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      LocaleController.currentLocale.value = Locale(code);
      // an earlier run already named the served model, as it does on the device
      GeminiGateway.servedModel.value = 'gemini-3.6-flash';

      await tester.pumpWidget(_app(const AiLegalClauseAdvisorDialog(), Locale(code)));
      await tester.pumpAndSettle();
      expect(find.text('Google Search Grounded'), findsNothing);
      expect(find.byType(ActiveAiModelText), findsNothing);
      expect(find.text('gemini-3.6-flash'), findsNothing);

      // close and open it again: still no chips
      await tester.pumpWidget(_app(const SizedBox.shrink(), Locale(code)));
      await tester.pumpWidget(_app(const AiLegalClauseAdvisorDialog(), Locale(code)));
      await tester.pumpAndSettle();
      expect(find.text('Google Search Grounded'), findsNothing);
      expect(find.text('gemini-3.6-flash'), findsNothing);
    });
  }
}
