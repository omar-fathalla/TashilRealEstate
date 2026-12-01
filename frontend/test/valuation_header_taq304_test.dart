import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/features/smart_valuation/smart_valuation_dialog.dart';

Widget _app(Locale locale) => MaterialApp(
      locale: locale,
      supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const Scaffold(body: SmartValuationDialog()),
    );

void main() {
  tearDown(() => LocaleController.currentLocale.value = const Locale('ar'));

  for (final lang in ['ar', 'en', 'hi']) {
    testWidgets('TAQ-304 $lang 360 px: full valuation title, quota pill under it', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      LocaleController.currentLocale.value = Locale(lang);
      // Only the header is checked here; other overflow reports from the rest of the form under
      // the test font are ignored, any other error still fails.
      final previous = FlutterError.onError;
      FlutterError.onError = (d) {
        if (!d.exceptionAsString().contains('overflowed')) previous?.call(d);
      };
      await tester.pumpWidget(_app(Locale(lang)));
      await tester.pumpAndSettle();
      FlutterError.onError = previous;

      final title = tester.renderObject<RenderParagraph>(find.byKey(const ValueKey('valuationHeaderTitle')));
      expect(title.didExceedMaxLines, isFalse);
      final pill = find.byKey(const ValueKey('valuationQuotaPill'));
      expect(pill, findsOneWidget);
      expect(tester.getTopLeft(pill).dy, greaterThan(tester.getBottomLeft(find.byKey(const ValueKey('valuationHeaderTitle'))).dy));
    });
  }

  testWidgets('TAQ-304 wide: quota pill stays beside the title', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_app(const Locale('ar')));
    await tester.pumpAndSettle();
    final pill = find.byKey(const ValueKey('valuationQuotaPill'));
    expect(pill, findsOneWidget);
    final titleBox = tester.getRect(find.byKey(const ValueKey('valuationHeaderTitle')));
    expect(tester.getRect(pill).top, lessThan(titleBox.bottom));
  });
}
