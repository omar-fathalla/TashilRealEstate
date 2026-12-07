import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/design_system/snackbars/tashil_snackbars.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/features/fast_onboarding/utils/voice_fill_notice.dart';

Future<void> _pump(WidgetTester tester, Widget child, Locale locale) async {
  LocaleController.setLocale(locale);
  await tester.pumpWidget(MaterialApp(
    locale: locale,
    supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: Scaffold(body: child),
  ));
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() => LocaleController.setLocale(const Locale('ar')));

  // TAQ-385 / TAQ-386: the whole warning, in the form, in every language.
  for (final code in ['ar', 'en', 'hi']) {
    testWidgets('TAQ-385 banner shows the full warning ($code) and closes', (tester) async {
      var closed = false;
      await _pump(tester, VoiceLocalFillBanner(onClose: () => closed = true), Locale(code));
      final text = AppLocalizations(Locale(code)).tr('aiFillLocalParserNotice');
      final shown = tester.widget<Text>(find.text(text));
      expect(shown.maxLines, isNull);
      expect(shown.overflow, isNull);
      await tester.tap(find.byIcon(Icons.close_rounded));
      expect(closed, isTrue);
    });
  }

  testWidgets('TAQ-385 a later snackbar (location found) does not remove the banner', (tester) async {
    await _pump(
      tester,
      Builder(builder: (context) => Column(children: [
            VoiceLocalFillBanner(onClose: () {}),
            TextButton(
              onPressed: () => TashilSnackBar.showSuccess(context: context, message: 'Property location detected'),
              child: const Text('locate'),
            ),
          ])),
      const Locale('en'),
    );
    await tester.tap(find.text('locate'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 20));
    expect(find.textContaining('Check every field before publishing.'), findsOneWidget);
  });

  testWidgets('TAQ-386 snackbar messages allow 4 lines', (tester) async {
    await _pump(
      tester,
      Builder(builder: (context) => TextButton(
            onPressed: () => TashilSnackBar.showWarning(context: context, message: 'long message'),
            child: const Text('go'),
          )),
      const Locale('en'),
    );
    await tester.tap(find.text('go'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.widget<Text>(find.text('long message')).maxLines, 4);
  });

  group('TAQ-387 / TAQ-284 description after a fill', () {
    test('no description: suggest one', () {
      expect(suggestDescriptionAfterFill(isEditing: false, hasDescription: false, untouchedAiDescription: false, hasSpecs: true), isTrue);
    });
    test('the AI text from the first fill, untouched: write a new one', () {
      expect(suggestDescriptionAfterFill(isEditing: false, hasDescription: true, untouchedAiDescription: true, hasSpecs: true), isTrue);
    });
    test('text the user wrote or changed: keep it', () {
      expect(suggestDescriptionAfterFill(isEditing: false, hasDescription: true, untouchedAiDescription: false, hasSpecs: true), isFalse);
    });
    test('editing a listing: never', () {
      expect(suggestDescriptionAfterFill(isEditing: true, hasDescription: true, untouchedAiDescription: true, hasSpecs: true), isFalse);
      expect(suggestDescriptionAfterFill(isEditing: true, hasDescription: false, untouchedAiDescription: false, hasSpecs: true), isFalse);
    });
    test('nothing to describe: no', () {
      expect(suggestDescriptionAfterFill(isEditing: false, hasDescription: false, untouchedAiDescription: false, hasSpecs: false), isFalse);
    });
  });
}
