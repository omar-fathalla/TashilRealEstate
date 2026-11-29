// TAQ-250: outside demo builds the SuperAdmin "Agencies" badge on the rail and on the mobile drawer
// is the real Agencies count, from the same watchAgencies subscription the agencies panel shows.
// No badge while loading or after an error; the sample 48 stays for DEMO_DATA builds only.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/design_system/drawer/tashil_drawer_destination.dart';
import 'package:tashil_real_estate/core/design_system/navigation_rail/tashil_rail_destination.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/features/admin/admin_data_source.dart';
import 'package:tashil_real_estate/features/super_admin/super_admin_dashboard.dart';

AdminAgencyRow _agency(int i, {String status = 'pending'}) => AdminAgencyRow(
      id: 'agency-$i',
      name: 'Agency $i',
      verified: status == 'verified',
      city: 'Cairo',
      orn: 'ORN-$i',
      licenceStatus: status,
      countryCode: 'EG',
    );

class _FakeAgencies implements AdminDataSource {
  _FakeAgencies({List<AdminAgencyRow>? agencies, this.controller, this.error}) : agencies = agencies ?? const [];

  final List<AdminAgencyRow> agencies;
  final StreamController<List<AdminAgencyRow>>? controller;
  final Object? error;
  int watchCalls = 0;
  final writes = <String>[];

  @override
  Stream<List<AdminAgencyRow>> watchAgencies(String langCode) {
    watchCalls++;
    if (error != null) return Stream.error(error!);
    return controller?.stream ?? Stream.value(agencies);
  }

  @override
  Future<bool> canVerifyAgencies() async => true;

  @override
  Future<void> setAgencyLicence(String agencyId, String status) async => writes.add('$agencyId:$status');

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _pump(
  WidgetTester tester, {
  AdminDataSource? data,
  bool demo = false,
  int initialIndex = 1,
  Size size = const Size(1280, 1400),
  Locale locale = const Locale('en'),
}) async {
  LocaleController.setLocale(locale);
  // The layout reads MediaQuery, so size the view itself (setSurfaceSize alone keeps 800x600).
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    LocaleController.setLocale(const Locale('ar'));
  });
  await tester.pumpWidget(MaterialApp(
    locale: locale,
    supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    theme: ThemeData(useMaterial3: true),
    home: SuperAdminDashboard(initialIndex: initialIndex, agencyData: data, demoAgencies: demo),
  ));
  await _settle(tester);
}

const _label = 'Agencies';

TashilRailDestination _rail(WidgetTester tester) =>
    tester.widget<TashilRailDestination>(find.byWidgetPredicate((w) => w is TashilRailDestination && w.label == _label));

Future<TashilDrawerDestination> _openDrawer(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.menu_rounded).first);
  await _settle(tester);
  return tester.widget<TashilDrawerDestination>(find.byWidgetPredicate((w) => w is TashilDrawerDestination && w.label == _label));
}

String _total(WidgetTester tester) {
  final card = find.byKey(const Key('sa-agencies-count-total'));
  return tester.widgetList<Text>(find.descendant(of: card, matching: find.byType(Text))).first.data!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('rail badge is the real count (1 agency, as on dev), never 48', (tester) async {
    final data = _FakeAgencies(agencies: [_agency(1)]);
    await _pump(tester, data: data);
    expect(_rail(tester).badgeCount, '1');
    expect(_rail(tester).badgeCount, isNot('48'));
    expect(_total(tester), '1');
    expect(find.text('48'), findsNothing);
  });

  testWidgets('badge and panel share one watchAgencies subscription', (tester) async {
    final data = _FakeAgencies(agencies: [_agency(1), _agency(2)]);
    await _pump(tester, data: data);
    expect(data.watchCalls, 1);
    expect(_rail(tester).badgeCount, '2');
    expect(_total(tester), '2');
  });

  testWidgets('zero agencies: badge shows the real 0, like the panel', (tester) async {
    await _pump(tester, data: _FakeAgencies());
    expect(_rail(tester).badgeCount, '0');
    expect(_total(tester), '0');
  });

  testWidgets('badge is the real count on another tab too', (tester) async {
    await _pump(tester, data: _FakeAgencies(agencies: [_agency(1), _agency(2), _agency(3)]), initialIndex: 0);
    expect(_rail(tester).badgeCount, '3');
  });

  testWidgets('mobile drawer badge is the real count', (tester) async {
    await _pump(tester, data: _FakeAgencies(agencies: [_agency(1), _agency(2), _agency(3)]), size: const Size(400, 900));
    final drawer = await _openDrawer(tester);
    expect(drawer.badgeCount, '3');
    expect(find.text('48'), findsNothing);
  });

  testWidgets('mobile drawer badge with 1 agency in Arabic', (tester) async {
    await _pump(tester, data: _FakeAgencies(agencies: [_agency(1)]), size: const Size(400, 900), locale: const Locale('ar'));
    await tester.tap(find.byIcon(Icons.menu_rounded).first);
    await _settle(tester);
    final drawer = tester.widget<TashilDrawerDestination>(
        find.byWidgetPredicate((w) => w is TashilDrawerDestination && w.label == 'الوكالات'));
    expect(drawer.badgeCount, '1');
  });

  testWidgets('while loading: no badge (null), never 48; then the count when the list arrives', (tester) async {
    final controller = StreamController<List<AdminAgencyRow>>();
    addTearDown(controller.close);
    await _pump(tester, data: _FakeAgencies(controller: controller));
    expect(_rail(tester).badgeCount, isNull);
    expect(find.text('48'), findsNothing);
    controller.add([_agency(1), _agency(2)]);
    await _settle(tester);
    expect(_rail(tester).badgeCount, '2');
    expect(_total(tester), '2');
    controller.add([_agency(1), _agency(2), _agency(3), _agency(4)]);
    await _settle(tester);
    expect(_rail(tester).badgeCount, '4');
    expect(_total(tester), '4');
  });

  testWidgets('while loading on mobile: drawer has no badge', (tester) async {
    final controller = StreamController<List<AdminAgencyRow>>();
    addTearDown(controller.close);
    await _pump(tester, data: _FakeAgencies(controller: controller), size: const Size(400, 900));
    final drawer = await _openDrawer(tester);
    expect(drawer.badgeCount, isNull);
    expect(find.text('48'), findsNothing);
  });

  testWidgets('stream error: no badge, panel shows its error state', (tester) async {
    await _pump(tester, data: _FakeAgencies(error: Exception('unavailable')));
    expect(_rail(tester).badgeCount, isNull);
    expect(find.byKey(const Key('sa-agencies-error')), findsOneWidget);
    expect(find.text('48'), findsNothing);
  });

  testWidgets('no Firebase (default data source): no badge and no 48', (tester) async {
    await _pump(tester);
    expect(_rail(tester).badgeCount, isNull);
    expect(find.text('48'), findsNothing);
  });

  testWidgets('demo build keeps the sample 48 badge on rail and drawer', (tester) async {
    final data = _FakeAgencies(agencies: [_agency(1)]);
    // Opened on the overview tab: the sample agencies view itself is not what this test checks.
    await _pump(tester, data: data, demo: true, initialIndex: 0);
    expect(_rail(tester).badgeCount, '48');
    expect(data.watchCalls, 0);
    await _pump(tester, data: data, demo: true, initialIndex: 0, size: const Size(400, 900));
    final drawer = await _openDrawer(tester);
    expect(drawer.badgeCount, '48');
  });

  testWidgets('reading the count writes nothing', (tester) async {
    final data = _FakeAgencies(agencies: [_agency(1)]);
    await _pump(tester, data: data);
    expect(data.writes, isEmpty);
  });
}
