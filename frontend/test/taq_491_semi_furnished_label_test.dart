// TAQ-491 (Retest 26): a semi-furnished listing reads "Semi-Furnished" on the public card and in the
// comparison, never "Furnished" (AR, EN, HI). The server copy keeps isFurnished == true plus the
// "Semi Furnished" amenity written by the owner form.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/features/public_marketplace/models/property_item.dart';
import 'package:tashil_real_estate/features/public_marketplace/widgets/property_card.dart';

PropertyItem _public({required bool furnished, List<String> en = const [], List<String> ar = const [], List<String> hi = const []}) =>
    PropertyItem.fromMap({
      'titles': {'ar': 'شقة', 'en': 'Flat', 'hi': 'फ्लैट'},
      'countryCode': 'AE',
      'pricePerMonth': 9000,
      'isFurnished': furnished,
      'amenitiesMap': {'ar': ar, 'en': en, 'hi': hi},
    }, docId: 'QA-RETEST26-h1-copy');

final _semi = _public(
  furnished: true,
  ar: const ['نصف مفروش', 'تكييف مركزي'],
  en: const ['Semi Furnished', 'Central A/C'],
  hi: const ['अर्ध-सुसज्जित', 'केंद्रीय एसी'],
);

const _labels = {
  'ar': {'semi': 'نصف مفروش', 'full': 'مفروش'},
  'en': {'semi': 'Semi-Furnished', 'full': 'Furnished'},
  'hi': {'semi': 'अर्ध-सुसज्जित', 'full': 'सुसज्जित'},
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => LocaleController.currentLocale.value = const Locale('ar'));

  test('the server copy of a semi-furnished listing maps to semiFurnishedOption', () {
    expect(_semi.isFurnished, isTrue);
    expect(_semi.isSemiFurnished, isTrue);
    expect(_semi.furnishingLabelKey, 'semiFurnishedOption');
  });

  test('fully furnished and unfurnished keep their labels', () {
    expect(_public(furnished: true, en: const ['Fully Furnished']).furnishingLabelKey, 'furnished');
    expect(_public(furnished: false).furnishingLabelKey, 'unfurnished');
    // A stray amenity on an unfurnished listing does not make it semi-furnished.
    expect(_public(furnished: false, en: const ['Semi Furnished']).furnishingLabelKey, 'unfurnished');
  });

  test('any one language list marks it semi-furnished', () {
    expect(_public(furnished: true, hi: const ['अर्ध-सुसज्जित']).isSemiFurnished, isTrue);
    expect(_public(furnished: true, ar: const ['نصف مفروش']).isSemiFurnished, isTrue);
  });

  for (final lang in ['ar', 'en', 'hi']) {
    testWidgets('[$lang] the public card shows Semi-Furnished, not Furnished', (tester) async {
      tester.view.physicalSize = const Size(1000, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      LocaleController.currentLocale.value = Locale(lang);
      await tester.pumpWidget(MaterialApp(
        locale: Locale(lang),
        supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: ThemeData(useMaterial3: true),
        home: Scaffold(body: SingleChildScrollView(child: Center(child: SizedBox(width: 460, child: PropertyCard(property: _semi))))),
      ));
      await tester.pump();
      expect(find.text(_labels[lang]!['semi']!), findsOneWidget);
      expect(find.text(_labels[lang]!['full']!), findsNothing);
    });
  }
}
