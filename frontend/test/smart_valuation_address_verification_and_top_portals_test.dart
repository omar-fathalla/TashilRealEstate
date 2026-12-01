import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/services/gemini_ai_service.dart';
import 'package:tashil_real_estate/core/services/location/location_geocoding_service.dart';
import 'package:tashil_real_estate/core/design_system/loading/tashil_loading.dart';
import 'package:tashil_real_estate/features/smart_valuation/smart_valuation_dialog.dart';

Widget wrapWithApp(Widget child, {Locale locale = const Locale('ar')}) {
  return MaterialApp(
    locale: locale,
    supportedLocales: const [
      Locale('ar'),
      Locale('en'),
      Locale('hi'),
    ],
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF0F172A),
        primary: const Color(0xFF0F172A),
        secondary: const Color(0xFF3B82F6),
      ),
    ),
    home: Scaffold(
      body: Center(
        child: child,
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    LocaleController.currentLocale.value = const Locale('ar');
  });

  group('Google Maps Address Verification & Autocorrection Tests', () {
    test('LocationGeocodingService verifies and autocorrects Alexandria Gomrok address', () async {
      final service = LocationGeocodingService();
      
      // User typed exactly "37شارع الجمرك القديم الاسكندريه بحري"
      final result = await service.verifyAndCorrectAddress(
        '37شارع الجمرك القديم الاسكندريه بحري',
        countryCode: 'EG',
      );

      expect(result.isVerified, isTrue);
      expect(result.district, contains('الجمرك'));
      expect(result.city, contains('الإسكندرية'));
      expect(result.formattedAddress, contains('الجمرك'));
      expect(result.formattedAddress, contains('الإسكندرية'));
      // Must NEVER false-match Smouha
      expect(result.district.contains('سموحة'), isFalse);
      expect(result.formattedAddress.contains('سموحة'), isFalse);
    });

    test('LocationGeocodingService handles Sheikh Zayed, Tagamoa, and Dubai Downtown', () async {
      final service = LocationGeocodingService();

      final zayed = await service.verifyAndCorrectAddress('زايد الحي الثامن', countryCode: 'EG');
      expect(zayed.isVerified, isTrue);
      expect(zayed.city, contains('الجيزة'));

      final dubai = await service.verifyAndCorrectAddress('Downtown Dubai Boulevard', countryCode: 'AE');
      expect(dubai.isVerified, isTrue);
      expect(dubai.city, contains('دبي'));
    });
  });

  group('Top 4 Real Estate Portals & Gemini Grounding Tests', () {
    test('TAQ-259: offline valuation fallback in Egypt is indicative, with no invented comps', () async {
      final service = GeminiAiService();
      final valuation = await service.estimateRentalValue(
        countryCode: 'EG',
        cityOrArea: '37 شارع الجمرك القديم',
        propertyType: 'apartment',
        areaSqm: 90,
        bedrooms: 2,
        bathrooms: 1,
        finishingType: 'super_lux',
        isFurnished: false,
        specialAmenities: ['sea_view'],
        langCode: 'ar',
      );

      // TAQ-259: the offline estimate is labelled indicative: no comps, sources or accuracy claim.
      expect(valuation.isGrounded, isFalse);
      expect(valuation.verifiedAddress, contains('الجمرك'));
      expect(valuation.groundingSources, isEmpty);
      expect(valuation.comparableUnits, isEmpty);
      expect(valuation.confidenceScore, 0);
      expect(valuation.marketAnalysis, isNot(contains('92')));
      expect(valuation.marketAnalysis, contains('تقدير تقريبي دون اتصال'));
      expect(valuation.estimatedRent, greaterThan(0));
    });

    test('TAQ-259: offline valuation fallback in UAE is indicative, with no invented comps', () async {
      final service = GeminiAiService();
      final valuation = await service.estimateRentalValue(
        countryCode: 'AE',
        cityOrArea: 'Dubai Marina',
        propertyType: 'apartment',
        areaSqm: 110,
        bedrooms: 2,
        bathrooms: 2,
        finishingType: 'luxury',
        isFurnished: true,
        specialAmenities: ['sea_view', 'parking'],
        langCode: 'en',
      );

      expect(valuation.isGrounded, isFalse);
      expect(valuation.groundingSources, isEmpty);
      expect(valuation.comparableUnits, isEmpty);
      expect(valuation.marketAnalysis, contains('Rough offline estimate'));
    });
  });

  group('M3 Wavy Progress & Loading Indicator Suite Tests', () {
    testWidgets('TashilLinearProgressIndicator.wavy renders sinusoidal indeterminate track cleanly', (tester) async {
      await tester.pumpWidget(
        wrapWithApp(
          const SizedBox(
            width: 300,
            child: TashilLinearProgressIndicator.wavy(
              showStopIndicator: true,
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(TashilLinearProgressIndicator), findsOneWidget);
    });

    testWidgets('TashilLoadingIndicator renders organic M3 morphing clover without white hole', (tester) async {
      await tester.pumpWidget(
        wrapWithApp(
          const TashilLoadingIndicator.large(),
        ),
      );

      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(TashilLoadingIndicator), findsOneWidget);
    });
  });

  group('SmartValuationDialog Address & Portals Integration Tests', () {
    testWidgets('SmartValuationDialog verifies address and shows verified address card upon valuation', (tester) async {
      tester.view.physicalSize = const Size(1200, 950);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        wrapWithApp(
          const SmartValuationDialog(
            initialCity: '37 شارع الجمرك القديم',
            initialArea: 90,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify input contains address
      expect(find.text('37 شارع الجمرك القديم'), findsOneWidget);

      // Tap calculate fair rent
      final buttonFinder = find.text('السعر بالذكاء الاصطناعي');
      expect(buttonFinder, findsOneWidget);
      await tester.tap(buttonFinder);

      // Verify loading state is shown with progress indicator
      await tester.pump();
      expect(find.byType(TashilLinearProgressIndicator), findsOneWidget);
      expect(find.byType(TashilLoadingIndicator), findsOneWidget);

      // Settle delayed stages and computation
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();

      // TAQ-259: the address card says it is the address as entered, not a verified one.
      expect(find.text('العنوان كما أُدخل'), findsOneWidget);
      expect(find.text('العنوان المدقق والمطابق جغرافياً'), findsNothing);
      expect(find.text('خرائط Google والأحياء'), findsOneWidget);

      // TAQ-259: an offline estimate shows the indicative notice and claims no portal comps.
      expect(find.byKey(const ValueKey('valuationIndicativeNotice')), findsOneWidget);
      expect(find.text(AppLocalizations(const Locale('ar')).tr('googleSearchGroundingTitle')), findsNothing);
    });
  });
}
