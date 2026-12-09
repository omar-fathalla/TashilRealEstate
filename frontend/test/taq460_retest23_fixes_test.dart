// TAQ-460 (Retest 23 TAQ-454 findings): F1 other-country banner, F2 price dialog and blank photo,
// O1 pending total and bookkeeping docs, O2 investor-dashboard redirect.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tashil_real_estate/core/auth/role_session.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/country_controller.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/routing/app_router.dart';
import 'package:tashil_real_estate/features/owner_portal/models/managed_property_model.dart';
import 'package:tashil_real_estate/features/owner_portal/models/owner_portfolio.dart';
import 'package:tashil_real_estate/features/owner_portal/views/owner_portfolio_view.dart';
import 'package:tashil_real_estate/features/owner_portal/widgets/other_country_listings_banner.dart';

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

ManagedPropertyModel _listing(String id, {String country = 'EG', double? price}) => ManagedPropertyModel.fromMap({
      'titles': {'en': 'L $id'},
      'countryCode': country,
      'currencyCode': country == 'AE' ? 'AED' : 'EGP',
      if (price != null) 'purchasePrice': price,
    }, docId: id);

PortfolioPropertySummary _ready(String id) => PortfolioPropertySummary(propertyId: id, rent12m: 1000, byCurrency: const {'EGP': PortfolioCurrencyTotal(1000, 1)}, occupancyPct: 50);

Future<void> _pumpPortfolio(WidgetTester tester, List<ManagedPropertyModel> props, OwnerPortfolio portfolio, {PurchasePriceWriter? write, String lang = 'en'}) async {
  LocaleController.currentLocale.value = Locale(lang);
  tester.view.physicalSize = const Size(1400, 6000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(OwnerPortfolioView(properties: ValueNotifier(props), portfolio: Stream.value(portfolio), writePrice: write), lang: lang));
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() {
    LocaleController.currentLocale.value = const Locale('ar');
    CountryController.setCountry('EG');
  });

  group('F2: blank photos and the purchase price', () {
    test('an empty or whitespace image counts as 0 photos', () {
      expect(ManagedPropertyModel.draftPhotoRefs(const [], ''), isEmpty);
      expect(ManagedPropertyModel.draftPhotoRefs(const [], '   '), isEmpty);
      expect(ManagedPropertyModel.draftPhotoRefs(const ['', ' ', '\t'], 'x'), isEmpty);
      expect(ManagedPropertyModel.draftPhotoRefs(const ['a', ' ', 'b'], ''), ['a', 'b']);
      expect(ManagedPropertyModel.draftPhotoRefs(const [], 'cover.jpg'), ['cover.jpg']);
      final draft = ManagedPropertyModel.fromMap({'countryCode': 'EG', 'image': '', 'imageUrls': <String>[]}, docId: 'p').toDraft();
      expect(draft.photoUrls, isEmpty, reason: 'the seed listing with image "" has no photo, not 1');
    });

    test('the price parser accepts > 0 up to the cap, in Arabic digits and with separators', () {
      expect(PurchasePriceDialog.parse('1500000'), 1500000);
      expect(PurchasePriceDialog.parse('1,500,000'), 1500000);
      expect(PurchasePriceDialog.parse('١٥٠٠٠٠٠'), 1500000);
      expect(PurchasePriceDialog.parse('100000000000'), 1e11);
      for (final bad in ['', '0', '-5', 'abc', '100000000001']) {
        expect(PurchasePriceDialog.parse(bad), isNull, reason: bad);
      }
    });

    testWidgets('the price dialog writes only the price, in the listing country currency, and can clear it', (tester) async {
      final writes = <MapEntry<String, double?>>[];
      Future<void> write(String id, double? price) async => writes.add(MapEntry(id, price));
      await _pumpPortfolio(tester, [_listing('ae1', country: 'AE'), _listing('eg1', price: 900000)],
          OwnerPortfolio(properties: {'ae1': _ready('ae1'), 'eg1': _ready('eg1')}, total: const PortfolioTotal(propertiesCount: 2)), write: write);

      await tester.tap(find.byKey(const Key('portfolioPrice-ae1')));
      await tester.pumpAndSettle();
      expect(find.text('AED'), findsOneWidget, reason: 'the currency comes from the country; there is no currency input');
      expect(find.byType(DropdownButton<String>), findsNothing);
      expect(find.byKey(const Key('purchasePriceDialogClear')), findsNothing, reason: 'nothing to clear yet');
      await tester.enterText(find.byKey(const Key('purchasePriceDialogField')), '0');
      await tester.tap(find.byKey(const Key('purchasePriceDialogSave')));
      await tester.pumpAndSettle();
      expect(find.text('Enter a number above 0'), findsOneWidget);
      expect(writes, isEmpty);
      await tester.enterText(find.byKey(const Key('purchasePriceDialogField')), '2,400,000');
      await tester.tap(find.byKey(const Key('purchasePriceDialogSave')));
      await tester.pumpAndSettle();
      expect(writes.single.key, 'ae1');
      expect(writes.single.value, 2400000);

      await tester.tap(find.byKey(const Key('portfolioPrice-eg1')));
      await tester.pumpAndSettle();
      expect(find.text('EGP'), findsOneWidget);
      expect(find.text('900000'), findsOneWidget);
      await tester.tap(find.byKey(const Key('purchasePriceDialogClear')));
      await tester.pumpAndSettle();
      expect(writes.last.key, 'eg1');
      expect(writes.last.value, isNull, reason: 'clearing deletes the field, never writes 0');
    });
  });

  group('O1: pending total, never 0%', () {
    test('the total is pending while any listing lacks a ready summary or the count differs', () {
      final two = [_listing('a'), _listing('b')];
      final ready = OwnerPortfolio(properties: {'a': _ready('a'), 'b': _ready('b')}, total: const PortfolioTotal(propertiesCount: 2, occupancyPct: 50));
      expect(portfolioTotalPending(two, ready), isFalse);
      expect(portfolioTotalPending(two, const OwnerPortfolio()), isTrue);
      expect(portfolioTotalPending(two, OwnerPortfolio(properties: {'a': _ready('a')}, total: const PortfolioTotal(propertiesCount: 1))), isTrue);
      expect(portfolioTotalPending(two, OwnerPortfolio(properties: {'a': _ready('a'), 'b': _ready('b')}, total: const PortfolioTotal(propertiesCount: 3))), isTrue);
      expect(portfolioTotalPending(two, OwnerPortfolio(properties: {'a': _ready('a'), 'b': const PortfolioPropertySummary(propertyId: 'b', state: 'pending')}, total: const PortfolioTotal(propertiesCount: 2))), isTrue);
    });

    test('demo listings are not portfolio listings; _heal is not a summary', () {
      final list = portfolioListings([_listing('a'), _listing('prop-eg-101'), _listing('prop-ae-102')]);
      expect(list.map((p) => p.id), ['a']);
      final p = OwnerPortfolio.fromDocs([
        const MapEntry('a', {'state': 'ready'}),
        const MapEntry('_total', {'properties_count': 1}),
        const MapEntry('_heal', {'at': 1}),
      ]);
      expect(p.properties.keys, ['a']);
      expect(p.total?.propertiesCount, 1);
    });

    testWidgets('a partial total shows "calculating" instead of an occupancy of 0%', (tester) async {
      await _pumpPortfolio(tester, [for (final id in ['a', 'b', 'c']) _listing(id)],
          OwnerPortfolio(properties: {'a': _ready('a')}, total: const PortfolioTotal(propertiesCount: 1, occupancyPct: 0)));
      expect(find.byKey(const Key('portfolioTotalPending')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('portfolioTotals')), matching: find.text('0%')), findsNothing);
      expect(find.byKey(const Key('portfolioPending-b')), findsOneWidget);
    });
  });

  group('F1: the other-country banner', () {
    Future<void> pumpBanner(WidgetTester tester, OtherCountryCountLoader loader, {String lang = 'en'}) async {
      LocaleController.currentLocale.value = Locale(lang);
      await tester.pumpWidget(_app(OtherCountryListingsBanner(uid: 'u1', loader: loader), lang: lang));
      await tester.pumpAndSettle();
    }

    testWidgets('counts the other country on the server, switches to it, and hides at 0', (tester) async {
      final asked = <String>[];
      final counts = {'EG': 2, 'AE': 0};
      CountryController.setCountry('AE');
      await pumpBanner(tester, (uid, code) async {
        asked.add('$uid:$code');
        return counts[code]!;
      });
      expect(asked, ['u1:EG']);
      expect(find.byKey(const ValueKey('ownerOtherCountryBanner')), findsOneWidget);
      expect(find.text('You have 2 of your listings in Egypt. This list shows the selected country only.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ownerOtherCountryBannerSwitch')));
      await tester.pumpAndSettle();
      expect(CountryController.countryCode, 'EG');
      expect(asked.last, 'u1:AE');
      expect(find.byKey(const ValueKey('ownerOtherCountryBanner')), findsNothing, reason: 'no AE listings: no banner');
    });

    testWidgets('a failed query shows no banner rather than a guess', (tester) async {
      CountryController.setCountry('EG');
      await pumpBanner(tester, (uid, code) async => throw StateError('offline'));
      expect(find.byKey(const ValueKey('ownerOtherCountryBanner')), findsNothing);
    });

    testWidgets('the banner text exists in AR and HI', (tester) async {
      for (final lang in ['ar', 'hi']) {
        CountryController.setCountry('EG');
        await pumpBanner(tester, (uid, code) async => 3, lang: lang);
        final text = tester.widget<Text>(find.byKey(const ValueKey('ownerOtherCountryBannerText'))).data!;
        expect(text, contains('3'), reason: lang);
        expect(text, isNot(contains('{')), reason: lang);
        expect(text, isNot(contains('ownerOther')), reason: lang);
      }
    });
  });

  group('O2: the old investor dashboard link', () {
    testWidgets('/investor-dashboard redirects to the owner portfolio, never a blank page', (tester) async {
      final session = RoleSession();
      addTearDown(session.dispose);
      session.debugSet(RoleSessionStatus.signedIn, 'Owner');
      final router = buildAppRouter(session: session, initialLocation: '/investor-dashboard', screenOverride: (route) => Text('screen:$route', textDirection: TextDirection.ltr));
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      expect(router.state.uri.toString(), investorDashboardRedirect);
      expect(find.text('screen:/owner'), findsOneWidget);
      router.go('/investor-dashboard');
      await tester.pumpAndSettle();
      expect(router.state.uri.path, '/owner');
      expect(router.state.uri.queryParameters['tab'], 'portfolio');
      expect(GoRouter.of(tester.element(find.text('screen:/owner'))), router);
    });
  });
}
