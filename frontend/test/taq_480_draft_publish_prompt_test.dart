// TAQ-480 (Retest 24 O3, TAQ-473): saving an edit keeps the stored publish state, rent status and
// installments; a Private Draft asks "Publish now" / "Keep as draft" (AR, EN, HI).
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/features/fast_onboarding/utils/edit_listing_state.dart';
import 'package:tashil_real_estate/features/owner_portal/models/managed_property_model.dart';

const _publishNow = {'ar': 'انشر الآن', 'en': 'Publish now', 'hi': 'अभी प्रकाशित करें'};
const _keepDraft = {'ar': 'إبقاء كمسودة', 'en': 'Keep draft', 'hi': 'ड्राफ्ट रखें'};

ManagedPropertyModel _listing(String id, {bool published = true, String status = 'available'}) =>
    ManagedPropertyModel.fromMap({
      'title': 'QA flat',
      'isPublished': published,
      'rentalStatus': status,
      'countryCode': 'AE',
      'pricePerMonth': 9000,
    }, docId: id);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => LocaleController.currentLocale.value = const Locale('ar'));

  test('a new listing (or one not loaded) is published and available, as before', () {
    final s = EditListingState.from(null);
    expect(s.isPublished, isTrue);
    expect(s.isDraft, isFalse);
    expect(s.rentalStatus, PropertyRentalStatus.available);
    expect(s.installments, isEmpty);
  });

  test('editing a Private Draft keeps it unpublished until the owner chooses', () {
    final s = EditListingState.from(_listing('d1', published: false));
    expect(s.isDraft, isTrue);
    expect(s.isPublished, isFalse);
    expect(s.withPublish(true).isPublished, isTrue);
    expect(s.withPublish(false).isPublished, isFalse);
  });

  test('editing a published listing keeps it published and asks nothing', () {
    final s = EditListingState.from(_listing('p1'));
    expect(s.isDraft, isFalse);
    expect(s.isPublished, isTrue);
  });

  test('editing a rented listing keeps it rented (never available again)', () {
    final stored = _listing('r1', status: 'rented');
    final s = EditListingState.from(stored);
    expect(s.rentalStatus, stored.rentalStatus);
    expect(s.rentalStatus, isNot(PropertyRentalStatus.available));
    expect(identical(s.installments, stored.installments), isTrue);
  });

  test('the stored listing is found by id in the owner list', () {
    final list = [_listing('a'), _listing('b', published: false)];
    expect(storedOwnerListing('b', from: list)?.isPublished, isFalse);
    expect(storedOwnerListing('zzz', from: list), isNull);
    expect(storedOwnerListing(null, from: list), isNull);
  });

  for (final lang in ['ar', 'en', 'hi']) {
    for (final choice in [true, false]) {
      final label = choice ? 'publish' : 'keep draft';
      testWidgets('[$lang] the draft prompt returns $label', (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        LocaleController.currentLocale.value = Locale(lang);
        bool? result;
        var done = false;
        await tester.pumpWidget(MaterialApp(
          locale: Locale(lang),
          supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: ThemeData(useMaterial3: true),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    result = await askPublishDraftOnSave(context);
                    done = true;
                  },
                  child: const Text('save'),
                ),
              ),
            ),
          ),
        ));
        await tester.pumpAndSettle();
        await tester.tap(find.text('save'));
        await tester.pumpAndSettle();
        expect(find.text(_publishNow[lang]!), findsOneWidget);
        expect(find.text(_keepDraft[lang]!), findsOneWidget);
        await tester.tap(find.byKey(ValueKey(choice ? 'draftPromptPublishNow' : 'draftPromptKeepDraft')));
        await tester.pumpAndSettle();
        expect(done, isTrue);
        expect(result, choice);
      });
    }
  }
}
