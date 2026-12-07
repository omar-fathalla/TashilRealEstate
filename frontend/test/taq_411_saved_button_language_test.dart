// TAQ-411 (Retest 16 LOW-R): the home "Saved (n)" button follows the app language at once.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/features/favorites/favorites_controller.dart';
import 'package:tashil_real_estate/features/favorites/widgets/saved_listings_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Saved (3) label changes language without a rebuild from above', (tester) async {
    LocaleController.setLocale(const Locale('ar'));
    addTearDown(() => LocaleController.setLocale(const Locale('ar')));
    final c = FavoritesController(userIds: () => const Stream<String?>.empty());
    addTearDown(c.dispose);
    await c.toggle('a');
    await c.toggle('b');
    await c.toggle('c');
    // The button is const and nothing above it rebuilds, as on the marketplace page.
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SavedListingsButton(controller: c))));
    expect(find.text('المحفوظات (3)'), findsOneWidget);
    LocaleController.setLocale(const Locale('en'));
    await tester.pump();
    expect(find.text('Saved (3)'), findsOneWidget);
    expect(find.text('المحفوظات (3)'), findsNothing);
    LocaleController.setLocale(const Locale('hi'));
    await tester.pump();
    expect(find.text('सहेजे गए (3)'), findsOneWidget);
    // The count still follows the list.
    await c.toggle('c');
    await tester.pump();
    expect(find.text('सहेजे गए (2)'), findsOneWidget);
  });
}
