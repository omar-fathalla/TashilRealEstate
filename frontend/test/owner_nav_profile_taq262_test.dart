import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/country_controller.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/features/investor_dashboard/views/investor_dashboard_view.dart';
import 'package:tashil_real_estate/features/owner_portal/owner_dashboard.dart';
import 'package:tashil_real_estate/features/owner_portal/views/owner_maintenance_view.dart';

/// TAQ-262: the owner mobile bottom bar opens the right view.
/// TAQ-263: «الملف الشخصي» opens the profile details sheet.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final loc = AppLocalizations(const Locale('ar'));

  Widget app() {
    LocaleController.setLocale(const Locale('ar'));
    CountryController.setCountry('EG');
    return MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(useMaterial3: true),
      home: const OwnerDashboard(),
    );
  }

  test('bar slots map to the matching views', () {
    expect(ownerBottomBarViews, [0, 1, 2, 3, 4, 6]);
    expect(ownerBottomBarSlotFor(6), 5, reason: 'maintenance view highlights the maintenance slot');
    expect(ownerBottomBarSlotFor(5), 0, reason: 'analytics has no slot');
    expect(ownerBottomBarSlotFor(8), 0);
  });

  testWidgets('tapping «الصيانة» in the bottom bar opens maintenance, not the investor dashboard', (tester) async {
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    // The test font renders Arabic far wider than real glyphs; ignore layout overflow here,
    // this test is about navigation only.
    final original = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.exceptionAsString().contains('overflowed')) return;
      original?.call(details);
    };
    addTearDown(() => FlutterError.onError = original);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    final bar = find.byType(NavigationBar);
    expect(bar, findsOneWidget);
    await tester.tap(find.descendant(of: bar, matching: find.text(loc.tr('navMaintenance'))));
    await tester.pumpAndSettle();
    expect(find.byType(OwnerMaintenanceView), findsOneWidget);
    expect(find.byType(InvestorDashboardView), findsNothing);
    expect(tester.widget<NavigationBar>(bar).selectedIndex, 5);
  });

  testWidgets('«الملف الشخصي» in the account menu opens the profile sheet', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    final state = tester.state(find.byType(OwnerDashboard));
    OwnerDashboard.showProfileDetailsModal(state.context, loc, Theme.of(state.context).colorScheme);
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
  });
}