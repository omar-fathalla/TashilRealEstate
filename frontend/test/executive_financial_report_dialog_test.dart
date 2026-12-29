import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/country_controller.dart';
import 'package:tashil_real_estate/features/executive_reporting/models/executive_report_model.dart';
import 'package:tashil_real_estate/features/executive_reporting/widgets/executive_financial_report_dialog.dart';
import 'package:tashil_real_estate/features/financial_kpi_dashboard/models/financial_kpi_model.dart';
import 'package:tashil_real_estate/features/financial_kpi_dashboard/views/financial_kpi_dashboard_view.dart';
import 'package:tashil_real_estate/features/portfolio/models/portfolio_models.dart';
import 'package:tashil_real_estate/features/portfolio/services/portfolio_controller.dart';
import 'package:tashil_real_estate/features/portfolio/services/portfolio_data_service.dart';

import 'support/portfolio_fakes.dart';

final _now = DateTime(2026, 8, 20);

/// Three leases: l1 paid July but not August, l2 is Egyptian, l3 is ended.
FakePortfolioBackend _backend() => FakePortfolioBackend()
  ..leases = [
    lease('l1', start: '2026-05-01', end: '2026-09-30', rent: 8000),
    lease('l2', start: '2026-07-01', end: '2027-06-30', rent: 5000, country: 'EG'),
    lease('l3', start: '2025-08-01', end: '2026-07-31', rent: 3000, status: 'expired', title: 'Old Flat'),
  ]
  ..transactions = [
    PortfolioTransaction(id: 'l1_2026-07', leaseId: 'l1', period: '2026-07', amount: 8000, status: 'paid', paidAt: DateTime(2026, 7, 2)),
    PortfolioTransaction(id: 'l1_2026-05', leaseId: 'l1', period: '2026-05', amount: 8000, status: 'paid', paidAt: DateTime(2026, 5, 2)),
  ]
  ..invoices = [
    const PortfolioInvoice(invoiceNumber: 'INV-1', leaseId: 'l1', transactionId: 'l1_2026-07', amount: 8000, ownerPayout: 7600),
  ];

/// TAQ-542: the executive report shows the manager's own records and nothing else.
void main() {
  setUp(() => CountryController.setCountry('AE'));
  tearDown(() => CountryController.setCountry('EG'));

  Future<PortfolioController> controller(FakePortfolioBackend backend) async {
    final c = PortfolioController(data: PortfolioDataService(backend: backend), includeRequests: false);
    addTearDown(c.dispose);
    await c.start();
    await Future<void>.delayed(Duration.zero);
    return c;
  }

  group('ReportPeriod', () {
    test('offers the last four quarters and the current year', () {
      expect(ReportPeriod.availableAt(DateTime(2026, 8, 20)).map((p) => p.label), ['Q3 2026', 'Q2 2026', 'Q1 2026', 'Q4 2025', '2026']);
      expect(ReportPeriod.availableAt(DateTime(2027, 1, 1)).map((p) => p.label), ['Q1 2027', 'Q4 2026', 'Q3 2026', 'Q2 2026', '2027']);
      expect(ReportPeriod.availableAt(DateTime(2026, 12, 31)).first, const ReportPeriod(2026, 4));
    });
  });

  group('ExecutiveFinancialReport.compute', () {
    Future<ExecutiveFinancialReport> compute(ReportPeriod period, {String country = 'AE', FakePortfolioBackend? backend}) async =>
        ExecutiveFinancialReport.compute((await controller(backend ?? _backend())).snapshot, countryCode: country, period: period, now: _now);

    test('counts the rent of the period, the fees withheld and the arrears', () async {
      final report = await compute(const ReportPeriod(2026, 3));
      // July paid, August overdue, September due within 30 days.
      expect(report.rentDue, 24000);
      expect(report.rentCollected, 8000);
      expect(report.netToOwners, 7600);
      expect(report.fees, 400);
      expect(report.overdue, 8000);
      expect(report.collectionRate, closeTo(33.33, 0.01));
      expect(report.months.map((m) => (m.month, m.due, m.collected)), [(7, 8000, 8000), (8, 8000, 0), (9, 8000, 0)]);
      expect(report.activeLeases, 1);
      expect(report.monthlyRent, 8000);
    });

    test('another period gives other figures', () async {
      final report = await compute(const ReportPeriod(2026, 2));
      expect(report.rentDue, 16000); // May and June; April is before the lease
      expect(report.rentCollected, 8000);
      expect(report.months.map((m) => m.month), [4, 5, 6]);
      final year = await compute(const ReportPeriod(2026));
      expect(year.rentCollected, 16000);
      expect(year.months.last.month, 9); // no rows for months not due yet
    });

    test('keeps the countries apart', () async {
      final report = await compute(const ReportPeriod(2026, 3), country: 'EG');
      expect(report.activeLeases, 1);
      expect(report.monthlyRent, 5000);
      expect(report.rentCollected, 0);
    });

    test('has no collection rate when nothing was due', () async {
      final report = await compute(const ReportPeriod(2025, 4));
      expect(report.rentDue, 0);
      expect(report.collectionRate, isNull);
    });

    test('lists only active leases that end within 90 days, soonest first', () async {
      final backend = FakePortfolioBackend()
        ..leases = [
          lease('in-90', end: '2026-11-18'),
          lease('in-91', end: '2026-11-19'),
          lease('today', end: '2026-08-20'),
          lease('past', end: '2026-08-19'),
          lease('draft', end: '2026-09-01', status: 'draft'),
          lease('no-date', end: ''),
        ];
      final report = await compute(const ReportPeriod(2026, 3), backend: backend);
      expect(report.expiringLeases.map((e) => (e.lease.id, e.daysRemaining)), [('today', 0), ('in-90', 90)]);
    });
  });

  group('ExecutiveFinancialReportDialog', () {
    Future<void> open(WidgetTester tester, PortfolioController c, {Locale locale = const Locale('en'), Size size = const Size(1400, 1000)}) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(testApp(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => ExecutiveFinancialReportDialog.show(context, c, now: _now),
            child: const Text('open report'),
          ),
        ),
        locale: locale,
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('open report'));
      await tester.pumpAndSettle();
    }

    testWidgets('shows the real figures and follows the period', (tester) async {
      final c = (await tester.runAsync(() => controller(_backend())))!;
      await open(tester, c);
      expect(find.text('33.3%'), findsOneWidget);
      expect(find.textContaining('Fees withheld: 400'), findsOneWidget);
      expect(find.text('Marina Tower 1204 • Tenant: Tenant l1'), findsOneWidget);
      expect(find.text('41 days remaining'), findsOneWidget);
      expect(find.text('Lease End Date: 2026-09-30'), findsOneWidget);

      await tester.tap(find.text('Q3 2026'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Q2 2026').last);
      await tester.pumpAndSettle();
      expect(find.text('50.0%'), findsOneWidget);
      expect(find.textContaining('May 2026'), findsOneWidget);
    });

    testWidgets('makes no claim the platform has no data for', (tester) async {
      final c = (await tester.runAsync(() => controller(_backend())))!;
      await open(tester, c);
      for (final claim in ['Gemini', 'Cap Rate', 'Cash-on-Cash', 'ROI', 'NOI', '14.2%', 'Acquisition']) {
        expect(find.textContaining(claim), findsNothing, reason: claim);
      }
    });

    testWidgets('a portfolio with nothing in it shows zeros and no lease', (tester) async {
      final c = (await tester.runAsync(() => controller(FakePortfolioBackend())))!;
      await open(tester, c);
      expect(find.text('—'), findsOneWidget);
      expect(find.text('No active lease ends within 90 days.'), findsOneWidget);
    });

    testWidgets('offers no figures when the records could not be read', (tester) async {
      final c = (await tester.runAsync(() => controller(FakePortfolioBackend()..failStreams = true)))!;
      await open(tester, c);
      expect(find.text('Could not load your data'), findsOneWidget);
      expect(find.text('Rent Collection Efficiency'), findsNothing);
      expect(find.text('Export PDF Report'), findsNothing);
    });

    for (final (locale, texts) in [
      (const Locale('ar'), ['كفاءة تحصيل الإيجار', 'صافي الملاك بعد الرسوم', 'مشاركة موجز واتساب', 'تحميل تقرير PDF', 'تصدير إكسل CSV']),
      (const Locale('hi'), ['किराया संग्रह दक्षता', 'शुल्क के बाद मालिकों को शुद्ध राशि', 'व्हाट्सएप सारांश साझा करें']),
    ]) {
      testWidgets('is translated in ${locale.languageCode}, with no raw keys', (tester) async {
        final c = (await tester.runAsync(() => controller(_backend())))!;
        await open(tester, c, locale: locale);
        for (final text in texts) {
          expect(find.text(text), findsOneWidget, reason: text);
        }
        expect(find.textContaining(RegExp(r'^(exec|lease|rent|gross|total|expected|active)[A-Z]')), findsNothing);
      });
    }
  });

  group('the report button', () {
    final button = find.text('Executive Financial & Analytics Report');

    Future<void> show(WidgetTester tester, FinancialPortalRole role, PortfolioController? c) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1400, 2000);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(testApp(FinancialKpiDashboardView(role: role, portfolio: c)));
      await tester.pumpAndSettle();
    }

    testWidgets('opens the report on the dashboard\'s own records', (tester) async {
      final backend = FakePortfolioBackend()..leases = [lease('l1', start: '2020-01-01', end: '2099-12-31')];
      final c = (await tester.runAsync(() => controller(backend)))!;
      await show(tester, FinancialPortalRole.agency, c);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.byType(ExecutiveFinancialReportDialog), findsOneWidget);
      expect(find.text('Expected Monthly Rent: 8,000'), findsOneWidget);
    });

    testWidgets('is not offered over sample figures', (tester) async {
      for (final role in [FinancialPortalRole.agency, FinancialPortalRole.superAdmin]) {
        await show(tester, role, null);
        expect(button, findsNothing);
        final signedOut = (await tester.runAsync(() => controller(FakePortfolioBackend(signedIn: false, agency: ''))))!;
        await show(tester, role, signedOut);
        expect(button, findsNothing);
      }
    });
  });
}
