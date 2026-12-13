import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/features/fast_onboarding/models/property_onboarding_model.dart';
import 'package:tashil_real_estate/features/fast_onboarding/services/listing_content.dart';
import 'package:tashil_real_estate/features/fast_onboarding/widgets/fast_property_onboarding_dialog.dart';
import 'package:tashil_real_estate/features/owner_portal/models/managed_property_model.dart';
import 'package:tashil_real_estate/features/owner_portal/widgets/public_text_filtered_notice.dart';

// TAQ-440: the owner is told which texts the public copy changed because they looked like a phone
// number (server notice `public_text_filtered`). TAQ-441: a typed title is the title in every language.
Map<String, dynamic> _propertyMap({Object? notice}) => {
      'id': 'p1',
      'titles': {'ar': 'QA عنوان', 'en': 'Voice EN', 'hi': 'Voice HI'},
      'descriptions': {'ar': 'وصف', 'en': 'Description', 'hi': 'विवरण'},
      'locations': {'ar': 'القاهرة', 'en': 'Cairo', 'hi': 'काहिरा'},
      'pricePerMonth': 9000,
      if (notice != null) 'public_text_filtered': notice,
    };

Widget _app(String lang, Widget home) => MaterialApp(
      locale: Locale(lang),
      supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(useMaterial3: true, colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0F172A))),
      home: home,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('model', () {
    test('reads only the known field names, in the server order', () {
      expect(ManagedPropertyModel.fromMap(_propertyMap(notice: ['buildingName', 'titles', 'phone', 5])).publicTextFiltered,
          ['titles', 'buildingName']);
      expect(ManagedPropertyModel.fromMap(_propertyMap(notice: 'titles')).publicTextFiltered, isEmpty);
      expect(ManagedPropertyModel.fromMap(_propertyMap()).publicTextFiltered, isEmpty);
    });

    test('the client never writes the notice: toMap leaves it out, and toDraft carries it', () {
      final model = ManagedPropertyModel.fromMap(_propertyMap(notice: ['titles', 'descriptions']));
      expect(model.toMap().containsKey('public_text_filtered'), isFalse);
      expect(model.toMap().containsKey('publicTextFiltered'), isFalse);
      expect(model.toDraft().publicTextFiltered, ['titles', 'descriptions']);
      expect(model.copyWith(pricePerMonth: 1).publicTextFiltered, ['titles', 'descriptions']);
    });
  });

  group('text', () {
    test('every key exists in AR, EN and HI and names each field', () {
      for (final lang in ['ar', 'en', 'hi']) {
        final loc = AppLocalizations(Locale(lang));
        final labels = ['titles', 'descriptions', 'locations', 'buildingName'].map((f) => PublicTextFiltered.fieldLabel(loc, f)).toList();
        expect(labels.toSet().length, 4, reason: '$lang labels are distinct');
        for (final label in labels) {
          expect(label, isNot(startsWith('publicTextField_')), reason: '$lang label is translated');
        }
        final message = PublicTextFiltered.message(loc, ['titles', 'buildingName'])!;
        expect(message, contains(labels[0]), reason: lang);
        expect(message, contains(labels[3]), reason: lang);
        expect(message, isNot(contains('{fields}')), reason: lang);
        expect(PublicTextFiltered.message(loc, const []), isNull);
        final hint = PublicTextFiltered.hintFor(loc, ['titles'], 'titles')!;
        expect(hint, contains(labels[0]), reason: lang);
        expect(hint, isNot(contains('{field}')), reason: lang);
        expect(PublicTextFiltered.hintFor(loc, ['titles'], 'descriptions'), isNull);
      }
      expect(PublicTextFiltered.message(AppLocalizations(const Locale('en')), ['titles', 'locations']),
          'The public copy of your listing hid what looked like a phone number in: title, location. Your own text is kept exactly as you wrote it.');
    });
  });

  for (final lang in ['ar', 'en', 'hi']) {
    testWidgets('the edit form names each field and hints under the title and the description ($lang)', (tester) async {
      tester.view.physicalSize = const Size(1280, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      LocaleController.setLanguage(lang);
      final loc = AppLocalizations(Locale(lang));
      final draft = ManagedPropertyModel.fromMap(_propertyMap(notice: ['titles', 'descriptions', 'buildingName'])).toDraft()
        ..photoUrls = ['a', 'b', 'c'];

      await tester.pumpWidget(_app(lang, Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => FastPropertyOnboardingDialog.show(context, initialDraft: draft, existingPropertyId: 'p1'),
            child: const Text('Open'),
          ),
        ),
      )));
      await tester.pump();
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byKey(const ValueKey('public-text-filtered-banner'), skipOffstage: false), findsOneWidget);
      expect(find.text(PublicTextFiltered.message(loc, ['titles', 'descriptions', 'buildingName'])!, skipOffstage: false), findsOneWidget);
      expect(find.text(PublicTextFiltered.hintFor(loc, ['titles'], 'titles')!, skipOffstage: false), findsOneWidget);
      expect(find.textContaining(PublicTextFiltered.hintFor(loc, ['descriptions'], 'descriptions')!, skipOffstage: false), findsOneWidget);
      // A field the server did not change gets no hint.
      expect(find.text(PublicTextFiltered.hintFor(loc, ['locations'], 'locations')!, skipOffstage: false), findsNothing);
    });
  }

  testWidgets('no notice, no banner and no hint', (tester) async {
    tester.view.physicalSize = const Size(1280, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    LocaleController.setLanguage('en');
    final draft = ManagedPropertyModel.fromMap(_propertyMap()).toDraft()..photoUrls = ['a', 'b', 'c'];
    await tester.pumpWidget(_app('en', Scaffold(
      body: Builder(
        builder: (context) => ElevatedButton(
          onPressed: () => FastPropertyOnboardingDialog.show(context, initialDraft: draft, existingPropertyId: 'p1'),
          child: const Text('Open'),
        ),
      ),
    )));
    await tester.pump();
      await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('public-text-filtered-banner'), skipOffstage: false), findsNothing);
    expect(find.textContaining('hid what looked like a phone number', skipOffstage: false), findsNothing);
  });

  group('TAQ-441: the title the owner types is the title in every language', () {
    testWidgets('typing in the title field clears the voice-fill English and Hindi titles', (tester) async {
      tester.view.physicalSize = const Size(1280, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      LocaleController.setLanguage('ar');
      final draft = ManagedPropertyModel.fromMap(_propertyMap()).toDraft()..photoUrls = ['a', 'b', 'c'];
      expect(draft.titleEn, 'Voice EN');
      expect(draft.titleHi, 'Voice HI');

      await tester.pumpWidget(_app('ar', Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => FastPropertyOnboardingDialog.show(context, initialDraft: draft, existingPropertyId: 'p1'),
            child: const Text('Open'),
          ),
        ),
      )));
      await tester.pump();
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.widgetWithText(TextFormField, 'QA عنوان'), 'QA Typed Title');
      await tester.pump();
      expect(draft.titleAr, 'QA Typed Title');
      expect(draft.titleEn, isEmpty);
      expect(draft.titleHi, isEmpty);
    });

    test('with no other title the published English and Hindi titles are the typed one', () {
      final draft = FastPropertyDraft(titleAr: 'QA Typed Title', titleEn: '', titleHi: '');
      final titles = ListingContent.fromDraft(draft, AppLocalizations(const Locale('en'))).titles;
      expect(titles, {'ar': 'QA Typed Title', 'en': 'QA Typed Title', 'hi': 'QA Typed Title'});
    });
  });
}