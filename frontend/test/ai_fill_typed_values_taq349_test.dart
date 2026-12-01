import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/features/fast_onboarding/models/property_onboarding_model.dart';
import 'package:tashil_real_estate/features/fast_onboarding/utils/ai_fill_merge.dart';
import 'package:tashil_real_estate/features/fast_onboarding/widgets/voice_property_input_modal.dart';

// TAQ-349: the AI fill never replaces a typed value without the user's OK, and a value already
// in the form is not listed as missing.
// The model's constructor defaults are demo values, so every field a parse would leave empty is
// set to empty here, as the parsers do.
FastPropertyDraft _blank() => FastPropertyDraft(
      city: '',
      district: '',
      monthlyRent: 0,
      securityDeposit: 0,
      areaSqm: 0,
      bedrooms: 0,
      bathrooms: 0,
    );

FastPropertyDraft _ai() => _blank()
  ..monthlyRent = 60000
  ..areaSqm = 150
  ..bedrooms = 3
  ..bathrooms = 2
  ..city = 'القاهرة'
  ..district = 'التجمع الخامس';

void main() {
  test('typed rent 52000 vs AI rent 60000: kept, reported as a conflict, AI value only on OK', () {
    final typed = AiFillFormValues({AiFillField.rent: '52000', AiFillField.area: '150'});
    final draft = _ai();
    final conflicts = mergeTypedValues(draft, typed);
    expect(conflicts.map((c) => c.field), [AiFillField.rent]);
    expect(conflicts.single.typed, '52000');
    expect(conflicts.single.ai, '60000');
    expect(draft.monthlyRent, 52000, reason: 'kept until the user chooses the AI value');
    useAiValues(draft, conflicts);
    expect(draft.monthlyRent, 60000);
  });

  test('same value in other digits or separators is not a conflict; an empty AI value keeps the typed one', () {
    final typed = AiFillFormValues({AiFillField.rent: '٦٠٬٠٠٠', AiFillField.deposit: '10000'});
    final draft = _ai();
    expect(mergeTypedValues(draft, typed), isEmpty);
    expect(draft.securityDeposit, 10000);
    expect(draft.monthlyRent, 60000);
  });

  test('typed text fields (city, title) are not replaced silently', () {
    final typed = AiFillFormValues({AiFillField.city: 'Dubai', AiFillField.titleAr: 'شقتي'});
    final draft = _ai()..titleAr = 'عنوان من الذكاء الاصطناعي';
    final conflicts = mergeTypedValues(draft, typed);
    expect(conflicts.map((c) => c.field).toSet(), {AiFillField.city, AiFillField.titleAr});
    expect(draft.city, 'Dubai');
    expect(draft.titleAr, 'شقتي');
  });

  test('a rent already in the form is not listed as missing in the AI-fill dialog', () {
    final fromText = _blank()
      ..city = 'القاهرة'
      ..district = 'التجمع الخامس'
      ..areaSqm = 150;
    final merged = VoicePropertyInputModal.withFormValues(fromText, const AiFillFormValues({AiFillField.rent: '52000'}));
    expect(merged.monthlyRent, 52000);
    final none = VoicePropertyInputModal.withFormValues(_blank(), const AiFillFormValues({}));
    expect(none.monthlyRent, 0, reason: 'still missing when neither has it');
  });

  for (final lang in ['ar', 'en', 'hi']) {
    testWidgets('$lang: the confirm dialog keeps typed values unless "use AI values" is tapped', (tester) async {
      final conflicts = [const AiFillConflict(AiFillField.rent, '52000', '60000')];
      final answers = <bool>[];
      await tester.pumpWidget(MaterialApp(
        locale: Locale(lang),
        supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => answers.add(await confirmAiValues(context, conflicts)),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      for (final action in ['aiFillKeepMine', 'aiFillUseAi', 'barrier']) {
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('aiFillConflict_rent')), findsOneWidget);
        final row = tester.widget<Text>(find.descendant(of: find.byKey(const ValueKey('aiFillConflict_rent')), matching: find.byType(Text)));
        expect(row.data, contains('52000'));
        expect(row.data, contains('60000'));
        expect(row.data, isNot(contains('aiFill')), reason: 'labels are translated');
        if (action == 'barrier') {
          await tester.tapAt(const Offset(5, 5));
        } else {
          await tester.tap(find.byKey(ValueKey(action)));
        }
        await tester.pumpAndSettle();
      }
      expect(answers, [false, true, false]);
    });
  }
}
