import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/features/rent_collection/models/rent_invoice_model.dart';
import 'package:tashil_real_estate/features/rent_collection/services/rent_collection_service.dart';
import 'package:tashil_real_estate/features/requests/models/request_models.dart';
import 'package:tashil_real_estate/features/requests/services/requests_service.dart';
import 'package:tashil_real_estate/features/tenant_portal/models/tenant_models.dart';
import 'package:tashil_real_estate/features/tenant_portal/services/tenant_lease_service.dart';
import 'package:tashil_real_estate/features/tenant_portal/views/tenant_home_view.dart';
import 'package:tashil_real_estate/features/tenant_portal/widgets/tenant_ui.dart';
import 'package:tashil_real_estate/features/tenant_portal/views/tenant_notifications_view.dart';
import 'package:tashil_real_estate/features/tenant_portal/views/tenant_payments_view.dart';
import 'package:tashil_real_estate/features/tenant_portal/views/tenant_requests_view.dart';
import 'package:tashil_real_estate/features/tenant_portal/tenant_dashboard.dart';
import 'package:tashil_real_estate/core/theme/theme_palette_controller.dart';
import 'package:tashil_real_estate/features/rent_collection/widgets/tenant_checkout_dialog.dart';

class FakeTenantBackend implements TenantBackend {
  String? uid;
  List<TenantLease> leases = const [];
  List<TenantTransaction> transactions = const [];
  List<TenantInvoice> invoices = const [];
  List<TenantNotification> notifications = const [];
  Object? failDecision;
  final decisions = <String, bool>{};
  final read = <String>[];
  final watched = <String>[];

  FakeTenantBackend({this.uid = 'tenant1'});

  @override
  String? get currentUserId => uid;
  @override
  Stream<List<TenantLease>> watchLeases(String uid) {
    watched.add('leases:$uid');
    return Stream.value(leases);
  }

  @override
  Stream<List<TenantTransaction>> watchTransactions(String uid) {
    watched.add('transactions:$uid');
    return Stream.value(transactions);
  }

  @override
  Stream<List<TenantInvoice>> watchInvoices(String uid) {
    watched.add('invoices:$uid');
    return Stream.value(invoices);
  }

  @override
  Stream<List<TenantNotification>> watchNotifications(String uid) {
    watched.add('notifications:$uid');
    return Stream.value(notifications);
  }

  @override
  Future<void> decideLease(String leaseId, {required bool approve}) async {
    if (failDecision != null) throw failDecision!;
    decisions[leaseId] = approve;
  }

  @override
  Future<void> markNotificationRead(String uid, String notificationId) async => read.add(notificationId);
}

class FakeRequestsBackend implements RequestsBackend {
  List<ViewingRequestItem> viewings = const [];
  List<RentalApplicationItem> applications = const [];
  @override
  String? get currentUserId => 'tenant1';
  @override
  bool get isSignedIn => true;
  @override
  Future<String> currentAgencyId() async => '';
  @override
  Stream<List<ViewingRequestItem>> watchViewings(RequestScope scope) => Stream.value(viewings);
  @override
  Stream<List<RentalApplicationItem>> watchApplications(RequestScope scope) => Stream.value(applications);
  @override
  Future<Map<String, dynamic>> call(String function, Map<String, dynamic> data) async => {};
  @override
  Stream<String> watchLeaseStatus(String leaseId) => Stream.value('');
  @override
  Future<void> sendLeaseOffer(String leaseId) async {}
}

/// TAQ-319: a requests backend that also lets the requester withdraw.
class FakeWithdrawingBackend extends FakeRequestsBackend implements RequestWithdrawer {
  final withdrawn = <String>[];
  Object? fail;
  @override
  Future<void> withdrawViewing(String requestId) async {
    if (fail != null) throw fail!;
    withdrawn.add('v:$requestId');
  }

  @override
  Future<void> withdrawApplication(String applicationId) async {
    if (fail != null) throw fail!;
    withdrawn.add('a:$applicationId');
  }
}

const activeLease = TenantLease(
  id: 'l1',
  status: 'active',
  propertyTitle: 'Marina Apartment',
  monthlyRent: 8500,
  currencyCode: 'AED',
  startDate: '2026-01-01',
  endDate: '2027-12-31',
);

const offer = TenantLease(
  id: 'l2',
  status: 'pending_tenant_approval',
  propertyTitle: 'Palm Villa',
  monthlyRent: 12000,
  currencyCode: 'AED',
  startDate: '2026-12-01',
  endDate: '2027-11-30',
);

Widget app(Widget child, {Locale locale = const Locale('en')}) {
  LocaleController.setLocale(locale);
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
    home: Scaffold(body: child),
  );
}

Future<void> pump(WidgetTester tester, Widget child, {Locale locale = const Locale('en')}) async {
  await tester.pumpWidget(app(child, locale: locale));
  await tester.pumpAndSettle();
}

TenantHomeView home(FakeTenantBackend backend, {FakeRequestsBackend? requests, VoidCallback? onFind}) => TenantHomeView(
      key: UniqueKey(),
      service: TenantLeaseService(backend: backend),
      requests: RequestsService(backend: requests ?? FakeRequestsBackend()),
      onFindProperty: onFind,
    );

/// Left edge of the painted glyph boxes of [part] inside [p] (TAQ-244).
double paintedLeft(RenderParagraph p, String part) {
  final text = p.text.toPlainText();
  final i = text.indexOf(part);
  expect(i, isNonNegative, reason: 'missing "$part"');
  final boxes = p.getBoxesForSelection(TextSelection(baseOffset: i, extentOffset: i + part.length));
  expect(boxes, isNotEmpty);
  return boxes.map((b) => b.left).reduce((x, y) => x < y ? x : y);
}

void main() {
  group('models and service', () {
    test('leases read the new fields and the legacy rent fields, and hide drafts', () {
      final a = TenantLease.fromMap('a', {'status': 'active', 'monthly_rent': 5000, 'country_code': 'EG'});
      expect(a.monthlyRent, 5000);
      expect(a.currencyCode, 'EGP');
      final b = TenantLease.fromMap('b', {'financialTerms': {'annualRent': 120000}, 'status': 'active'});
      expect(b.monthlyRent, 10000);
      expect(TenantLease.fromMap('c', {'status': 'draft'}).visibleToTenant, isFalse);
      expect(TenantLease.fromMap('d', {'status': 'weird'}).visibleToTenant, isFalse);
      expect(TenantLease.fromMap('e', {'status': 'pending_tenant_approval'}).visibleToTenant, isTrue);
    });

    test('streams are scoped to the signed-in tenant; signed out gets nothing', () async {
      final backend = FakeTenantBackend()..leases = const [activeLease, TenantLease(id: 'd', status: 'draft')];
      final service = TenantLeaseService(backend: backend);
      expect((await service.watchLeases().first).map((l) => l.id), ['l1']);
      await service.watchTransactions().first;
      await service.watchInvoices().first;
      await service.watchNotifications().first;
      expect(backend.watched, ['leases:tenant1', 'transactions:tenant1', 'invoices:tenant1', 'notifications:tenant1']);
      final out = TenantLeaseService(backend: FakeTenantBackend(uid: null));
      expect(await out.watchLeases().first, isEmpty);
      expect(await out.watchNotifications().first, isEmpty);
    });

    test('nextDuePeriod: current month, skips paid months, respects the lease range', () {
      final now = DateTime(2026, 11, 25);
      TenantTransaction paid(String period) => TenantTransaction(id: 'l1_$period', leaseId: 'l1', period: period, status: 'paid');
      expect(nextDuePeriod(activeLease, const [], now), '2026-11');
      expect(nextDuePeriod(activeLease, [paid('2026-11')], now), '2026-12');
      expect(nextDuePeriod(activeLease, [paid('2026-11'), paid('2026-12')], now), '2027-01');
      expect(nextDuePeriod(activeLease, [const TenantTransaction(id: 'x', leaseId: 'l1', period: '2026-11', status: 'pending')], now), '2026-11');
      expect(nextDuePeriod(activeLease, [const TenantTransaction(id: 'x', leaseId: 'other', period: '2026-11', status: 'paid')], now), '2026-11');
      expect(nextDuePeriod(offer, const [], now), isNull);
      const ending = TenantLease(id: 'l1', status: 'active', startDate: '2026-01-01', endDate: '2026-11-30');
      expect(nextDuePeriod(ending, [paid('2026-11')], now), isNull);
      const later = TenantLease(id: 'l1', status: 'active', startDate: '2027-02-01', endDate: '2027-12-31');
      expect(nextDuePeriod(later, const [], now), '2027-02');
      expect(nextDuePeriod(activeLease, [paid('2026-12')], DateTime(2026, 12, 31)), '2027-01');
    });
  });

  group('home', () {
    testWidgets('shows the tenant\'s real active lease, not demo data', (tester) async {
      final backend = FakeTenantBackend()..leases = const [activeLease];
      await pump(tester, home(backend));
      expect(find.text('Marina Apartment'), findsOneWidget);
      expect(find.textContaining('8,500'), findsOneWidget);
      expect(find.text(leasePeriodText(AppLocalizations(const Locale('en')), '2026-01-01', '2027-12-31')), findsOneWidget);
      expect(find.textContaining('From'), findsOneWidget);
      expect(find.textContaining('Karim'), findsNothing);
      expect(find.textContaining('Beverly'), findsNothing);
      expect(find.text('2026-11-01'), findsNothing);
      expect(find.text('Find a property'), findsNothing);
    });

    testWidgets('no lease: welcome with the Find a property button, requests and applications with statuses', (tester) async {
      var found = 0;
      final requests = FakeRequestsBackend()
        ..viewings = const [ViewingRequestItem(id: 'v1', listingId: 'p1', status: 'confirmed', listingTitles: {'en': 'Marina Apartment'}, preferredDate: '2026-12-02')]
        ..applications = const [RentalApplicationItem(id: 'a1', listingId: 'p2', status: 'pending', listingTitles: {'en': 'Palm Villa'})];
      await pump(tester, home(FakeTenantBackend(), requests: requests, onFind: () => found++));
      expect(find.text('Welcome to your tenant account'), findsOneWidget);
      expect(find.textContaining('lease offer, you will be notified and can approve it here'), findsOneWidget);
      expect(find.text('Marina Apartment'), findsOneWidget);
      expect(find.text('Confirmed'), findsOneWidget);
      expect(find.text('Palm Villa'), findsOneWidget);
      expect(find.text('Pending'), findsOneWidget);
      await tester.tap(find.text('Find a property'));
      expect(found, 1);
    });

    testWidgets('no lease and nothing sent yet: empty hints', (tester) async {
      await pump(tester, home(FakeTenantBackend()));
      expect(find.text('You have not requested any viewings yet.'), findsOneWidget);
      expect(find.text('You have not applied to rent anything yet.'), findsOneWidget);
    });

    testWidgets('TAQ-243: a tenant with an active lease and an offer still sees their viewings and applications with statuses', (tester) async {
      final backend = FakeTenantBackend()..leases = const [offer, activeLease];
      final requests = FakeRequestsBackend()
        ..viewings = const [
          ViewingRequestItem(id: 'v1', listingId: 'p3', status: 'confirmed', listingTitles: {'en': 'Downtown Studio'}, preferredDate: '2026-12-02', responseNote: 'See you at 5pm'),
        ]
        ..applications = const [
          RentalApplicationItem(id: 'a1', listingId: 'p4', status: 'rejected', listingTitles: {'en': 'JLT Loft'}, responseNote: 'Already rented'),
        ];
      await pump(tester, home(backend, requests: requests));
      expect(find.text('Palm Villa'), findsOneWidget);
      expect(find.text('Marina Apartment'), findsOneWidget);
      expect(find.text('Welcome to your tenant account'), findsNothing);
      expect(find.text('Find a property'), findsNothing);
      final loc = AppLocalizations(const Locale('en'));
      expect(find.text(loc.tr('tnMyViewings')), findsOneWidget);
      expect(find.text(loc.tr('tnMyApplications')), findsOneWidget);
      expect(find.text('Downtown Studio'), findsOneWidget);
      expect(find.text('Confirmed'), findsOneWidget);
      expect(find.text('See you at 5pm'), findsOneWidget);
      expect(find.text('JLT Loft'), findsOneWidget);
      expect(find.text(loc.tr('rqStatus_rejected')), findsOneWidget);
      expect(find.text('Already rented'), findsOneWidget);
    });

    testWidgets('TAQ-243: a tenant with only an active lease and nothing sent sees the empty request hints', (tester) async {
      final backend = FakeTenantBackend()..leases = const [activeLease];
      await pump(tester, home(backend));
      expect(find.text('You have not requested any viewings yet.'), findsOneWidget);
      expect(find.text('You have not applied to rent anything yet.'), findsOneWidget);
    });

    testWidgets('TAQ-243: same in Arabic for a tenant with an offer', (tester) async {
      final backend = FakeTenantBackend()..leases = const [offer];
      await pump(tester, home(backend), locale: const Locale('ar'));
      final loc = AppLocalizations(const Locale('ar'));
      expect(find.text(loc.tr('tnMyViewings')), findsOneWidget);
      expect(find.text(loc.tr('tnMyApplications')), findsOneWidget);
    });

    testWidgets('a lease offer can be approved after confirming', (tester) async {
      final backend = FakeTenantBackend()..leases = const [offer];
      await pump(tester, home(backend));
      expect(find.text('A lease offer is waiting for you'), findsOneWidget);
      expect(find.text('Welcome to your tenant account'), findsNothing);
      await tester.tap(find.text('Approve lease'));
      await tester.pumpAndSettle();
      expect(backend.decisions, isEmpty, reason: 'nothing is sent before confirming');
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(backend.decisions, {'l2': true});
      expect(find.textContaining('now active'), findsOneWidget);
    });

    testWidgets('a lease offer can be rejected, and cancelling sends nothing', (tester) async {
      final backend = FakeTenantBackend()..leases = const [offer];
      await pump(tester, home(backend));
      await tester.tap(find.text('Reject lease'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(backend.decisions, isEmpty);
      await tester.tap(find.text('Reject lease'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(backend.decisions, {'l2': false});
    });

    testWidgets('a refused decision is reported', (tester) async {
      final backend = FakeTenantBackend()
        ..leases = const [offer]
        ..failDecision = Exception('permission-denied');
      await pump(tester, home(backend));
      await tester.tap(find.text('Approve lease'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(find.text('We could not save your decision. Please try again.'), findsOneWidget);
    });

    testWidgets('a second tenant accepting a leased property is told why (TAQ-110)', (tester) async {
      final backend = FakeTenantBackend()
        ..leases = const [offer]
        ..failDecision = FirebaseFunctionsException(
          code: 'failed-precondition',
          message: 'This property already has an active lease.',
          details: {'reason': 'property_already_leased'},
        );
      await pump(tester, home(backend));
      await tester.tap(find.text('Approve lease'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(find.text('This property already has an active lease, so this offer cannot be accepted.'), findsOneWidget);
    });

    for (final locale in const [Locale('en'), Locale('ar')]) {
      testWidgets('TAQ-110 N-4: accepting an offer on a property that is not available is explained (${locale.languageCode})', (tester) async {
        final backend = FakeTenantBackend()
          ..leases = const [offer]
          ..failDecision = FirebaseFunctionsException(
            code: 'failed-precondition',
            message: 'This property is not available to let right now.',
            details: {'reason': 'property_not_available', 'rentalStatus': 'maintenance'},
          );
        final loc = AppLocalizations(locale);
        await pump(tester, home(backend), locale: locale);
        await tester.tap(find.text(loc.tr('tnApprove')));
        await tester.pumpAndSettle();
        await tester.tap(find.text(loc.tr('confirm')));
        await tester.pumpAndSettle();
        expect(find.text(loc.tr('tnPropertyNotAvailable')), findsOneWidget);
        expect(find.text('This property is not available to let right now.'), findsNothing, reason: 'the server text is not shown');
        expect(backend.decisions, isEmpty);
      });
    }

    test('TAQ-110: unavailable, unregistered and conflicting properties map to their own messages', () {
      expect(decisionErrorKey('try_again'), 'tnDecisionTryAgain');
      expect(decisionErrorKey('property_not_available'), 'tnPropertyNotAvailable');
      expect(decisionErrorKey('property_not_registered'), 'tnOfferPropertyInvalid');
      expect(decisionErrorKey('property_id_conflict'), 'tnOfferPropertyInvalid');
      expect(AppLocalizations(const Locale('ar')).tr('tnPropertyNotAvailable'), 'هذا العقار غير متاح للإيجار حالياً، ولا يمكن قبول هذا العرض. تواصل مع المالك أو الوكالة.');
      expect(AppLocalizations(const Locale('en')).tr('tnPropertyNotAvailable'), 'This property is not available to let right now, so this offer cannot be accepted. Contact the owner or agency.');
      expect(AppLocalizations(const Locale('hi')).tr('tnPropertyNotAvailable'), isNot('tnPropertyNotAvailable'));
    });

    test('every refusal reason maps to a message in all three languages (TAQ-110)', () {
      final keys = {
        for (final reason in [
          'property_already_leased', 'offer_expired', 'not_pending', 'property_not_found', 'property_not_managed',
          'property_agency_managed', 'owner_not_landlord', 'rent_invalid', 'rent_missing', 'lease_dates_invalid', 'other', '',
          'property_not_available', 'property_not_registered', 'property_id_conflict',
        ])
          decisionErrorKey(reason),
      };
      expect(keys, containsAll(['tnPropertyAlreadyLeased', 'tnOfferExpired', 'tnOfferNotPending', 'tnOfferPropertyInvalid', 'tnOfferTermsInvalid', 'tnDecisionFailed']));
      for (final lang in ['ar', 'en', 'hi']) {
        final loc = AppLocalizations(Locale(lang));
        for (final key in keys) {
          expect(loc.tr(key), isNot(key), reason: '$lang $key');
        }
      }
    });

    testWidgets('past leases are listed with their status; drafts are hidden', (tester) async {
      final backend = FakeTenantBackend()
        ..leases = const [
          activeLease,
          TenantLease(id: 'old', status: 'expired', propertyTitle: 'Old Flat', startDate: '2024-01-01', endDate: '2024-12-31'),
          TenantLease(id: 'dr', status: 'draft', propertyTitle: 'Secret Draft'),
        ];
      await pump(tester, home(backend));
      expect(find.text('Old Flat'), findsOneWidget);
      expect(find.text('Expired'), findsOneWidget);
      expect(find.text('Secret Draft'), findsNothing);
    });

    test('TAQ-244: lease period strings: two RTL lines in Arabic, one LTR line otherwise, no arrows', () {
      final ar = AppLocalizations(const Locale('ar'));
      final (from, to) = leasePeriodLines(ar, '2026-12-01', '2027-11-30');
      expect(from, 'من \u20662026-12-01\u2069');
      expect(to, 'إلى \u20662027-11-30\u2069');
      expect(from, isNot(contains('2027-11-30')));
      expect(to, isNot(contains('2026-12-01')));
      expect(leasePeriodSemantics(ar, '2026-12-01', '2027-11-30'), 'من 2026-12-01 إلى 2027-11-30');
      expect(leasePeriodLines(ar, '', '2027-11-30').$1, 'من —');
      expect(leasePeriodText(AppLocalizations(const Locale('en')), '2026-12-01', '2027-11-30'),
          'From \u20662026-12-01\u2069 to \u20662027-11-30\u2069');
      expect(leasePeriodText(AppLocalizations(const Locale('hi')), '2026-12-01', '2027-11-30'),
          '\u20662026-12-01\u2069 से \u20662027-11-30\u2069 तक');
      for (final lang in ['ar', 'en', 'hi']) {
        final loc = AppLocalizations(Locale(lang));
        final all = [leasePeriodText(loc, 'a', 'b'), leasePeriodLines(loc, 'a', 'b').$1, leasePeriodLines(loc, 'a', 'b').$2];
        for (final t in all) {
          expect(t, isNot(contains('→')), reason: lang);
          expect(t, isNot(contains('←')), reason: lang);
          expect(t, isNot(contains('{')), reason: lang);
        }
      }
    });

    Future<void> expectArabicTwoLines(WidgetTester tester, String start, String end) async {
      final (from, to) = leasePeriodLines(AppLocalizations(const Locale('ar')), start, end);
      final line1 = find.text(from);
      final line2 = find.text(to);
      expect(line1, findsOneWidget, reason: from);
      expect(line2, findsOneWidget, reason: to);
      for (final line in [line1, line2]) {
        expect(find.ancestor(of: line, matching: find.byType(TenantDetailRow)), findsOneWidget);
        expect(tester.widget<Text>(line).textAlign, TextAlign.end);
        expect(Directionality.of(tester.element(line)), TextDirection.rtl);
      }
      // Start line above end line.
      expect(tester.getRect(line1).top, lessThan(tester.getRect(line2).top));
      // On each RTL line the word paints right of its date.
      final p1 = tester.renderObject<RenderParagraph>(line1);
      final p2 = tester.renderObject<RenderParagraph>(line2);
      if (start.isNotEmpty) expect(paintedLeft(p1, 'من'), greaterThan(paintedLeft(p1, start)));
      expect(paintedLeft(p2, 'إلى'), greaterThan(paintedLeft(p2, end)));
      // Screen readers get the logical sentence.
      final value = find.ancestor(of: line1, matching: find.byType(LeasePeriodValue));
      expect(value, findsOneWidget);
      final sentence = 'من ${start.isEmpty ? '—' : start} إلى $end';
      final semanticsWidget = tester.widget<Semantics>(find.descendant(of: value, matching: find.byType(Semantics)).first);
      expect(semanticsWidget.properties.label, sentence);
      expect(semanticsWidget.excludeSemantics, isTrue);
      expect(tester.getSemantics(value).label, sentence);
      expect(find.bySemanticsLabel(sentence), findsOneWidget);
    }

    testWidgets('TAQ-244: in Arabic the period row is two RTL lines, من start above إلى end (offer and active lease)', (tester) async {
      final semantics = tester.ensureSemantics();
      final backend = FakeTenantBackend()..leases = const [offer, activeLease];
      await pump(tester, home(backend), locale: const Locale('ar'));
      await expectArabicTwoLines(tester, '2026-12-01', '2027-11-30');
      await expectArabicTwoLines(tester, '2026-01-01', '2027-12-31');
      expect(find.textContaining('→'), findsNothing);
      expect(find.textContaining('←'), findsNothing);
      semantics.dispose();
    });

    testWidgets('TAQ-244: at 390 px wide Arabic still puts the start line above the end line', (tester) async {
      final semantics = tester.ensureSemantics();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final backend = FakeTenantBackend()..leases = const [offer, activeLease];
      await pump(tester, home(backend), locale: const Locale('ar'));
      await expectArabicTwoLines(tester, '2026-12-01', '2027-11-30');
      await expectArabicTwoLines(tester, '2026-01-01', '2027-12-31');
      semantics.dispose();
    });

    testWidgets('TAQ-244: a missing start date shows — on the من line', (tester) async {
      final semantics = tester.ensureSemantics();
      final backend = FakeTenantBackend()
        ..leases = const [
          TenantLease(id: 'l9', status: 'active', propertyTitle: 'No Start', monthlyRent: 1000, currencyCode: 'AED', endDate: '2027-12-31'),
        ];
      await pump(tester, home(backend), locale: const Locale('ar'));
      expect(find.text('من —'), findsOneWidget);
      await expectArabicTwoLines(tester, '', '2027-12-31');
      semantics.dispose();
    });

    testWidgets('TAQ-244: in English and Hindi the period is one line, start left of end, no arrows', (tester) async {
      for (final lang in ['en', 'hi']) {
        final backend = FakeTenantBackend()..leases = const [activeLease];
        await pump(tester, home(backend), locale: Locale(lang));
        final loc = AppLocalizations(Locale(lang));
        final finder = find.text(leasePeriodText(loc, '2026-01-01', '2027-12-31'));
        expect(finder, findsOneWidget, reason: lang);
        expect(find.text(leasePeriodLines(loc, '2026-01-01', '2027-12-31').$1), findsNothing, reason: lang);
        final p = tester.renderObject<RenderParagraph>(finder);
        expect(paintedLeft(p, '2026-01-01'), lessThan(paintedLeft(p, '2027-12-31')), reason: lang);
        final text = p.text.toPlainText();
        if (lang == 'en') {
          expect(text, allOf(contains('From'), contains(' to ')));
        } else {
          expect(text, allOf(contains('से'), contains('तक')));
        }
        expect(find.textContaining('→'), findsNothing);
        expect(find.textContaining('←'), findsNothing);
      }
    });

    testWidgets('renders in Arabic and Hindi', (tester) async {
      await pump(tester, home(FakeTenantBackend()), locale: const Locale('ar'));
      expect(find.text('ابحث عن عقار'), findsOneWidget);
      await pump(tester, home(FakeTenantBackend()), locale: const Locale('hi'));
      expect(find.text('संपत्ति खोजें'), findsOneWidget);
    });
  });

  group('payments', () {
    TenantPaymentsView payments(FakeTenantBackend backend) => TenantPaymentsView(
          key: UniqueKey(),
          service: TenantLeaseService(backend: backend),
          now: () => DateTime(2026, 11, 25),
        );

    testWidgets('shows rent due with a visible but disabled Pay now', (tester) async {
      final backend = FakeTenantBackend()..leases = const [activeLease];
      await pump(tester, payments(backend));
      expect(find.text('Rent for November 2026'), findsOneWidget);
      expect(find.textContaining('8,500'), findsOneWidget);
      expect(find.text('Online payment is coming soon.'), findsOneWidget);
      final button = find.ancestor(of: find.text('Pay Now Online'), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton));
      expect(button, findsOneWidget);
      expect(tester.widget<ButtonStyleButton>(button).onPressed, isNull);
      await tester.tap(find.text('Pay Now Online'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
    });

    testWidgets('history lists real transactions with receipt details; invoices are not invented', (tester) async {
      final backend = FakeTenantBackend()
        ..leases = const [activeLease]
        ..transactions = const [
          TenantTransaction(id: 'l1_2026-10', leaseId: 'l1', period: '2026-10', amount: 8500, status: 'paid', invoiceNumber: 'TASHIL-INV-l1_2026-10'),
          TenantTransaction(id: 'l1_2026-11', leaseId: 'l1', period: '2026-11', amount: 8500, status: 'failed'),
        ]
        ..invoices = const [
          TenantInvoice(invoiceNumber: 'TASHIL-INV-l1_2026-10', transactionId: 'l1_2026-10', paymentMethod: 'cash', paymentReference: 'RCPT-77'),
        ];
      await pump(tester, payments(backend));
      expect(find.text('Paid'), findsOneWidget);
      expect(find.text('Failed'), findsOneWidget);
      expect(find.textContaining(friendlyInvoiceNumber('TASHIL-INV-l1_2026-10')), findsOneWidget);
      expect(find.textContaining('TASHIL-INV-'), findsNothing, reason: 'TAQ-265: no internal lease id on screen');
      expect(find.text(activeLease.propertyTitle), findsWidgets, reason: 'TAQ-265: the unit is named');
      expect(find.text('Cash'), findsOneWidget);
      expect(find.text('RCPT-77'), findsOneWidget);
      expect(find.text('Rent for November 2026'), findsNWidgets(2), reason: 'the due card and the failed attempt');
    });

    testWidgets('a paid month moves the due card to the next month', (tester) async {
      final backend = FakeTenantBackend()
        ..leases = const [activeLease]
        ..transactions = const [TenantTransaction(id: 'l1_2026-11', leaseId: 'l1', period: '2026-11', amount: 8500, status: 'paid')];
      await pump(tester, payments(backend));
      expect(find.text('Rent for December 2026'), findsOneWidget);
    });

    testWidgets('TAQ-265: Arabic shows the month by name, not a digits pair that reads backwards', (tester) async {
      final backend = FakeTenantBackend()..leases = const [activeLease];
      await pump(tester, payments(backend), locale: const Locale('ar'));
      expect(find.text('إيجار شهر نوفمبر 2026'), findsOneWidget);
      expect(find.textContaining('2026-11'), findsNothing);
    });

    test('TAQ-265: invoice numbers are short and stable; other formats are kept', () {
      final a = friendlyInvoiceNumber('TASHIL-INV-demo-owner-lease-active-1_2026-10');
      expect(a, matches(RegExp(r'^INV-202610-[0-9A-Z]{4}$')));
      expect(friendlyInvoiceNumber('TASHIL-INV-demo-owner-lease-active-1_2026-10'), a);
      expect(friendlyInvoiceNumber('TASHIL-INV-other_2026-10'), isNot(a));
      expect(friendlyInvoiceNumber('RCPT-1'), 'RCPT-1');
    });

    testWidgets('no lease: empty state and no Pay now', (tester) async {
      await pump(tester, payments(FakeTenantBackend()));
      expect(find.text('No active lease yet'), findsOneWidget);
      expect(find.text('Pay Now Online'), findsNothing);
      expect(find.text('No payments yet.'), findsOneWidget);
    });

    testWidgets('the legacy checkout dialog never marks an invoice paid and its button is disabled', (tester) async {
      final service = RentCollectionService();
      final invoice = RentInvoiceModel(
        id: 'inv-x',
        invoiceNumber: 'INV-X',
        contractNumber: 'C-1',
        countryCode: 'AE',
        unitTitle: 'Unit',
        unitNumber: '1',
        buildingName: 'B',
        district: 'D',
        tenant: TenantInfo(name: 'T', phone: '1', email: 't@example.com', idNumber: '1'),
        owner: OwnerPayoutInfo(name: 'O', bankName: 'Bank', iban: 'AE000', accountNumber: '1', walletOrVpa: 'o'),
        baseAmount: 1000,
        dueDate: DateTime(2026, 12, 1),
        status: 'due_soon',
      );
      await pump(tester, TenantCheckoutDialog(invoice: invoice));
      final button = find.ancestor(of: find.text('Pay Now Online'), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton));
      expect(tester.widget<ButtonStyleButton>(button).onPressed, isNull);
      expect(find.text('Online payment is coming soon.'), findsOneWidget);
      expect(invoice.status, 'due_soon');
      expect(service.invoicesNotifier.value.where((i) => i.id == 'inv-x'), isEmpty, reason: 'showing the dialog does not touch the service');
    });
  });

  group('notifications', () {
    final unread = TenantNotification(id: 'n1', type: 'lease_offer', title: const {'en': 'A lease offer is waiting', 'ar': 'عرض عقد'}, body: const {'en': 'Review it.'}, createdAt: DateTime(2026, 11, 25));
    final readOne = TenantNotification(id: 'n2', title: const {'en': 'Rent payment confirmed'}, body: const {'en': 'Paid.'}, read: true, createdAt: DateTime(2026, 11, 1));

    TenantNotificationsView view(FakeTenantBackend backend) => TenantNotificationsView(key: UniqueKey(), service: TenantLeaseService(backend: backend));

    testWidgets('lists notifications newest first with a read state', (tester) async {
      final backend = FakeTenantBackend()..notifications = [readOne, unread];
      await pump(tester, view(backend));
      expect(find.text('A lease offer is waiting'), findsOneWidget);
      expect(find.text('Rent payment confirmed'), findsOneWidget);
      expect(tester.getTopLeft(find.text('A lease offer is waiting')).dy, lessThan(tester.getTopLeft(find.text('Rent payment confirmed')).dy));
      expect(find.byIcon(Icons.notifications_active_rounded), findsOneWidget);
      expect(find.byIcon(Icons.notifications_none_rounded), findsOneWidget);
    });

    testWidgets('tapping an unread notification marks it read; read ones are left alone', (tester) async {
      final backend = FakeTenantBackend()..notifications = [unread, readOne];
      await pump(tester, view(backend));
      await tester.tap(find.text('Rent payment confirmed'));
      await tester.pumpAndSettle();
      expect(backend.read, isEmpty);
      await tester.tap(find.text('A lease offer is waiting'));
      await tester.pumpAndSettle();
      expect(backend.read, ['n1']);
    });

    testWidgets('mark all read only touches unread ones', (tester) async {
      final backend = FakeTenantBackend()..notifications = [unread, readOne];
      await pump(tester, view(backend));
      await tester.tap(find.text('Mark all as read'));
      await tester.pumpAndSettle();
      expect(backend.read, ['n1']);
    });

    testWidgets('empty state, and the text follows the language', (tester) async {
      await pump(tester, view(FakeTenantBackend()));
      expect(find.text('No notifications yet.'), findsOneWidget);
      expect(find.text('Mark all as read'), findsNothing);
      final backend = FakeTenantBackend()..notifications = [unread];
      await pump(tester, view(backend), locale: const Locale('ar'));
      expect(find.text('عرض عقد'), findsOneWidget);
    });
  });

  group('TAQ-266 notifications open what they are about', () {
    test('each notification type maps to its tab', () {
      expect(tenantTabForNotification('lease_offer'), 0);
      expect(tenantTabForNotification('rental_due_reminder'), 1);
      expect(tenantTabForNotification('rent_payment_receipt'), 1);
      expect(tenantTabForNotification('refund_required'), 1);
      expect(tenantTabForNotification('viewing_declined'), 3);
      expect(tenantTabForNotification('application_rejected'), 3);
      expect(tenantTabForNotification('something_else'), isNull);
    });

    testWidgets('tapping marks read and opens the tab; the listing and the time are shown', (tester) async {
      final declined = TenantNotification(
        id: 'n9',
        type: 'viewing_declined',
        title: const {'en': 'Viewing declined'},
        body: const {'en': 'Your viewing request could not be accepted this time.'},
        listingTitles: const {'en': 'Marina 2BR'},
        createdAt: DateTime(2026, 11, 30, 0, 57),
      );
      final backend = FakeTenantBackend()..notifications = [declined];
      final opened = <int>[];
      await pump(tester, TenantNotificationsView(service: TenantLeaseService(backend: backend), onOpen: opened.add));
      expect(find.text('Marina 2BR'), findsOneWidget);
      expect(find.textContaining('November 30, 2026'), findsOneWidget);
      await tester.tap(find.text('Viewing declined'));
      await tester.pumpAndSettle();
      expect(backend.read, ['n9']);
      expect(opened, [3]);
    });

    test('the listing title is read from the server document', () {
      final n = TenantNotification.fromMap('x', {'type': 'application_rejected', 'listingTitles': {'ar': 'شقة', 'en': 'Flat'}});
      expect(n.listingTitleFor('ar'), 'شقة');
      expect(n.listingTitleFor('hi'), 'Flat');
    });
  });

  group('TAQ-267 my requests tab', () {
    testWidgets('lists viewings and applications with status and sent date', (tester) async {
      final requests = FakeRequestsBackend()
        ..viewings = [ViewingRequestItem(id: 'v1', listingId: 'p1', status: 'declined', listingTitles: const {'en': 'Marina 2BR'}, createdAt: DateTime(2026, 11, 29))]
        ..applications = const [RentalApplicationItem(id: 'a1', listingId: 'p2', status: 'pending', listingTitles: {'en': 'Bay Studio'})];
      await pump(tester, TenantRequestsView(requests: RequestsService(backend: requests)));
      expect(find.text('My requests'), findsOneWidget);
      expect(find.text('Marina 2BR'), findsOneWidget);
      expect(find.text('Declined'), findsOneWidget);
      expect(find.textContaining('Sent on'), findsOneWidget);
      expect(find.text('Bay Studio'), findsOneWidget);
      expect(find.text('Pending'), findsOneWidget);
    });
  });

  group('TAQ-319 withdraw a pending request', () {
    FakeWithdrawingBackend backend() => FakeWithdrawingBackend()
      ..viewings = const [
        ViewingRequestItem(id: 'v1', listingId: 'p1', status: 'pending', listingTitles: {'en': 'Marina 2BR', 'ar': 'شقة المارينا'}),
        ViewingRequestItem(id: 'v2', listingId: 'p2', status: 'confirmed', listingTitles: {'en': 'Bay Studio'}),
      ]
      ..applications = const [
        RentalApplicationItem(id: 'a1', listingId: 'p3', status: 'pending', listingTitles: {'en': 'Palm Villa'}),
        RentalApplicationItem(id: 'a2', listingId: 'p4', status: 'withdrawn', listingTitles: {'en': 'JLT Loft'}),
      ];

    testWidgets('only pending items offer Withdraw, and it asks before sending', (tester) async {
      final b = backend();
      await pump(tester, TenantRequestsView(requests: RequestsService(backend: b)));
      expect(find.byKey(const ValueKey('tnWithdraw:v:v1')), findsOneWidget);
      expect(find.byKey(const ValueKey('tnWithdraw:a:a1')), findsOneWidget);
      expect(find.byKey(const ValueKey('tnWithdraw:v:v2')), findsNothing);
      expect(find.byKey(const ValueKey('tnWithdraw:a:a2')), findsNothing);
      expect(find.text('Withdrawn'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('tnWithdraw:v:v1')));
      await tester.pumpAndSettle();
      expect(find.text('Withdraw this request?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(b.withdrawn, isEmpty);

      await tester.tap(find.byKey(const ValueKey('tnWithdraw:a:a1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Withdraw').last);
      await tester.pumpAndSettle();
      expect(b.withdrawn, ['a:a1']);
      expect(find.text('Request withdrawn'), findsOneWidget);
    });

    testWidgets('a failed withdraw says so and sends nothing else', (tester) async {
      final b = backend()..fail = Exception('permission-denied');
      await pump(tester, TenantRequestsView(requests: RequestsService(backend: b)));
      await tester.tap(find.byKey(const ValueKey('tnWithdraw:v:v1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Withdraw').last);
      await tester.pumpAndSettle();
      expect(find.text('Could not withdraw the request. Please try again.'), findsOneWidget);
    });

    testWidgets('a backend without withdraw shows no button', (tester) async {
      final b = FakeRequestsBackend()..viewings = const [ViewingRequestItem(id: 'v1', listingId: 'p1', status: 'pending')];
      await pump(tester, TenantRequestsView(requests: RequestsService(backend: b)));
      expect(find.byKey(const ValueKey('tnWithdraw:v:v1')), findsNothing);
    });

    for (final (locale, button, status) in [
      (const Locale('ar'), 'سحب الطلب', 'تم سحبه'),
      (const Locale('hi'), 'वापस लें', 'वापस लिया गया'),
    ]) {
      testWidgets('labels in ${locale.languageCode}', (tester) async {
        await pump(tester, TenantRequestsView(requests: RequestsService(backend: backend())), locale: locale);
        expect(find.text(button), findsNWidgets(2));
        expect(find.text(status), findsOneWidget);
      });
    }
  });

  group('TAQ-268 header', () {
    testWidgets('logout asks first; cancelling keeps the tenant signed in', (tester) async {
      bool? result;
      await pump(tester, Builder(builder: (context) => TextButton(onPressed: () async => result = await confirmLogout(context), child: const Text('out'))));
      await tester.tap(find.text('out'));
      await tester.pumpAndSettle();
      expect(find.text('Log out?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(result, isFalse);
      await tester.tap(find.text('out'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Logout'));
      await tester.pumpAndSettle();
      expect(result, isTrue);
    });

    test('the blue palette has one name in every language', () {
      expect(M3ThemePalette.oceanBlue.getLocalizedName('en'), 'Royal Blue');
      expect(M3ThemePalette.oceanBlue.getLocalizedName('ar'), 'الأزرق الملكي');
    });
  });
}
