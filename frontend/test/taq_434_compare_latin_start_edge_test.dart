// TAQ-434 (Retest 19 LOW-Y): in the AR compare sheet a Latin title starts at the column's start edge
// (the right in RTL) like the Arabic cells, while its text stays left to right.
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

  Rect col(WidgetTester tester, int i) => tester.getRect(find.byKey(Key('fav-compare-col-p$i')));
  Rect textRect(WidgetTester tester, String t, int column) {
    final all = find.descendant(of: find.byKey(const Key('fav-compare-table')), matching: find.text(t));
    // the same text can sit in several columns; take the one inside this column
    final c = col(tester, column);
    for (final e in all.evaluate()) {
      final r = tester.getRect(find.byWidget(e.widget));
      if (r.center.dx >= c.left && r.center.dx <= c.right) return r;
    }
    throw StateError('no "$t" in column $column');
  }

  testWidgets('AR: every line of a wrapped Latin title ends at the column start edge (the right)', (tester) async {
    await _open(tester, 'ar', [_p('p0', 'QA-RETEST9-c808 S2 3p'), _p('p1', 'QA-RETEST15-3fb1 397 3p'), _p('p2', 'شقة فاخرة')]);
    for (final (t, i) in [('QA-', 0), ('RETEST9-', 0), ('QA-', 1)]) {
      expect(textRect(tester, t, i).right, closeTo(col(tester, i).right, 0.6), reason: '"$t" in column $i');
    }
    // the Arabic cell in the same sheet ends at the same edge
    expect(textRect(tester, 'غير مفروش', 0).right, closeTo(col(tester, 0).right, 0.6));
    // the reading order inside is still left to right
    final qa = find.descendant(of: find.byKey(const Key('fav-compare-table')), matching: find.text('QA-')).first;
    expect(Directionality.of(tester.element(qa)), TextDirection.ltr);
  });

  testWidgets('AR: a short Latin title that fits one line sits at the right edge too', (tester) async {
    await _open(tester, 'ar', [_p('p0', 'Flat A'), _p('p1', 'QA-RETEST9-c808 S2 3p'), _p('p2', 'شقة')]);
    expect(textRect(tester, 'Flat A', 0).right, closeTo(col(tester, 0).right, 0.6));
  });

  for (final code in ['en', 'hi']) {
    testWidgets('$code: Latin titles still start at the left edge', (tester) async {
      await _open(tester, code, [_p('p0', 'QA-RETEST9-c808 S2 3p'), _p('p1', 'QA-RETEST15-3fb1 397 3p'), _p('p2', 'Flat A')]);
      expect(textRect(tester, 'QA-', 0).left, closeTo(col(tester, 0).left, 0.6));
      expect(textRect(tester, 'Flat A', 2).left, closeTo(col(tester, 2).left, 0.6));
    });
  }
}
