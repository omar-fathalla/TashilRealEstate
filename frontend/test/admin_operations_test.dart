import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/features/admin/admin_dashboard.dart';
import 'package:tashil_real_estate/features/admin/admin_data_source.dart';
import 'package:tashil_real_estate/features/admin/admin_operations.dart';
import 'package:tashil_real_estate/features/maintenance/models/maintenance_ticket.dart';
import 'package:tashil_real_estate/features/portfolio/models/portfolio_models.dart';

/// TAQ-320: a data source with maintenance and contracts, on top of the usual admin calls.
class _FakeOpsData implements AdminDataSource, AdminOperationsSource {
  _FakeOpsData({this.superAdmin = false, this.contracts = true, List<MaintenanceTicket>? tickets, this.leases = const []})
      : tickets = tickets ?? _defaultTickets();

  final bool superAdmin;
  final bool contracts;
  List<MaintenanceTicket> tickets;
  final List<PortfolioLease> leases;
  final calls = <String>[];
  bool failWrites = false;
  final _mt = StreamController<List<MaintenanceTicket>>.broadcast();

  static List<MaintenanceTicket> _defaultTickets() => [
        MaintenanceTicket(id: 'm1', title: 'Leaking tap', status: 'pending', propertyTitle: 'Marina flat', createdAt: DateTime(2026, 11, 3)),
        MaintenanceTicket(id: 'm2', title: 'AC broken', status: 'escalated', propertyTitle: 'Marina flat', createdAt: DateTime(2026, 11, 2)),
        MaintenanceTicket(id: 'm3', title: 'Door fixed', status: 'resolved', propertyTitle: 'JVC villa', createdAt: DateTime(2026, 11, 1)),
        MaintenanceTicket(id: 'm4', title: 'Withdrawn ask', status: 'cancelled', createdAt: DateTime(2026, 10, 1)),
      ];

  Future<void> _write(String call) async {
    calls.add(call);
    if (failWrites) throw Exception('permission-denied');
  }

  @override
  Stream<List<AdminListing>> watchListings(String langCode) => Stream.value(const []);
  @override
  Future<void> setVerified(String listingId, bool verified) => _write('verify');
  @override
  Future<void> hide(AdminListing listing, {String reason = ''}) => _write('hide');
  @override
  Future<void> restore(AdminListing listing) => _write('restore');
  @override
  Future<AdminUserPage> loadUsers({String? startAfter}) async => const AdminUserPage(users: []);
  @override
  Stream<List<AdminAgencyRow>> watchAgencies(String langCode) => Stream.value(const []);
  @override
  Future<bool> canVerifyAgencies() async => superAdmin;
  @override
  Future<void> setAgencyLicence(String agencyId, String status) => _write('licence');

  @override
  Stream<List<MaintenanceTicket>> watchMaintenance() async* {
    yield tickets;
    yield* _mt.stream;
  }

  @override
  Future<void> escalateMaintenance(String id) => _write('escalate:$id');
  @override
  Future<void> resolveMaintenance(String id, {String note = ''}) => _write('resolve:$id');
  @override
  Future<bool> canReadContracts() async => contracts;
  @override
  Stream<List<PortfolioLease>> watchContracts() {
    calls.add('watchContracts');
    return Stream.value(leases);
  }
}

Widget _app(Widget home, Locale locale) => MaterialApp(
      locale: locale,
      supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(useMaterial3: true),
      home: home,
    );

Future<void> _pump(WidgetTester tester, _FakeOpsData data,
    {Locale locale = const Locale('en'), Size size = const Size(1000, 900)}) async {
  LocaleController.setLocale(locale);
  await tester.binding.setSurfaceSize(size);
  addTearDown(() {
    tester.binding.setSurfaceSize(null);
    LocaleController.setLocale(const Locale('ar'));
  });
  await tester.pumpWidget(_app(AdminDashboard(dataSource: data, onSignOut: () async {}), locale));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _open(WidgetTester tester, String tab) async {
  await tester.ensureVisible(find.text(tab));
  await tester.tap(find.text(tab));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the Admin action follows the maintenance status', () {
    expect(adminActionFor(const MaintenanceTicket(id: 'a', title: 't', status: 'pending')), AdminMaintenanceAction.escalate);
    expect(adminActionFor(const MaintenanceTicket(id: 'a', title: 't', status: 'in_progress')), AdminMaintenanceAction.escalate);
    expect(adminActionFor(const MaintenanceTicket(id: 'a', title: 't', status: 'escalated')), AdminMaintenanceAction.resolve);
    expect(adminActionFor(const MaintenanceTicket(id: 'a', title: 't', status: 'resolved')), isNull);
    expect(adminActionFor(const MaintenanceTicket(id: 'a', title: 't', status: 'cancelled')), isNull);
  });

  group('TAQ-320 admin maintenance', () {
    testWidgets('TAQ-345: a plain Admin sees Maintenance and Contracts', (tester) async {
      await _pump(tester, _FakeOpsData());
      expect(find.text('Maintenance'), findsOneWidget);
      expect(find.text('Contracts'), findsOneWidget);
    });

    testWidgets('no Contracts tab when the account may not read leases', (tester) async {
      await _pump(tester, _FakeOpsData(contracts: false));
      expect(find.text('Maintenance'), findsOneWidget);
      expect(find.text('Contracts'), findsNothing);
    });

    testWidgets('open requests are listed with the right action each; resolved ones are filtered out', (tester) async {
      await _pump(tester, _FakeOpsData());
      await _open(tester, 'Maintenance');
      expect(find.text('Leaking tap'), findsOneWidget);
      expect(find.text('AC broken'), findsOneWidget);
      expect(find.text('Door fixed'), findsNothing);
      expect(find.byKey(const Key('admin-mt-escalate-m1')), findsOneWidget);
      expect(find.byKey(const Key('admin-mt-resolve-m2')), findsOneWidget);
      expect(find.byKey(const Key('admin-mt-escalate-m2')), findsNothing);

      await tester.tap(find.byKey(const Key('admin-mt-filter-all')));
      await tester.pump();
      expect(find.text('Door fixed'), findsOneWidget);
      expect(find.text('Withdrawn ask'), findsOneWidget);
      expect(find.byKey(const Key('admin-mt-escalate-m3')), findsNothing);
      expect(find.byKey(const Key('admin-mt-resolve-m3')), findsNothing);
      expect(find.byKey(const Key('admin-mt-escalate-m4')), findsNothing);
    });

    testWidgets('escalate asks first; cancelling writes nothing, confirming escalates', (tester) async {
      final data = _FakeOpsData();
      await _pump(tester, data);
      await _open(tester, 'Maintenance');

      await tester.tap(find.byKey(const Key('admin-mt-escalate-m1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(data.calls, isEmpty);

      await tester.tap(find.byKey(const Key('admin-mt-escalate-m1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Escalate').last);
      await tester.pumpAndSettle();
      expect(data.calls, ['escalate:m1']);
    });

    testWidgets('resolving an escalated request calls the data source', (tester) async {
      final data = _FakeOpsData();
      await _pump(tester, data);
      await _open(tester, 'Maintenance');
      await tester.tap(find.byKey(const Key('admin-mt-resolve-m2')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mark resolved').last);
      await tester.pumpAndSettle();
      expect(data.calls, ['resolve:m2']);
    });

    testWidgets('a rejected write shows an error and does not crash', (tester) async {
      final data = _FakeOpsData()..failWrites = true;
      await _pump(tester, data);
      await _open(tester, 'Maintenance');
      await tester.tap(find.byKey(const Key('admin-mt-escalate-m1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Escalate').last);
      await tester.pumpAndSettle();
      expect(find.text('The action failed'), findsOneWidget);
    });

    testWidgets('no requests shows the empty state', (tester) async {
      await _pump(tester, _FakeOpsData(tickets: []));
      await _open(tester, 'Maintenance');
      expect(find.text('No maintenance requests here'), findsOneWidget);
    });

    testWidgets('on a phone the tabs scroll and Maintenance still opens', (tester) async {
      await _pump(tester, _FakeOpsData(superAdmin: true), size: const Size(360, 780));
      expect(find.byKey(const Key('admin-tabs-scroll')), findsOneWidget);
      await _open(tester, 'Maintenance');
      expect(find.text('Leaking tap'), findsOneWidget);
      await _open(tester, 'Contracts');
      expect(find.text('No contracts yet'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders in Arabic and Hindi', (tester) async {
      await _pump(tester, _FakeOpsData(superAdmin: true), locale: const Locale('ar'), size: const Size(360, 780));
      await _open(tester, 'الصيانة');
      expect(find.text('تصعيد للإدارة'), findsOneWidget);
      expect(find.text('العقود'), findsOneWidget);

      await _pump(tester, _FakeOpsData(superAdmin: true), locale: const Locale('hi'), size: const Size(360, 780));
      await _open(tester, 'रखरखाव');
      expect(find.text('आगे बढ़ाएँ'), findsOneWidget);
      expect(find.text('अनुबंध'), findsOneWidget);
    });
  });

  group('TAQ-320 admin contracts', () {
    testWidgets('an Admin reads contracts, with no edit controls (TAQ-345)', (tester) async {
      final data = _FakeOpsData(leases: [
        PortfolioLease(
          id: 'l1',
          status: 'active',
          propertyTitle: 'Marina flat',
          tenantName: 'Demo Tenant',
          monthlyRent: 12000,
          startDate: '2026-01-01',
          endDate: '2026-12-31',
          updatedAt: DateTime(2026, 11, 1),
        ),
        const PortfolioLease(id: 'l2', status: 'weird_status', propertyTitle: 'JVC villa'),
      ]);
      await _pump(tester, data);
      expect(data.calls, isNot(contains('watchContracts')));
      await _open(tester, 'Contracts');
      expect(data.calls, contains('watchContracts'));
      expect(find.text('Marina flat'), findsOneWidget);
      expect(find.text('Active'), findsOneWidget);
      expect(find.text('Unknown'), findsOneWidget);
      expect(find.textContaining('Demo Tenant'), findsOneWidget);
      expect(find.byKey(const Key('admin-read-only-note')), findsOneWidget);
      expect(find.byType(TextButton), findsNothing);
    });
  });

  test('the Firestore operations source writes only the Maintenance fields the rules allow', () {
    final source = File('lib/features/admin/admin_operations_firebase.dart').readAsStringSync();
    final writes = RegExp(r'\.update\(\{(.*?)\}\);', dotAll: true).allMatches(source).toList();
    expect(writes.length, 2);
    for (final write in writes) {
      final keys = RegExp(r"'([a-z_]+)'\s*:").allMatches(write.group(1)!).map((m) => m.group(1)!).toSet();
      expect({'status', 'escalated', 'resolution_note', 'updated_at'}.containsAll(keys), isTrue, reason: write.group(0));
    }
    for (final forbidden in ['.set(', '.delete(', '.add(', 'batch']) {
      expect(source.contains(forbidden), isFalse, reason: forbidden);
    }
    expect(RegExp(r"collection\('Leases'\)\.limit\(200\)\.snapshots\(\)").hasMatch(source), isTrue);
    // TAQ-345: Admin and SuperAdmin read contracts; nobody else.
    expect(source.contains("claims['role'] == 'SuperAdmin' || claims['role'] == 'Admin'"), isTrue);
  });

  test('every TAQ-320 key exists in Arabic, English and Hindi', () {
    const keys = [
      'adminTabMaintenance', 'adminTabContracts', 'adminMtFilter_open', 'adminMtFilter_escalated',
      'adminMtFilter_resolved', 'adminMtFilter_all', 'adminMtEmpty', 'adminMtEscalate', 'adminMtEscalateBody',
      'adminMtResolve', 'adminMtResolveBody', 'adminContractsEmpty', 'adminPerMonth', 'adminLeaseStatus_draft',
      'adminLeaseStatus_pending_tenant_approval', 'adminLeaseStatus_active', 'adminLeaseStatus_rejected',
      'adminLeaseStatus_expired', 'adminLeaseStatus_terminated', 'adminLeaseStatus_other',
    ];
    for (final lang in ['ar', 'en', 'hi']) {
      final loc = AppLocalizations(Locale(lang));
      for (final k in keys) {
        expect(loc.tr(k), isNot(k), reason: '$lang is missing $k');
      }
    }
  });
}
