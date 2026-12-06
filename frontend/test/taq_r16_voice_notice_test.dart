import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/features/fast_onboarding/utils/voice_fill_notice.dart';
import 'package:tashil_real_estate/features/fast_onboarding/widgets/voice_property_input_modal.dart';

Widget _app(Widget child, Locale locale) => MaterialApp(
      locale: locale,
      supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(body: child),
    );

Future<void> _pump(WidgetTester tester, (Widget, Locale) args) async {
  LocaleController.setLocale(args.$2); // the app text follows this, not only MaterialApp.locale
  await tester.pumpWidget(_app(args.$1, args.$2));
  await tester.pumpAndSettle();
}

final _arabic = RegExp(r'[\u0600-\u06FF]');

void main() {
  tearDown(() => LocaleController.setLocale(const Locale('ar')));

  // TAQ-374: the on-device fill shows the warning only; the AI fill shows the success text only.
  for (final code in ['ar', 'en', 'hi']) {
    for (final local in [true, false]) {
      testWidgets('TAQ-374 voice fill notice ($code, local=$local)', (tester) async {
        late AppLocalizations loc;
        await _pump(tester, (
          Builder(builder: (context) {
            loc = AppLocalizations.of(context);
            return TextButton(
              onPressed: () => showVoiceFillNotice(context, local: local),
              child: const Text('go'),
            );
          }),
          Locale(code),
        ));
        await tester.tap(find.text('go'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        final warning = loc.tr('aiFillLocalParserNotice');
        final success = loc.tr('voiceAutofillSuccessNotice');
        expect(warning, isNot(success));
        expect(find.text(warning), local ? findsOneWidget : findsNothing);
        expect(find.text(success), local ? findsNothing : findsOneWidget);
      });
    }
  }

  testWidgets('TAQ-374 a local notice is not replaced by a later success snackbar', (tester) async {
    await _pump(tester, (
      Builder(builder: (context) => TextButton(
            onPressed: () => showVoiceFillNotice(context, local: true),
            child: const Text('go'),
          )),
      const Locale('en'),
    ));
    await tester.tap(find.text('go'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(find.textContaining('simple on-device reader'), findsOneWidget);
    expect(find.textContaining('autofilled with AI'), findsNothing);
  });

  // TAQ-384: no Arabic labels in EN or HI, and the Arabic text is unchanged in AR.
  const keys = [
    'voiceMissLocation', 'voiceMissRent', 'voiceMissArea', 'voiceMissBedrooms', 'voiceMissBathrooms',
    'voiceMissFurnishing', 'voiceDetStudio', 'voiceDetBedrooms', 'voiceDetBathrooms', 'voiceDetUnit',
    'voiceDetFloor', 'voiceDetAreaType', 'voiceTypeVilla', 'voiceTypeStudio', 'voiceTypeChalet',
    'voiceTypePenthouse', 'voiceTypeOffice', 'voiceTypeApartment', 'voiceFurnFull', 'voiceFurnSemi',
    'voiceFurnNone', 'voiceAmParking', 'voiceAmAc', 'voiceAmPoolGym', 'voiceAmSecurity', 'voiceAmBalcony',
    'voiceAmPets', 'voiceAmNone', 'voiceChipBed1', 'voiceChipBed2', 'voiceChipBed3', 'voiceChipBed4',
    'voiceChipBath1', 'voiceChipBath2', 'voiceChipBath3', 'voiceChipFurnFull', 'voiceChipFurnSemi',
    'speechRecognitionNotSupportedDevice', 'voiceCurrencyAe', 'voiceCurrencyEg', 'voiceWordCount',
  ];
  for (final code in ['en', 'hi']) {
    testWidgets('TAQ-384 voice dialog strings have no Arabic ($code)', (tester) async {
      late AppLocalizations loc;
      await _pump(tester, (Builder(builder: (c) {
        loc = AppLocalizations.of(c);
        return const SizedBox();
      }), Locale(code)));
      for (final k in keys) {
        final v = loc.tr(k);
        expect(v, isNot(k), reason: '$k is missing in $code');
        expect(_arabic.hasMatch(v), isFalse, reason: '$k in $code has Arabic: $v');
      }
    });
  }

  testWidgets('TAQ-384 the Arabic labels are word for word what they were', (tester) async {
    late AppLocalizations loc;
    await _pump(tester, (Builder(builder: (c) {
      loc = AppLocalizations.of(c);
      return const SizedBox();
    }), const Locale('ar')));
    expect(loc.tr('voiceMissRent'), 'قيمة الإيجار الشهري المطلوب');
    expect(loc.tr('voiceMissBathrooms'), 'عدد الحمامات');
    expect(loc.tr('voiceChipBath1'), '1 حمام');
    expect(loc.tr('voiceDetBedrooms').replaceAll('{n}', '3'), '3 غرف نوم');
    expect(loc.tr('voiceCurrencyEg'), 'ج.م');
  });

  testWidgets('TAQ-384 voice dialog in English shows no Arabic text', (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await _pump(tester, (const VoicePropertyInputModal(), const Locale('en')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'apartment 90 sqm in Dubai Marina 2 bedrooms');
    await tester.pumpAndSettle();
    final texts = tester.widgetList<Text>(find.byType(Text)).map((t) => t.data ?? t.textSpan?.toPlainText() ?? '');
    // The three Egypt sample sentences (what to say) stay Arabic; everything else must not.
    final bad = texts.where((t) => _arabic.hasMatch(t) && !t.contains('جنيه')).toList();
    expect(bad, isEmpty, reason: 'Arabic text in the EN dialog: $bad');
  });
}
