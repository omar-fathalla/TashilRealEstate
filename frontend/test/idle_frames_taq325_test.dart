// TAQ-325: after an offline save the idle publish form kept drawing frames (an endless shimmer on
// the cover badge), using most of an emulator's CPU. Idle screens must stop scheduling frames.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/features/fast_onboarding/fast_onboarding_screen.dart';
import 'package:tashil_real_estate/features/fast_onboarding/widgets/property_media_gallery_uploader.dart';

const _photos = [
  'assets/images/properties/prop_eg_1_1.jpg',
  'assets/images/properties/prop_eg_2_1.jpg',
  'assets/images/properties/prop_eg_3_1.jpg',
  'assets/images/properties/prop_eg_4_1.jpg',
  'assets/images/properties/prop_eg_5_1.jpg',
];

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

// Idle for 5 s. Photos decode asynchronously, so their last frames are let through (at most
// three short pumps); after that nothing may still be scheduling frames.
Future<void> _idleFiveSeconds(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  for (var i = 0; i < 3 && tester.binding.hasScheduledFrame; i++) {
    await tester.pump(const Duration(milliseconds: 500));
  }
}

void main() {
  testWidgets('gallery with 5 photos: no frame is scheduled after 5 s idle; static cover badge', (tester) async {
    _ignoreImageAndOverflowNoise();
    tester.view.physicalSize = const Size(1000, 900);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_app(Scaffold(
      body: SingleChildScrollView(
        child: PropertyMediaGalleryUploader(photoUrls: List.of(_photos), onPhotosChanged: (_) {}),
      ),
    )));
    await _idleFiveSeconds(tester);
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'an idle gallery must not keep animating');
    expect(tester.binding.transientCallbackCount, 0);

    final loc = AppLocalizations.of(tester.element(find.byType(PropertyMediaGalleryUploader)));
    expect(find.text(loc.tr('coverPhotoBadge')), findsOneWidget, reason: 'the badge still shows which photo is the cover');
    expect(find.byIcon(Icons.star_rounded), findsOneWidget);

    for (var i = 0; i < 3; i++) {
      final tile = find.byKey(ValueKey('galleryTile$i'));
      expect(tile, findsOneWidget);
      expect(tester.widget(tile), isA<RepaintBoundary>());
    }
    final image = tester.widgetList<Image>(find.byType(Image)).first.image;
    expect(image, isA<ResizeImage>());
    expect((image as ResizeImage).width, 340, reason: '170 px tile x 2.0 device pixel ratio');
    expect(image.height, isNull, reason: 'aspect ratio kept');
  });

  test('thumbnails decode at tile size', () {
    expect(PropertyMediaGalleryUploader.thumbnailDecodeWidth('https://x/p.jpg', 1.0), 170);
    expect(PropertyMediaGalleryUploader.thumbnailDecodeWidth('/data/user/0/app/cache/p.jpg', 3.0), 510);
  });

  testWidgets('publish form with 5 photos: no frame is scheduled after 5 s idle', (tester) async {
    _ignoreImageAndOverflowNoise();
    tester.view.physicalSize = const Size(1200, 8000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_app(const FastOnboardingScreen()));
    await tester.pumpAndSettle();
    final gallery = find.byType(PropertyMediaGalleryUploader);
    expect(gallery, findsOneWidget);
    tester.widget<PropertyMediaGalleryUploader>(gallery).onPhotosChanged(List.of(_photos));
    await tester.pump();
    expect(find.byKey(const ValueKey('galleryTile4')), findsOneWidget);
    await _idleFiveSeconds(tester);
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'an idle form must not keep animating');
    expect(tester.binding.transientCallbackCount, 0);
  });
}
