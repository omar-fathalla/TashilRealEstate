import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/services/media/listing_photo_uploader.dart';
import 'package:tashil_real_estate/core/utils/property_ids.dart';

void main() {
  group('TAQ-292 publish photos', () {
    test('uploads at most 3 photos at once, keeps order, reports progress', () async {
      var running = 0;
      var peak = 0;
      final seen = <(int, int)?>[];
      void listener() => seen.add(ListingPhotoUploader.progress.value);
      ListingPhotoUploader.progress.addListener(listener);
      final uploader = ListingPhotoUploader(uploadOverride: (ref, i) async {
        running++;
        if (running > peak) peak = running;
        await Future<void>.delayed(Duration(milliseconds: 5 + (i % 3) * 3));
        running--;
        return 'https://firebasestorage.googleapis.com/o/photo_$i.jpg';
      });
      final refs = [for (var i = 0; i < 10; i++) '/data/user/0/app/cache/p$i.jpg'];
      final out = await uploader.uploadLocal(ownerId: 'o', propertyId: 'p', refs: refs);
      ListingPhotoUploader.progress.removeListener(listener);
      expect(peak, ListingPhotoUploader.maxParallel);
      expect(out, [for (var i = 0; i < 10; i++) 'https://firebasestorage.googleapis.com/o/photo_$i.jpg']);
      expect(seen.first, (0, 10));
      expect(seen.contains((10, 10)), isTrue);
      expect(ListingPhotoUploader.progress.value, isNull);
    });

    test('a failed upload keeps the local ref so the save can refuse to publish', () async {
      final uploader = ListingPhotoUploader(uploadOverride: (ref, i) async => i == 1 ? ref : 'https://x/$i.jpg');
      final out = await uploader.uploadLocal(
        ownerId: 'o',
        propertyId: 'p',
        refs: ['/a/0.jpg', '/a/1.jpg', 'https://keep/2.jpg'],
      );
      expect(out, ['https://x/0.jpg', '/a/1.jpg', 'https://keep/2.jpg']);
      expect(out.where(ListingPhotoUploader.isLocalFile).length, 1);
    });

    test('a photo upload failure shows the hidden-until-uploaded retry message', () {
      const e = ListingPhotoUploadException(failed: 1, total: 3);
      expect(propertySaveErrorKey(e, creating: true), 'photoUploadFailedRetry');
      expect(propertySaveErrorKey(e, creating: false), 'photoUploadFailedRetry');
      final ar = AppLocalizations(const Locale('ar'));
      final en = AppLocalizations(const Locale('en'));
      expect(en.tr('photoUploadFailedRetry'), contains('hidden'));
      expect(ar.tr('photoUploadFailedRetry'), contains('مخفياً'));
      expect(en.tr('uploadingPhotosProgress'), 'Uploading photos');
    });
  });
}
