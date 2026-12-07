import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/services/media/listing_photo_uploader.dart';

void main() {
  group('TAQ-294 offline publish fails fast', () {
    test('a stalled upload is cancelled after the no-progress timeout', () async {
      var stalled = 0;
      final dog = StallWatchdog(const Duration(milliseconds: 60), onStall: () => stalled++);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(stalled, 1);
      dog.stop();
    });

    test('a slow upload that keeps moving is never cancelled', () async {
      var stalled = 0;
      final dog = StallWatchdog(const Duration(milliseconds: 80), onStall: () => stalled++);
      for (var b = 1; b <= 6; b++) {
        await Future<void>.delayed(const Duration(milliseconds: 40));
        dog.progress(b * 1000);
      }
      expect(stalled, 0);
      dog.stop();
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(stalled, 0);
    });

    test('after the first failed photo no new uploads start and progress resets', () async {
      var started = 0;
      final uploader = ListingPhotoUploader(uploadOverride: (ref, i) async {
        started++;
        await Future<void>.delayed(const Duration(milliseconds: 5));
        return ref; // offline: every photo fails
      });
      final refs = [for (var i = 0; i < 10; i++) '/data/user/0/app/cache/p$i.jpg'];
      final out = await uploader.uploadLocal(ownerId: 'o', propertyId: 'p', refs: refs);
      expect(started, ListingPhotoUploader.maxParallel);
      expect(out, refs);
      expect(ListingPhotoUploader.progress.value, isNull);
    });

    test('Storage retries are capped well below the 10-minute default', () {
      expect(ListingPhotoUploader.storageRetryLimit, const Duration(seconds: 15), reason: 'TAQ-392');
      expect(ListingPhotoUploader.stallTimeout, const Duration(seconds: 20));
    });
  });
}
