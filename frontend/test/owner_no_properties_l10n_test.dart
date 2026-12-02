// TAQ-248: the owner empty state showed the raw key "noPropertiesFound"
// because the key was missing from every language.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/country_controller.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/features/owner_portal/models/managed_property_model.dart';
import 'package:tashil_real_estate/features/owner_portal/services/property_lifecycle_service.dart';
import 'package:tashil_real_estate/features/owner_portal/utils/owner_country_filter.dart';
import 'package:tashil_real_estate/features/owner_portal/views/owner_properties_view.dart';

const _langs = ['ar', 'en', 'hi'];

String _tr(String key, String lang) => AppLocalizations(Locale(lang)).tr(key);

ManagedPropertyModel _prop(String id, String country) => ManagedPropertyModel(
      id: id,
      countryCode: country,
      currencyCode: country == 'AE' ? 'AED' : 'EGP',
      titles: const {'ar': 'شقة', 'en': 'Apartment', 'hi': 'अपार्टमेंट'},
      descriptions: const {'ar': 'وصف', 'en': 'Desc', 'hi': 'विवरण'},
      locations: const {'ar': 'دبي', 'en': 'Dubai', 'hi': 'दुबई'},
      cityCode: 'dubai',
      propertyTypeCode: 'apartment',
      unitNumber: '1',
      buildingName: 'B1',
      pricePerMonth: 1000,
      bedrooms: 1,
      bathrooms: 1,
      areaSqM: 50,
      image: '',
      imageUrls: const [],
    );

Widget _app(Locale locale) => MaterialApp(
      locale: locale,
      supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(useMaterial3: true),
      home: const Scaffold(body: OwnerPropertiesView()),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    PropertyLifecycleService().propertiesNotifier.value = [];
    LocaleController.setLanguage('ar');
    CountryController.setCountry('EG');
  });

  test('noPropertiesFound and the other-country hint exist in ar, en and hi', () {
    for (final key in ['noPropertiesFound', 'noPropertiesOtherCountryHint']) {
      for (final lang in _langs) {
        final value = _tr(key, lang);
        expect(value, isNot(key), reason: '$key/$lang');
        expect(value.trim(), isNotEmpty, reason: '$key/$lang');
      }
    }
    expect(_tr('noPropertiesFound', 'ar'), 'لا توجد عقارات في هذه الدولة');
  });

  test('every literal loc.tr key in the owner portal is translated', () {
    final keyPattern = RegExp(r"\.tr\('([^'$]+)'\)");
    final missing = <String>{};
    final files = Directory('lib/features/owner_portal')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    for (final file in files) {
      for (final m in keyPattern.allMatches(file.readAsStringSync())) {
        final key = m.group(1)!;
        // tr() returns the key when it is missing. Some English values equal
        // their key ("month"), so check Arabic and Hindi, whose values never
        // equal an ASCII key.
        for (final lang in const ['ar', 'hi']) {
          if (_tr(key, lang) == key) missing.add('$key/$lang (${file.path})');
        }
      }
    }
    expect(missing, isEmpty);
  });

  test('hasPropertiesInOtherCountry only flags owners whose properties are all elsewhere', () {
    expect(hasPropertiesInOtherCountry(const [], 'EG'), isFalse);
    expect(hasPropertiesInOtherCountry([_prop('a', 'AE')], 'EG'), isTrue);
    expect(hasPropertiesInOtherCountry([_prop('a', 'AE'), _prop('b', 'EG')], 'EG'), isFalse);
  });

  for (final lang in _langs) {
    testWidgets('owner properties empty state is translated ($lang)', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      LocaleController.setLanguage(lang);
      CountryController.setCountry('EG');
      PropertyLifecycleService().propertiesNotifier.value = [];

      await tester.pumpWidget(_app(Locale(lang)));
      await tester.pumpAndSettle();

      expect(find.text('noPropertiesFound'), findsNothing);
      expect(find.text(_tr('noPropertiesFound', lang)), findsWidgets);
      expect(find.byKey(const ValueKey('ownerPropertiesOtherCountryHint')), findsNothing);
    });
  }

  testWidgets('empty EG list hints that the owner has properties in another country', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    LocaleController.setLanguage('ar');
    CountryController.setCountry('EG');
    PropertyLifecycleService().propertiesNotifier.value = [_prop('uae-1', 'AE')];

    await tester.pumpWidget(_app(const Locale('ar')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('ownerPropertiesEmptyTitle')), findsOneWidget);
    expect(find.text(_tr('noPropertiesOtherCountryHint', 'ar')), findsOneWidget);
  });
}
