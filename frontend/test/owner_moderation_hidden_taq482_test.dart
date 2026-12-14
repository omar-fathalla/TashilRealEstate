// TAQ-482 (Retest 25 P9-F1): a listing held by moderation shows "Hidden by review" to its owner (never
// "Live on Marketplace"), and the share sheet offers no Hide/Show action while it is held. AR, EN, HI.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/features/owner_portal/models/managed_property_model.dart';
import 'package:tashil_real_estate/features/owner_portal/views/owner_properties_view.dart';
import 'package:tashil_real_estate/features/owner_portal/widgets/property_share_dialog.dart';

const _hiddenByReview = {
  'ar': 'محجوب للمراجعة',
  'en': 'Hidden by review',
  'hi': 'समीक्षा के लिए छिपाया गया',
};
const _live = {
  'ar': 'معروضة في السوق',
  'en': 'Live on Marketplace',
};
const _hideFromMarket = {
  'ar': 'إخفاء من السوق',
  'en': 'Hide from marketplace',
  'hi': 'मार्केटप्लेस से छिपाएं',
};

Widget _app(Widget child, String lang) {
  LocaleController.currentLocale.value = Locale(lang);
  return MaterialApp(
    locale: Locale(lang),
    supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    theme: ThemeData(useMaterial3: true),
    home: Scaffold(body: Center(child: child)),
  );
}

ManagedPropertyModel _listing({bool held = false, bool published = true}) => ManagedPropertyModel.fromMap({
      'title': 'QA flat',
      'isPublished': published,
      'rentalStatus': 'available',
      'countryCode': 'AE',
      'pricePerMonth': 9000,
      if (held) 'moderation_hidden': true,
    }, docId: 'QA-RETEST23-prop-1');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() => LocaleController.currentLocale.value = const Locale('ar'));

  test('the model reads the server mirror and never writes it back', () {
    expect(_listing(held: true).moderationHidden, isTrue);
    expect(_listing().moderationHidden, isFalse);
    expect(_listing(held: true).toMap().containsKey('moderation_hidden'), isFalse);
    expect(_listing(held: true).copyWith(pricePerMonth: 1).moderationHidden, isTrue);
  });

  for (final lang in ['ar', 'en', 'hi']) {
    testWidgets('[$lang] a held listing shows "Hidden by review", never "Live on Marketplace"', (tester) async {
      await tester.pumpWidget(_app(OwnerPropertyStatusBadge(prop: _listing(held: true)), lang));
      await tester.pumpAndSettle();
      expect(find.text(_hiddenByReview[lang]!), findsOneWidget);
      if (_live[lang] != null) expect(find.text(_live[lang]!), findsNothing);
      expect(find.byIcon(Icons.gpp_maybe_rounded), findsOneWidget);
      expect(find.byIcon(Icons.storefront_rounded), findsNothing);
    });

    testWidgets('[$lang] the badge goes back to normal once the hold is lifted', (tester) async {
      await tester.pumpWidget(_app(OwnerPropertyStatusBadge(prop: _listing()), lang));
      await tester.pumpAndSettle();
      expect(find.text(_hiddenByReview[lang]!), findsNothing);
      expect(find.byIcon(Icons.storefront_rounded), findsOneWidget);
    });

    testWidgets('[$lang] the share sheet of a held listing has no Hide/Show action and explains the hold', (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      var toggled = false;
      await tester.pumpWidget(_app(
        PropertyShareDialog(
          id: 'QA-RETEST23-prop-1',
          imageUrl: '',
          pricePerMonth: 9000,
          titleGetter: (_) => 'QA flat',
          locationGetter: (_) => 'Dubai',
          countryCode: 'AE',
          isPublished: true,
          moderationHidden: true,
          onToggleVisibility: () => toggled = true,
        ),
        lang,
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('propertyVisibilityAction')), findsNothing);
      expect(find.text(_hideFromMarket[lang]!), findsNothing);
      expect(find.byKey(const ValueKey('propertyModerationHeldNote')), findsOneWidget);
      final note = tester.widget<Text>(find.descendant(of: find.byKey(const ValueKey('propertyModerationHeldNote')), matching: find.byType(Text)).first); // TAQ-493 added a second line (delete note)
      expect(note.data, isNot('propModerationHeldNote'), reason: 'the note is translated');
      expect(note.data, isNotEmpty);
      expect(toggled, isFalse);
    });

    testWidgets('[$lang] a listing that is not held still offers Hide from marketplace', (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(_app(
        PropertyShareDialog(
          id: 'QA-RETEST23-prop-1',
          imageUrl: '',
          pricePerMonth: 9000,
          titleGetter: (_) => 'QA flat',
          locationGetter: (_) => 'Dubai',
          countryCode: 'AE',
          isPublished: true,
          onToggleVisibility: () {},
        ),
        lang,
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('propertyVisibilityAction')), findsOneWidget);
      expect(find.text(_hideFromMarket[lang]!), findsOneWidget);
      expect(find.byKey(const ValueKey('propertyModerationHeldNote')), findsNothing);
    });
  }
}
