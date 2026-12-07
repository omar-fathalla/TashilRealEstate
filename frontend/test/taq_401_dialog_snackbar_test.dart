import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/features/fast_onboarding/widgets/fast_property_onboarding_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/design_system/snackbars/tashil_snackbars.dart';
import 'package:tashil_real_estate/features/fast_onboarding/widgets/dialog_snackbar_scope.dart';

void main() {
  // TAQ-401: the snackbar of a dialog is drawn inside the dialog, not on the page behind it.
  testWidgets('TAQ-401 a snackbar shown from a dialog scope appears inside the dialog', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => Dialog(
                child: DialogSnackbarScope(
                  child: Builder(
                    builder: (inner) => ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 400, maxHeight: 400),
                      child: Center(
                        child: TextButton(
                          onPressed: () => TashilSnackBar.showSuccess(context: inner, message: 'AI filled the form'),
                          child: const Text('inside'),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('inside'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('AI filled the form'), findsOneWidget);
    expect(find.descendant(of: find.byType(Dialog), matching: find.byType(SnackBar)), findsOneWidget);
  });

  // TAQ-401 (Retest 15 LOW-N): the REAL dialog State shows its snackbars inside the dialog. Its own
  // context sits above the dialog, so before this fix they went to the page behind it.
  testWidgets('TAQ-401 the Add Property dialog shows its validation error inside the dialog', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    LocaleController.setLanguage('ar');
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => FastPropertyOnboardingDialog.show(context),
            child: const Text('Open'),
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(FastPropertyOnboardingDialog), findsOneWidget);

    final loc = AppLocalizations(const Locale('ar'));
    await tester.tap(find.text(loc.tr('publishPropertyDirectBtn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text(loc.tr('mandatoryFieldsErrorMsg')), findsOneWidget);
    expect(find.descendant(of: find.byType(Dialog), matching: find.byType(SnackBar)), findsOneWidget);
    // and none on the page's own messenger (behind the dialog)
    expect(find.byType(SnackBar), findsOneWidget);
  });
}
