// TAQ-249: saved listings for a signed-in user (Investor first), the saved list and compare.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/features/favorites/favorites_controller.dart';
import 'package:tashil_real_estate/features/favorites/widgets/saved_listings_dialog.dart';
import 'package:tashil_real_estate/features/public_marketplace/models/property_item.dart';
import 'package:tashil_real_estate/features/public_marketplace/widgets/property_card.dart';

/// An account store: what Users/{uid}/favorites would hold.
class _FakeBackend implements FavoritesBackend {
  final Map<String, Set<String>> stored = {};
  final Map<String, StreamController<Set<String>>> _streams = {};
  final calls = <String>[];
  bool fail = false;

  StreamController<Set<String>> _ctl(String uid) => _streams.putIfAbsent(uid, () => StreamController<Set<String>>.broadcast());

  @override
  Stream<Set<String>> watch(String uid) {
    calls.add('watch:$uid');
    final ctl = _ctl(uid);
    scheduleMicrotask(() => ctl.add({...?stored[uid]}));
    return ctl.stream;
  }

  @override
  Future<void> add(String uid, String propertyId) async {
    calls.add('add:$uid:$propertyId');
    if (fail) throw Exception('permission-denied');
    stored.putIfAbsent(uid, () => {}).add(propertyId);
    _ctl(uid).add({...stored[uid]!});
  }

  @override
  Future<void> remove(String uid, String propertyId) async {
    calls.add('remove:$uid:$propertyId');
    if (fail) throw Exception('unavailable');
    stored[uid]?.remove(propertyId);
    _ctl(uid).add({...?stored[uid]});
  }
}

PropertyItem _p(String id, String title, {double price = 10000, int beds = 2, bool furnished = false, String country = 'EG'}) => PropertyItem(
      id: id,
      countryCode: country,
      currencyCode: country == 'AE' ? 'AED' : 'EGP',
      titles: {'en': title, 'ar': title, 'hi': title},
      descriptions: const {'en': 'd'},
      propertyTypeCode: 'apartment',
      locations: const {'en': 'Maadi', 'ar': 'المعادي', 'hi': 'Maadi'},
      cityCode: 'maadi',
      pricePerMonth: price,
      bedrooms: beds,
      bathrooms: 1,
      areaSqM: 100,
      imageUrls: const [],
      amenitiesMap: const {},
      isFurnished: furnished,
      agencyNames: const {'en': 'Nile Homes', 'ar': 'Nile Homes', 'hi': 'Nile Homes'},
    );

final _a = _p('pa', 'Flat A', price: 12000, beds: 2);
final _b = _p('pb', 'Villa B', price: 30000, beds: 4, furnished: true);
final _c = _p('pc', 'Studio C', price: 8000, beds: 1);
final _d = _p('pd', 'Duplex D', price: 20000, beds: 3);
final _byId = {for (final p in [_a, _b, _c, _d]) p.id: p};

Widget _app(Widget child, {Locale locale = const Locale('en')}) => MaterialApp(
      locale: locale,
      supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(useMaterial3: true),
      home: Scaffold(body: child),
    );

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// A controller signed in as [uid] (or signed out when null), installed as the app-wide one.
Future<(FavoritesController, StreamController<String?>)> _install(_FakeBackend backend, String? uid) async {
  final users = StreamController<String?>.broadcast();
  final c = FavoritesController(backend: backend, userIds: () => users.stream);
  FavoritesController.instance = c;
  c.ensureStarted();
  users.add(uid);
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
  return (c, users);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FavoritesController original;
  setUp(() => original = FavoritesController.instance);
  tearDown(() {
    FavoritesController.instance = original;
    LocaleController.setLocale(const Locale('ar'));
  });

  group('FavoritesController', () {
    test('signed out: hearts are local only, nothing goes to the server', () async {
      final backend = _FakeBackend();
      final (c, _) = await _install(backend, null);
      expect(c.savesToAccount, isFalse);
      expect(await c.toggle('pa'), isTrue);
      expect(c.isSaved('pa'), isTrue);
      expect(backend.calls, isEmpty);
    });

    test('signed in: reads the account list and saves / removes there', () async {
      final backend = _FakeBackend()..stored['investor1'] = {'pb'};
      final (c, _) = await _install(backend, 'investor1');
      expect(c.savesToAccount, isTrue);
      expect(backend.calls, contains('watch:investor1'));
      expect(c.ids, {'pb'});
      await c.toggle('pa');
      expect(backend.calls, contains('add:investor1:pa'));
      expect(backend.stored['investor1'], {'pa', 'pb'});
      await c.toggle('pb');
      expect(backend.calls, contains('remove:investor1:pb'));
      expect(c.ids, {'pa'});
    });

    test('a failed save is undone and reported', () async {
      final backend = _FakeBackend()..fail = true;
      final (c, _) = await _install(backend, 'investor1');
      await expectLater(c.toggle('pa'), throwsException);
      expect(c.isSaved('pa'), isFalse);
    });

    test('signing out or switching account starts from that account list', () async {
      final backend = _FakeBackend()
        ..stored['investor1'] = {'pa'}
        ..stored['owner1'] = {'pc'};
      final (c, users) = await _install(backend, 'investor1');
      expect(c.ids, {'pa'});
      users.add('owner1');
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(c.ids, {'pc'});
      users.add(null);
      await Future<void>.delayed(Duration.zero);
      expect(c.ids, isEmpty);
      expect(c.savesToAccount, isFalse);
    });

    test('a reload (new controller) shows what the account saved', () async {
      final backend = _FakeBackend();
      final (first, _) = await _install(backend, 'investor1');
      await first.toggle('pa');
      final (second, _) = await _install(backend, 'investor1');
      expect(second.isSaved('pa'), isTrue);
    });
  });

  group('PropertyCard heart', () {
    testWidgets('reflects the saved state and saves to the account', (tester) async {
      tester.view.physicalSize = const Size(1000, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      final backend = _FakeBackend()..stored['investor1'] = {'pb'};
      await tester.runAsync(() => _install(backend, 'investor1'));
      await tester.pumpWidget(_app(
        SingleChildScrollView(
          child: Column(children: [
            SizedBox(width: 460, child: PropertyCard(property: _a)),
            SizedBox(width: 460, child: PropertyCard(property: _b)),
          ]),
        ),
        locale: const Locale('ar'),
      ));
      await _settle(tester);
      Icon heart(String id) => tester.widget<Icon>(find.descendant(of: find.byKey(Key('fav-heart-$id')), matching: find.byType(Icon)));
      expect(heart('pb').icon, Icons.favorite_rounded);
      expect(heart('pa').icon, Icons.favorite_border_rounded);
      await tester.tap(find.byKey(const Key('fav-heart-pa')));
      await _settle(tester);
      expect(backend.calls, contains('add:investor1:pa'));
      expect(heart('pa').icon, Icons.favorite_rounded);
    });

    testWidgets('a failed save puts the heart back and says so', (tester) async {
      tester.view.physicalSize = const Size(1000, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      final backend = _FakeBackend()..fail = true;
      await tester.runAsync(() => _install(backend, 'investor1'));
      await tester.pumpWidget(_app(SingleChildScrollView(child: SizedBox(width: 460, child: PropertyCard(property: _a))), locale: const Locale('ar')));
      await _settle(tester);
      await tester.tap(find.byKey(const Key('fav-heart-pa')));
      await _settle(tester);
      expect(find.text('تعذّر تحديث المحفوظات. حاول مرة أخرى.'), findsOneWidget);
      final icon = tester.widget<Icon>(find.descendant(of: find.byKey(const Key('fav-heart-pa')), matching: find.byType(Icon)));
      expect(icon.icon, Icons.favorite_border_rounded);
    });
  });

  group('Saved list and compare', () {
    Future<FavoritesController> open(WidgetTester tester, {String? uid = 'investor1', Set<String> saved = const {}, Locale locale = const Locale('en')}) async {
      LocaleController.setLocale(locale);
      await tester.binding.setSurfaceSize(const Size(1200, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final backend = _FakeBackend();
      if (uid != null) backend.stored[uid] = {...saved};
      final (c, _) = (await tester.runAsync(() => _install(backend, uid)))!;
      if (uid == null) {
        for (final id in saved) {
          await c.toggle(id);
        }
      }
      await tester.pumpWidget(_app(
        Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => SavedListingsDialog.show(context, controller: c, resolve: (id) => _byId[id]),
              child: const Text('open'),
            ),
          ),
        ),
        locale: locale,
      ));
      await tester.pump();
      await tester.tap(find.text('open'));
      await _settle(tester);
      return c;
    }

    testWidgets('lists saved listings; a gone listing can still be removed', (tester) async {
      final c = await open(tester, saved: {'pa', 'pb', 'gone'});
      expect(find.text('Saved listings'), findsOneWidget);
      expect(find.text('Flat A'), findsOneWidget);
      expect(find.text('Villa B'), findsOneWidget);
      expect(find.text('This listing is no longer available'), findsOneWidget);
      expect(find.byKey(const Key('fav-local-note')), findsNothing);
      await tester.tap(find.byKey(const Key('fav-remove-gone')));
      await _settle(tester);
      expect(c.ids, {'pa', 'pb'});
      expect(find.text('This listing is no longer available'), findsNothing);
    });

    testWidgets('empty list', (tester) async {
      await open(tester);
      expect(find.byKey(const Key('fav-empty')), findsOneWidget);
      expect(find.byKey(const Key('fav-compare')), findsNothing);
    });

    testWidgets('signed out says the list is not saved to an account', (tester) async {
      await open(tester, uid: null, saved: {'pa'});
      expect(find.byKey(const Key('fav-local-note')), findsOneWidget);
      expect(find.text('Flat A'), findsOneWidget);
    });

    testWidgets('compare needs 2, takes at most 3, and shows them side by side', (tester) async {
      await open(tester, saved: {'pa', 'pb', 'pc', 'pd'});
      TashilButtonLike compare() => TashilButtonLike(tester, const Key('fav-compare'));
      expect(compare().enabled, isFalse);
      await tester.tap(find.byKey(const Key('fav-select-pa')));
      await tester.pump();
      expect(compare().enabled, isFalse);
      await tester.tap(find.byKey(const Key('fav-select-pb')));
      await tester.pump();
      expect(compare().enabled, isTrue);
      await tester.tap(find.byKey(const Key('fav-select-pc')));
      await tester.pump();
      // A fourth cannot be picked.
      expect(tester.widget<Checkbox>(find.byKey(const Key('fav-select-pd'))).onChanged, isNull);
      expect(find.text('Compare (3)'), findsOneWidget);
      await tester.tap(find.byKey(const Key('fav-compare')));
      await _settle(tester);
      expect(find.text('Compare listings'), findsOneWidget);
      expect(find.byKey(const Key('fav-compare-table')), findsOneWidget);
      for (final id in ['pa', 'pb', 'pc']) {
        expect(find.byKey(Key('fav-compare-col-$id')), findsOneWidget);
      }
      expect(find.byKey(const Key('fav-compare-col-pd')), findsNothing);
      final table = find.byKey(const Key('fav-compare-table'));
      for (final text in ['Price', 'Location', 'Type', 'Furnishing', 'Agency', 'Furnished', 'Unfurnished', '4', '1']) {
        expect(find.descendant(of: table, matching: find.text(text)), findsWidgets, reason: text);
      }
    });

    testWidgets('renders in Arabic and Hindi', (tester) async {
      await open(tester, saved: {'pa'}, locale: const Locale('ar'));
      expect(find.text('العقارات المحفوظة'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await open(tester, saved: {'pa'}, locale: const Locale('hi'));
      expect(find.text('सहेजी गई लिस्टिंग'), findsOneWidget);
    });
  });

  testWidgets('the Saved button hides at zero and shows the count', (tester) async {
    final backend = _FakeBackend()..stored['investor1'] = {};
    final (c, _) = (await tester.runAsync(() => _install(backend, 'investor1')))!;
    LocaleController.setLocale(const Locale('en'));
    await tester.pumpWidget(_app(Center(child: SavedListingsButton(controller: c))));
    await tester.pump();
    expect(find.byKey(const Key('fav-open-saved')), findsNothing);
    await tester.runAsync(() => c.toggle('pa'));
    await tester.pump();
    expect(find.text('Saved (1)'), findsOneWidget);
  });

  test('every new string exists in ar, en and hi', () {
    const keys = [
      'favRemove', 'favSaveFailed', 'favSavedButton', 'favSavedTitle', 'favLocalOnlyNote', 'favEmptyTitle',
      'favEmptyBody', 'favUnavailable', 'favCompare', 'favCompareHint', 'favCompareTitle', 'favRowPrice',
      'favRowLocation', 'favRowType', 'favRowArea', 'favRowFurnishing', 'favRowAgency',
    ];
    for (final lang in ['ar', 'en', 'hi']) {
      final loc = AppLocalizations(Locale(lang));
      for (final k in keys) {
        expect(loc.tr(k), isNot(k), reason: '$lang:$k');
      }
    }
  });
}

/// Reads whether a TashilButton (or any button with onPressed) found by key is enabled.
class TashilButtonLike {
  TashilButtonLike(this.tester, this.key);
  final WidgetTester tester;
  final Key key;
  bool get enabled => (tester.widget(find.byKey(key)) as dynamic).onPressed != null;
}
