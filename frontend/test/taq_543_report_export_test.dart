import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/country_controller.dart';
import 'package:tashil_real_estate/core/services/files/file_export.dart';
import 'package:tashil_real_estate/features/executive_reporting/models/executive_report_model.dart';
import 'package:tashil_real_estate/features/executive_reporting/services/executive_report_export.dart';
import 'package:tashil_real_estate/features/executive_reporting/widgets/executive_financial_report_dialog.dart';
import 'package:tashil_real_estate/features/portfolio/models/portfolio_models.dart';
import 'package:tashil_real_estate/features/portfolio/services/portfolio_controller.dart';
import 'package:tashil_real_estate/features/portfolio/services/portfolio_data_service.dart';

import 'support/portfolio_fakes.dart';

final _now = DateTime(2026, 8, 20);

/// TAQ-543: the report's export buttons carry the real figures, and never claim a success that
/// did not happen.
void main() {
  FakePortfolioBackend backend({String title = 'Marina Tower 1204', double rent = 8000, String country = 'AE'}) => FakePortfolioBackend()
    ..leases = [lease('l1', start: '2026-07-01', end: '2026-09-30', title: title, rent: rent, country: country)]
    ..transactions = [
      PortfolioTransaction(id: 'l1_2026-07', leaseId: 'l1', period: '2026-07', amount: rent, status: 'paid', paidAt: DateTime(2026, 7, 2)),
    ];

  Future<PortfolioController> controller(FakePortfolioBackend backend) async {
    final c = PortfolioController(data: PortfolioDataService(backend: backend), includeRequests: false);
    addTearDown(c.dispose);
    await c.start();
    await Future<void>.delayed(Duration.zero);
    return c;
  }

  Future<ExecutiveReportExport> export({FakePortfolioBackend? from, String lang = 'en', ReportPeriod period = const ReportPeriod(2026, 3)}) async =>
      ExecutiveReportExport(
        report: ExecutiveFinancialReport.compute(
          (await controller(from ?? backend())).snapshot,
          countryCode: 'AE',
          period: period,
          now: _now,
        ),
        period: period,
        countryCode: 'AE',
        loc: AppLocalizations(Locale(lang)),
        lang: lang,
      );

  group('CSV', () {
    test('holds the figures, the months and the expiring leases', () async {
      final e = await export();
      expect(e.fileName, 'tashil-executive-report-AE-Q3-2026.csv');
      expect(e.csv(now: _now).split('\r\n'), [
        'Executive Financial & Analytics Report',
        'Period,Q3 2026',
        'Currency,AED',
        'Report date,2026-08-20',
        '',
        'Rent due,24000.00',
        'Gross Rent Collected,8000.00',
        'Fees withheld,0.00',
        'Net to owners after fees,8000.00',
        'Overdue Arrears,8000.00',
        'Rent Collection Efficiency (%),33.3',
        'Active Leases,1',
        'Expected Monthly Rent,8000.00',
        '',
        'Month,Rent due,Gross Rent Collected',
        'Jul 2026,8000.00,8000.00',
        'Aug 2026,8000.00,0.00',
        'Sep 2026,8000.00,0.00',
        '',
        'Proactive Lease Expiration & Vacancy Alerts',
        'Unit,Tenant,Lease End Date,days remaining,Monthly Rent',
        'Marina Tower 1204,Tenant l1,2026-09-30,41,8000.00',
        '',
      ]);
    });

    test('opens in Excel as UTF-8', () async {
      final bytes = (await export(lang: 'ar')).csvBytes(now: _now);
      expect(bytes.take(3), [0xEF, 0xBB, 0xBF]);
      expect(utf8.decode(bytes.sublist(3)), contains('الفترة,Q3 2026'));
    });

    test('quotes separators and never lets a name run as a formula', () async {
      Future<String> row(String title) async => (await export(from: backend(title: title))).csv(now: _now).split('\r\n')[21];
      expect(await row('Villa 3, "Palm"'), startsWith('"Villa 3, ""Palm""",'));
      for (final title in ['=1+1', '+1', '-1', '@SUM(A1)', ' =1+1']) {
        expect(await row(title), startsWith("'$title,"));
      }
    });

    test('leaves the rate empty when nothing was due', () async {
      final csv = (await export(period: const ReportPeriod(2025, 4))).csv(now: _now);
      expect(csv, contains('\r\nRent Collection Efficiency (%)\r\n'));
    });
  });

  test('the WhatsApp message has the totals and names nobody', () async {
    final e = await export();
    final text = e.whatsAppLink().queryParameters['text']!;
    expect(e.whatsAppLink().host, 'wa.me');
    expect(text, e.whatsAppMessage());
    expect(text, contains('Gross Rent Collected: 8,000 AED'));
    expect(text, contains('Rent Collection Efficiency: 33.3%'));
    expect(text, isNot(contains('Tenant l1')));
    expect(text, isNot(contains('Marina Tower')));
    for (final lang in ['ar', 'hi']) {
      expect((await export(lang: lang)).whatsAppMessage(), isNot(matches(r'(exec|rent|gross|total|active)[A-Z]')));
    }
  });

  group('the dialog', () {
    final originalSave = FileExport.save;
    final originalOpen = ExecutiveFinancialReportDialog.openLink;
    setUp(() => CountryController.setCountry('AE'));
    tearDown(() {
      CountryController.setCountry('EG');
      FileExport.save = originalSave;
      ExecutiveFinancialReportDialog.openLink = originalOpen;
    });

    Future<void> open(WidgetTester tester, {FakePortfolioBackend? from, Size size = const Size(1400, 1000), Locale locale = const Locale('en')}) async {
      final c = (await tester.runAsync(() => controller(from ?? backend())))!;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(testApp(ExecutiveFinancialReportDialog(portfolio: c, now: _now), locale: locale));
      await tester.pumpAndSettle();
    }

    const done = 'Financial metrics exported to CSV successfully';
    const failed = 'The file could not be exported. Try again.';

    for (final (result, message) in [
      (FileExportResult.downloaded, done),
      (FileExportResult.shared, null),
      (FileExportResult.failed, failed),
    ]) {
      testWidgets('CSV ${result.name}: says ${message ?? 'nothing'}', (tester) async {
        Uint8List? saved;
        FileExport.save = (bytes, {required name, required mimeType}) async {
          saved = bytes;
          expect(name, 'tashil-executive-report-AE-Q2-2026.csv');
          expect(mimeType, 'text/csv');
          return result;
        };
        await open(tester);
        await tester.tap(find.text('Q3 2026'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Q2 2026').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Export Excel CSV'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(utf8.decode(saved!.sublist(3)), contains('Period,Q2 2026'));
        expect(find.text(done), message == done ? findsOneWidget : findsNothing);
        expect(find.text(failed), message == failed ? findsOneWidget : findsNothing);
        await tester.pumpAndSettle(const Duration(seconds: 10));
      });
    }

    testWidgets('WhatsApp opens the message, and says so when nothing could open it', (tester) async {
      final links = <Uri>[];
      var opens = true;
      ExecutiveFinancialReportDialog.openLink = (uri) async {
        links.add(uri);
        return opens;
      };
      const noApp = 'No app on this device can open this link.';
      await open(tester);
      await tester.tap(find.text('Share WhatsApp Digest'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(links.single.queryParameters['text'], contains('Period: Q3 2026'));
      expect(find.text(noApp), findsNothing);
      opens = false;
      await tester.tap(find.text('Share WhatsApp Digest'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(noApp), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 10));
    });

    testWidgets('offers no PDF', (tester) async {
      await open(tester);
      expect(find.textContaining('PDF'), findsNothing);
    });

    testWidgets('large Egyptian rents fit on a phone', (tester) async {
      CountryController.setCountry('EG');
      await open(tester, from: backend(rent: 12500000, country: 'EG'), size: const Size(390, 844));
      expect(find.textContaining('12,500,000 / 12,500,000'), findsOneWidget);
    });
  });
}
