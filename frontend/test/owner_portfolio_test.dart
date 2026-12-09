// TAQ-453: the portfolio dashboard in the Owner portal shows the owner's own listings with the server's
// real figures: empty, pending, no paid rent, stale, last updated, and never ∞ / NaN / a negative yield.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/features/owner_portal/models/managed_property_model.dart';
import 'package:tashil_real_estate/features/owner_portal/models/owner_portfolio.dart';
import 'package:tashil_real_estate/features/owner_portal/views/owner_portfolio_view.dart';

Widget _app(Widget home, {String lang = 'en'}) => MaterialApp(
      locale: Locale(lang),
      supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(body: home),
    );

ManagedPropertyModel _listing(String id, String title) =>
    ManagedPropertyModel.fromMap({'titles': {'en': title}, 'countryCode': 'EG', 'currencyCode': 'EGP'}, docId: id);

final _when = DateTime(2026, 12, 9, 14, 30);

Future<void> _pump(WidgetTester tester, List<ManagedPropertyModel> props, OwnerPortfolio? portfolio, {VoidCallback? onAdd, String lang = 'en'}) async {
  LocaleController.currentLocale.value = Locale(lang);
  tester.view.physicalSize = const Size(1400, 6000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final stream = portfolio == null ? const Stream<OwnerPortfolio>.empty() : Stream.value(portfolio);
  await tester.pumpWidget(_app(
    OwnerPortfolioView(properties: ValueNotifier(props), portfolio: stream, onAdd: onAdd),
    lang: lang,
  ));
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() => LocaleController.currentLocale.value = const Locale('ar'));

  test('yield text: null, NaN, infinity, negative and absurd values show a dash', () {
    for (final v in [null, double.nan, double.infinity, double.negativeInfinity, -3.0, 1e9]) {
      expect(PortfolioFormat.yieldText(v), PortfolioFormat.dash, reason: '$v');
    }
    expect(PortfolioFormat.yieldText(2.333), '2.33%');
    expect(PortfolioFormat.yieldText(0), '0.00%');
    expect(PortfolioFormat.money(28000, 'EGP'), '28,000 EGP');
  });

  testWidgets('0 listings: the empty state and Add opens the listing flow', (tester) async {
    var added = 0;
    await _pump(tester, const [], null, onAdd: () => added++);
    expect(find.byKey(const Key('portfolioEmpty')), findsOneWidget);
    await tester.tap(find.byKey(const Key('portfolioAdd')));
    expect(added, 1);
  });

  testWidgets('a listing without a summary yet is pending, never a zero card', (tester) async {
    await _pump(tester, [_listing('p1', 'Flat')], const OwnerPortfolio());
    expect(find.byKey(const Key('portfolioPending-p1')), findsOneWidget);
    expect(find.byKey(const Key('portfolioTotalPending')), findsOneWidget);
    expect(find.textContaining('0 EGP'), findsNothing);
  });

  testWidgets('real figures, no paid rent, other currencies and last updated', (tester) async {
    final portfolio = OwnerPortfolio(
      properties: {
        'p1': PortfolioPropertySummary(
          propertyId: 'p1', titles: const {'en': 'Flat'}, rent12m: 28000, months12m: 3, purchasePriceSet: true, grossYieldPct: 2.33,
          occupancyPct: 52, byCurrency: const {'EGP': PortfolioCurrencyTotal(28000, 3), 'AED': PortfolioCurrencyTotal(500, 1)},
          otherCurrencies: const ['AED'], computedAt: _when),
        'p2': PortfolioPropertySummary(propertyId: 'p2', titles: const {'en': 'Vacant'}, computedAt: _when),
      },
      total: PortfolioTotal(propertiesCount: 2, byCurrency: const {'EGP': PortfolioCurrencyTotal(28000, 3), 'AED': PortfolioCurrencyTotal(500, 1)}, occupancyPct: 26, computedAt: _when),
    );
    await _pump(tester, [_listing('p1', 'Flat'), _listing('p2', 'Vacant')], portfolio);
    expect(find.text('28,000 EGP'), findsWidgets);
    expect(find.text('2.33%'), findsOneWidget);
    expect(find.textContaining('500 AED'), findsWidgets);
    expect(find.byKey(const Key('portfolioNoPaid-p2')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('portfolioYield-p2')), matching: find.text('—')), findsOneWidget);
    expect(find.byKey(const Key('portfolioLastUpdated')), findsOneWidget);
    expect(find.textContaining('2026-12-09 14:30'), findsWidgets);
  });

  testWidgets('bad purchase price or bad yield value: the card shows a dash, never ∞, NaN or a negative', (tester) async {
    final bad = {'a': null, 'b': double.infinity, 'c': double.nan, 'd': -12.5, 'e': 5e6};
    final portfolio = OwnerPortfolio(properties: {
      for (final e in bad.entries)
        e.key: PortfolioPropertySummary(propertyId: e.key, rent12m: 1000, byCurrency: const {'EGP': PortfolioCurrencyTotal(1000, 1)}, grossYieldPct: e.value),
    });
    await _pump(tester, [for (final k in bad.keys) _listing(k, 'L$k')], portfolio);
    for (final k in bad.keys) {
      expect(find.descendant(of: find.byKey(Key('portfolioYield-$k')), matching: find.text('—')), findsOneWidget, reason: k);
    }
    expect(find.textContaining('∞'), findsNothing);
    expect(find.textContaining('NaN'), findsNothing);
    expect(find.textContaining('-12'), findsNothing);
    expect(find.text('Add a purchase price to see the yield'), findsNWidgets(bad.length));
  });

  testWidgets('a failed recompute keeps the last values and marks the card stale', (tester) async {
    final portfolio = OwnerPortfolio(properties: {
      'p1': PortfolioPropertySummary(propertyId: 'p1', state: 'stale', rent12m: 28000, byCurrency: const {'EGP': PortfolioCurrencyTotal(28000, 3)}, computedAt: _when),
    });
    await _pump(tester, [_listing('p1', 'Flat')], portfolio);
    expect(find.byKey(const Key('portfolioStale-p1')), findsOneWidget);
    expect(find.text('28,000 EGP'), findsOneWidget);
    expect(find.byKey(const Key('portfolioPending-p1')), findsNothing);
  });

  testWidgets('no stale card: a summary whose listing is gone shows no card', (tester) async {
    final portfolio = OwnerPortfolio(properties: {'gone': const PortfolioPropertySummary(propertyId: 'gone', rent12m: 5)});
    await _pump(tester, [_listing('p1', 'Flat')], portfolio);
    expect(find.byKey(const ValueKey('portfolio-card-gone')), findsNothing);
    expect(find.byKey(const ValueKey('portfolio-card-p1')), findsOneWidget);
  });

  testWidgets('the strings exist in AR and HI too', (tester) async {
    for (final lang in ['ar', 'hi']) {
      await _pump(tester, const [], null, lang: lang);
      expect(find.textContaining('ownerPortfolio'), findsNothing, reason: lang);
    }
  });

  test('source guards: the Owner portal uses the real view; no sample addAsset', () {
    final dash = File('lib/features/owner_portal/owner_dashboard.dart').readAsStringSync();
    expect(dash, contains('const OwnerPortfolioView()'));
    expect(dash, isNot(contains('InvestorDashboardView')));
    // TAQ-460 (O2): the sample investor dashboard is removed; its old route redirects to the portfolio.
    expect(Directory('lib/features/investor_dashboard/views').existsSync(), isFalse);
    expect(File('lib/features/investor_dashboard/investor_dashboard_screen.dart').existsSync(), isFalse);
    final router = File('lib/core/routing/app_router.dart').readAsStringSync();
    expect(router, contains("GoRoute(path: '/investor-dashboard', redirect:"));
    expect(router, isNot(contains('InvestorDashboardScreen')));
    final view = File('lib/features/owner_portal/views/owner_portfolio_view.dart').readAsStringSync();
    expect(view, isNot(contains('InvestorAnalyticsService')));
    expect(view, isNot(contains('PortfolioAssetItem')));
    expect(File('lib/features/investor_dashboard/services/investor_analytics_service.dart').readAsStringSync(), isNot(contains('addAsset')));
    expect(view, isNot(contains('.set(')), reason: 'the client never writes the summary');
  });

  test('the purchase price is private: saved on the owner doc, never in the public copy', () {
    final m = _listing('p1', 'Flat').copyWith(purchasePrice: 1200000);
    expect(m.toMap()['purchasePrice'], 1200000);
    expect(_listing('p1', 'Flat').toMap().containsKey('purchasePrice'), isFalse);
    expect(ManagedPropertyModel.fromMap({'purchasePrice': 5, 'titles': {'en': 'x'}}, docId: 'x').purchasePrice, 5);
    expect(m.toDraft().purchasePrice, 1200000);
  });
}