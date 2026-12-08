// TAQ-419 (Retest 17 LOW-U): compare titles break only at spaces and after a hyphen, never inside a
// piece; a piece too wide at 10 sp is shortened with "…" and the full title shows on long-press.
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

double _w(String s, TextStyle? style) {
  final tp = TextPainter(text: TextSpan(text: s, style: style), textDirection: TextDirection.ltr)..layout();
  final w = tp.width;
  tp.dispose();
  return w;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('pieces: spaces and after hyphens only', () {
    expect(compareTitleParts('QA-RETEST15-3fb1 397 3p'), ['QA-', 'RETEST15-', '3fb1 ', '397 ', '3p']);
    expect(compareTitleParts('Flat A'), ['Flat ', 'A']);
    expect(compareTitleParts('Unfurnished'), ['Unfurnished']);
  });

  test('layout: whole words, then pieces, then ellipsis (Ahem: 1 em per character)', () {
    const base = TextStyle(fontSize: 14);
    expect(compareCellLayout('Flat A', base, 200, TextDirection.ltr), (CompareCellMode.text, 14.0));
    // 13 characters do not fit 100 at 10 sp, but the widest piece ("RETEST15-", 9) fits at 11 sp.
    expect(compareCellLayout('RETEST15-3fb1', base, 100, TextDirection.ltr), (CompareCellMode.pieces, 11.0));
    expect(compareCellLayout('ABCDEFGHIJKLMNOP', base, 100, TextDirection.ltr), (CompareCellMode.ellipsis, 10.0));
    // a larger accessibility text size is measured too
    expect(compareCellLayout('Flat A', base, 70, TextDirection.ltr, textScaler: const TextScaler.linear(1.5)), (CompareCellMode.text, 11.5));
  });

  for (final code in ['en', 'hi', 'ar']) {
    testWidgets('3 listings in $code: no title piece is split across lines', (tester) async {
      await _open(tester, code, [
        _p('p0', 'QA-RETEST9-c808 S2 3p'),
        _p('p1', 'QA-RETEST15-3fb1 397 3p'),
        _p('p2', 'QA-RETEST9-c808 293 10p'),
      ]);
      final table = find.byKey(const Key('fav-compare-table'));
      expect(table, findsOneWidget);
      var checked = 0;
      for (final e in find.descendant(of: table, matching: find.byType(Text)).evaluate()) {
        final t = e.widget as Text;
        final data = t.data ?? '';
        if (data.isEmpty) continue;
        final para = tester.renderObject<RenderParagraph>(find.descendant(of: find.byWidget(t), matching: find.byType(RichText)).first);
        if (t.maxLines == 1) {
          // a piece: laid out on one line (shortened with "…" only in ellipsis mode, at 10 sp)
          expect(para.didExceedMaxLines == false || t.style!.fontSize == compareMinFontSize, isTrue, reason: data);
        } else {
          // plain text: every whole word fits the cell, so a line never ends inside a word
          for (final word in data.split(RegExp(r'\s+'))) {
            expect(_w(word, t.style) <= para.size.width + 0.5, isTrue, reason: '"$word" in "$data" ($code)');
          }
        }
        checked++;
      }
      expect(checked, greaterThan(20));
      for (var i = 0; i < 3; i++) {
        final r = tester.getRect(find.byKey(Key('fav-compare-col-p$i')));
        expect(r.left, greaterThanOrEqualTo(0));
        expect(r.right, lessThanOrEqualTo(360));
      }
    });
  }

  testWidgets('a piece too long even at 10 sp gets "…" and the full title on long-press', (tester) async {
    const long = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    await _open(tester, 'en', [_p('p0', long), _p('p1', 'Flat A'), _p('p2', 'Villa B')]);
    final tip = find.byWidgetPredicate((w) => w is Tooltip && w.message == long);
    expect(tip, findsOneWidget);
    final piece = tester.widget<Text>(find.descendant(of: tip, matching: find.byType(Text)).first);
    expect(piece.maxLines, 1);
    expect(piece.overflow, TextOverflow.ellipsis);
    await tester.longPress(tip);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(long), findsWidgets);
  });
}
