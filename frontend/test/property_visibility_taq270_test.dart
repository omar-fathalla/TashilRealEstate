import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/config/public_site.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/features/owner_portal/widgets/property_share_dialog.dart';

void main() {
  test('TAQ-270: share links follow the build environment', () {
    expect(propertyShareUrlFor('p1', 'dev'), 'https://tashil-aqar-dev.web.app/property/p1');
    expect(propertyShareUrlFor('p1', 'prod'), 'https://tashil-proptech-os.web.app/property/p1');
  });

  Widget host(Widget child) {
    LocaleController.currentLocale.value = const Locale('ar');
    return MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(body: SingleChildScrollView(child: child)),
    );
  }

  PropertyShareDialog dialog({VoidCallback? toggle, bool published = true}) => PropertyShareDialog(
        id: 'p1',
        imageUrl: '',
        pricePerMonth: 1000,
        titleGetter: (_) => 'شقة',
        locationGetter: (_) => 'القاهرة',
        countryCode: 'EG',
        onToggleVisibility: toggle,
        isPublished: published,
      );

  testWidgets('TAQ-270: owner can hide a published listing', (tester) async {
    final prev = FlutterError.onError;
    FlutterError.onError = (d) {
      if (!d.exceptionAsString().contains('overflowed')) prev?.call(d);
    };
    addTearDown(() => FlutterError.onError = prev);
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    var toggled = 0;
    await tester.pumpWidget(host(dialog(toggle: () => toggled++)));
    await tester.pumpAndSettle();
    expect(find.text('إخفاء من السوق'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('propertyVisibilityAction')));
    await tester.pump();
    expect(toggled, 1);
    await tester.pumpWidget(const SizedBox());

    await tester.pumpWidget(host(dialog(toggle: () {}, published: false)));
    await tester.pumpAndSettle();
    expect(find.text('إظهار في السوق'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(host(dialog()));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('propertyVisibilityAction')), findsNothing);
  });
}