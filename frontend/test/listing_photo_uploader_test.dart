import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/services/media/listing_photo_uploader.dart';

void main() {
  group('TAQ-283 ListingPhotoUploader', () {
    test('only device file paths count as local photos', () {
      expect(ListingPhotoUploader.isLocalFile('/data/user/0/com.tashil.aqar.dev/cache/a.jpg'), isTrue);
      expect(ListingPhotoUploader.isLocalFile('file:///data/user/0/x/cache/b.png'), isTrue);
      expect(ListingPhotoUploader.isLocalFile('https://firebasestorage.googleapis.com/v0/b/x/o/y?alt=media'), isFalse);
      expect(ListingPhotoUploader.isLocalFile('assets/images/properties/prop_eg_1_1.jpg'), isFalse);
      expect(ListingPhotoUploader.isLocalFile('prop_eg_1_1.jpg'), isFalse);
      expect(ListingPhotoUploader.isLocalFile(''), isFalse);
    });

    test('content type follows the file extension', () {
      expect(ListingPhotoUploader.contentTypeFor('/a/b.PNG'), 'image/png');
      expect(ListingPhotoUploader.contentTypeFor('/a/b.webp'), 'image/webp');
      expect(ListingPhotoUploader.contentTypeFor('/a/b.jpg'), 'image/jpeg');
      expect(ListingPhotoUploader.contentTypeFor('/a/b'), 'image/jpeg');
    });

    test('refs that are not local files are returned unchanged without touching Storage', () async {
      final refs = ['https://example.com/a.jpg', 'assets/images/properties/prop_eg_1_1.jpg'];
      final out = await ListingPhotoUploader().uploadLocal(ownerId: 'o', propertyId: 'p', refs: refs);
      expect(out, refs);
    });
  });
}
