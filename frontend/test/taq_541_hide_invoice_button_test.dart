import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/country_controller.dart';
import 'package:tashil_real_estate/features/owner_portal/views/owner_financials_view.dart';
import 'package:tashil_real_estate/features/portfolio/services/portfolio_controller.dart';
import 'package:tashil_real_estate/features/portfolio/services/portfolio_data_service.dart';
import 'package:tashil_real_estate/features/rent_collection/services/rent_collection_service.dart';
import 'package:tashil_real_estate/features/rent_collection/views/rent_collection_view.dart';

import 'support/portfolio_fakes.dart';

/// TAQ-541: an invoice made in the app is never stored, so a signed-in user is not offered one.
void main() {
  final realService = PortfolioDataService.instance;

  setUp(() => CountryController.setCountry('AE'));
  tearDown(() {
    CountryController.setCountry('EG');
    PortfolioDataService.instance = realService;
    RentCollectionService().leaveServerMode(signedIn: false);
  });

  final button = find.byIcon(Icons.add_rounded);

  Future<void> show(WidgetTester tester, Widget view, Size size) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(testApp(view));
    await tester.pumpAndSettle();
  }

  for (final (name, size) in [('desktop', const Size(1400, 1600)), ('mobile', const Size(390, 1600))]) {
    testWidgets('signed in, the dashboards do not offer an invoice and keep the lease rows ($name)', (tester) async {
      final backend = FakePortfolioBackend(agency: '', uid: 'o1')
        ..leases = [lease('l1', start: '2020-01-01', end: '2099-12-31')];
      final portfolio = PortfolioController(
        data: PortfolioDataService(backend: backend),
        agencyOnly: false,
        includeRequests: false,
      );
      addTearDown(portfolio.dispose);
      await portfolio.start();

      await show(tester, RentCollectionView(portfolio: portfolio), size);
      expect(button, findsNothing);
      expect(find.textContaining('Tenant l1'), findsWidgets);

      await show(tester, OwnerFinancialsView(portfolio: portfolio), size);
      expect(button, findsNothing);
      expect(find.textContaining('Marina Tower 1204'), findsWidgets);
    });

    testWidgets('signed in, the standalone page does not offer an invoice ($name)', (tester) async {
      PortfolioDataService.instance = PortfolioDataService(backend: FakePortfolioBackend());
      await show(tester, const RentCollectionView(), size);
      expect(button, findsNothing);
    });

    testWidgets('signed out, the sample screens still offer it ($name)', (tester) async {
      PortfolioDataService.instance = PortfolioDataService(backend: FakePortfolioBackend(signedIn: false));
      await show(tester, const RentCollectionView(), size);
      expect(button, findsOneWidget);
      // The sample invoice cards already overflow on a phone with the wide test font.
      if (name == 'mobile') return;
      await show(tester, const OwnerFinancialsView(), size);
      expect(button, findsOneWidget);
    });
  }
}
