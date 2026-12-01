import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';

import 'local_file_stub.dart' if (dart.library.io) 'local_file_io.dart';

/// TAQ-283: the mobile picker returns paths to files on the device. Those paths mean nothing on
/// another device and the marketplace sync drops them, so a listing published with them had no
/// photos anywhere. Before they can be shown to anyone they are uploaded to
/// public/listings/{ownerUid}/{propertyId}/ (see storage.rules) and replaced by download URLs.
class ListingPhotoUploader {
  ListingPhotoUploader({FirebaseStorage? storage}) : _storage = storage;

  final FirebaseStorage? _storage;

  /// True for a path to a file on this device (not a URL, bundled asset, or inline image).
  static bool isLocalFile(String ref) {
    if (kIsWeb) return false;
    final r = ref.trim();
    return r.startsWith('/') || r.startsWith('file://');
  }

  static String contentTypeFor(String ref) {
    final lower = ref.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.gif')) return 'image/gif';
    return 'image/jpeg';
  }

  static String _extensionFor(String contentType) => switch (contentType) {
        'image/png' => 'png',
        'image/webp' => 'webp',
        'image/gif' => 'gif',
        _ => 'jpg',
      };

  /// Returns [refs] with each local file replaced by its download URL. A file that cannot be read
  /// or uploaded keeps its original ref, so nothing the owner picked is silently dropped.
  Future<List<String>> uploadLocal({
    required String ownerId,
    required String propertyId,
    required List<String> refs,
  }) async {
    final out = <String>[];
    final stamp = DateTime.now().millisecondsSinceEpoch;
    for (var i = 0; i < refs.length; i++) {
      final ref = refs[i];
      if (!isLocalFile(ref)) {
        out.add(ref);
        continue;
      }
      try {
        final bytes = await readLocalFile(ref.trim());
        if (bytes == null) {
          out.add(ref);
          continue;
        }
        final type = contentTypeFor(ref);
        final object = (_storage ?? FirebaseStorage.instance)
            .ref('public/listings/$ownerId/$propertyId/photo_${stamp}_$i.${_extensionFor(type)}');
        await object.putData(Uint8List.fromList(bytes), SettableMetadata(contentType: type));
        out.add(await object.getDownloadURL());
      } catch (e) {
        debugPrint('[ListingPhotoUploader] upload failed: $e');
        out.add(ref);
      }
    }
    return out;
  }
}
