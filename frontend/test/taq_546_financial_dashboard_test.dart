import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/auth/role_session.dart';
import 'package:tashil_real_estate/core/routing/app_router.dart';
import 'package:tashil_real_estate/features/auth/login_screen.dart';
import 'package:tashil_real_estate/features/financial_kpi_dashboard/models/financial_kpi_model.dart';
import 'package:tashil_real_estate/features/financial_kpi_dashboard/views/financial_kpi_dashboard_view.dart';
import 'package:tashil_real_estate/features/owner_portal/owner_dashboard.dart';
import 'package:tashil_real_estate/features/portfolio/services/portfolio_controller.dart';
import 'package:tashil_real_estate/features/portfolio/services/portfolio_data_service.dart';
import 'package:tashil_real_estate/features/requests/services/requests_service.dart';

import 'support/portfolio_fakes.dart';

// TAQ-546: /financial-dashboard showed made-up figures to anyone. The link now opens the real
// workspace of the signed-in role, and the dashboard has no sample figures left to show.
void main() {
  group('the old /financial-dashboard link', () {
    Future<String> open(WidgetTester tester, RoleSessionStatus status, String role) async {
      final session = RoleSession();
      addTearDown(session.dispose);
      session.debugSet(status, role);
      final router = buildAppRouter(
        session: session,
        initialLocation: '/financial-dashboard',
        screenOverride: (route) => Text('screen:$route', textDirection: TextDirection.ltr),
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pump();
      await tester.pump();
      return router.state.uri.toString();
    }

    const homes = {
      'Owner': '/owner?tab=financials',
      'AgencyAdmin': '/agency',
      'AgencyAgent': '/agency',
      'SuperAdmin': '/super-admin',
      'Admin': '/admin',
      'Tenant': '/tenant',
      'Investor': '/',
    };
    homes.forEach((role, target) {
      testWidgets('$role goes to $target', (tester) async {
        expect(await open(tester, RoleSessionStatus.signedIn, role), target);
        expect(find.text('screen:${Uri.parse(target).path}'), findsOneWidget);
      });
    });

    testWidgets('a visitor signs in, then follows the same link', (tester) async {
      final at = Uri.parse(await open(tester, RoleSessionStatus.signedOut, ''));
      expect(at.path, '/login');
      final back = at.queryParameters['redirect'];
      expect(back, '/financial-dashboard');
      expect(postLoginDestination(role: 'Owner', redirect: back), '/financial-dashboard');
    });

    testWidgets('while the role loads it waits, then continues by itself', (tester) async {
      final session = RoleSession();
      addTearDown(session.dispose);
      session.debugSet(RoleSessionStatus.loading, '');
      final router = buildAppRouter(
        session: session,
        initialLocation: '/financial-dashboard',
        screenOverride: (route) => Text('screen:$route', textDirection: TextDirection.ltr),
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pump();
      expect(router.state.uri.path, '/auth-check');
      session.debugSet(RoleSessionStatus.signedIn, 'Owner');
      await tester.pumpAndSettle();
      expect(router.state.uri.toString(), '/owner?tab=financials');
    });

    test('the owner tab value opens Financials', () {
      expect(OwnerDashboard.viewForTab('financials'), OwnerDashboard.financialsViewIndex);
      final dash = File('lib/features/owner_portal/owner_dashboard.dart').readAsStringSync();
      final views = dash.substring(dash.indexOf('_views = ['), dash.indexOf('];', dash.indexOf('_views = [')));
      final entries = RegExp(r'^      (?:const )?(\w+View)\(', multiLine: true).allMatches(views).map((m) => m.group(1)).toList();
      expect(entries[OwnerDashboard.financialsViewIndex], 'OwnerFinancialsView');
    });
  });

  testWidgets('without a signed-in manager the dashboard shows the empty state, no figures', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1400, 1800);
    addTearDown(tester.view.reset);
    final c = PortfolioController(
      data: PortfolioDataService(backend: FakePortfolioBackend(signedIn: false)),
      requests: RequestsService(backend: FakeRequestsBackendForPortfolio()),
    );
    addTearDown(c.dispose);
    await tester.runAsync(c.start);
    expect(c.snapshot.load, PortfolioLoad.signedOut);
    for (final role in FinancialPortalRole.values) {
      await tester.pumpWidget(testApp(FinancialKpiDashboardView(role: role, portfolio: c)));
      await tester.pumpAndSettle();
      expect(find.text('No financial data yet'), findsOneWidget, reason: role.name);
      expect(find.textContaining('480'), findsNothing, reason: role.name);
    }
  });
}
