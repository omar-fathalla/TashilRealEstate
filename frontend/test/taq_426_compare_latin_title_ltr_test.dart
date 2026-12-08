// TAQ-426 (Retest 18 LOW-X): in the AR compare sheet a Latin title keeps its left-to-right order
// (no "-QA" or "c808 S23p"); an Arabic title stays right to left.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
      locations: const {'en': 'Business Bay, Dubai', 'ar': 'الخليج التجاري، دبي', 'hi': 'Business Bay, Dubai'},
      cityCode: 'dubai',
      pricePerMonth: 52000,
      bedrooms: 2,
      bathrooms: 2,
      areaSqM: 100,
      imageUrls: const [],
      amenitiesMap: const {},
      isFurnished: false,
      agencyNames: const {'en': 'Tashil Real Estate', 'ar': 'تسهيل عقار', 'hi': 'Tashil Real Estate'},
    );

Future<void> _open(WidgetTester tester, String code, List<PropertyItem> listings, {double width = 360}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 740);
  addTearDown(tester.view.reset);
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
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('AR: Latin title parts are laid out left to right, in order', (tester) async {
    await _open(tester, 'ar', [
      _p('p0', 'QA-RETEST9-c808 S2 3p'),
      _p('p1', 'QA-RETEST15-3fb1 397 3p'),
      _p('p2', 'QA-RETEST9-c808 293 10p'),
    ]);
    final table = find.byKey(const Key('fav-compare-table'));
    expect(table, findsOneWidget);
    // the parts that Retest 18 saw flipped: each one is its own paragraph and must read left to right
    for (final part in ['QA-', 'RETEST15-', '3fb1 ', '397 ', '3p']) {
      final f = find.descendant(of: table, matching: find.text(part));
      expect(f, findsWidgets, reason: 'part "$part"');
      for (final e in f.evaluate()) {
        expect(Directionality.of(e), TextDirection.ltr, reason: 'part "$part"');
        final p = (e.renderObject! as RenderParagraph);
        expect(p.textDirection, TextDirection.ltr, reason: 'part "$part"');
      }
    }
    // the sheet itself is still right to left
    final sheet = tester.element(table);
    expect(Directionality.of(sheet), TextDirection.rtl);
    // all 3 columns inside the screen, as before
    for (var i = 0; i < 3; i++) {
      final r = tester.getRect(find.byKey(Key('fav-compare-col-p$i')));
      expect(r.left, greaterThanOrEqualTo(0));
      expect(r.right, lessThanOrEqualTo(360));
    }
  });

  testWidgets('AR: an Arabic title stays right to left', (tester) async {
    await _open(tester, 'ar', [_p('p0', 'شقة فاخرة بالمارينا'), _p('p1', 'QA-RETEST15-3fb1 397 3p'), _p('p2', 'فيلا B')]);
    final table = find.byKey(const Key('fav-compare-table'));
    final f = find.descendant(of: table, matching: find.textContaining('شقة'));
    expect(f, findsWidgets);
    for (final e in f.evaluate()) {
      expect(Directionality.of(e), TextDirection.rtl);
    }
    // a title with an Arabic letter in it is not forced left to right
    final mixed = find.descendant(of: table, matching: find.textContaining('فيلا'));
    expect(mixed, findsWidgets);
    for (final e in mixed.evaluate()) {
      expect(Directionality.of(e), TextDirection.rtl);
    }
  });

  for (final code in ['en', 'hi']) {
    testWidgets('$code: unchanged, still left to right', (tester) async {
      await _open(tester, code, [_p('p0', 'QA-RETEST9-c808 S2 3p'), _p('p1', 'QA-RETEST15-3fb1 397 3p'), _p('p2', 'Flat A')]);
      final table = find.byKey(const Key('fav-compare-table'));
      final f = find.descendant(of: table, matching: find.text('QA-'));
      expect(f, findsWidgets);
      for (final e in f.evaluate()) {
        expect(Directionality.of(e), TextDirection.ltr);
      }
    });
  }
}


