import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/design_system/buttons/tashil_buttons.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/country_controller.dart';
import 'package:tashil_real_estate/core/services/user_profile_service.dart';
import 'package:tashil_real_estate/features/owner_portal/services/property_lifecycle_service.dart';
import 'package:tashil_real_estate/features/portfolio/models/portfolio_models.dart';
import 'package:tashil_real_estate/features/rent_collection/models/rent_invoice_model.dart';
import 'package:tashil_real_estate/features/rent_collection/services/rent_collection_service.dart';
import 'package:tashil_real_estate/features/rent_collection/widgets/create_rent_invoice_dialog.dart';

import 'support/portfolio_fakes.dart';

const _lease = PortfolioLease(
  id: 'lease-real-1',
  status: 'active',
  propertyId: 'home-1',
  propertyTitle: 'Real Flat 7',
  tenantName: 'Mona Real',
  tenantPhone: '+971520000001',
  monthlyRent: 7250.5,
  startDate: '2026-01-01',
  endDate: '2026-12-31',
  payoutBankName: 'Lease Bank',
  payoutIban: 'AE-LEASE-IBAN',
);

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

  Future<void> open(WidgetTester tester, List<PortfolioLease>? leases) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 1000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(testApp(Builder(
      builder: (context) => TextButton(
        onPressed: () => CreateRentInvoiceDialog.show(context, leases: leases),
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

  testWidgets('a signed-in manager invoices a real active lease, with nothing made up', (tester) async {
    await open(tester, const [
      PortfolioLease(id: 'draft-1', propertyTitle: 'Draft Flat'),
      PortfolioLease(id: 'eg-1', status: 'active', countryCode: 'EG', propertyTitle: 'Cairo Flat'),
      _lease,
    ]);
    expect(find.text('Real Flat 7'), findsOneWidget);
    expect(find.text('Draft Flat'), findsNothing);
    expect(find.text('Cairo Flat'), findsNothing);
    expect(find.text('7250.50'), findsOneWidget);

    await submit(tester);
    final invoice = service.invoicesNotifier.value.single;
    expect(invoice.propertyId, 'home-1');
    expect(invoice.contractNumber, 'lease-real-1');
    expect(invoice.baseAmount, 7250.5);
    expect(invoice.dailyPenaltyRate, 0);
    expect(invoice.tenant.toJson(), {'name': 'Mona Real', 'phone': '+971520000001', 'email': '', 'idNumber': ''});
    expect(invoice.owner.toJson(), {
      'name': '',
      'bankName': 'Lease Bank',
      'iban': 'AE-LEASE-IBAN',
      'accountNumber': '',
      'walletOrVpa': '',
    });
  });

  testWidgets('without an active lease there is no form and no issue button', (tester) async {
    await open(tester, const []);
    expect(find.text('No units to invoice'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
    expect(find.byType(TashilButton), findsNothing);
  });

  testWidgets('a detail missing from the lease stays empty and is asked for', (tester) async {
    await open(tester, const [
      PortfolioLease(id: 'l-2', status: 'active', propertyTitle: 'Bare Flat', tenantName: 'Mona Real'),
    ]);
    await submit(tester);
    expect(find.text('This field is required'), findsOneWidget); // the phone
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
