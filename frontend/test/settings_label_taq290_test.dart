import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/country_controller.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/widgets/public_header_navbar.dart';

Widget _app() => MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(useMaterial3: true),
      home: const Scaffold(appBar: PublicHeaderNavbar(), body: SizedBox()),
    );

String _label(Locale locale, String country) {
  final loc = AppLocalizations(locale);
  final name = country == 'AE' ? loc.tr('country_ae') : loc.tr('country_eg');
  final lang = switch (locale.languageCode) { 'ar' => 'العربية', 'hi' => 'हिन्दी', _ => 'English' };
  return '${loc.tr('settings')} ($name • $lang)';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    CountryController.currentCountry.value = 'EG';
    LocaleController.currentLocale.value = const Locale('ar');
  });
  tearDown(() {
    CountryController.currentCountry.value = 'EG';
    LocaleController.currentLocale.value = const Locale('ar');
  });

  for (final width in [400.0, 1400.0]) {
    testWidgets('TAQ-290 settings label follows country and language at once (width $width)', (tester) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();
      expect(find.byTooltip(_label(const Locale('ar'), 'EG')), findsOneWidget);

      // Country change.
      CountryController.currentCountry.value = 'AE';
      await tester.pump();
      expect(find.byTooltip(_label(const Locale('ar'), 'AE')), findsOneWidget);
      expect(find.byTooltip(_label(const Locale('ar'), 'EG')), findsNothing);

      // Language change.
      LocaleController.currentLocale.value = const Locale('en');
      await tester.pump();
      expect(find.byTooltip(_label(const Locale('en'), 'AE')), findsOneWidget);
      expect(find.byTooltip(_label(const Locale('ar'), 'AE')), findsNothing);
    });
  }
}
