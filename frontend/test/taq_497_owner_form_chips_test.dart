import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/design_system/buttons/tashil_button_group.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/features/fast_onboarding/fast_onboarding_screen.dart';
import 'package:tashil_real_estate/features/fast_onboarding/models/property_onboarding_model.dart';

/// TAQ-497: the furnished and Building Age options of the owner form were cut off with an ellipsis
/// on a phone ("Fully Furni…", "Brand New…").
void main() {
  Widget app(Widget home, {Locale locale = const Locale('en')}) => MaterialApp(
        locale: locale,
        supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: ThemeData(useMaterial3: true),
        home: home,
      );

  void setWidth(WidgetTester tester, double width) {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  void expectNoCutLabel(WidgetTester tester, Finder group, {required int labels}) {
    final paragraphs = tester
        .renderObjectList<RenderParagraph>(find.descendant(of: group, matching: find.byType(RichText)))
        // Icons are drawn as text too; only the labels have a line limit.
        .where((p) => p.maxLines == 1)
        .toList();
    expect(paragraphs, hasLength(labels));
    for (final p in paragraphs) {
      expect(p.didExceedMaxLines, isFalse, reason: 'cut off: ${p.text.toPlainText()}');
    }
  }

  for (final language in ['ar', 'en', 'hi']) {
    testWidgets('owner form options are readable in full on a phone ($language)', (tester) async {
      setWidth(tester, 411);
      await tester.pumpWidget(app(const FastOnboardingScreen(), locale: Locale(language)));
      await tester.pumpAndSettle();

      expectNoCutLabel(tester, find.byType(TashilConnectedButtonGroup<BuildingAge>), labels: 3);
      expectNoCutLabel(tester, find.byType(TashilConnectedButtonGroup<FurnishingStatus>), labels: 3);
      expect(tester.takeException(), isNull);
    });
  }

  Widget group({required String? selected, required ValueChanged<String> onChanged}) => app(Scaffold(
        body: TashilConnectedButtonGroup<String>(
          isFullWidth: true,
          stackWhenTight: true,
          height: 44,
          selectedValue: selected,
          onSelectionChanged: onChanged,
          segments: const [
            TashilConnectedButtonSegment(value: 'a', label: 'Fully Furnished', icon: Icons.chair_rounded),
            TashilConnectedButtonSegment(value: 'b', label: 'Semi-Furnished', icon: Icons.weekend_outlined),
            TashilConnectedButtonSegment(value: 'c', label: 'Unfurnished', icon: Icons.meeting_room_outlined),
          ],
        ),
      ));

  testWidgets('stacks when a label does not fit, keeps one row when all fit', (tester) async {
    setWidth(tester, 360);
    await tester.pumpWidget(group(selected: 'a', onChanged: (_) {}));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Semi-Furnished')).dy,
        greaterThan(tester.getBottomLeft(find.text('Fully Furnished')).dy));

    tester.view.physicalSize = const Size(1000, 900);
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('Semi-Furnished')).dy, tester.getCenter(find.text('Fully Furnished')).dy);
  });

  testWidgets('a stacked option is a 48dp target and reports its value', (tester) async {
    setWidth(tester, 360);
    String? picked;
    await tester.pumpWidget(group(selected: 'a', onChanged: (v) => picked = v));
    await tester.pumpAndSettle();
    final option = find.ancestor(of: find.text('Unfurnished'), matching: find.byType(InkWell));
    expect(tester.getSize(option).height, greaterThanOrEqualTo(46));
    await tester.tap(option);
    expect(picked, 'c');
  });

  testWidgets('selecting another option never switches between one row and stacked', (tester) async {
    for (double width = 300; width <= 900; width += 20) {
      setWidth(tester, width);
      final heights = <double>{};
      for (final selected in ['a', 'b', 'c', null]) {
        await tester.pumpWidget(group(selected: selected, onChanged: (_) {}));
        await tester.pumpAndSettle();
        heights.add(tester.getSize(find.byType(TashilConnectedButtonGroup<String>)).height);
        expectNoCutLabel(tester, find.byType(TashilConnectedButtonGroup<String>), labels: 3);
      }
      expect(heights, hasLength(1), reason: 'width $width');
    }
  });
}
