import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/services/media/listing_photo_uploader.dart';
import 'package:tashil_real_estate/core/utils/property_ids.dart';

/// A listing doc whose writes are queued while offline and applied in order on reconnect, like
/// Firestore's local write queue.
class _QueuedDoc {
  final Map<String, dynamic> server = {};
  final List<(Map<String, dynamic>, Completer<void>)> queue = [];
  int docsCreated = 0;

  Future<void> write(Map<String, dynamic> data) {
    final c = Completer<void>();
    queue.add((data, c));
    return c.future;
  }

  void reconnect() {
    for (final (data, c) in queue) {
      if (server.isEmpty) docsCreated++;
      server.addAll(data);
      c.complete();
    }
    queue.clear();
  }
}

void main() {
  group('TAQ-299 offline publish', () {
    setUp(() => OfflineSafeListingWrites.offlineTimeout = const Duration(milliseconds: 200));

    test('failed uploads: error at once, and reconnecting without Publish keeps the listing hidden', () async {
      final doc = _QueuedDoc();
      // The pre-upload save already happened online: hidden while photos are on the device.
      doc.server.addAll({'id': 'p', 'isPublished': false});
      doc.docsCreated = 1;
      final watch = Stopwatch()..start();
      await expectLater(
        OfflineSafeListingWrites.finishPhotos(
          update: doc.write,
          uploaded: ['https://x/a.jpg', '/data/user/0/app/cache/b.jpg'],
          total: 2,
          publish: true,
          serverTimestamp: 't',
        ),
        throwsA(isA<ListingPhotoUploadException>()),
      );
      expect(watch.elapsedMilliseconds, lessThan(1000));
      doc.reconnect();
      expect(doc.server['isPublished'], false);
      expect(doc.docsCreated, 1);
    });

    test('offline before Publish: offline error after the timeout; reconnecting keeps a new listing hidden', () async {
      final doc = _QueuedDoc();
      final propWrite = doc.write({'id': 'p', 'isPublished': true});
      await expectLater(
        OfflineSafeListingWrites.writeOrHide(
          write: propWrite,
          wasPublic: false,
          hide: () => doc.write({'isPublished': false}),
        ),
        throwsA(isA<ListingSaveOfflineException>()),
      );
      doc.reconnect();
      expect(doc.server['isPublished'], false);
      expect(doc.docsCreated, 1);
    });

    test('offline edit of an already public listing does not hide it', () async {
      final doc = _QueuedDoc()..server.addAll({'id': 'p', 'isPublished': true});
      var hidden = false;
      await expectLater(
        OfflineSafeListingWrites.writeOrHide(
          write: doc.write({'price': 1}),
          wasPublic: true,
          hide: () async => hidden = true,
        ),
        throwsA(isA<ListingSaveOfflineException>()),
      );
      doc.reconnect();
      expect(hidden, false);
      expect(doc.server['isPublished'], true);
    });

    test('online: all photos uploaded publishes as asked', () async {
      final applied = <String, dynamic>{};
      await OfflineSafeListingWrites.finishPhotos(
        update: (d) async => applied.addAll(d),
        uploaded: ['https://x/a.jpg'],
        total: 1,
        publish: true,
        serverTimestamp: 't',
      );
      expect(applied['isPublished'], true);
    });

    test('TAQ-397: the connection drops after the uploads: the final write times out with the offline error and stays queued', () async {
      final never = Completer<void>();
      final applied = <String, dynamic>{};
      await expectLater(
        OfflineSafeListingWrites.finishPhotos(
          update: (d) {
            applied.addAll(d);
            return never.future;
          },
          uploaded: ['https://x/a.jpg'],
          total: 1,
          publish: true,
          serverTimestamp: 't',
        ),
        throwsA(isA<ListingSaveOfflineException>()),
      );
      expect(applied['isPublished'], true, reason: 'the write is queued and publishes after reconnect');
      never.complete();
    });

    test('the offline error has its own message and the publish forms show it in the banner', () {
      expect(propertySaveErrorKey(const ListingSaveOfflineException(), creating: true), 'listingSaveOfflineError');
      for (final path in ['lib/features/fast_onboarding/fast_onboarding_screen.dart', 'lib/features/fast_onboarding/widgets/fast_property_onboarding_dialog.dart']) {
        expect(File(path).readAsStringSync(), contains('e is ListingSaveOfflineException'), reason: path);
      }
    });
  });
}
