// TAQ-492 / TAQ-493 (Retest 26): a listing held by moderation is never announced as live after a save,
// and it cannot be deleted while under review (no delete action, an explanatory note, and the delete
// flow refuses it). AR, EN, HI.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/features/fast_onboarding/utils/edit_listing_state.dart';
import 'package:tashil_real_estate/features/owner_portal/models/managed_property_model.dart';
import 'package:tashil_real_estate/features/owner_portal/widgets/delete_property_flow.dart';
import 'package:tashil_real_estate/features/owner_portal/widgets/property_share_dialog.dart';

ManagedPropertyModel _listing({bool held = false, bool published = true, String status = 'available'}) =>
    ManagedPropertyModel.fromMap({
      'title': 'QA flat',
      'isPublished': published,
      'rentalStatus': status,
      'countryCode': 'AE',
      'pricePerMonth': 9000,
      if (held) 'moderation_hidden': true,
    }, docId: 'QA-RETEST26-prop-1');

const _heldSaved = {
  'ar': 'تم حفظ تعديلاتك. سيبقى إعلانك محجوبًا عن السوق إلى أن تنتهي المراجعة.',
  'en': 'Your changes are saved. Your listing stays hidden from the marketplace while it is under review.',
  'hi': 'आपके बदलाव सहेज लिए गए हैं। समीक्षा पूरी होने तक आपकी लिस्टिंग मार्केटप्लेस से छिपी रहेगी।',
};
const _deleteBlocked = {
  'ar': 'لا يمكن حذف الإعلان أثناء المراجعة. يمكنك حذفه بعد انتهاء المراجعة.',
  'en': 'This listing cannot be deleted while it is under review. You can delete it once the review is over.',
  'hi': 'समीक्षा के दौरान इस लिस्टिंग को हटाया नहीं जा सकता। समीक्षा पूरी होने के बाद आप इसे हटा सकते हैं।',
};

Widget _app(String lang, Widget Function(BuildContext) body) {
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
    home: Scaffold(body: Builder(builder: body)),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => LocaleController.currentLocale.value = const Locale('ar'));

  group('TAQ-492 save outcome', () {
    test('a held listing is "held" whatever its publish state', () {
      expect(EditListingState.from(_listing(held: true)).saveOutcome, ListingSaveOutcome.held);
      expect(EditListingState.from(_listing(held: true, published: false)).withPublish(true).saveOutcome, ListingSaveOutcome.held);
    });
    test('a private draft and a rented listing are "not listed"', () {
      expect(EditListingState.from(_listing(published: false)).saveOutcome, ListingSaveOutcome.notListed);
      expect(EditListingState.from(_listing(status: 'rented')).saveOutcome, ListingSaveOutcome.notListed);
    });
    test('a published available listing and a new listing are "live"', () {
      expect(EditListingState.from(_listing()).saveOutcome, ListingSaveOutcome.live);
      expect(EditListingState.newListing.saveOutcome, ListingSaveOutcome.live);
      expect(EditListingState.from(_listing(published: false)).withPublish(true).saveOutcome, ListingSaveOutcome.live);
    });
    test('only "live" uses the live texts', () {
      expect(listingSavedMessageKeys(ListingSaveOutcome.held, editing: true), (title: 'listingChangesSavedTitle', body: 'listingSavedHeldDesc'));
      expect(listingSavedMessageKeys(ListingSaveOutcome.notListed, editing: true).body, 'listingSavedNotListedDesc');
      expect(listingSavedMessageKeys(ListingSaveOutcome.live, editing: true), (title: 'listingUpdatedSuccessSnackbar', body: 'propertyPublishedSuccessDesc'));
      expect(listingSavedSnackbarKey(ListingSaveOutcome.held, editing: true), 'listingSavedHeldDesc');
      expect(listingSavedSnackbarKey(ListingSaveOutcome.notListed, editing: true), 'listingSavedNotListedDesc');
      expect(listingSavedSnackbarKey(ListingSaveOutcome.live, editing: false), 'propertyPublishedSuccessSnackbar');
    });
  });

  test('TAQ-493: the delete check refuses a held listing first', () {
    expect(propertyDeleteBlockReason(_listing(held: true), const []), 'propDeleteBlockedReview');
    expect(propertyDeleteBlockReason(_listing(), const []), isNull);
  });

  for (final lang in ['ar', 'en', 'hi']) {
    testWidgets('[$lang] TAQ-492: the held and not-listed texts never say live', (tester) async {
      late AppLocalizations loc;
      await tester.pumpWidget(_app(lang, (c) {
        loc = AppLocalizations.of(c);
        return const SizedBox();
      }));
      await tester.pumpAndSettle();
      expect(loc.tr('listingSavedHeldDesc'), _heldSaved[lang]);
      for (final k in ['listingChangesSavedTitle', 'listingSavedHeldDesc', 'listingSavedNotListedDesc']) {
        final t = loc.tr(k);
        expect(t, isNot(k), reason: 'missing $k in $lang');
        expect(t.toLowerCase().contains('live'), isFalse);
        expect(t.contains('लाइव'), isFalse);
      }
    });

    testWidgets('[$lang] TAQ-493: a held listing has no Delete action and explains why', (tester) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(_app(lang, (c) => Center(
            child: ElevatedButton(onPressed: () => PropertyShareDialog.show(c, _listing(held: true)), child: const Text('open')),
          )));
      await tester.pumpAndSettle();
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('propertyDeleteAction')), findsNothing);
      expect(find.byKey(const ValueKey('propertyDeleteHeldNote')), findsOneWidget);
      expect(find.text(_deleteBlocked[lang]!), findsOneWidget);
    });

    testWidgets('[$lang] TAQ-493: a listing that is not held still offers Delete', (tester) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(_app(lang, (c) => Center(
            child: ElevatedButton(onPressed: () => PropertyShareDialog.show(c, _listing()), child: const Text('open')),
          )));
      await tester.pumpAndSettle();
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('propertyDeleteAction')), findsOneWidget);
      expect(find.byKey(const ValueKey('propertyDeleteHeldNote')), findsNothing);
    });

    testWidgets('[$lang] TAQ-493: the delete flow stops a held listing with the review message', (tester) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      bool? result;
      await tester.pumpWidget(_app(lang, (c) => Center(
            child: ElevatedButton(
              onPressed: () async => result = await DeletePropertyFlow.run(c, _listing(held: true)),
              child: const Text('delete'),
            ),
          )));
      await tester.pumpAndSettle();
      await tester.tap(find.text('delete'));
      await tester.pumpAndSettle();
      expect(find.text(_deleteBlocked[lang]!), findsOneWidget);
      expect(find.byKey(const ValueKey('propDeleteConfirm')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('propDeleteBlockedClose')));
      await tester.pumpAndSettle();
      expect(result, isFalse);
    });
  }
}
