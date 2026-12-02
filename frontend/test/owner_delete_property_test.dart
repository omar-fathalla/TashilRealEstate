// TAQ-245: an owner can delete a property that is not rented and has no live
// lease, from "Share & property options", after confirming. A rented property
// or one with an active lease or pending offer is never deleted.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/services/firestore_service.dart';
import 'package:tashil_real_estate/features/owner_portal/models/managed_property_model.dart';
import 'package:tashil_real_estate/features/owner_portal/services/property_lifecycle_service.dart';
import 'package:tashil_real_estate/features/owner_portal/widgets/delete_property_flow.dart';
import 'package:tashil_real_estate/features/owner_portal/widgets/property_share_dialog.dart';
import 'package:tashil_real_estate/features/portfolio/models/portfolio_models.dart';
import 'package:tashil_real_estate/features/portfolio/services/portfolio_data_service.dart';
import 'package:tashil_real_estate/features/public_marketplace/models/property_item.dart';

class _FakeFirestore implements FirestoreService {
  _FakeFirestore({this.fail = false});
  final bool fail;
  final deleted = <String>[];

  @override
  Future<void> deleteOwnerProperty({required String ownerId, required String propertyId}) async {
    if (fail) throw StateError('permission-denied');
    deleted.add(propertyId);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeBackend implements PortfolioBackend {
  _FakeBackend(this.leases, {this.failLeases = false});
  final List<PortfolioLease> leases;
  final bool failLeases;

  @override
  String? get currentUserId => 'owner-1';
  @override
  Future<String> currentAgencyId() async => '';
  @override
  Stream<List<PortfolioLease>> watchLeases(PortfolioScope scope) =>
      failLeases ? Stream.error(StateError('unavailable')) : Stream.value(leases);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ManagedPropertyModel _prop({String id = 'QA-prop-1', PropertyRentalStatus status = PropertyRentalStatus.available}) =>
    ManagedPropertyModel(
      id: id,
      countryCode: 'EG',
      currencyCode: 'EGP',
      titles: const {'ar': 'شقة اختبار', 'en': 'Test apartment', 'hi': 'परीक्षण अपार्टमेंट'},
      descriptions: const {'ar': 'وصف', 'en': 'Desc', 'hi': 'विवरण'},
      locations: const {'ar': 'القاهرة', 'en': 'Cairo', 'hi': 'काहिरा'},
      cityCode: 'cairo',
      propertyTypeCode: 'apartment',
      unitNumber: '1',
      buildingName: 'B1',
      pricePerMonth: 1000,
      bedrooms: 1,
      bathrooms: 1,
      areaSqM: 50,
      image: '',
      imageUrls: const [],
      rentalStatus: status,
    );

PortfolioLease _lease(String propertyId, String status) => PortfolioLease(id: 'L-$status', status: status, propertyId: propertyId);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final loc = AppLocalizations(const Locale('en'));
  late PortfolioDataService originalPortfolio;

  setUp(() {
    LocaleController.setLanguage('en');
    originalPortfolio = PortfolioDataService.instance;
  });
  tearDown(() {
    PortfolioDataService.instance = originalPortfolio;
    PropertyLifecycleService().firestoreServiceForTesting = null;
    PropertyLifecycleService().propertiesNotifier.value = [];
    LocaleController.setLanguage('ar');
  });

  group('propertyDeleteBlockReason', () {
    test('rented property is blocked', () {
      expect(propertyDeleteBlockReason(_prop(status: PropertyRentalStatus.rented), const []), 'propDeleteBlockedRented');
    });
    test('active lease or pending offer on this property is blocked', () {
      expect(propertyDeleteBlockReason(_prop(), [_lease('QA-prop-1', 'active')]), 'propDeleteBlockedLease');
      expect(propertyDeleteBlockReason(_prop(), [_lease('QA-prop-1', 'pending_tenant_approval')]), 'propDeleteBlockedLease');
    });
    test('drafts, ended leases and other properties do not block', () {
      expect(
        propertyDeleteBlockReason(_prop(), [
          _lease('QA-prop-1', 'draft'),
          _lease('QA-prop-1', 'expired'),
          _lease('QA-prop-1', 'terminated'),
          _lease('other', 'active'),
        ]),
        isNull,
      );
    });
  });

  group('delete flow', () {
    Future<void> openOptions(WidgetTester tester, ManagedPropertyModel prop) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      PropertyLifecycleService().propertiesNotifier.value = [prop];
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: ThemeData(useMaterial3: true),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => PropertyShareDialog.show(context, prop),
              child: const Text('open-options'),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('open-options'));
      await tester.pumpAndSettle();
    }

    Future<void> tapDelete(WidgetTester tester) async {
      final action = find.byKey(const ValueKey('propertyDeleteAction'));
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pumpAndSettle();
    }

    List<String> ids() => PropertyLifecycleService().propertiesNotifier.value.map((p) => p.id).toList();

    testWidgets('confirmed delete calls deleteOwnerProperty and removes the property', (tester) async {
      final store = _FakeFirestore();
      PropertyLifecycleService().firestoreServiceForTesting = store;
      PortfolioDataService.instance = PortfolioDataService(backend: _FakeBackend([_lease('QA-prop-1', 'draft')]));
      await openOptions(tester, _prop());

      await tapDelete(tester);
      expect(find.text(loc.tr('propDeleteConfirmTitle')), findsOneWidget);
      expect(find.textContaining('Test apartment'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('propDeleteConfirm')));
      await tester.pumpAndSettle();

      expect(store.deleted, ['QA-prop-1']);
      expect(ids(), isEmpty);
      expect(find.text(loc.tr('propDeletedSuccess')), findsOneWidget);
    });

    testWidgets('cancel deletes nothing', (tester) async {
      final store = _FakeFirestore();
      PropertyLifecycleService().firestoreServiceForTesting = store;
      PortfolioDataService.instance = PortfolioDataService(backend: _FakeBackend(const []));
      await openOptions(tester, _prop());
      await tapDelete(tester);
      await tester.tap(find.byKey(const ValueKey('propDeleteCancel')));
      await tester.pumpAndSettle();
      expect(store.deleted, isEmpty);
      expect(ids(), ['QA-prop-1']);
    });

    for (final c in [
      ('rented property', PropertyRentalStatus.rented, <PortfolioLease>[], 'propDeleteBlockedRented', false),
      ('active lease', PropertyRentalStatus.available, [_lease('QA-prop-1', 'active')], 'propDeleteBlockedLease', false),
      ('pending offer', PropertyRentalStatus.available, [_lease('QA-prop-1', 'pending_tenant_approval')], 'propDeleteBlockedLease', false),
      ('lease check failure', PropertyRentalStatus.available, <PortfolioLease>[], 'propDeleteCheckFailed', true),
    ]) {
      testWidgets('blocked: ${c.$1} explains why and deletes nothing', (tester) async {
        final store = _FakeFirestore();
        PropertyLifecycleService().firestoreServiceForTesting = store;
        PortfolioDataService.instance = PortfolioDataService(backend: _FakeBackend(c.$3, failLeases: c.$5));
        await openOptions(tester, _prop(status: c.$2));
        await tapDelete(tester);

        expect(find.text(loc.tr('propDeleteBlockedTitle')), findsOneWidget);
        expect(find.text(loc.tr(c.$4)), findsOneWidget);
        expect(find.byKey(const ValueKey('propDeleteConfirm')), findsNothing);
        await tester.tap(find.byKey(const ValueKey('propDeleteBlockedClose')));
        await tester.pumpAndSettle();
        expect(store.deleted, isEmpty);
        expect(ids(), ['QA-prop-1']);
      });
    }

    testWidgets('a failed delete keeps the property and says so', (tester) async {
      PropertyLifecycleService().firestoreServiceForTesting = _FakeFirestore(fail: true);
      PortfolioDataService.instance = PortfolioDataService(backend: _FakeBackend(const []));
      await openOptions(tester, _prop());
      await tapDelete(tester);
      await tester.tap(find.byKey(const ValueKey('propDeleteConfirm')));
      await tester.pumpAndSettle();
      expect(ids(), ['QA-prop-1']);
      expect(find.text(loc.tr('propDeleteFailed')), findsOneWidget);
    });

    testWidgets('the public marketplace share dialog has no delete action', (tester) async {
      final item = PropertyItem.sampleProperties.first;
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: const [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate],
        supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
        locale: const Locale('en'),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => PropertyShareDialog.showForMarketplace(context, item),
              child: const Text('open-share'),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('open-share'));
      await tester.pumpAndSettle();
      expect(find.text(loc.tr('sharePropertyTitle')), findsOneWidget);
      expect(find.byKey(const ValueKey('propertyDeleteAction')), findsNothing);
    });
  });

  test('delete strings exist in ar, en and hi', () {
    for (final key in [
      'propDeleteAction', 'propDeleteConfirmTitle', 'propDeleteConfirmBody', 'propDeleteConfirmBtn',
      'propDeleteBlockedTitle', 'propDeleteBlockedRented', 'propDeleteBlockedLease', 'propDeleteCheckFailed',
      'propDeletedSuccess', 'propDeleteFailed',
    ]) {
      for (final lang in ['ar', 'en', 'hi']) {
        expect(AppLocalizations(Locale(lang)).tr(key), isNot(key), reason: '$key/$lang');
      }
    }
  });
}
