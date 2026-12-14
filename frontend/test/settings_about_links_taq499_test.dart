import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/auth/role_session.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/widgets/app_settings_dialog.dart';

// TAQ-499 (TAQ-511, TAQ-512): About values line up with their titles in every language and size,
// and a link that no app can open shows a message instead of failing silently.
void main() {
  final originalOpenLink = AppSettingsDialog.openLink;
  tearDown(() {
    AppSettingsDialog.openLink = originalOpenLink;
    RoleSession.instance.debugSet(RoleSessionStatus.signedOut);
    LocaleController.setLocale(const Locale('ar'));
  });

  Future<void> openAbout(WidgetTester tester, String lang, Size size) async {
    tester.view.physicalSize = size;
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
    await tester.scrollUntilVisible(find.byKey(const ValueKey('settingsAboutSection')), 300,
        scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();
  }

  const sizes = {'phone': Size(390, 844), 'desktop': Size(1280, 2400)};

  for (final lang in ['ar', 'en', 'hi']) {
    for (final entry in sizes.entries) {
      testWidgets('TAQ-511: About values sit at their title edge ($lang ${entry.key})', (tester) async {
        await openAbout(tester, lang, entry.value);
        for (final id in ['email', 'whatsapp', 'phone', 'website']) {
          final tile = find.byKey(ValueKey('settingsAbout_$id'));
          final texts = find.descendant(of: tile, matching: find.byType(Text));
          final title = tester.getRect(texts.at(0));
          final value = tester.getRect(texts.at(1));
          if (lang == 'ar') {
            expect(value.right, closeTo(title.right, 1.0), reason: '$id right edge');
          } else {
            expect(value.left, closeTo(title.left, 1.0), reason: '$id left edge');
          }
        }
      });
    }
  }

  const failed = {
    'ar': 'لا يوجد تطبيق على جهازك يمكنه فتح هذا الرابط',
    'en': 'No app on this device can open this link.',
    'hi': 'इस डिवाइस पर कोई ऐप यह लिंक नहीं खोल सकता।',
  };
  for (final lang in ['ar', 'en', 'hi']) {
    testWidgets('TAQ-512: a link no app can open shows a visible message ($lang, phone)', (tester) async {
      Uri? tried;
      AppSettingsDialog.openLink = (uri) async {
        tried = uri;
        return false;
      };
      await openAbout(tester, lang, sizes['phone']!);
      await tester.ensureVisible(find.byKey(const ValueKey('settingsAbout_email')));
      await tester.tap(find.byKey(const ValueKey('settingsAbout_email')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(tried, Uri(scheme: 'mailto', path: 'support@sw-point.com'));
      expect(find.text(failed[lang]!).hitTestable(), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      expect(find.text(failed[lang]!), findsNothing);
    });
  }

  testWidgets('TAQ-512: a link that opens shows no message', (tester) async {
    AppSettingsDialog.openLink = (uri) async => true;
    await openAbout(tester, 'en', sizes['phone']!);
    await tester.ensureVisible(find.byKey(const ValueKey('settingsAbout_phone')));
    await tester.tap(find.byKey(const ValueKey('settingsAbout_phone')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('settingsAboutLinkFailed')), findsNothing);
  });
}
