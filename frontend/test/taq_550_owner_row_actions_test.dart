import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/country_controller.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/features/owner_portal/views/owner_properties_view.dart';

/// TAQ-550: on a narrow phone a long status pushed the last buttons of an owner's listing row off
/// the screen. They now go under the status when the line is too short.
void main() {
  Future<void> pump(WidgetTester tester, String lang, String country, double width, double scale) async {
    LocaleController.setLanguage(lang);
    CountryController.setCountry(country);
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(() => LocaleController.setLanguage('ar'));
    addTearDown(() => CountryController.setCountry('AE'));
    await tester.pumpWidget(MaterialApp(
      locale: Locale(lang),
      supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: const Scaffold(body: OwnerPropertiesView()),
    ));
    await tester.pumpAndSettle();
  }

  for (final lang in ['ar', 'en', 'hi']) {
    for (final width in [320.0, 360.0, 411.0]) {
      for (final scale in [1.0, 1.3]) {
        testWidgets('every row button is on screen ($lang, ${width.round()} wide, text x$scale)', (tester) async {
          for (final country in ['EG', 'AE']) {
            await pump(tester, lang, country, width, scale);
            final edit = find.byIcon(Icons.edit_outlined);
            expect(edit, findsWidgets);
            for (final element in edit.evaluate()) {
              // The whole joined button group of the row, not just this icon.
              final group = find
                  .ancestor(of: find.byElementPredicate((e) => e == element), matching: find.byType(ClipPath))
                  .first;
              final rect = tester.getRect(group);
              expect(rect.left, greaterThanOrEqualTo(0));
              expect(rect.right, lessThanOrEqualTo(width));
            }
            expect(tester.takeException(), isNull);
          }
        });
      }
    }
  }
}
