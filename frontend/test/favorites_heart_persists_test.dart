// TAQ-249: the heart is not throwaway widget state. Saving a listing and rebuilding the card (as
// scrolling, filtering or going back to the marketplace does) keeps it saved. Uses only the old
// PropertyCard API, so it also runs against the code before the fix.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/features/public_marketplace/models/property_item.dart';
import 'package:tashil_real_estate/features/public_marketplace/widgets/property_card.dart';

const _listing = PropertyItem(
  id: 'taq249-persist',
  titles: {'ar': 'شقة للحفظ', 'en': 'Flat to save', 'hi': 'फ्लैट'},
  descriptions: {'en': 'x'},
  propertyTypeCode: 'apartment',
  locations: {'en': 'Maadi'},
  cityCode: 'maadi',
  pricePerMonth: 12000,
  bedrooms: 2,
  bathrooms: 1,
  areaSqM: 90,
  imageUrls: [],
  amenitiesMap: {},
  agencyNames: {'en': 'Agency'},
);

Widget _app(Widget child) => MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(useMaterial3: true),
      home: Scaffold(body: SingleChildScrollView(child: Center(child: SizedBox(width: 460, child: child)))),
    );

void main() {
  testWidgets('TAQ-249: a saved heart stays saved when the card is rebuilt', (tester) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(_app(const PropertyCard(property: _listing)));
    await tester.pump();
    expect(find.byIcon(Icons.favorite_border_rounded), findsOneWidget);
    await tester.tap(find.byIcon(Icons.favorite_border_rounded));
    await tester.pump();
    expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);

    // The card leaves the tree and comes back.
    await tester.pumpWidget(_app(const SizedBox()));
    await tester.pumpWidget(_app(const PropertyCard(property: _listing)));
    await tester.pump();
    expect(find.byIcon(Icons.favorite_rounded), findsOneWidget, reason: 'the heart must not reset');
  });
}
