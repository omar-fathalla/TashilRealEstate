import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/auth/role_session.dart';
import 'package:tashil_real_estate/core/config/demo_data.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/country_controller.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/features/public_marketplace/models/property_item.dart';
import 'package:tashil_real_estate/features/public_marketplace/public_marketplace_screen.dart';
import 'package:tashil_real_estate/features/public_marketplace/repositories/property_repository.dart';

/// TAQ-240: the live marketplace never shows the hard-coded sample listings (fake agency, working
/// contact and booking buttons). Only published Firestore listings appear, or an empty state.
void main() {
  group('PropertyRepository seed', () {
    test('a normal build seeds no listings in any country', () {
      expect(DemoData.enabled, isFalse);
      final cache = PropertyRepository.initialCache(demo: DemoData.enabled);
      expect(cache.values.every((list) => list.isEmpty), isTrue);
    });

    test('the samples appear only behind the explicit DEMO_DATA flag', () {
      final cache = PropertyRepository.initialCache(demo: true);
      expect(cache['EG'], isNotEmpty);
      expect(cache['AE'], isNotEmpty);
    });

    test('the shared repository holds none of the sample listings', () {
      final repo = PropertyRepository();
      for (final sample in PropertyItem.sampleProperties) {
        expect(repo.getPropertyById(sample.id), isNull, reason: sample.id);
      }
      expect(repo.getPropertiesByCountry('EG'), isEmpty);
      expect(repo.getPropertiesByCountry('AE'), isEmpty);
    });
  });

  group('marketplace screen with no published listings', () {
    tearDown(() {
      LocaleController.setLocale(const Locale('ar'));
      CountryController.setCountry('EG');
      RoleSession.instance.debugSet(RoleSessionStatus.signedOut);
    });

    Future<void> pumpMarketplace(WidgetTester tester, Locale locale) async {
      tester.view.physicalSize = const Size(1400, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      LocaleController.setLocale(locale);
      RoleSession.instance.debugSet(RoleSessionStatus.signedOut);
      await tester.pumpWidget(MaterialApp(
        locale: locale,
        supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: ThemeData(useMaterial3: true),
        home: const PublicMarketplaceScreen(),
      ));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    for (final country in ['EG', 'AE']) {
      for (final lang in ['ar', 'en']) {
        testWidgets('[$country/$lang] shows the empty state, no fake listing and no contact or booking button', (tester) async {
          CountryController.setCountry(country);
          await pumpMarketplace(tester, Locale(lang));
          final loc = AppLocalizations(Locale(lang));
          expect(find.byKey(const ValueKey('marketplaceEmpty')), findsOneWidget);
          expect(find.text(loc.tr('marketplaceEmptyTitle')), findsOneWidget);
          expect(find.text('${loc.tr('availableUnits')} (0)'), findsOneWidget);
          expect(find.text(loc.tr('noResultsTitle')), findsNothing);
          for (final sample in PropertyItem.sampleProperties) {
            expect(find.text(sample.getTitle(lang)), findsNothing, reason: sample.id);
            expect(find.textContaining(sample.getAgencyName(lang)), findsNothing, reason: sample.id);
          }
          expect(find.textContaining('سكون لإدارة العقارات'), findsNothing);
        });
      }
    }
  });
}
