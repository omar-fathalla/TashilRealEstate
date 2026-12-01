import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/services/gemini_gateway.dart';
import 'package:tashil_real_estate/core/widgets/active_ai_model_text.dart';

void main() {
  tearDown(() {
    LocaleController.currentLocale.value = const Locale('ar');
    GeminiGateway.servedModel.value = null;
  });

  testWidgets('TAQ-302: the model chip follows a language switch without its parent rebuilding', (tester) async {
    GeminiGateway.servedModel.value = null;
    LocaleController.currentLocale.value = const Locale('ar');
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: ActiveAiModelText())));
    expect(find.text('النموذج المُعدّ على الخادم'), findsOneWidget);

    LocaleController.currentLocale.value = const Locale('en');
    await tester.pump();
    expect(find.text('Server-configured model'), findsOneWidget);

    LocaleController.currentLocale.value = const Locale('hi');
    await tester.pump();
    expect(find.text('सर्वर पर सेट मॉडल'), findsOneWidget);

    // After an AI call the served model id shows in every language.
    GeminiGateway.servedModel.value = 'gemini-x';
    await tester.pump();
    expect(find.text('gemini-x'), findsOneWidget);
  });
}
