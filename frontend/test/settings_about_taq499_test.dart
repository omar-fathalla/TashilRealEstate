import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/auth/role_session.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/widgets/app_settings_dialog.dart';

// TAQ-499: Settings names the operator (Switch Point), its Egypt CR, both offices and the support
// channels, in every language, for signed-out visitors too.
void main() {
  tearDown(() {
    RoleSession.instance.debugSet(RoleSessionStatus.signedOut);
    LocaleController.setLocale(const Locale('ar'));
  });

  for (final lang in ['ar', 'en', 'hi']) {
    testWidgets('TAQ-499: About section in $lang', (tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      LocaleController.setLocale(Locale(lang));
      RoleSession.instance.debugSet(RoleSessionStatus.signedOut);
      await tester.pumpWidget(MaterialApp(
        locale: Locale(lang),
        supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => AppSettingsDialog.show(context),
              child: const Text('open settings'),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('open settings'));
      await tester.pumpAndSettle();

      final section = find.byKey(const ValueKey('settingsAboutSection'));
      await tester.scrollUntilVisible(section, 300, scrollable: find.byType(Scrollable).last);
      expect(section, findsOneWidget);
      expect(find.descendant(of: section, matching: find.textContaining('Switch Point')), findsOneWidget);
      expect(find.descendant(of: section, matching: find.textContaining('32363')), findsOneWidget);
      for (final value in ['support@sw-point.com', '+971558715615', '+201211857725', 'www.sw-point.com']) {
        expect(find.descendant(of: section, matching: find.text(value)), findsOneWidget, reason: value);
      }
      for (final id in ['email', 'whatsapp', 'phone', 'website']) {
        expect(find.byKey(ValueKey('settingsAbout_$id')), findsOneWidget, reason: id);
      }
    });
  }
}
