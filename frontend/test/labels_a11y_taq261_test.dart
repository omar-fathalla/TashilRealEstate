import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/design_system/motion/tashil_motion.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/features/auth/login_screen.dart';

/// TAQ-261: small label / a11y mix-ups.
void main() {
  test('the app name is Arabic in Arabic', () {
    expect(AppLocalizations(const Locale('ar')).tr('appName'), 'تسهيل عقار');
    expect(AppLocalizations(const Locale('en')).tr('appName'), 'Tashil Aqar');
    expect(AppLocalizations(const Locale('hi')).tr('appName'), 'Tashil Aqar');
  });

  test('Apple sign-in is hidden in the Android app only', () {
    expect(showsAppleSignIn(isWeb: false, platform: TargetPlatform.android), isFalse);
    expect(showsAppleSignIn(isWeb: false, platform: TargetPlatform.iOS), isTrue);
    expect(showsAppleSignIn(isWeb: true, platform: TargetPlatform.android), isTrue);
  });

  for (final lang in ['ar', 'en']) {
    testWidgets('[$lang] dialog scrim label follows the app language', (tester) async {
      late BuildContext ctx;
      await tester.pumpWidget(MaterialApp(
        locale: Locale(lang),
        supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Builder(builder: (c) {
          ctx = c;
          return const SizedBox();
        }),
      ));
      await tester.pumpAndSettle();
      TashilTransitions.showM3Dialog<void>(context: ctx, builder: (_) => const Text('body'));
      await tester.pumpAndSettle();
      final route = ModalRoute.of(tester.element(find.text('body')))!;
      final expected = MaterialLocalizations.of(ctx).modalBarrierDismissLabel;
      expect(route.barrierLabel, expected);
      if (lang == 'ar') expect(route.barrierLabel, isNot('Dismiss'));
    });
  }
}