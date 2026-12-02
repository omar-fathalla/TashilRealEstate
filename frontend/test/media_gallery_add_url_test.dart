// TAQ-246: adding a photo by URL left the dialog open and broke the page.
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tashil_real_estate/core/design_system/cards/tashil_cards.dart';
import 'package:tashil_real_estate/core/design_system/dialogs/tashil_dialogs.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/features/fast_onboarding/fast_onboarding_screen.dart';
import 'package:tashil_real_estate/features/fast_onboarding/widgets/property_media_gallery_uploader.dart';

const _unsplash =
    'https://images.unsplash.com/photo-1512917774080-9991f1c4c750?auto=format&fit=crop&w=1000&q=80';

class _Probe extends StatefulWidget {
  const _Probe();
  static int mounts = 0;
  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  void initState() {
    super.initState();
    _Probe.mounts++;
  }

  @override
  Widget build(BuildContext context) => const ColoredBox(color: Colors.transparent);
}

class _Host extends StatefulWidget {
  const _Host();
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  List<String> urls = [];
  @override
  Widget build(BuildContext context) => Scaffold(
        body: SingleChildScrollView(
          child: PropertyMediaGalleryUploader(
            photoUrls: urls,
            onPhotosChanged: (u) => setState(() => urls = u),
          ),
        ),
      );
}

Widget _app({Widget home = const _Host()}) => MaterialApp.router(
      locale: const Locale('en'),
      supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: GoRouter(routes: [
        GoRoute(path: '/', builder: (_, __) => home),
      ]),
    );

void main() {
  setUp(() => LocaleController.setLanguage('en'));

  testWidgets('add by URL closes the dialog and adds the photo', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final semantics = tester.ensureSemantics();

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.add_link_rounded).first);
    await tester.pumpAndSettle();
    expect(find.byType(TashilAlertDialog), findsOneWidget);

    await tester.enterText(find.byType(TextField), _unsplash);
    await tester.tap(find.text('Add'));
    // The cover badge shimmers forever, so pump frames instead of settling.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(tester.takeException(), isNull);
    expect(find.byType(TashilAlertDialog), findsNothing);
    final host = tester.state<_HostState>(find.byType(_Host));
    expect(host.urls, [_unsplash]);
    semantics.dispose();
  });

  testWidgets('add by URL on the real fast onboarding screen', (tester) async {
    tester.view.physicalSize = const Size(1366, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final semantics = tester.ensureSemantics();

    await tester.pumpWidget(_app(home: const FastOnboardingScreen()));
    await tester.pumpAndSettle();

    final addBtn = find.byIcon(Icons.add_link_rounded).first;
    await tester.scrollUntilVisible(addBtn, 300, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(addBtn);
    await tester.pumpAndSettle();
    expect(find.byType(TashilAlertDialog), findsOneWidget);

    await tester.enterText(find.descendant(of: find.byType(TashilAlertDialog), matching: find.byType(TextField)), _unsplash);
    await tester.tap(find.descendant(of: find.byType(TashilAlertDialog), matching: find.text('Add')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(tester.takeException(), isNull);
    expect(find.byType(TashilAlertDialog), findsNothing);
    expect(find.byType(PropertyMediaGalleryUploader), findsOneWidget);
    final uploader = tester.widget<PropertyMediaGalleryUploader>(find.byType(PropertyMediaGalleryUploader));
    expect(uploader.photoUrls, [_unsplash]);
    semantics.dispose();
  });

  // In the browser the "Add Image URL" button has keyboard/semantics focus
  // when it is activated. Opening the dialog moves focus out of the outlined
  // section card, which used to rebuild the card with a different tree and
  // recreate the uploader underneath the open dialog.
  testWidgets('add by URL when the button had focus (real screen)', (tester) async {
    tester.view.physicalSize = const Size(1366, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final semantics = tester.ensureSemantics();

    await tester.pumpWidget(_app(home: const FastOnboardingScreen()));
    await tester.pumpAndSettle();
    final addBtn = find.byIcon(Icons.add_link_rounded).first;
    await tester.scrollUntilVisible(addBtn, 300, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();

    Focus.of(tester.element(addBtn)).requestFocus();
    await tester.pumpAndSettle();
    final uploaderState = tester.state(find.byType(PropertyMediaGalleryUploader));

    await tester.tap(addBtn);
    await tester.pumpAndSettle();
    expect(find.byType(TashilAlertDialog), findsOneWidget);
    expect(tester.state(find.byType(PropertyMediaGalleryUploader)), same(uploaderState),
        reason: 'the uploader must not be recreated while its dialog is open');

    await tester.enterText(find.descendant(of: find.byType(TashilAlertDialog), matching: find.byType(TextField)), _unsplash);
    await tester.tap(find.descendant(of: find.byType(TashilAlertDialog), matching: find.text('Add')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(tester.takeException(), isNull);
    expect(find.byType(TashilAlertDialog), findsNothing);
    final uploader = tester.widget<PropertyMediaGalleryUploader>(find.byType(PropertyMediaGalleryUploader));
    expect(uploader.photoUrls, [_unsplash]);
    semantics.dispose();
  });

  testWidgets('focus moving in and out of an outlined card keeps its stateful children', (tester) async {
    _Probe.mounts = 0;
    final inside = FocusNode();
    final outside = FocusNode();
    addTearDown(inside.dispose);
    addTearDown(outside.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            TashilCard.outlined(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  const SizedBox(width: 200, height: 40, child: _Probe()),
                  TextButton(focusNode: inside, onPressed: () {}, child: const Text('inside')),
                ],
              ),
            ),
            TextButton(focusNode: outside, onPressed: () {}, child: const Text('outside')),
          ],
        ),
      ),
    ));
    expect(_Probe.mounts, 1);
    inside.requestFocus();
    await tester.pumpAndSettle();
    expect(_Probe.mounts, 1, reason: 'focus entering the card must not recreate its children');
    outside.requestFocus();
    await tester.pumpAndSettle();
    expect(_Probe.mounts, 1, reason: 'focus leaving the card must not recreate its children');
  });

  testWidgets('hovering an outlined card keeps its stateful children', (tester) async {
    _Probe.mounts = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: TashilCard.outlined(
            onTap: () {},
            padding: const EdgeInsets.all(16),
            child: const SizedBox(width: 200, height: 100, child: _Probe()),
          ),
        ),
      ),
    ));
    expect(_Probe.mounts, 1);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(1, 1));
    addTearDown(mouse.removePointer);
    await tester.pump();
    await mouse.moveTo(tester.getCenter(find.byType(_Probe)));
    await tester.pumpAndSettle();
    expect(_Probe.mounts, 1, reason: 'hover in must not recreate the child');
    await mouse.moveTo(const Offset(1, 1));
    await tester.pumpAndSettle();
    expect(_Probe.mounts, 1, reason: 'hover out must not recreate the child');
  });

  test('addPhotoUrl skips empty, duplicate and over-limit URLs', () {
    expect(addPhotoUrl(const [], '  ', maxPhotos: 10), isNull);
    expect(addPhotoUrl(const ['a'], 'a', maxPhotos: 10), isNull);
    expect(addPhotoUrl(const ['a', 'b'], 'c', maxPhotos: 2), isNull);
    expect(addPhotoUrl(const ['a'], ' b ', maxPhotos: 10), ['a', 'b']);
  });
}
