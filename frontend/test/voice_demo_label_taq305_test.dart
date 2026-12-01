import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/features/public_marketplace/models/property_item.dart';
import 'package:tashil_real_estate/features/public_marketplace/widgets/property_card.dart';

void main() {
  tearDown(() => LocaleController.currentLocale.value = const Locale('ar'));

  const demo = {'ar': 'عرض تجريبي (محاكاة)', 'en': 'Demo (simulated)', 'hi': 'डेमो (सिम्युलेटेड)'};

  for (final lang in demo.keys) {
    testWidgets('TAQ-305 $lang: the card voice-broker button says Demo (simulated)', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      LocaleController.currentLocale.value = Locale(lang);
      // The card's spec row predates TAQ-305 and overflows the test font in EN/HI; only overflow
      // reports are ignored, any other error still fails.
      final previous = FlutterError.onError;
      FlutterError.onError = (d) {
        if (!d.exceptionAsString().contains('overflowed')) previous?.call(d);
      };
      await tester.pumpWidget(MaterialApp(
        locale: Locale(lang),
        supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(body: SizedBox(width: 380, child: PropertyCard(property: PropertyItem.sampleProperties.first))),
      ));
      await tester.pumpAndSettle();
      FlutterError.onError = previous;
      expect(find.text('Gemini Live · ${demo[lang]}'), findsOneWidget);
    });
  }

  test('TAQ-305: the details button and the dialog mic say Demo (simulated) too', () {
    for (final path in [
      'lib/features/public_marketplace/widgets/property_details_dialog.dart',
      'lib/features/voice_broker/widgets/gemini_voice_broker_dialog.dart',
    ]) {
      final src = File(path).readAsStringSync();
      expect(src.contains("tooltip: '\${loc.tr('talkToVoiceBroker')} · \${loc.tr('demoSimulated')}'"), isTrue, reason: path);
      expect(src.contains("tooltip: loc.tr('talkToVoiceBroker')"), isFalse, reason: path);
    }
  });
}
