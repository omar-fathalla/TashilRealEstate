import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/country_controller.dart';
import 'package:tashil_real_estate/core/widgets/public_header_navbar.dart';
import 'package:tashil_real_estate/features/financial_kpi_dashboard/models/financial_kpi_model.dart';
import 'package:tashil_real_estate/features/financial_kpi_dashboard/views/financial_kpi_dashboard_view.dart';
import 'package:tashil_real_estate/features/portfolio/services/portfolio_controller.dart';
import 'package:tashil_real_estate/features/portfolio/services/portfolio_data_service.dart';
import 'package:tashil_real_estate/features/requests/services/requests_service.dart';
import 'package:tashil_real_estate/features/super_admin/super_admin_dashboard.dart';

import 'support/portfolio_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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
        body: child,
      ),
    );
  }

  // TAQ-546: the dashboard is built from real records only, so these tests give it one lease.
  Future<PortfolioController> withOneLease(WidgetTester tester, {bool platform = false}) async {
    final c = PortfolioController(
      data: PortfolioDataService(backend: FakePortfolioBackend()
        ..superAdmin = platform
        ..leases = [lease('l1', start: '2020-01-01', end: '2099-12-31')]),
      requests: RequestsService(backend: FakeRequestsBackendForPortfolio()),
      includeRequests: false,
      platform: platform,
    );
    addTearDown(c.dispose);
    await tester.runAsync(() async {
      await c.start();
      await Future<void>.delayed(Duration.zero);
    });
    return c;
  }

  setUp(() => CountryController.setCountry('AE'));
  tearDown(() => CountryController.setCountry('EG'));

  group('Financial Roles & Admin Google AI Hub Suite Tests', () {
    testWidgets('Renders specific dashboard for Agency without role tabs', (tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final portfolio = await withOneLease(tester);
      await tester.pumpWidget(wrapWithApp(FinancialKpiDashboardView(role: FinancialPortalRole.agency, portfolio: portfolio)));
      await tester.pumpAndSettle();

      expect(find.text('مؤشرات الأداء المالي والعمولات للوكالة'), findsOneWidget);
      // TAQ-542: real records, so the executive report is offered.
      expect(find.text('التقرير المالي والتحليلي التنفيذي'), findsOneWidget);
    });

    testWidgets('Renders specific dashboard for SuperAdmin without role tabs', (tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final portfolio = await withOneLease(tester, platform: true);
      await tester.pumpWidget(wrapWithApp(FinancialKpiDashboardView(role: FinancialPortalRole.superAdmin, portfolio: portfolio)));
      await tester.pumpAndSettle();

      expect(find.text('مؤشرات الأداء المالي العام للمنصة'), findsOneWidget);
      // TAQ-542: real records, so the executive report is offered.
      expect(find.text('التقرير المالي والتحليلي التنفيذي'), findsOneWidget);
    });

    testWidgets('PublicHeaderNavbar does NOT show Google AI Hub or Financials in public header', (tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(wrapWithApp(const PublicHeaderNavbar(currentRoute: '/')));
      await tester.pumpAndSettle();

      // Ensure Google AI Hub and Financials are NOT present in the public header
      expect(find.text('خريطة Google AI والخدمات'), findsNothing);
      expect(find.text('الرسوم والمؤشرات المالية'), findsNothing);
    });

    testWidgets('SuperAdminDashboard includes Google AI Hub in desktop header and rail', (tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(wrapWithApp(const SuperAdminDashboard()));
      await tester.pumpAndSettle();

      // Verify Google AI Hub button is present in Super Admin
      expect(find.text('خريطة Google AI والخدمات'), findsWidgets);
    });
  });
}
