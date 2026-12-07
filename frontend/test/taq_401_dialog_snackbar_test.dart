import 'package:flutter/material.dart';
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
}
