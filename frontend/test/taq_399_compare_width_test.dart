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
      isFurnished: true,
      agencyNames: const {'en': 'Nile Homes', 'ar': 'نايل هومز', 'hi': 'Nile Homes'},
    );

/// TAQ-399 (Retest 15 LOW-O): on a phone, 2 and 3 compared listings fit the dialog with no sideways
/// scroll, so no column is cut at an edge (it was, in Arabic).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final code in ['ar', 'en']) {
    for (final n in [2, 3]) {
      testWidgets('$n listings fit a 360 dp phone in $code', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(360, 740);
        addTearDown(tester.view.reset);
        final listings = [for (var i = 0; i < n; i++) _p('p$i', 'Listing number $i in the marina')];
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
            body: Builder(
              builder: (context) => TextButton(onPressed: () => CompareListingsDialog.show(context, listings), child: const Text('open')),
            ),
          ),
        ));
        await tester.pump();
        await tester.tap(find.text('open'));
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        final table = find.byKey(const Key('fav-compare-table'));
        expect(table, findsOneWidget);
        final scrollables = find.ancestor(of: table, matching: find.byType(Scrollable));
        for (final e in scrollables.evaluate()) {
          expect((e.widget as Scrollable).axis, Axis.vertical, reason: 'no sideways scroll');
        }
        for (var i = 0; i < n; i++) {
          final r = tester.getRect(find.byKey(Key('fav-compare-col-p$i')));
          expect(r.left, greaterThanOrEqualTo(0), reason: 'column $i left edge');
          expect(r.right, lessThanOrEqualTo(360), reason: 'column $i right edge');
        }
      });
    }
  }
}


