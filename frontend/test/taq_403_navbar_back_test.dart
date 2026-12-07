import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/widgets/public_header_navbar.dart';

/// TAQ-403: a screen can take over the sub-page back arrow (edit mode asks before it leaves).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Widget app(Widget bar) => MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(appBar: bar as PreferredSizeWidget, body: const SizedBox()),
      );

  testWidgets('the back arrow calls onBack when given', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    var calls = 0;
    await tester.pumpWidget(app(PublicHeaderNavbar(isSubPage: true, onBack: () => calls++)));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pumpAndSettle();
    expect(calls, 1);
  });
}
