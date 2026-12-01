import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';

import 'local_file_stub.dart' if (dart.library.io) 'local_file_io.dart';

/// TAQ-283: the mobile picker returns paths to files on the device. Those paths mean nothing on
/// another device and the marketplace sync drops them, so a listing published with them had no
/// photos anywhere. Before they can be shown to anyone they are uploaded to
/// public/listings/{ownerUid}/{propertyId}/ (see storage.rules) and replaced by download URLs.
class ListingPhotoUploader {
  ListingPhotoUploader({FirebaseStorage? storage, @visibleForTesting this.uploadOverride}) : _storage = storage;

  final FirebaseStorage? _storage;

  /// Test seam: replaces the Storage upload of one local file (returns the new ref).
  final Future<String> Function(String ref, int index)? uploadOverride;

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

  /// TAQ-293: the Storage file name of a photo inside its listing folder. It comes from the photo's
  /// bytes, not its position, so the same photo always maps to the same file (a
  /// retry or a second save overwrites it) and reordering or replacing photos never overwrites a
  /// different photo.
  static String objectName(List<int> bytes, String contentType) {
    // Two 32-bit FNV-1a passes with different seeds plus the length (no 64-bit literals, so the
    // web build compiles; only device files are ever hashed).
    var h1 = 0x811c9dc5;
    var h2 = 0x050c5d1f;
    for (final b in bytes) {
      h1 = ((h1 ^ (b & 0xff)) * 0x01000193) & 0xffffffff;
      h2 = ((h2 ^ (b & 0xff)) * 0x01000193) & 0xffffffff;
    }
    String hex(int v) => v.toRadixString(16).padLeft(8, '0');
    return 'photo_${hex(h1)}${hex(h2)}_${bytes.length.toRadixString(16)}.${_extensionFor(contentType)}';
  }

  /// TAQ-292: how many photos are uploaded at the same time.
  static const int maxParallel = 3;

  /// TAQ-292: (done, total) while photos are uploading, null otherwise. Publish buttons show it.
  static final ValueNotifier<(int, int)?> progress = ValueNotifier<(int, int)?>(null);

  /// Returns [refs] with each local file replaced by its download URL. A file that cannot be read
  /// or uploaded keeps its original ref, so nothing the owner picked is silently dropped; callers
  /// treat a remaining local ref as a failed upload. Up to [maxParallel] uploads run at once and
  /// the order of [refs] is kept.
  Future<List<String>> uploadLocal({
    required String ownerId,
    required String propertyId,
    required List<String> refs,
  }) async {
    final out = List<String>.of(refs);
    final local = [for (var i = 0; i < refs.length; i++) if (isLocalFile(refs[i])) i];
    if (local.isEmpty) return out;
    final watch = Stopwatch()..start();
    var next = 0;
    var done = 0;
    progress.value = (0, local.length);
    Future<void> worker() async {
      while (next < local.length) {
        final i = local[next++];
        out[i] = uploadOverride != null
            ? await uploadOverride!(refs[i], i)
            : await _uploadOne(ownerId, propertyId, refs[i]);
        done++;
        progress.value = (done, local.length);
      }
    }

    try {
      final workers = local.length < maxParallel ? local.length : maxParallel;
      await Future.wait(List.generate(workers, (_) => worker()));
    } finally {
      progress.value = null;
    }
    debugPrint('[TAQ-292] uploaded ${local.length} photos in ${watch.elapsedMilliseconds} ms');
    return out;
  }

  Future<String> _uploadOne(String ownerId, String propertyId, String ref) async {
    try {
      final bytes = await readLocalFile(ref.trim());
      if (bytes == null) return ref;
      final type = contentTypeFor(ref);
      final object = (_storage ?? FirebaseStorage.instance)
          .ref('public/listings/$ownerId/$propertyId/${objectName(bytes, type)}');
      await object.putData(Uint8List.fromList(bytes), SettableMetadata(contentType: type));
      return await object.getDownloadURL();
    } catch (e) {
      debugPrint('[ListingPhotoUploader] upload failed: $e');
      return ref;
    }
  }
}

/// TAQ-292: some photos did not upload. The listing stays hidden (isPublished false) until a
/// later save uploads them all.
class ListingPhotoUploadException implements Exception {
  const ListingPhotoUploadException({required this.failed, required this.total});

  final int failed;
  final int total;

  @override
  String toString() => 'ListingPhotoUploadException($failed of $total photos failed)';
}
