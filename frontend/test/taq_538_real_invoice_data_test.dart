import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/design_system/buttons/tashil_buttons.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/country_controller.dart';
import 'package:tashil_real_estate/core/services/user_profile_service.dart';
import 'package:tashil_real_estate/features/owner_portal/models/managed_property_model.dart';
import 'package:tashil_real_estate/features/owner_portal/services/property_lifecycle_service.dart';
import 'package:tashil_real_estate/features/rent_collection/models/rent_invoice_model.dart';
import 'package:tashil_real_estate/features/rent_collection/services/rent_collection_service.dart';
import 'package:tashil_real_estate/features/rent_collection/widgets/create_rent_invoice_dialog.dart';

import 'support/portfolio_fakes.dart';

void main() {
  final service = RentCollectionService();

  setUp(() {
    CountryController.setCountry('AE');
    UserProfileService().setMockProfile(const UserProfileData(uid: 'u1', email: 'o@example.com', fullName: ''));
    PropertyLifecycleService().resetToSampleData();
    service.applyServerInvoices(const []);
  });
  tearDown(() {
    CountryController.setCountry('EG');
    UserProfileService().setMockProfile(const UserProfileData(uid: '', email: '', fullName: ''));
    service.leaveServerMode(signedIn: false);
    PropertyLifecycleService().resetToSampleData();
    service.resetToDefaults();
  });

  /// Leaves one rented property in Dubai, with a real tenant and an odd rent.
  void onlyRealHome({String phone = '+971520000001', double rent = 7250.5}) {
    final properties = PropertyLifecycleService();
    final sample = properties.propertiesNotifier.value.firstWhere((p) => p.id == 'prop-ae-101');
    properties.propertiesNotifier.value = [
      sample.copyWith(id: 'home-1', tenantName: 'Mona Real', tenantPhone: phone, pricePerMonth: rent),
      sample.copyWith(id: 'home-2', rentalStatus: PropertyRentalStatus.available, tenantName: 'Vacant Tenant'),
      sample.copyWith(id: 'home-3', countryCode: 'EG', tenantName: 'Cairo Tenant'),
    ];
  }

  Future<void> open(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 1000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(testApp(Builder(
      builder: (context) => TextButton(
        onPressed: () => CreateRentInvoiceDialog.show(context),
        child: const Text('open'),
      ),
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> submit(WidgetTester tester) async {
    await tester.tap(find.byType(TashilButton));
    await tester.pumpAndSettle();
  }

  testWidgets('an invoice is filled from the rented property, with nothing made up', (tester) async {
    onlyRealHome();
    await open(tester);
    expect(find.text('Mona Real'), findsOneWidget);
    expect(find.text('Vacant Tenant'), findsNothing);
    expect(find.text('Cairo Tenant'), findsNothing);
    expect(find.text('7250.50'), findsOneWidget);

    // No contract number is recorded on a property, so it is asked for.
    await submit(tester);
    expect(find.text('This field is required'), findsOneWidget);
    expect(service.invoicesNotifier.value, isEmpty);

    await tester.enterText(find.byType(TextFormField).first, 'C-77');
    await submit(tester);
    final invoice = service.invoicesNotifier.value.single;
    expect(invoice.propertyId, 'home-1');
    expect(invoice.contractNumber, 'C-77');
    expect(invoice.baseAmount, 7250.5);
    expect(invoice.dailyPenaltyRate, 0);
    expect(invoice.tenant.toJson(), {'name': 'Mona Real', 'phone': '+971520000001', 'email': '', 'idNumber': ''});
    expect(invoice.owner.toJson().values.toSet(), {''});
  });

  testWidgets('without a rented property there is no form and no issue button', (tester) async {
    PropertyLifecycleService().propertiesNotifier.value = [];
    await open(tester);
    expect(find.text('No units to invoice'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
    expect(find.byType(TashilButton), findsNothing);
  });

  testWidgets('a detail missing from the property stays empty and is asked for', (tester) async {
    onlyRealHome(phone: '', rent: 0);
    await open(tester);
    await submit(tester);
    expect(find.text('This field is required'), findsNWidgets(2)); // the contract number and the phone
    expect(find.text('Enter a valid amount in numbers'), findsOneWidget); // the rent
    expect(service.invoicesNotifier.value, isEmpty);
  });

  test('invoices of a real property carry no made-up owner or tenant details', () {
    service.leaveServerMode(signedIn: true);
    final properties = PropertyLifecycleService();
    final sample = properties.propertiesNotifier.value.firstWhere((p) => p.id == 'prop-eg-101');
    properties.propertiesNotifier.value = [sample.copyWith(id: 'real-home-9')];
    final rows = service.invoicesNotifier.value.where((i) => i.propertyId == 'real-home-9').toList();
    expect(rows, isNotEmpty);
    for (final row in rows) {
      expect(row.owner.toJson().values.toSet(), {''});
      expect(row.tenant.email, '');
      expect(row.tenant.idNumber, '');
    }
  });

  test('a profile change does not touch the payout details of server rows', () {
    const owner = OwnerPayoutInfo(name: '', bankName: 'Lease Bank', iban: 'AE-LEASE-IBAN', accountNumber: '');
    service.applyServerInvoices([
      RentInvoiceModel(
        id: 'inv_l1_2026-08',
        invoiceNumber: 'n1',
        contractNumber: 'l1',
        countryCode: 'AE',
        unitTitle: 'Real Flat 7',
        unitNumber: '',
        buildingName: '',
        district: '',
        tenant: const TenantInfo(name: 'Mona Real', phone: '', email: '', idNumber: ''),
        owner: owner,
        baseAmount: 1000,
        dueDate: DateTime(2026, 8, 1),
        gracePeriodDays: 5,
        dailyPenaltyRate: 0,
        status: 'due_soon',
        payoutStatus: 'pending',
      ),
    ]);
    UserProfileService().setMockProfile(const UserProfileData(
      uid: 'agency-admin',
      email: 'a@example.com',
      fullName: 'Agency Admin',
      bankName: 'Agency Bank',
    ));
    expect(service.invoicesNotifier.value.single.owner.toJson(), owner.toJson());
  });

  test('the dialog texts exist in every language', () {
    for (final lang in ['ar', 'en', 'hi']) {
      final loc = AppLocalizations(Locale(lang));
      for (final key in ['requiredField', 'day', 'invoiceAmountInvalid', 'invoiceNoUnitsTitle', 'invoiceNoUnitsMessage']) {
        // 'day' reads the same in English.
        if (lang == 'en' && key == 'day') continue;
        expect(loc.tr(key), isNot(key), reason: '$lang/$key');
      }
    }
  });
}
