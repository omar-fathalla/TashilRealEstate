// TAQ-412 (Retest 16 LOW-S): in a 3-column compare in EN and HI no word is cut in the middle.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/features/favorites/widgets/saved_listings_dialog.dart';
import 'package:tashil_real_estate/features/public_marketplace/models/property_item.dart';

PropertyItem _p(String id, String title) => PropertyItem(
      id: id,
      countryCode: 'AE',
      currencyCode: 'AED',
      titles: {'en': title, 'ar': title, 'hi': title},
      descriptions: const {'en': 'd'},
      propertyTypeCode: 'apartment',
      locations: const {'en': 'Dubai Marina', 'ar': 'دبي مارينا', 'hi': 'Dubai Marina'},
      cityCode: 'dubai',
      pricePerMonth: 52000,
      bedrooms: 2,
      bathrooms: 2,
      areaSqM: 100,
      imageUrls: const [],
      amenitiesMap: const {},
      isFurnished: false,
      agencyNames: const {'en': 'Nile Homes', 'ar': 'نايل هومز', 'hi': 'Nile Homes'},
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('compareFontSizeFor shrinks only as far as the longest word needs', () {
    // The test font (Ahem) is exactly 1 em per character, so the widths below are exact.
    const base = TextStyle(fontSize: 14);
    expect(compareFontSizeFor('Hi', base, 200, TextDirection.ltr), 14);
    // 11 characters: fits at 10.5 sp (115.5) but not at 11 sp (121) in 120 dp.
    expect(compareFontSizeFor('Unfurnished', base, 120, TextDirection.ltr), 10.5);
    expect(compareFontSizeFor('Unfurnished', base, 5, TextDirection.ltr), 10);
    // a hyphen is a break point: only the longest piece ("RETEST15-", 9 characters) has to fit
    expect(compareFontSizeFor('QA-RETEST15-3fb1', base, 100, TextDirection.ltr), 11);
    expect(compareFontSizeFor('QA_RETEST15_3fb1', base, 100, TextDirection.ltr), 10);
  });

  for (final code in ['en', 'hi']) {
    testWidgets('3 listings in $code: no word is cut in the middle at 360 dp', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 740);
      addTearDown(tester.view.reset);
      final listings = [for (var i = 0; i < 3; i++) _p('p$i', 'QA-RETEST15-3fb$i 397 3p')];
      await tester.pumpWidget(MaterialApp(
        locale: Locale(code),
        supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(
          body: Builder(builder: (context) => TextButton(onPressed: () => CompareListingsDialog.show(context, listings), child: const Text('open'))),
        ),
      ));
      await tester.pump();
      await tester.tap(find.text('open'));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final table = find.byKey(const Key('fav-compare-table'));
      expect(table, findsOneWidget);
      var checked = 0;
      for (final e in find.descendant(of: table, matching: find.byType(Text)).evaluate()) {
        final w = e.widget as Text;
        final text = w.data ?? '';
        if (text.isEmpty) continue;
        final width = (e.renderObject! as RenderBox).size.width;
        for (final m in RegExp(r'[^\s\-]+-?').allMatches(text)) {
          final tp = TextPainter(text: TextSpan(text: m.group(0), style: w.style), textDirection: TextDirection.ltr)..layout();
          final size = w.style!.fontSize!;
          expect(tp.width <= width + 0.5 || size <= 10, isTrue, reason: '"${m.group(0)}" ($size sp, ${tp.width}) does not fit $width in $code');
          tp.dispose();
        }
        checked++;
      }
      expect(checked, greaterThan(20));
    });
  }
}
