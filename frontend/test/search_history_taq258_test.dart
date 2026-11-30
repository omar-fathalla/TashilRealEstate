import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/design_system/search/tashil_search.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/features/public_marketplace/recent_searches.dart';

/// TAQ-258: the search "history" is the visitor's own searches only, filtered by the typed
/// text, and it never blocks scrolling.
void main() {
  tearDown(RecentSearches.clear);

  Widget app(Widget child) => MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(body: Center(child: SizedBox(width: 500, child: child))),
      );

  group('RecentSearches', () {
    test('a fresh install has no history', () {
      expect(RecentSearches.forCountry('EG'), isEmpty);
      expect(RecentSearches.forCountry('AE'), isEmpty);
    });

    test('records newest first, per country, without duplicates, capped', () {
      RecentSearches.record('EG', 'المعادي');
      RecentSearches.record('EG', ' زايد ');
      RecentSearches.record('EG', 'المعادي');
      RecentSearches.record('AE', 'Marina');
      RecentSearches.record('EG', 'x'); // too short
      expect(RecentSearches.forCountry('EG'), ['المعادي', 'زايد']);
      expect(RecentSearches.forCountry('AE'), ['Marina']);
      for (var i = 0; i < 10; i++) {
        RecentSearches.record('EG', 'q$i');
      }
      expect(RecentSearches.forCountry('EG').length, RecentSearches.maxEntries);
      expect(RecentSearches.forCountry('EG').first, 'q9');
    });
  });

  test('filterSearchSuggestions matches the typed text, case-insensitive', () {
    const all = ['Apartment in Dubai Marina', 'Villa in Palm', 'شقة في المعادي'];
    expect(filterSearchSuggestions(all, ''), all);
    expect(filterSearchSuggestions(all, ' VILLA '), ['Villa in Palm']);
    expect(filterSearchSuggestions(all, 'المعادي'), ['شقة في المعادي']);
    expect(filterSearchSuggestions(all, 'zzzxqq'), isEmpty);
  });

  testWidgets('typing filters the list and hides it when nothing matches', (tester) async {
    final controller = TextEditingController();
    await tester.pumpWidget(app(TashilSearchBar(
      controller: controller,
      suggestions: const ['Apartment in Dubai Marina', 'Villa in Palm'],
      onSelectSuggestion: (_) {},
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.history_rounded), findsNWidgets(2));

    await tester.enterText(find.byType(TextField), 'vil');
    await tester.pumpAndSettle();
    expect(find.text('Villa in Palm'), findsOneWidget);
    expect(find.text('Apartment in Dubai Marina'), findsNothing);

    await tester.enterText(find.byType(TextField), 'zzzxqq');
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.history_rounded), findsNothing);
  });

  testWidgets('no history means no list at all, even with text typed', (tester) async {
    final controller = TextEditingController();
    await tester.pumpWidget(app(TashilSearchBar(controller: controller, suggestions: const [])));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'zzzxqq');
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.history_rounded), findsNothing);
  });

  testWidgets('tapping outside closes the list; tapping a suggestion still selects it', (tester) async {
    final controller = TextEditingController();
    String picked = '';
    await tester.pumpWidget(app(TashilSearchBar(
      controller: controller,
      suggestions: const ['Villa in Palm'],
      onSelectSuggestion: (s) => picked = s,
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Villa in Palm'));
    await tester.pumpAndSettle();
    expect(picked, 'Villa in Palm');

    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.history_rounded), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.history_rounded), findsNothing);
  });
}
