import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/features/fast_onboarding/fast_onboarding_screen.dart';
import 'package:tashil_real_estate/features/fast_onboarding/widgets/fast_property_onboarding_dialog.dart';
import 'package:tashil_real_estate/features/owner_portal/models/managed_property_model.dart';
import 'package:tashil_real_estate/features/owner_portal/widgets/public_text_filtered_notice.dart';

// TAQ-446: the owner's edit form (FastOnboardingScreen, route /fast-onboarding) and the add/agency form
// (FastPropertyOnboardingDialog) both tell the owner which texts the public copy changed, read fresh from
// the owner doc every time the form opens.
//
// The list of fields comes from the SERVER: backend/test/filtered_fields_contract.test.js probes
// sanitizeForMarketplace and fails unless this fixture equals what the server really changes.
final List<String> _serverFields =
    (jsonDecode(File('test/fixtures/public_text_filtered_fields.json').readAsStringSync()) as List).cast<String>();

String _source(String path) => File(path).readAsStringSync();
const _screenPath = 'lib/features/fast_onboarding/fast_onboarding_screen.dart';
const _dialogPath = 'lib/features/fast_onboarding/widgets/fast_property_onboarding_dialog.dart';

Map<String, dynamic> _propertyMap({Object? notice}) => {
      'id': 'p1',
      'titles': {'ar': 'QA عنوان', 'en': 'Voice EN', 'hi': 'Voice HI'},
      'descriptions': {'ar': 'وصف', 'en': 'Description', 'hi': 'विवरण'},
      'locations': {'ar': 'القاهرة', 'en': 'Cairo', 'hi': 'काहिरा'},
      'buildingName': 'Tower',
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

const _banner = ValueKey('public-text-filtered-banner');

void _bigSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(1280, 6000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
}

// Opens the owner's edit form the way the owner card does: ManagedPropertyModel.fromMap -> toDraft().
Future<void> _openScreen(WidgetTester tester, String lang, Object? stored, PublicTextFilteredLoader loader) async {
  _bigSurface(tester);
  LocaleController.setLanguage(lang);
  final draft = ManagedPropertyModel.fromMap(_propertyMap(notice: stored)).toDraft()..photoUrls = ['a', 'b', 'c'];
  await tester.pumpWidget(_app(lang, FastOnboardingScreen(
    key: UniqueKey(),
    initialDraft: draft,
    existingPropertyId: 'p1',
    publicTextFilteredLoader: loader,
  )));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _openDialog(WidgetTester tester, String lang, Object? stored, PublicTextFilteredLoader loader) async {
  _bigSurface(tester);
  LocaleController.setLanguage(lang);
  final draft = ManagedPropertyModel.fromMap(_propertyMap(notice: stored)).toDraft()..photoUrls = ['a', 'b', 'c'];
  await tester.pumpWidget(_app(lang, Scaffold(
    body: Builder(
      builder: (context) => ElevatedButton(
        onPressed: () => FastPropertyOnboardingDialog.show(context,
            initialDraft: draft, existingPropertyId: 'p1', publicTextFilteredLoader: loader),
        child: const Text('Open'),
      ),
    ),
  )));
  await tester.pump();
  await tester.tap(find.text('Open'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _closeDialog(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(milliseconds: 400));
}

typedef _Open = Future<void> Function(WidgetTester, String, Object?, PublicTextFilteredLoader);

bool _hint(AppLocalizations loc, String field) =>
    find.textContaining(PublicTextFiltered.hintFor(loc, [field], field)!, skipOffstage: false).evaluate().isNotEmpty;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the field list is the server list', () {
    test('the fixture is non-empty and each name has an AR, EN and HI label', () {
      expect(_serverFields, isNotEmpty);
      for (final lang in ['ar', 'en', 'hi']) {
        final loc = AppLocalizations(Locale(lang));
        for (final field in _serverFields) {
          expect(PublicTextFiltered.fieldLabel(loc, field), isNot(startsWith('publicTextField_')), reason: '$lang $field');
        }
      }
    });

    test('the model keeps every server field name', () {
      expect(ManagedPropertyModel.fromMap(_propertyMap(notice: _serverFields)).publicTextFiltered, _serverFields);
    });

    for (final entry in {'screen': _screenPath, 'dialog': _dialogPath}.entries) {
      test('source guard: the ${entry.key} gives every server field a hint and shows the banner', () {
        final src = _source(entry.value);
        for (final field in _serverFields) {
          expect(RegExp("PublicTextFiltered\\.hintFor\\([^)]*'$field'\\)").hasMatch(src), isTrue,
              reason: '${entry.value} has no hint for the server field "$field"');
        }
        expect(src.contains('PublicTextFilteredBanner('), isTrue, reason: '${entry.value} shows no banner');
        expect(src.contains('_draft.publicTextFiltered'), isFalse,
            reason: 'a voice fill replaces _draft: read the notice from _publicTextFiltered');
      });
    }

    test('source guard: the owner card opens the screen with the draft of the stored listing', () {
      final router = _source('lib/core/routing/app_router.dart');
      expect(router.contains("'/fast-onboarding'") && router.contains('FastOnboardingScreen('), isTrue);
      expect(router.contains("extra?['initialDraft']"), isTrue);
      final ownerView = _source('lib/features/owner_portal/views/owner_properties_view.dart');
      expect(RegExp("'/fast-onboarding',[^;]*?'initialDraft': prop\\.toDraft\\(\\)", dotAll: true).allMatches(ownerView).length,
          greaterThanOrEqualTo(2));
    });
  });

  final forms = <String, _Open>{'edit screen': _openScreen, 'add/agency dialog': _openDialog};
  for (final form in forms.entries) {
    group(form.key, () {
      for (final lang in ['ar', 'en', 'hi']) {
        testWidgets('each server field gets its own hint and the banner names it ($lang)', (tester) async {
          final loc = AppLocalizations(Locale(lang));
          for (final field in _serverFields) {
            await form.value(tester, lang, [field], (_) async => null);
            expect(find.byKey(_banner, skipOffstage: false), findsOneWidget, reason: '$lang banner for $field');
            expect(find.textContaining(PublicTextFiltered.fieldLabel(loc, field), skipOffstage: false), findsWidgets);
            for (final other in _serverFields) {
              expect(_hint(loc, other), other == field, reason: '$lang flag=$field hint for $other');
            }
            if (form.key == 'add/agency dialog') await _closeDialog(tester);
          }
        });
      }

      testWidgets('no notice: no banner and no hint', (tester) async {
        await form.value(tester, 'en', null, (_) async => null);
        expect(find.byKey(_banner, skipOffstage: false), findsNothing);
        final loc = AppLocalizations(const Locale('en'));
        for (final field in _serverFields) {
          expect(_hint(loc, field), isFalse, reason: field);
        }
      });

      testWidgets('fresh read: a stale notice in the list model is replaced when the form opens', (tester) async {
        final calls = <String>[];
        await form.value(tester, 'en', ['titles'], (id) async {
          calls.add(id);
          return <String>[];
        });
        expect(calls, ['p1']);
        expect(find.byKey(_banner, skipOffstage: false), findsNothing, reason: 'the server cleared it');
        expect(_hint(AppLocalizations(const Locale('en')), 'titles'), isFalse);
      });

      testWidgets('fresh read: a notice the list model does not have yet appears when the form opens', (tester) async {
        final loc = AppLocalizations(const Locale('en'));
        await form.value(tester, 'en', null, (_) async => ['descriptions']);
        expect(find.byKey(_banner, skipOffstage: false), findsOneWidget);
        expect(_hint(loc, 'descriptions'), isTrue);
        expect(_hint(loc, 'titles'), isFalse);
      });

      testWidgets('fresh read: save, then reopen shows the current state each time, and each open reads again', (tester) async {
        var serverNotice = <String>['titles'];
        var reads = 0;
        Future<List<String>?> loader(String id) async {
          reads++;
          return List<String>.of(serverNotice);
        }

        final loc = AppLocalizations(const Locale('en'));
        await form.value(tester, 'en', null, loader);
        expect(reads, 1);
        expect(_hint(loc, 'titles'), isTrue);

        if (form.key == 'add/agency dialog') await _closeDialog(tester);
        serverNotice = <String>[]; // the owner fixed the title, saved, and the sync cleared the flag
        await form.value(tester, 'en', ['titles'], loader); // the list model still holds the old notice
        expect(reads, 2);
        expect(find.byKey(_banner, skipOffstage: false), findsNothing);

        if (form.key == 'add/agency dialog') await _closeDialog(tester);
        serverNotice = <String>['locations']; // a later save cut something else
        await form.value(tester, 'en', null, loader);
        expect(reads, 3);
        expect(find.byKey(_banner, skipOffstage: false), findsOneWidget);
        expect(_hint(loc, 'locations'), isTrue);
        expect(_hint(loc, 'titles'), isFalse);
      });

      testWidgets('offline: a failed read keeps the notice the form opened with', (tester) async {
        await form.value(tester, 'en', ['titles'], (_) async => null);
        expect(find.byKey(_banner, skipOffstage: false), findsOneWidget);
        if (form.key == 'add/agency dialog') await _closeDialog(tester);
        await form.value(tester, 'en', ['titles'], (_) async => throw Exception('offline'));
        expect(find.byKey(_banner, skipOffstage: false), findsOneWidget);
      });
    });
  }

  group('TAQ-441 on the owner edit screen', () {
    testWidgets('typing in the title field clears the voice-fill English and Hindi titles', (tester) async {
      _bigSurface(tester);
      LocaleController.setLanguage('ar');
      final draft = ManagedPropertyModel.fromMap(_propertyMap()).toDraft()..photoUrls = ['a', 'b', 'c'];
      expect(draft.titleEn, 'Voice EN');
      expect(draft.titleHi, 'Voice HI');
      await tester.pumpWidget(_app('ar', FastOnboardingScreen(
        initialDraft: draft,
        existingPropertyId: 'p1',
        publicTextFilteredLoader: (_) async => null,
      )));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      await tester.enterText(find.widgetWithText(TextFormField, 'QA عنوان'), 'QA Typed Title');
      await tester.pump();
      expect(draft.titleAr, 'QA Typed Title');
      expect(draft.titleEn, isEmpty);
      expect(draft.titleHi, isEmpty);
    });
  });
}