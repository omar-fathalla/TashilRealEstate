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
import 'package:tashil_real_estate/features/owner_portal/widgets/property_share_dialog.dart';
import 'package:tashil_real_estate/features/public_marketplace/models/property_item.dart';
import 'package:tashil_real_estate/features/public_marketplace/repositories/property_repository.dart';
import 'package:tashil_real_estate/features/public_marketplace/widgets/property_link_opener.dart';

/// TAQ-321: a shared listing link opens that listing, not the marketplace home.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('share link address', () {
    test('the share link is a /property/<id> address on the build\'s own site', () {
      expect(propertyShareUrl('prop-1', 'dev'), 'https://tashil-aqar-dev.web.app/property/prop-1');
      expect(propertyShareUrl('prop-1', 'prod'), 'https://tashil-proptech-os.web.app/property/prop-1');
    });

    test('a plain /property/<id> address starts on that listing', () {
      expect(initialLocationFor(Uri.parse('https://tashil-proptech-os.web.app/property/prop-1')), '/property/prop-1');
      expect(initialLocationFor(Uri.parse('https://tashil-proptech-os.web.app/property/AbC_9-x/')), '/property/AbC_9-x');
      expect(initialLocationFor(Uri.parse('https://tashil-proptech-os.web.app/property/prop-1?utm=wa')), '/property/prop-1');
    });

    test('bad ids show "not available"; other paths and hashes keep the normal start', () {
      // TAQ-339: an empty or malformed share id is not a silent marketplace.
      expect(initialLocationFor(Uri.parse('https://tashil-proptech-os.web.app/property/')), '/property');
      expect(initialLocationFor(Uri.parse('https://tashil-proptech-os.web.app/property/a/b')), '/property');
      expect(initialLocationFor(Uri.parse('https://tashil-proptech-os.web.app/property/%3Cscript%3E')), '/property');
      expect(initialLocationFor(Uri.parse('https://tashil-proptech-os.web.app/property/prop-1#/tenant')), '/');
      expect(initialLocationFor(Uri.parse('https://example.test/listing/prop-1')), '/');
      expect(isShareableListingId('x' * 129), isFalse);
      expect(isShareableListingId('prop-vy7Lttt3vuaLG32Nc2Wm'), isTrue);
    });

    test('the router has a /property/:id route', () {
      final router = buildAppRouter(session: RoleSession());
      final paths = router.configuration.routes.whereType<GoRoute>().map((r) => r.path);
      expect(paths, contains('/property/:id'));
    });

    testWidgets('the /property/<id> route is public and reaches the listing screen', (tester) async {
      final session = RoleSession();
      addTearDown(session.dispose);
      final router = buildAppRouter(
        session: session,
        initialLocation: '/property/prop-1',
        screenOverride: (route) => Text('screen:$route', textDirection: TextDirection.ltr),
      );
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pump();
      expect(find.text('screen:/property/:id'), findsOneWidget);
      expect(router.routerDelegate.currentConfiguration.uri.path, '/property/prop-1');
    });
  });

  group('PropertyLinkOpener', () {
    late StreamController<List<PropertyItem>> cloud;
    late PropertyRepository repo;
    late List<String> opened;
    final listing = PropertyItem.sampleProperties.firstWhere((p) => p.countryCode == 'AE');

    setUp(() {
      cloud = StreamController<List<PropertyItem>>();
      repo = PropertyRepository.forTesting(cloud.stream);
      opened = [];
      CountryController.currentCountry.value = 'EG';
    });
    tearDown(() async {
      await cloud.close();
      CountryController.currentCountry.value = 'EG';
      LocaleController.setLocale(const Locale('ar'));
    });

    Future<void> pump(WidgetTester tester, String id, {Locale locale = const Locale('en')}) async {
      LocaleController.setLocale(locale);
      await tester.pumpWidget(MaterialApp(
        locale: locale,
        supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(
          body: PropertyLinkOpener(
            propertyId: id,
            repository: repo,
            openDetails: (context, property) async => opened.add(property.id),
            child: const Text('marketplace'),
          ),
        ),
      ));
      await tester.pump();
    }

    testWidgets('waits for the published listings, then opens the shared one in its country', (tester) async {
      await pump(tester, listing.id);
      expect(opened, isEmpty);
      cloud.add([listing]);
      await tester.pump();
      await tester.pump();
      expect(opened, [listing.id]);
      expect(CountryController.countryCode, 'AE');
      expect(find.text('marketplace'), findsOneWidget);

      // Later updates do not reopen it.
      cloud.add([listing]);
      await tester.pump();
      expect(opened, [listing.id]);
    });

    testWidgets('a listing that is not published shows "no longer available" and stays on the marketplace', (tester) async {
      await pump(tester, 'prop-hidden-1');
      cloud.add([listing]);
      await tester.pump();
      await tester.pump();
      expect(opened, isEmpty);
      expect(find.text('This listing is no longer available'), findsOneWidget);
      expect(find.text('marketplace'), findsOneWidget);
    });

    testWidgets('the unavailable message is translated', (tester) async {
      await pump(tester, 'prop-hidden-1', locale: const Locale('ar'));
      cloud.add(const []);
      await tester.pump();
      await tester.pump();
      expect(find.text('هذا الإعلان لم يعد متاحاً'), findsOneWidget);
    });

    test('the unavailable message exists in Arabic, English and Hindi', () {
      for (final lang in ['ar', 'en', 'hi']) {
        expect(AppLocalizations(Locale(lang)).tr('listingLinkUnavailable'), isNot('listingLinkUnavailable'));
      }
    });
  });
}
