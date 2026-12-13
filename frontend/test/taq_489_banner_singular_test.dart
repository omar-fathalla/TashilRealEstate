// TAQ-489 (Retest 25 HI plural): one listing in the other country reads in the singular.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/features/owner_portal/widgets/other_country_listings_banner.dart';

Future<String> _bannerText(WidgetTester tester, String lang, int count) async {
  LocaleController.currentLocale.value = Locale(lang);
  await tester.pumpWidget(MaterialApp(
    locale: Locale(lang),
    supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: Scaffold(body: OtherCountryListingsBanner(uid: 'qa-owner', loader: (uid, country) async => count)),
  ));
  await tester.pumpAndSettle();
  return tester.widget<Text>(find.byKey(const ValueKey('ownerOtherCountryBannerText'))).data!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => LocaleController.currentLocale.value = const Locale('ar'));

  testWidgets('[hi] 1 listing uses the singular verb', (tester) async {
    final s = await _bannerText(tester, 'hi', 1);
    expect(s.contains('1 लिस्टिंग है।'), isTrue, reason: s);
    expect(s.contains('हैं'), isFalse, reason: s);
  });

  testWidgets('[hi] 2 listings keep the plural verb', (tester) async {
    final s = await _bannerText(tester, 'hi', 2);
    expect(s.contains('2 लिस्टिंग हैं।'), isTrue, reason: s);
  });

  testWidgets('[ar] 1 listing reads «عقار واحد»', (tester) async {
    final s = await _bannerText(tester, 'ar', 1);
    expect(s.contains('عقار واحد'), isTrue, reason: s);
    expect(s.contains('1'), isFalse, reason: s);
  });

  testWidgets('[en] 1 listing', (tester) async {
    expect((await _bannerText(tester, 'en', 1)).contains('1 listing in'), isTrue);
  });

  testWidgets('[en] 3 listings', (tester) async {
    expect((await _bannerText(tester, 'en', 3)).contains('3 of your listings in'), isTrue);
  });
}
