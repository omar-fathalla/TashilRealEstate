import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/design_system/buttons/tashil_split_button.dart';
import 'package:tashil_real_estate/core/design_system/search/tashil_search.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';

/// TAQ-241: the search bar and split button speak the selected language, with no Arabic left in
/// English (or Hindi) tooltips, hints or screen-reader labels.
void main() {
  final arabic = RegExp(r'[\u0600-\u06FF]');

  Widget searchBar(TextEditingController controller) => MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 700,
              child: TashilSearchBar(
                controller: controller,
                onVisualSearch: () {},
                onToggleSemantic: () {},
                splitMenuItems: const [
                  TashilSplitButtonItem<String>(value: 'location', label: 'Location', icon: Icons.location_on_outlined),
                ],
                selectedSplitMenuValue: 'location',
                onSplitMenuItemSelected: (_) {},
              ),
            ),
          ),
        ),
      );

  List<String> tooltipTexts(WidgetTester tester) => [
        ...tester.widgetList<Tooltip>(find.byType(Tooltip)).map((t) => t.message ?? ''),
        ...tester.widgetList<IconButton>(find.byType(IconButton)).map((b) => b.tooltip ?? ''),
        ...tester.widgetList<PopupMenuButton<String>>(find.byType(PopupMenuButton<String>)).map((b) => b.tooltip ?? ''),
      ];

  tearDown(() => LocaleController.setLocale(const Locale('ar')));

  for (final lang in ['en', 'hi', 'ar']) {
    testWidgets('[$lang] search bar tooltips and hint follow the language', (tester) async {
      LocaleController.setLocale(Locale(lang));
      final loc = AppLocalizations(Locale(lang));
      final controller = TextEditingController(text: 'marina');
      await tester.pumpWidget(searchBar(controller));
      await tester.pumpAndSettle();

      final texts = tooltipTexts(tester);
      expect(texts, containsAll([
        loc.tr('visualSearchTooltip'),
        loc.tr('semanticSearchTooltip'),
        loc.tr('searchClearTooltip'),
        loc.tr('searchOptionsTooltip'),
      ]));
      final hint = tester.widget<TextField>(find.byType(TextField)).decoration?.hintText;
      expect(hint, loc.tr('searchPlaceholder'));
      if (lang != 'ar') {
        expect(texts.where(arabic.hasMatch), isEmpty, reason: 'Arabic text in $lang tooltips: $texts');
        expect(arabic.hasMatch(hint ?? ''), isFalse);
        expect(texts.where((t) => t.contains(' / ')), isEmpty);
      }
    });
  }

  testWidgets('[en] TashilSplitButton default tooltip is English, an explicit tooltip still wins', (tester) async {
    LocaleController.setLocale(const Locale('en'));
    Widget split({String? tooltip}) => MaterialApp(
          home: Scaffold(
            body: Center(
              child: TashilSplitButton<String>(
                label: 'Search',
                onPressed: () {},
                tooltip: tooltip,
                items: const [TashilSplitButtonItem(value: 'a', label: 'A')],
              ),
            ),
          ),
        );
    await tester.pumpWidget(split());
    await tester.pumpAndSettle();
    expect(tester.widget<PopupMenuButton<String>>(find.byType(PopupMenuButton<String>)).tooltip, 'Search options');
    await tester.pumpWidget(split(tooltip: 'Custom'));
    await tester.pumpAndSettle();
    expect(tester.widget<PopupMenuButton<String>>(find.byType(PopupMenuButton<String>)).tooltip, 'Custom');
  });
}
