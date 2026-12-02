import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/services/media/listing_photo_uploader.dart';

void main() {
  group('TAQ-293 one upload per photo', () {
    test('an edit replacing 1 of 3 photos uploads exactly 1 file and drops the replaced one', () async {
      var uploads = 0;
      final uploader = ListingPhotoUploader(uploadOverride: (ref, i) async {
        uploads++;
        return 'https://firebasestorage.googleapis.com/o/new.jpg';
      });
      // Photo 2 of 3 was replaced: the form now holds two stored URLs and one new device file.
      final refs = ['https://firebasestorage.googleapis.com/o/a.jpg', '/data/user/0/app/cache/new.jpg', 'https://firebasestorage.googleapis.com/o/c.jpg'];
      final out = await uploader.uploadLocal(ownerId: 'o', propertyId: 'p', refs: refs);
      expect(uploads, 1);
      expect(out, ['https://firebasestorage.googleapis.com/o/a.jpg', 'https://firebasestorage.googleapis.com/o/new.jpg', 'https://firebasestorage.googleapis.com/o/c.jpg']);
      expect(out.where((r) => r.contains('/b.jpg')), isEmpty);
    });

    test('file names come from the photo bytes, not its position', () {
      final a = [1, 2, 3, 4, 5];
      final b = [5, 4, 3, 2, 1];
      expect(ListingPhotoUploader.objectName(a, 'image/jpeg'), ListingPhotoUploader.objectName(List.of(a), 'image/jpeg'));
      expect(ListingPhotoUploader.objectName(a, 'image/jpeg'), isNot(ListingPhotoUploader.objectName(b, 'image/jpeg')));
      expect(ListingPhotoUploader.objectName(a, 'image/png'), endsWith('.png'));
      expect(ListingPhotoUploader.objectName(a, 'image/jpeg'), matches(RegExp(r'^photo_[0-9a-f]{16}_5\.jpg$')));
    });

    test('the publish form saves once: the local list update does not save again', () {
      // Guard for the double save: both publish forms pass persist: false after their own save.
      for (final path in ['lib/features/fast_onboarding/fast_onboarding_screen.dart', 'lib/features/fast_onboarding/widgets/fast_property_onboarding_dialog.dart']) {
        final src = File(path).readAsStringSync();
        expect('saveOwnerProperty('.allMatches(src).length, 1, reason: path);
        expect(RegExp(r'PropertyLifecycleService\(\)\.(add|update)Property\(savedProp, persist: false\)').allMatches(src).length, 2, reason: path);
      }
    });
  });
}

