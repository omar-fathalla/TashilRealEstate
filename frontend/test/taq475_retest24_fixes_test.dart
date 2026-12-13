// TAQ-475 (Retest 24 findings): H1 the marketplace follows the server after a sign-out or a user
// switch and never shows the owner's form text, M1 the owner views follow a country switch, L1 the
// overview heading, L2 the price-cap message, O2b the plain /investor-dashboard address.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/country_controller.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/routing/app_router.dart';
import 'package:tashil_real_estate/features/owner_portal/models/managed_property_model.dart';
import 'package:tashil_real_estate/features/owner_portal/services/property_lifecycle_service.dart';
import 'package:tashil_real_estate/features/owner_portal/views/owner_overview_view.dart';
import 'package:tashil_real_estate/features/owner_portal/views/owner_portfolio_view.dart';
import 'package:tashil_real_estate/features/owner_portal/views/owner_properties_view.dart';
import 'package:tashil_real_estate/features/public_marketplace/models/property_item.dart';
import 'package:tashil_real_estate/features/public_marketplace/recent_searches.dart';
import 'package:tashil_real_estate/features/public_marketplace/repositories/property_repository.dart';

/// D2 as the server publishes it: the phone number typed into the location and building is masked.
PropertyItem _public(String id, {String location = '، دبي', double price = 9000, String country = 'AE'}) => PropertyItem(
  id: id,
  countryCode: country,
  currencyCode: country == 'AE' ? 'AED' : 'EGP',
  titles: const {'ar': 'شقة', 'en': 'Flat', 'hi': 'फ्लैट'},
  descriptions: const {'ar': '', 'en': '', 'hi': ''},
  propertyTypeCode: 'apartment',
  locations: {'ar': location, 'en': location, 'hi': location},
  cityCode: 'dubai',
  pricePerMonth: price,
  bedrooms: 1,
  bathrooms: 1,
  areaSqM: 50,
  imageUrls: const [],
  amenitiesMap: const {},
  agencyNames: const {'ar': '', 'en': '', 'hi': ''},
);

/// A fake Firestore + auth: every subscription gets its own stream that always starts with the
/// current server state (like a snapshot listener); a sign-out ends every open listener (TAQ-336).
class _Server {
  _Server(this.published);
  List<PropertyItem> published;
  final List<StreamController<List<PropertyItem>>> open = [];
  final auth = StreamController<String?>.broadcast();
  int subscriptions = 0;

  Stream<List<PropertyItem>> listen() {
    subscriptions++;
    late final StreamController<List<PropertyItem>> c;
    c = StreamController<List<PropertyItem>>(onListen: () => c.add(List.of(published)), onCancel: () => open.remove(c));
    open.add(c);
    return c.stream;
  }

  void publish(List<PropertyItem> items) {
    published = items;
    for (final c in List.of(open)) {
      c.add(List.of(items));
    }
  }

  Future<void> signOut() async {
    for (final c in List.of(open)) {
      await c.close();
    }
    open.clear();
    auth.add(null);
  }

  void signIn(String uid) => auth.add(uid);
}

bool _hasDigits(PropertyItem p) => RegExp(r'[0-9٠-٩]').hasMatch(p.locations.values.join(' '));

Widget _app(Widget home, {String lang = 'en'}) => MaterialApp(
  locale: Locale(lang),
  supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
  localizationsDelegates: const [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  theme: ThemeData(useMaterial3: true),
  home: Scaffold(body: home),
);

ManagedPropertyModel _owned(String id, String country, String title) => ManagedPropertyModel.fromMap({
  'titles': {'ar': title, 'en': title, 'hi': title},
  'countryCode': country,
  'currencyCode': country == 'AE' ? 'AED' : 'EGP',
  'pricePerMonth': 1000,
}, docId: id);

String _en(String key) => AppLocalizations(const Locale('en')).tr(key);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    PropertyLifecycleService().propertiesNotifier.value = [];
    LocaleController.setLanguage('ar');
    CountryController.setCountry('EG');
    RecentSearches.clear();
  });

  group('H1: the marketplace after a sign-out or a user switch', () {
    late _Server server;
    late PropertyRepository repo;

    setUp(() async {
      server = _Server([_public('d2')]);
      repo = PropertyRepository.forTesting(server.listen(), source: server.listen, userIds: () => server.auth.stream);
      server.signIn('owner');
      await pumpEventQueue();
    });

    tearDown(() async {
      await repo.dispose();
      await server.auth.close();
    });

    test('owner, sign-out, investor in one process: only the server public copy, never the form text', () async {
      expect(repo.getPropertyById('d2')!.locations['ar'], '، دبي');
      // The owner saves an edit with a phone number in the location: nothing from the form is cached.
      repo.awaitServerCopy('d2');
      repo.awaitServerCopy('d-new');
      RecentSearches.record('AE', 'Marina');
      expect(repo.isPending('d2'), isTrue);
      expect(repo.getPropertyById('d-new'), isNull);
      expect(_hasDigits(repo.getPropertyById('d2')!), isFalse);

      await server.signOut();
      await pumpEventQueue();
      expect(repo.isPending('d2'), isFalse, reason: 'sign-out drops the pending saves');
      expect(RecentSearches.forCountry('AE'), isEmpty);
      expect(server.subscriptions, 2, reason: 'the guest listens again');
      expect(repo.isLoaded.value, isTrue);

      server.signIn('investor');
      await pumpEventQueue();
      expect(server.subscriptions, 3, reason: 'the investor listens again');
      expect(server.open, hasLength(1), reason: 'one listener at a time');
      for (final lang in ['ar', 'en', 'hi']) {
        expect(repo.getPropertyById('d2')!.locations[lang], '، دبي', reason: lang);
      }
      for (final p in repo.getPropertiesByCountry('AE')) {
        expect(_hasDigits(p), isFalse, reason: p.id);
      }
    });

    test('a server update that arrives after the sign-out reaches the next user', () async {
      await server.signOut();
      await pumpEventQueue();
      server.publish([_public('d2', price: 9500)]);
      await pumpEventQueue();
      expect(repo.getPropertyById('d2')!.pricePerMonth, 9500, reason: 'the guest sees it');

      server.signIn('investor');
      await pumpEventQueue();
      server.publish([_public('d2', location: '، دبي مارينا', price: 9800)]);
      await pumpEventQueue();
      final d2 = repo.getPropertyById('d2')!;
      expect(d2.pricePerMonth, 9800);
      expect(d2.locations['en'], '، دبي مارينا');
      expect(_hasDigits(d2), isFalse);
    });

    test('a listing published after the sign-out appears, and one unpublished leaves', () async {
      await server.signOut();
      server.signIn('investor');
      await pumpEventQueue();
      server.publish([_public('d2'), _public('fresh', country: 'EG', location: 'القاهرة')]);
      await pumpEventQueue();
      expect(repo.getPropertyById('fresh'), isNotNull);
      expect(repo.getPropertiesByCountry('EG').map((p) => p.id), contains('fresh'));

      server.publish([_public('fresh', country: 'EG', location: 'القاهرة')]);
      await pumpEventQueue();
      expect(repo.getPropertyById('d2'), isNull);
    });

    test('a user switch without a sign-out event also starts over from the server', () async {
      repo.awaitServerCopy('x');
      server.signIn('investor');
      await pumpEventQueue();
      expect(repo.isPending('x'), isFalse);
      expect(server.subscriptions, 2);
      expect(server.open, hasLength(1));
      expect(repo.getPropertyById('d2'), isNotNull);
      // The same user again (e.g. a token refresh) does not re-subscribe.
      server.signIn('investor');
      await pumpEventQueue();
      expect(server.subscriptions, 2);
    });
  });

  group('M1: the owner views follow a country switch with no tab change', () {
    Future<void> pump(WidgetTester tester, Widget view) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      LocaleController.setLanguage('en');
      CountryController.setCountry('EG');
      await tester.pumpWidget(_app(view));
      await tester.pumpAndSettle();
    }

    Future<void> switchTo(WidgetTester tester, String country) async {
      CountryController.setCountry(country);
      await tester.pumpAndSettle();
    }

    testWidgets('Properties view: EG to AE and back', (tester) async {
      PropertyLifecycleService().propertiesNotifier.value = [_owned('eg1', 'EG', 'QA Cairo flat'), _owned('ae1', 'AE', 'QA Dubai flat')];
      await pump(tester, const OwnerPropertiesView());
      expect(find.textContaining('QA Cairo flat'), findsWidgets);
      expect(find.textContaining('QA Dubai flat'), findsNothing);

      await switchTo(tester, 'AE');
      expect(find.textContaining('QA Dubai flat'), findsWidgets);
      expect(find.textContaining('QA Cairo flat'), findsNothing);

      await switchTo(tester, 'EG');
      expect(find.textContaining('QA Cairo flat'), findsWidgets);
      expect(find.textContaining('QA Dubai flat'), findsNothing);
    });

    testWidgets('Overview: EG to AE and back', (tester) async {
      await pump(tester, const OwnerOverviewView());
      expect(find.text(_en('aqarmapIndexTitle')), findsWidgets);
      expect(find.text(_en('dxbMarketIndexTitle')), findsNothing);

      await switchTo(tester, 'AE');
      expect(find.text(_en('dxbMarketIndexTitle')), findsWidgets);
      expect(find.text(_en('aqarmapIndexTitle')), findsNothing);
      expect(find.textContaining('AED'), findsWidgets);

      await switchTo(tester, 'EG');
      expect(find.text(_en('aqarmapIndexTitle')), findsWidgets);
      expect(find.text(_en('dxbMarketIndexTitle')), findsNothing);
      expect(find.textContaining('AED'), findsNothing);
    });

    testWidgets('L1: the overview heading is the Overview item name, not "Portfolio"', (tester) async {
      await pump(tester, const OwnerOverviewView());
      expect(find.text(_en('navOverview')), findsWidgets);
      expect(find.text(_en('portfolioOverview')), findsNothing);
    });
  });

  group('L2 and O2b', () {
    test('L2: a price above the cap says so; other bad input asks for a number above 0', () {
      expect(PurchasePriceDialog.errorKey('100000000000'), isNull);
      expect(PurchasePriceDialog.errorKey('100000000001'), 'ownerPortfolioPriceTooLarge');
      expect(PurchasePriceDialog.errorKey('1,000,000,000,000'), 'ownerPortfolioPriceTooLarge');
      for (final bad in ['', '0', '-5', 'abc']) {
        expect(PurchasePriceDialog.errorKey(bad), 'ownerPortfolioPriceInvalid', reason: bad);
      }
      for (final lang in ['ar', 'en', 'hi']) {
        final loc = AppLocalizations(Locale(lang));
        expect(loc.tr('ownerPortfolioPriceTooLarge'), isNot('ownerPortfolioPriceTooLarge'));
        expect(loc.tr('ownerPortfolioPriceTooLarge'), isNot(loc.tr('ownerPortfolioPriceInvalid')));
      }
    });

    test('O2b: the plain /investor-dashboard address opens the portfolio', () {
      expect(initialLocationFor(Uri.parse('https://tashil-aqar-dev.web.app/investor-dashboard')), investorDashboardRedirect);
      expect(initialLocationFor(Uri.parse('https://tashil-aqar-dev.web.app/investor-dashboard/')), investorDashboardRedirect);
      expect(initialLocationFor(Uri.parse('https://tashil-aqar-dev.web.app/investor-dashboard#/tenant')), '/');
    });
  });
}
