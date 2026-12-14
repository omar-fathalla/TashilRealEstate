// TAQ-492 / TAQ-493 follow-ups (User Test QA notes on PR 299): the save message falls back to the
// neutral "saved" text when the hold state is unknown or unreadable (never "live"), and a delete that the
// server refuses (permission-denied) shows the held text instead of a generic error. AR, EN, HI.
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/services/firestore_service.dart';
import 'package:tashil_real_estate/features/fast_onboarding/utils/edit_listing_state.dart';
import 'package:tashil_real_estate/features/owner_portal/models/managed_property_model.dart';
import 'package:tashil_real_estate/features/owner_portal/services/property_lifecycle_service.dart';
import 'package:tashil_real_estate/features/owner_portal/widgets/delete_property_flow.dart';
import 'package:tashil_real_estate/features/portfolio/models/portfolio_models.dart';
import 'package:tashil_real_estate/features/portfolio/services/portfolio_data_service.dart';

ManagedPropertyModel _listing({bool held = false, bool published = true}) => ManagedPropertyModel.fromMap({
      'title': 'QA flat',
      'isPublished': published,
      'rentalStatus': 'available',
      'countryCode': 'AE',
      'pricePerMonth': 9000,
      if (held) 'moderation_hidden': true,
    }, docId: 'QA-RETEST27-prop-1');

class _DeniedFirestore implements FirestoreService {
  @override
  Future<void> deleteOwnerProperty({required String ownerId, required String propertyId}) async {
    throw FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied', message: 'denied');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoLeases implements PortfolioBackend {
  @override
  String? get currentUserId => 'owner-1';
  @override
  Future<String> currentAgencyId() async => '';
  @override
  Stream<List<PortfolioLease>> watchLeases(PortfolioScope scope) => Stream.value(const []);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _neutral = {
  'ar': 'تم حفظ تعديلاتك.',
  'en': 'Your changes are saved.',
  'hi': 'आपके बदलाव सहेज लिए गए हैं।',
};
const _deleteBlocked = {
  'ar': 'لا يمكن حذف الإعلان أثناء المراجعة. يمكنك حذفه بعد انتهاء المراجعة.',
  'en': 'This listing cannot be deleted while it is under review. You can delete it once the review is over.',
  'hi': 'समीक्षा के दौरान इस लिस्टिंग को हटाया नहीं जा सकता। समीक्षा पूरी होने के बाद आप इसे हटा सकते हैं।',
};

Widget _app(String lang, Widget Function(BuildContext) body) {
  LocaleController.setLanguage(lang);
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
  late PortfolioDataService originalPortfolio;
  setUp(() => originalPortfolio = PortfolioDataService.instance);
  tearDown(() {
    PortfolioDataService.instance = originalPortfolio;
    PropertyLifecycleService().firestoreServiceForTesting = null;
    PropertyLifecycleService().propertiesNotifier.value = [];
    LocaleController.setLanguage('ar');
  });

  group('TAQ-492 resolveSaveOutcome', () {
    Future<ListingSaveOutcome> go(EditListingState keep, Future<bool?> Function() fresh, {bool editing = true, Duration? timeout}) =>
        resolveSaveOutcome(keep, editing: editing, freshHeld: fresh, timeout: timeout ?? const Duration(seconds: 4));

    test('an edit whose stored listing was not found is neutral, never live', () async {
      final keep = EditListingState.forEdit(null);
      expect(keep.storedKnown, isFalse);
      expect(keep.saveOutcome, ListingSaveOutcome.neutral);
      expect(await go(keep, () async => false), ListingSaveOutcome.neutral);
    });

    test('a live edit with an unreadable server state (null, error, slow) is neutral', () async {
      final keep = EditListingState.forEdit(_listing());
      expect(await go(keep, () async => null), ListingSaveOutcome.neutral);
      expect(await go(keep, () async => throw StateError('offline')), ListingSaveOutcome.neutral);
      expect(
        await go(keep, () => Future.delayed(const Duration(seconds: 1), () => false), timeout: const Duration(milliseconds: 50)),
        ListingSaveOutcome.neutral,
      );
    });

    test('a stale local state that says "not held" while the server says held becomes held', () async {
      expect(await go(EditListingState.forEdit(_listing()), () async => true), ListingSaveOutcome.held);
    });

    test('a live edit confirmed not held stays live', () async {
      expect(await go(EditListingState.forEdit(_listing()), () async => false), ListingSaveOutcome.live);
    });

    test('a held, draft or new listing needs no server read', () async {
      var reads = 0;
      Future<bool?> fresh() async {
        reads++;
        return false;
      }

      expect(await go(EditListingState.forEdit(_listing(held: true)), fresh), ListingSaveOutcome.held);
      expect(await go(EditListingState.forEdit(_listing(published: false)), fresh), ListingSaveOutcome.notListed);
      expect(await go(EditListingState.newListing, fresh, editing: false), ListingSaveOutcome.live);
      expect(reads, 0);
    });

    test('the neutral outcome uses the neutral key in both forms', () {
      expect(listingSavedMessageKeys(ListingSaveOutcome.neutral, editing: true), (title: 'listingChangesSavedTitle', body: 'listingSavedNeutralDesc'));
      expect(listingSavedSnackbarKey(ListingSaveOutcome.neutral, editing: true), 'listingSavedNeutralDesc');
    });
  });

  for (final lang in ['ar', 'en', 'hi']) {
    testWidgets('[$lang] TAQ-492: the neutral text says saved and never live', (tester) async {
      late AppLocalizations loc;
      await tester.pumpWidget(_app(lang, (c) {
        loc = AppLocalizations.of(c);
        return const SizedBox();
      }));
      await tester.pumpAndSettle();
      expect(loc.tr('listingSavedNeutralDesc'), _neutral[lang]);
      expect(loc.tr('listingSavedNeutralDesc').toLowerCase().contains('live'), isFalse);
    });

    testWidgets('[$lang] TAQ-493: a delete refused by the server (permission-denied) shows the held text', (tester) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      PropertyLifecycleService().firestoreServiceForTesting = _DeniedFirestore();
      PortfolioDataService.instance = PortfolioDataService(backend: _NoLeases());
      final prop = _listing(); // the screen did not know about the hold yet
      PropertyLifecycleService().propertiesNotifier.value = [prop];
      bool? result;
      await tester.pumpWidget(_app(lang, (c) => Center(
            child: ElevatedButton(onPressed: () async => result = await DeletePropertyFlow.run(c, prop), child: const Text('delete')),
          )));
      await tester.pumpAndSettle();
      await tester.tap(find.text('delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('propDeleteConfirm')));
      await tester.pumpAndSettle();
      expect(find.text(_deleteBlocked[lang]!), findsOneWidget);
      expect(find.byKey(const ValueKey('propDeleteBlockedClose')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('propDeleteBlockedClose')));
      await tester.pumpAndSettle();
      expect(result, isFalse);
      expect(PropertyLifecycleService().propertiesNotifier.value.map((p) => p.id), ['QA-RETEST27-prop-1']);
      expect(tester.takeException(), isNull);
    });
  }

  test('TAQ-493: only permission-denied counts as a refusal', () {
    expect(DeletePropertyFlow.isDeletePermissionDenied(FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied')), isTrue);
    expect(DeletePropertyFlow.isDeletePermissionDenied(FirebaseException(plugin: 'cloud_firestore', code: 'unavailable')), isFalse);
    expect(DeletePropertyFlow.isDeletePermissionDenied(StateError('x')), isFalse);
  });
}
