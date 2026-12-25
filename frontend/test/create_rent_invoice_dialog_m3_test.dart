import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/country_controller.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/design_system/buttons/tashil_buttons.dart';
import 'package:tashil_real_estate/core/design_system/menus/tashil_menus.dart';
import 'package:tashil_real_estate/features/owner_portal/services/property_lifecycle_service.dart';
import 'package:tashil_real_estate/features/rent_collection/widgets/create_rent_invoice_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Widget buildTestDialog({Locale locale = const Locale('ar'), String country = 'EG'}) {
    LocaleController.setLocale(locale);
    CountryController.setCountry(country);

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
        ),
      ),
      home: const Scaffold(
        body: CreateRentInvoiceDialog(),
      ),
    );
  }

  // Signed out, the units are the app's own sample properties.
  setUp(() => PropertyLifecycleService().resetToSampleData());

  group('CreateRentInvoiceDialog M3 Tests', () {
    testWidgets('Renders in Arabic with pure translations, no raw keys, and shortened button label', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(buildTestDialog(locale: const Locale('ar'), country: 'EG'));
      await tester.pumpAndSettle();

      // Verify that no raw dictionary keys are shown
      expect(find.text('tenantDetailsTitle'), findsNothing);
      expect(find.text('district'), findsNothing);
      expect(find.text('tenantPhoneNumber'), findsNothing);
      expect(find.text('tenantEmail'), findsNothing);
      expect(find.text('gracePeriodDays 5'), findsNothing);

      // Verify Arabic localized titles and labels
      expect(find.text('بيانات المستأجر'), findsOneWidget);
      expect(find.text('الحي / المنطقة'), findsOneWidget);
      expect(find.text('رقم الهاتف / الجوال'), findsOneWidget);
      expect(find.text('البريد الإلكتروني'), findsOneWidget);
      expect(find.text('فترة السماح'), findsOneWidget);

      // Verify submit button has shortened label strictly without "وإرسال رابط السداد"
      expect(find.text('إصدار وتوثيق الفاتورة'), findsOneWidget);
      expect(find.textContaining('وإرسال رابط السداد'), findsNothing);

      // Verify TashilIconButton.close is present
      expect(find.byType(TashilIconButton), findsOneWidget);

      // Verify TashilDropdownMenu is used for registered units and grace period
      expect(find.byType(TashilDropdownMenu<String>), findsOneWidget);
      expect(find.byType(TashilDropdownMenu<int>), findsOneWidget);
    });

    testWidgets('Autofills fields when selecting a registered unit from dropdown', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(buildTestDialog(locale: const Locale('ar'), country: 'EG'));
      await tester.pumpAndSettle();

      // The first rented property, with the tenant recorded on it. A contract number is not
      // recorded on a property, so it is left for the user.
      expect(find.text('شقة فاخرة بالتجمع الخامس - النرجس'), findsOneWidget);
      expect(find.text('شقة 402'), findsOneWidget);
      expect(find.text('أحمد محمود القاضي'), findsOneWidget);
      expect(find.text('+20 101 234 5678'), findsOneWidget);
      expect(find.textContaining('EG-2026-'), findsNothing);

      await tester.tap(find.byType(TashilDropdownMenu<String>));
      await tester.pumpAndSettle();
      // The vacant chalet has no tenant to invoice.
      expect(find.text('شاليه بحري صف أول - أمواج'), findsNothing);
      await tester.tap(find.text('فيلا مستقلة بحمام سباحة - بيفرلي هيلز').last);
      await tester.pumpAndSettle();

      final villa = PropertyLifecycleService().propertiesNotifier.value.firstWhere((p) => p.id == 'prop-eg-102');
      expect(find.text('فيلا مستقلة بحمام سباحة - بيفرلي هيلز'), findsOneWidget);
      expect(find.text('فيلا 12'), findsOneWidget);
      expect(find.text('سارة خالد الدسوقي'), findsOneWidget);
      expect(find.text('+20 112 345 6789'), findsOneWidget);
      expect(find.text(villa.pricePerMonth.toStringAsFixed(0)), findsOneWidget);
    });

    testWidgets('Renders properly in English and UAE context', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(buildTestDialog(locale: const Locale('en'), country: 'AE'));
      await tester.pumpAndSettle();

      // Verify English labels and UAE defaults
      expect(find.text('Tenant Details'), findsOneWidget);
      expect(find.text('District / Area'), findsOneWidget);
      expect(find.text('Phone Number'), findsOneWidget);
      expect(find.text('Email Address'), findsOneWidget);
      expect(find.text('Grace Period'), findsOneWidget);
      expect(find.text('Issue & Authenticate Invoice'), findsOneWidget);

      expect(find.text('طارق عبد الله المنصوري'), findsOneWidget);
      expect(find.text('+971 50 123 4567'), findsOneWidget);
    });

    testWidgets('Renders properly in Hindi locale', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(buildTestDialog(locale: const Locale('hi'), country: 'EG'));
      await tester.pumpAndSettle();

      expect(find.text('किरायेदार का विवरण'), findsOneWidget);
      expect(find.text('जिला / क्षेत्र'), findsOneWidget);
      expect(find.text('फ़ोन नंबर'), findsOneWidget);
      expect(find.text('ईमेल पता'), findsOneWidget);
      expect(find.text('रियायत अवधि'), findsOneWidget);
      expect(find.text('चालान जारी और प्रमाणित करें'), findsOneWidget);
    });
  });
}
