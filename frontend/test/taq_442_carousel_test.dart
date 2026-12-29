import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/design_system/carousel/tashil_carousels.dart';

/// TAQ-442: the photo arrows did nothing on a wide card, and tapping a listing's photo did not
/// open the listing.
void main() {
  Future<void> pump(WidgetTester tester, double width, TextDirection direction, {VoidCallback? onTap}) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Directionality(
        textDirection: direction,
        child: Scaffold(
          body: SizedBox(
            height: 200,
            child: TashilCarousel.hero(
              imageUrls: const ['a', 'b', 'c', 'd'],
              height: double.infinity,
              onTap: onTap,
              imageBuilder: (_, __, i) => ColoredBox(color: Colors.primaries[i]),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  String badge(WidgetTester tester) => tester.widget<Text>(find.textContaining(' / 4')).data!;

  for (final direction in TextDirection.values) {
    final rtl = direction == TextDirection.rtl;
    final next = rtl ? Icons.chevron_left_rounded : Icons.chevron_right_rounded;
    final previous = rtl ? Icons.chevron_right_rounded : Icons.chevron_left_rounded;

    for (final width in [320.0, 380.0, 600.0, 900.0, 1400.0]) {
      testWidgets('arrows move one photo at a time (${direction.name}, ${width.round()} wide)', (tester) async {
        await pump(tester, width, direction);
        expect(find.byIcon(previous), findsNothing, reason: 'nothing before the first photo');
        for (final expected in ['2 / 4', '3 / 4', '4 / 4']) {
          await tester.tap(find.byIcon(next));
          await tester.pumpAndSettle();
          expect(badge(tester), expected);
        }
        expect(find.byIcon(next), findsNothing, reason: 'nothing after the last photo');
        for (final expected in ['3 / 4', '2 / 4', '1 / 4']) {
          await tester.tap(find.byIcon(previous));
          await tester.pumpAndSettle();
          expect(badge(tester), expected);
        }
      });
    }

    testWidgets('a swipe moves to the next photo (${direction.name})', (tester) async {
      await pump(tester, 380, direction, onTap: () {});
      await tester.fling(find.byType(CarouselView), Offset(rtl ? 150 : -150, 0), 800);
      await tester.pumpAndSettle();
      expect(badge(tester), '2 / 4');
    });
  }

  testWidgets('tapping a photo runs onTap; an arrow does not', (tester) async {
    var taps = 0;
    await pump(tester, 380, TextDirection.ltr, onTap: () => taps++);
    await tester.tapAt(const Offset(150, 60));
    await tester.pumpAndSettle();
    expect(taps, 1);
    await tester.tap(find.byIcon(Icons.chevron_right_rounded));
    await tester.pumpAndSettle();
    expect(taps, 1);
  });

  testWidgets('an arrow is a 48dp target with a label', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, 380, TextDirection.ltr);
    final target = find.ancestor(of: find.byIcon(Icons.chevron_right_rounded), matching: find.byType(InkWell));
    expect(tester.getSize(target.first), const Size(48, 48));
    expect(find.bySemanticsLabel('Next page'), findsOneWidget);
    semantics.dispose();
  });
}
