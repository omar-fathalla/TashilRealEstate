import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/country_controller.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/services/signout_listeners.dart';
import 'package:tashil_real_estate/features/admin/admin_dashboard.dart';
import 'package:tashil_real_estate/features/admin/admin_data_source.dart';
import 'package:tashil_real_estate/features/owner_portal/views/owner_financials_view.dart';
import 'package:tashil_real_estate/features/owner_portal/widgets/property_share_dialog.dart';
import 'package:tashil_real_estate/features/public_marketplace/models/property_item.dart';
import 'package:tashil_real_estate/features/public_marketplace/repositories/property_repository.dart';
import 'package:tashil_real_estate/features/rent_collection/models/rent_invoice_model.dart';
import 'package:tashil_real_estate/features/rent_collection/services/rent_collection_service.dart';

/// TAQ-528 to TAQ-531 (Retest 29 Lows): L4 sign-out listener, L5/L6/L9 brand leftovers, L7 share
/// buttons on Android 11+, L8 invoice card title layout.
class _CountingAdminData implements AdminDataSource {
  int watchListingsCalls = 0;
  int watchAgenciesCalls = 0;

  @override
  Stream<List<AdminListing>> watchListings(String langCode) {
    watchListingsCalls++;
    return Stream.value(const []);
  }

  @override
  Stream<List<AdminAgencyRow>> watchAgencies(String langCode) {
    watchAgenciesCalls++;
    return Stream.value(const []);
  }

  @override
  Future<void> setVerified(String listingId, bool verified) async {}

  @override
  Future<void> hide(AdminListing listing, {String reason = ''}) async {}

  @override
  Future<void> restore(AdminListing listing) async {}

  @override
  Future<AdminUserPage> loadUsers({String? startAfter}) async =>
      const AdminUserPage(users: []);

  @override
  Future<bool> canVerifyAgencies() async => false;

  @override
  Future<void> setAgencyLicence(String agencyId, String status) async {}
}

Widget _app(Widget home, {Locale locale = const Locale('en')}) {
  LocaleController.currentLocale.value = locale;
  return MaterialApp(
    locale: locale,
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
}

String _read(String path) => File(path).readAsStringSync();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('L4 (TAQ-528): no new Firestore listener after sign-out', () {
    final originalProbe = SignOutListeners.isSignedIn;
    tearDown(() => SignOutListeners.isSignedIn = originalProbe);

    test(
        'a role-scoped guarded stream opened while nobody is signed in ends at once and never listens',
        () async {
      SignOutListeners.isSignedIn = () => false;
      var listened = false;
      final source = StreamController<int>(onListen: () => listened = true);
      // close() on a never-listened controller only completes once someone listens: don't await it.
      addTearDown(() => unawaited(source.close()));
      final done = Completer<void>();
      SignOutListeners.guard(source.stream, requiresSignIn: true)
          .listen((_) {}, onDone: done.complete);
      await done.future.timeout(const Duration(seconds: 2));
      expect(listened, isFalse);
      expect(SignOutListeners.activeCount, 0);
    });

    test('while signed in it listens as before', () async {
      SignOutListeners.isSignedIn = () => true;
      final source = StreamController<int>();
      addTearDown(source.close);
      final got = <int>[];
      final sub = SignOutListeners.guard(source.stream).listen(got.add);
      source.add(1);
      await Future<void>.delayed(Duration.zero);
      expect(got, [1]);
      expect(SignOutListeners.activeCount, 1);
      await sub.cancel();
      expect(SignOutListeners.activeCount, 0);
    });

    testWidgets('the admin dashboard keeps one listings stream across rebuilds',
        (tester) async {
      final data = _CountingAdminData();
      Widget build() =>
          _app(AdminDashboard(dataSource: data, onSignOut: () async {}));
      await tester.binding.setSurfaceSize(const Size(1000, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(build());
      await tester.pump();
      expect(data.watchListingsCalls, 1);
      // Rebuilds (a locale or auth-state change reaches the dashboard) must not open another listener.
      await tester.pumpWidget(build());
      await tester.pump();
      await tester.pumpWidget(build());
      await tester.pump();
      expect(data.watchListingsCalls, 1);
    });
  });

  group('L4 follow-up (TAQ-528): the public marketplace is not a role query',
      () {
    final originalProbe = SignOutListeners.isSignedIn;
    final sample = PropertyItem.sampleProperties.first;
    tearDown(() {
      SignOutListeners.isSignedIn = originalProbe;
      SignOutListeners.endSignOut();
    });

    test(
        'only the staff queries opt in to the signed-in check, never the marketplace feed',
        () {
      final fs = _read('lib/core/services/firestore_service.dart');
      final start = fs.indexOf('watchMarketplaceProperties()');
      final feed =
          fs.substring(start, fs.indexOf('}', fs.indexOf('.map(', start)));
      expect(feed, contains('.untilSignOut()'));
      expect(feed, isNot(contains('requiresSignIn')));
      final admin = _read('lib/features/admin/admin_data_source.dart') +
          _read('lib/features/admin/admin_operations_firebase.dart');
      expect('untilSignOut(requiresSignIn: true)'.allMatches(admin).length, 4);
    });

    test('a signed-out visitor gets the marketplace', () async {
      SignOutListeners.isSignedIn = () => false;
      final cloud = StreamController<List<PropertyItem>>();
      addTearDown(() => unawaited(cloud.close()));
      final repo =
          PropertyRepository.forTesting(SignOutListeners.guard(cloud.stream));
      addTearDown(repo.dispose);
      cloud.add([sample]);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(repo.isLoaded.value, isTrue);
      expect(repo.getPropertyById(sample.id), isNotNull);
    });

    test(
        'after sign-out the marketplace re-subscribes and loads for the visitor',
        () async {
      final controllers = <StreamController<List<PropertyItem>>>[];
      Stream<List<PropertyItem>> source() {
        final c = StreamController<List<PropertyItem>>();
        controllers.add(c);
        return SignOutListeners.guard(c.stream);
      }

      final auth = StreamController<String?>();
      addTearDown(() {
        unawaited(auth.close());
        for (final c in controllers) {
          unawaited(c.close());
        }
      });
      final repo = PropertyRepository.forTesting(source(),
          source: source, userIds: () => auth.stream);
      addTearDown(repo.dispose);
      auth.add('owner-uid');
      controllers.first.add([sample]);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(repo.isLoaded.value, isTrue);

      // The sign-out: every guarded listener closes, the auth change arrives inside the window.
      await SignOutListeners.cancelAll();
      auth.add(null);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      SignOutListeners.endSignOut();
      SignOutListeners.isSignedIn = () => false;
      expect(repo.isLoaded.value, isFalse);

      await Future<void>.delayed(const Duration(milliseconds: 600));
      controllers.last.add([sample]);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(repo.isLoaded.value, isTrue);
      expect(repo.getPropertyById(sample.id), isNotNull);
      expect(controllers.length, lessThanOrEqualTo(4),
          reason: 'no tight re-listen loop');
    });

    test(
        'a feed that ends in a sign-out window that never ends is shown as loaded after a bounded wait (no loop)',
        () async {
      // TAQ-532: it waits for the window to end instead of retrying a fixed number of times.
      final originalWait = PropertyRepository.maxWindowWait;
      PropertyRepository.maxWindowWait = const Duration(milliseconds: 300);
      addTearDown(() => PropertyRepository.maxWindowWait = originalWait);
      var calls = 0;
      Stream<List<PropertyItem>> source() {
        calls++;
        return const Stream.empty();
      }

      await SignOutListeners.cancelAll();
      final repo = PropertyRepository.forTesting(source(), source: source);
      addTearDown(repo.dispose);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(repo.isLoaded.value, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(repo.isLoaded.value, isTrue);
      expect(calls, 1);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(calls, 1);
    });

    test(
        'a feed that ends outside a sign-out is shown as loaded at once, without a retry',
        () async {
      var calls = 0;
      Stream<List<PropertyItem>> source() {
        calls++;
        return Stream.value([sample]);
      }

      final repo = PropertyRepository.forTesting(source(), source: source);
      addTearDown(repo.dispose);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(repo.isLoaded.value, isTrue);
      expect(calls, 1);
    });

    test(
        'a role query (admin/moderator) still opens no listener once signed out',
        () async {
      SignOutListeners.isSignedIn = () => false;
      var listened = false;
      final source = StreamController<int>(onListen: () => listened = true);
      addTearDown(() => unawaited(source.close()));
      final done = Completer<void>();
      source.stream
          .untilSignOut(requiresSignIn: true)
          .listen((_) {}, onDone: done.complete);
      await done.future.timeout(const Duration(seconds: 2));
      expect(listened, isFalse);
    });
  });

  group('L5/L6/L9 (TAQ-529): brand leftovers', () {
    test('AI prompts use Tashil Aqar, not the old product name', () {
      const files = [
        'lib/features/voice_broker/services/gemini_live_voice_broker_service.dart',
        'lib/features/fast_onboarding/services/gemini_onboarding_service.dart',
        'lib/features/image_moderation/services/ai_image_moderation_service.dart',
        'lib/features/legal_ai_advisor/services/ai_legal_advisor_service.dart',
        'lib/features/semantic_search/services/ai_semantic_vector_search_service.dart',
      ];
      for (final f in files) {
        final src = _read(f);
        expect(src, contains('Tashil Aqar'), reason: f);
        expect(src, isNot(contains('Tashil Real Estate')), reason: f);
        expect(src, isNot(contains('تسهيل العقارية')), reason: f);
        expect(src, isNot(contains('ताशिल रियल एस्टेट')), reason: f);
      }
      expect(_read(files.first), contains('منصة "تسهيل عقار"'));
    });

    test('HI strings write the brand as Tashil Aqar', () {
      final hi = AppLocalizations(const Locale('hi'));
      for (final key in [
        'verifiedAgency',
        'promoSubtitle',
        'agencyLicence_rejected'
      ]) {
        final v = hi.tr(key);
        expect(v, contains('Tashil Aqar'), reason: key);
        expect(v, isNot(contains('ताशिल')), reason: key);
        expect(v, isNot(contains('तसहील')), reason: key);
      }
      final src = _read('lib/core/localization/app_localizations.dart');
      expect(src, isNot(contains('ताशिल')));
      expect(src, isNot(contains('तसहील')));
    });

    test('AR font preview sample carries the new brand', () {
      final ar = AppLocalizations(const Locale('ar')).tr('fontPreviewSample');
      expect(ar, contains('تسهيل عقار'));
      expect(ar, isNot(contains('سهل للعقارات')));
    });
  });

  group('L7 (TAQ-530): share buttons on Android 11+', () {
    test(
        'the manifest declares https VIEW and the share apps for package visibility',
        () {
      final m = _read('android/app/src/main/AndroidManifest.xml');
      final queries =
          m.substring(m.indexOf('<queries>'), m.indexOf('</queries>'));
      expect(queries, contains('android.intent.action.VIEW'));
      expect(queries, contains('android:scheme="https"'));
      for (final p in [
        'com.whatsapp',
        'com.facebook.katana',
        'com.facebook.orca'
      ]) {
        expect(queries, contains('<package android:name="$p"/>'), reason: p);
      }
    });

    Future<void> pumpDialog(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(_app(const PropertyShareDialog(
        id: 'prop-eg-3',
        imageUrl: '',
        pricePerMonth: 45000,
        titleGetter: _title,
        locationGetter: _title,
        countryCode: 'EG',
      )));
      await tester.pumpAndSettle();
    }

    testWidgets(
        'each button opens its share link without a canLaunch pre-check',
        (tester) async {
      final original = PropertyShareDialog.openLink;
      addTearDown(() => PropertyShareDialog.openLink = original);
      final opened = <Uri>[];
      PropertyShareDialog.openLink = (uri) async {
        opened.add(uri);
        return true;
      };
      await pumpDialog(tester);
      await tester.tap(find.byIcon(Icons.chat_bubble_outline_rounded));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.public_rounded));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.forum_outlined));
      await tester.pump();
      expect(opened.map((u) => '${u.scheme}://${u.host}'), [
        'https://wa.me',
        'https://www.facebook.com',
        'fb-messenger://share'
      ]);
      // Messenger: the app's share link carries the listing URL.
      expect(opened.last.queryParameters['link'], startsWith('http'));
      expect(opened.last.queryParameters['link'], contains('prop-eg-3'));
      expect(
          find.text('No app on this device can open this link.'), findsNothing);
    });

    testWidgets('when no app can open the link a message is shown',
        (tester) async {
      final original = PropertyShareDialog.openLink;
      addTearDown(() => PropertyShareDialog.openLink = original);
      PropertyShareDialog.openLink = (uri) async => false;
      await pumpDialog(tester);
      await tester.tap(find.byIcon(Icons.chat_bubble_outline_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('No app on this device can open this link.'),
          findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 6));
    });

    testWidgets(
        'without the Messenger app the link is copied and the user is told',
        (tester) async {
      final original = PropertyShareDialog.openLink;
      addTearDown(() => PropertyShareDialog.openLink = original);
      PropertyShareDialog.openLink = (uri) async => false;
      String? copied;
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      await pumpDialog(tester);
      await tester.tap(find.byIcon(Icons.forum_outlined));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(copied, contains('prop-eg-3'));
      expect(
          find.text(
              'No app on this device can open this link.\nProperty link copied to clipboard successfully'),
          findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 6));
    });
  });

  group('L8 (TAQ-531): owner invoice card title', () {
    setUp(() {
      CountryController.setCountry('AE');
      LocaleController.setLanguage('ar');
    });
    tearDown(() {
      CountryController.setCountry('EG');
      LocaleController.setLanguage('ar');
    });

    testWidgets(
        'a long invoice number cannot squeeze the title to one letter per line (AR, phone width)',
        (tester) async {
      tester.view.physicalSize = const Size(480, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      final service = RentCollectionService();
      final saved = service.invoicesNotifier.value;
      addTearDown(() => service.invoicesNotifier.value = saved);
      service.invoicesNotifier.value = [
        RentInvoiceModel(
          id: 'inv-long',
          invoiceNumber: 'TASHIL-INV-AbCdEfGhIjKlMnOpQrStUvWxYz0123456789',
          contractNumber: 'C-1',
          countryCode: 'AE',
          unitTitle: '2BR Apartment - Business Bay',
          unitNumber: '101',
          buildingName: 'Business Bay Tower',
          district: 'Dubai',
          tenant: TenantInfo(
              name: 'Tenant',
              phone: '+971500000000',
              email: 't@test.com',
              idNumber: '1'),
          owner: OwnerPayoutInfo(
              name: 'Owner',
              bankName: 'Bank',
              iban: 'AE000',
              accountNumber: '1',
              walletOrVpa: ''),
          baseAmount: 125000,
          dueDate: DateTime.now().add(const Duration(days: 10)),
          status: 'due_soon',
        ),
      ];
      await tester.pumpWidget(
          _app(const OwnerFinancialsView(), locale: const Locale('ar')));
      await tester.pumpAndSettle();
      final title = find.byKey(const ValueKey('invoiceCardTitle'));
      expect(title, findsOneWidget);
      final size = tester.getSize(title);
      // About three lines of 13.5pt text at most; the bug drew one character per line (width ~10).
      expect(size.width, greaterThan(120));
      expect(size.height, lessThan(70));
      expect(tester.takeException(), isNull);
    });
  });
}

String _title(String lang) => 'Beachfront Chalet';
