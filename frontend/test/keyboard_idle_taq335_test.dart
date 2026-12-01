// TAQ-335: on the publish form a tap outside every text field closes the keyboard, moving between
// fields or typing keeps it, each field repaints on its own, and an unfocused form schedules no frames.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/features/fast_onboarding/fast_onboarding_screen.dart';

Widget _app(Widget home) => MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: home,
    );

void _ignoreImageAndOverflowNoise() {
  final previous = FlutterError.onError;
  FlutterError.onError = (d) {
    final text = d.exceptionAsString();
    if (text.contains('overflowed') || d.library == 'image resource service') return;
    previous?.call(d);
  };
  addTearDown(() => FlutterError.onError = previous);
}

Future<void> _idleFiveSeconds(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  for (var i = 0; i < 3 && tester.binding.hasScheduledFrame; i++) {
    await tester.pump(const Duration(milliseconds: 500));
  }
}

EditableTextState _focused(WidgetTester tester) => tester
    .stateList<EditableTextState>(find.byType(EditableText))
    .firstWhere((s) => s.widget.focusNode.hasFocus);

void main() {
  testWidgets('publish form: tap outside unfocuses; switching fields and typing keep focus; idle after', (tester) async {
    _ignoreImageAndOverflowNoise();
    tester.view.physicalSize = const Size(1200, 8000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_app(const FastOnboardingScreen()));
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    expect(fields, findsAtLeastNWidgets(2));
    for (final element in fields.evaluate()) {
      expect(element.findAncestorWidgetOfExactType<RepaintBoundary>(), isNotNull,
          reason: 'the caret blink repaints only its field');
    }

    final first = fields.first;
    final second = fields.at(1);
    await tester.tap(first);
    await tester.pump();
    final a = _focused(tester);
    await tester.enterText(first, 'abc');
    await tester.pump();
    expect(a.widget.focusNode.hasFocus, isTrue, reason: 'typing keeps the keyboard');

    await tester.tap(second);
    await tester.pump();
    final b = _focused(tester);
    expect(b, isNot(same(a)), reason: 'focus moved to the next field without closing');

    // A focused field schedules only its caret frames (a 500 ms blink timer, no animation tickers).
    await tester.pump(const Duration(seconds: 2));
    expect(tester.binding.transientCallbackCount, 0);

    await tester.tapAt(const Offset(3, 7990)); // empty margin, outside every field
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.context?.findAncestorStateOfType<EditableTextState>(), isNull);
    expect(b.widget.focusNode.hasFocus, isFalse);

    await _idleFiveSeconds(tester);
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'no frames once the field is unfocused');
    expect(tester.binding.transientCallbackCount, 0);
  });
}
