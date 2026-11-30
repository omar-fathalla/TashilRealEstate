import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/features/super_admin/super_admin_dashboard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Widget app(Widget child) => MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: child,
      );

  void ignoreOverflow() {
    final prev = FlutterError.onError;
    FlutterError.onError = (d) {
      if (!d.exceptionAsString().contains('overflowed')) prev?.call(d);
    };
    addTearDown(() => FlutterError.onError = prev);
  }

  testWidgets('TAQ-275: escrow tab is labelled sample data and makes no ISO/CBE claims', (tester) async {
    ignoreOverflow();
    await tester.binding.setSurfaceSize(const Size(1280, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(app(const SuperAdminDashboard(initialIndex: 2, demoAgencies: false)));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('superAdminEscrowSampleNotice')), findsOneWidget);
    expect(find.text('بيانات تجريبية'), findsWidgets);
    expect(find.text('ISO/IEC 27001'), findsNothing);
    expect(find.text('CBE / CBUAE'), findsNothing);
    expect(find.text('100% Secured'), findsNothing);
    expect(find.textContaining('(CBE)'), findsNothing);
    // TAQ-275 retest: no signatures, central-bank audit or 100% match claims on the sample rows.
    expect(find.textContaining('SHA256'), findsNothing);
    expect(find.textContaining('معايير البنوك المركزية'), findsNothing);
    expect(find.textContaining('مطابقة 100%'), findsNothing);
    expect(find.text('مثال توضيحي'), findsWidgets);
    // The fake "certified audit export" is demo-build only.
    expect(find.text(AppLocalizations(const Locale('ar')).tr('exportOfficialAuditStatementBtn')), findsNothing);
  });

  testWidgets('TAQ-275: without the dev showcase the mobile 4th tab is users & roles', (tester) async {
    ignoreOverflow();
    await tester.binding.setSurfaceSize(const Size(400, 860));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(app(const SuperAdminDashboard(initialIndex: 2, demoAgencies: false, showDesignSystem: false)));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('superAdminUsersTab')), findsOneWidget);
    expect(find.text(AppLocalizations(const Locale('ar')).tr('m3Compact')), findsNothing);
  });
}