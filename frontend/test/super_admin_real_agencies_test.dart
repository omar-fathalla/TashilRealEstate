// TAQ-250: the SuperAdmin agencies tab lists the real Agencies docs, counts them, and verifies or
// rejects a pending licence through AdminDataSource.setAgencyLicence (the TAQ-154 write).
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/design_system/buttons/tashil_buttons.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/features/admin/admin_data_source.dart';
import 'package:tashil_real_estate/features/super_admin/super_admin_dashboard.dart';
import 'package:tashil_real_estate/features/super_admin/widgets/super_admin_agencies_panel.dart';

const _pending = AdminAgencyRow(
  id: 'agency_test_123',
  name: 'Test Agency',
  verified: false,
  city: 'Cairo',
  orn: 'ORN-1',
  licenceStatus: 'pending',
  countryCode: 'EG',
);
const _verified = AdminAgencyRow(
  id: 'agency-ae',
  name: 'Marina Realty',
  verified: true,
  city: 'Dubai',
  orn: '12345',
  rera: 'R-9',
  licenceStatus: 'verified',
  countryCode: 'AE',
);

class _FakeAgencies implements AdminDataSource {
  _FakeAgencies(this.agencies, {this.canVerify = true});

  List<AdminAgencyRow> agencies;
  bool canVerify;
  bool failWrites = false;
  Object? streamError;
  final calls = <String>[];

  @override
  Stream<List<AdminAgencyRow>> watchAgencies(String langCode) {
    calls.add('watch:$langCode');
    if (streamError != null) return Stream.error(streamError!);
    return Stream.value(agencies);
  }

  @override
  Future<bool> canVerifyAgencies() async => canVerify;

  @override
  Future<void> setAgencyLicence(String agencyId, String status) async {
    calls.add('licence:$agencyId:$status');
    if (failWrites) throw Exception('permission-denied');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _pump(WidgetTester tester, _FakeAgencies data, {Locale locale = const Locale('en')}) async {
  LocaleController.setLocale(locale);
  await tester.binding.setSurfaceSize(const Size(1280, 1400));
  addTearDown(() {
    tester.binding.setSurfaceSize(null);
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
    home: SuperAdminDashboard(initialIndex: 1, agencyData: data),
  ));
  await _settle(tester);
}

String _count(WidgetTester tester, String id) {
  final card = find.byKey(Key('sa-agencies-count-$id'));
  return tester.widgetList<Text>(find.descendant(of: card, matching: find.byType(Text))).first.data!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('lists the real agencies with counts from that list, pending first', (tester) async {
    final data = _FakeAgencies([_verified, _pending]);
    await _pump(tester, data);
    expect(data.calls, contains('watch:en'));
    expect(find.text('Test Agency'), findsOneWidget);
    expect(find.text('Marina Realty'), findsOneWidget);
    expect(find.text('Licence pending review'), findsOneWidget);
    expect(find.text('ORN: ORN-1'), findsOneWidget);
    expect(find.text('2 registered agencies | 1 verified licences'), findsOneWidget);
    expect(_count(tester, 'total'), '2');
    expect(_count(tester, 'verified'), '1');
    expect(_count(tester, 'pending'), '1');
    expect(_count(tester, 'rejected'), '0');
    expect(find.text('48'), findsNothing);
    expect(find.text('1,420'), findsNothing);
    expect(find.text('Add New Agency'), findsNothing);
    // TAQ-275: real data gets a source note, not a "sample data" banner.
    expect(find.byKey(const ValueKey('superAdminAgenciesSourceNote')), findsOneWidget);
    expect(find.text('Figures come from the agency records on the platform.'), findsOneWidget);
    expect(find.byKey(const ValueKey('superAdminAgenciesSampleNotice')), findsNothing);
    final pendingTop = tester.getTopLeft(find.byKey(const Key('sa-agency-agency_test_123'))).dy;
    final verifiedTop = tester.getTopLeft(find.byKey(const Key('sa-agency-agency-ae'))).dy;
    expect(pendingTop, lessThan(verifiedTop));
  });

  testWidgets('no agencies: empty state and zero counts', (tester) async {
    await _pump(tester, _FakeAgencies(const []));
    expect(find.byKey(const Key('sa-agencies-empty')), findsOneWidget);
    expect(find.text('No agencies'), findsOneWidget);
    expect(_count(tester, 'total'), '0');
    expect(find.text('0 registered agencies | 0 verified licences'), findsOneWidget);
  });

  testWidgets('a load error shows the error state, not samples', (tester) async {
    final data = _FakeAgencies(const [])..streamError = Exception('unavailable');
    await _pump(tester, data);
    expect(find.byKey(const Key('sa-agencies-error')), findsOneWidget);
    expect(find.byKey(const Key('sa-agencies-count-total')), findsNothing);
  });

  testWidgets('SuperAdmin verifies a pending licence after confirming', (tester) async {
    final data = _FakeAgencies([_pending, _verified]);
    await _pump(tester, data);
    await tester.tap(find.byKey(const Key('sa-agency-verify-agency_test_123')));
    await _settle(tester);
    expect(find.text("Verify this agency's licence?"), findsOneWidget);
    expect(find.textContaining('"Test Agency"'), findsOneWidget);
    await tester.tap(find.byKey(const Key('sa-agency-confirm-ok')));
    await _settle(tester);
    expect(data.calls, contains('licence:agency_test_123:verified'));
    expect(find.text('Licence status updated'), findsOneWidget);
    // The verified agency's verify button is disabled.
    final verifyAe = tester.widget<TashilButton>(find.byKey(const Key('sa-agency-verify-agency-ae')));
    expect(verifyAe.onPressed, isNull);
  });

  testWidgets('cancel writes nothing', (tester) async {
    final data = _FakeAgencies([_pending]);
    await _pump(tester, data);
    await tester.tap(find.byKey(const Key('sa-agency-reject-agency_test_123')));
    await _settle(tester);
    expect(find.text("Reject this agency's licence?"), findsOneWidget);
    await tester.tap(find.byKey(const Key('sa-agency-confirm-cancel')));
    await _settle(tester);
    expect(data.calls.where((c) => c.startsWith('licence:')), isEmpty);
    expect(find.text("Reject this agency's licence?"), findsNothing);
  });

  testWidgets('SuperAdmin rejects a licence; a failed write is reported', (tester) async {
    final data = _FakeAgencies([_pending])..failWrites = true;
    await _pump(tester, data);
    await tester.tap(find.byKey(const Key('sa-agency-reject-agency_test_123')));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('sa-agency-confirm-ok')));
    await _settle(tester);
    expect(data.calls, contains('licence:agency_test_123:rejected'));
    expect(find.text('Could not update the licence status. Try again.'), findsOneWidget);
  });

  testWidgets('without the SuperAdmin claim there are no licence buttons', (tester) async {
    await _pump(tester, _FakeAgencies([_pending], canVerify: false));
    expect(find.text('Test Agency'), findsOneWidget);
    expect(find.byKey(const Key('sa-agency-verify-agency_test_123')), findsNothing);
    expect(find.byKey(const Key('sa-agency-reject-agency_test_123')), findsNothing);
  });

  testWidgets('the country filter uses each agency countryCode', (tester) async {
    await _pump(tester, _FakeAgencies([_pending, _verified]));
    await tester.tap(find.text('UAE').first);
    await _settle(tester);
    expect(find.text('Marina Realty'), findsOneWidget);
    expect(find.text('Test Agency'), findsNothing);
    // Counts stay platform-wide.
    expect(_count(tester, 'total'), '2');
  });

  testWidgets('renders in Arabic and Hindi', (tester) async {
    await _pump(tester, _FakeAgencies([_pending]), locale: const Locale('ar'));
    expect(find.text('1 وكالة مسجّلة | 0 رخصة موثّقة'), findsOneWidget);
    expect(find.text('توثيق الرخصة'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await _pump(tester, _FakeAgencies([_pending]), locale: const Locale('hi'));
    expect(find.text('1 पंजीकृत एजेंसियां | 0 सत्यापित लाइसेंस'), findsOneWidget);
  });

  test('counts come from the agency list', () {
    final c = SuperAdminAgencyCounts.of(const [
      _pending,
      _verified,
      AdminAgencyRow(id: 'r', name: 'R', verified: false, city: '', licenceStatus: 'rejected'),
      AdminAgencyRow(id: 'u', name: 'U', verified: false, city: ''),
    ]);
    expect([c.total, c.verified, c.pending, c.rejected], [4, 1, 1, 1]);
  });

  testWidgets('every new string exists in ar, en and hi', (tester) async {
    const keys = [
      'saAgenciesTotalWord', 'saAgenciesVerifiedWord', 'saAgenciesPendingWord', 'saAgenciesRejectedWord',
      'saAgenciesEmptyBody', 'saAgenciesNoneInCountry', 'saAgenciesLoadError', 'saAgencyVerifyConfirmTitle',
      'saAgencyVerifyConfirmBody', 'saAgencyRejectConfirmTitle', 'saAgencyRejectConfirmBody',
      'saAgencyLicenceUpdated', 'saAgencyLicenceFailed',
    ];
    for (final lang in ['ar', 'en', 'hi']) {
      final loc = AppLocalizations(Locale(lang));
      for (final k in keys) {
        expect(loc.tr(k), isNot(k), reason: '$lang:$k');
      }
    }
  });
}
