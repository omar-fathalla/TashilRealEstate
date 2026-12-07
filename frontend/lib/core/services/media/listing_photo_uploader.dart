import 'dart:async';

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
    if (uploadOverride == null) _limitStorageRetries();
    var next = 0;
    var done = 0;
    // TAQ-294: after the first failed photo the rest are not started; the save fails fast and the
    // listing stays hidden.
    var failed = false;
    progress.value = (0, local.length);
    Future<void> worker() async {
      while (next < local.length && !failed) {
        final i = local[next++];
        out[i] = uploadOverride != null
            ? await uploadOverride!(refs[i], i)
            : await _uploadOne(ownerId, propertyId, refs[i]);
        if (isLocalFile(out[i])) failed = true;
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
    final uploadedCount = local.where((i) => !isLocalFile(out[i])).length;
    debugPrint('[TAQ-292] $uploadedCount of ${local.length} photos uploaded in ${watch.elapsedMilliseconds} ms');
    return out;
  }

  /// TAQ-294: Storage retries a dropped upload for 10 minutes by default; the owner should hear
  /// about it within seconds. TAQ-392: 15 s (it was 30 s). A cancelled upload only ends when its
  /// current retry budget runs out, so with 30 s the error came about 36 s after the cut, not 20 s.
  static const Duration storageRetryLimit = Duration(seconds: 15);

  /// TAQ-294: an upload whose byte count has not moved for this long is cancelled. It measures
  /// progress, not total time, so a slow but healthy upload keeps going.
  static Duration stallTimeout = const Duration(seconds: 20);

  void _limitStorageRetries() {
    try {
      final storage = _storage ?? FirebaseStorage.instance;
      storage.setMaxUploadRetryTime(storageRetryLimit);
      storage.setMaxOperationRetryTime(storageRetryLimit);
    } catch (e) {
      debugPrint('[ListingPhotoUploader] retry limit not set: $e');
    }
  }

  Future<String> _uploadOne(String ownerId, String propertyId, String ref) async {
    final watch = Stopwatch()..start();
    StallWatchdog? dog;
    try {
      final bytes = await readLocalFile(ref.trim());
      if (bytes == null) return ref;
      final type = contentTypeFor(ref);
      final object = (_storage ?? FirebaseStorage.instance)
          .ref('public/listings/$ownerId/$propertyId/${objectName(bytes, type)}');
      final task = object.putData(Uint8List.fromList(bytes), SettableMetadata(contentType: type));
      // TAQ-405: when the watchdog fires the photo is given up at once. The cancelled task can take
      // several more seconds to end (it was 28.8 s after the cut, not about 20 s).
      final stalled = Completer<void>();
      dog = StallWatchdog(stallTimeout, onStall: () {
        debugPrint('[TAQ-294] upload stalled for ${stallTimeout.inSeconds} s; cancelling');
        unawaited(task.cancel().then((_) {}, onError: (_) {}));
        if (!stalled.isCompleted) stalled.complete();
      });
      final sub = task.snapshotEvents.listen((s) => dog?.progress(s.bytesTransferred), onError: (_) {});
      final uploaded = await finishedBeforeStall(task, stalled.future).whenComplete(() => sub.cancel());
      dog.stop();
      if (!uploaded) {
        debugPrint('[ListingPhotoUploader] photo not uploaded after ${watch.elapsedMilliseconds} ms');
        return ref;
      }
      final url = await object.getDownloadURL().timeout(storageRetryLimit);
      // Sizes only (no names or paths): what QA reads to judge the compression.
      debugPrint('[TAQ-294] photo uploaded ${bytes.length} bytes in ${watch.elapsedMilliseconds} ms');
      return url;
    } catch (e) {
      debugPrint('[ListingPhotoUploader] upload failed after ${watch.elapsedMilliseconds} ms: $e');
      return ref;
    } finally {
      dog?.stop();
    }
  }
}

/// TAQ-405: true when [task] completes normally before [stalled] completes; false when it fails
/// or the stall comes first. A later error of [task] is swallowed (nobody awaits it any more).
Future<bool> finishedBeforeStall(Future<Object?> task, Future<void> stalled) {
  final done = task.then<bool>((_) => true, onError: (_) => false);
  return Future.any<bool>([done, stalled.then<bool>((_) => false)]);
}

/// TAQ-294: calls [onStall] once when [progress] has not reported new bytes for [timeout].
class StallWatchdog {
  StallWatchdog(this.timeout, {required this.onStall}) {
    _timer = Timer(timeout, _fire);
  }

  final Duration timeout;
  final void Function() onStall;
  Timer? _timer;
  int _bytes = -1;
  bool _stopped = false;

  void progress(int bytes) {
    if (_stopped || bytes <= _bytes) return;
    _bytes = bytes;
    _timer?.cancel();
    _timer = Timer(timeout, _fire);
  }

  void _fire() {
    if (_stopped) return;
    _stopped = true;
    onStall();
  }

  void stop() {
    _stopped = true;
    _timer?.cancel();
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

/// TAQ-299: a listing write did not reach the server in time (device offline). The write stays
/// queued in Firestore and syncs later; the listing stays hidden until a later save succeeds.
class ListingSaveOfflineException implements Exception {
  const ListingSaveOfflineException();

  @override
  String toString() => 'ListingSaveOfflineException(no connection)';
}

/// TAQ-299: listing writes that never leave the owner waiting on a lost connection. A Firestore
/// write future completes only when the server acknowledges it, so offline it would wait until
/// the network returns.
class OfflineSafeListingWrites {
  OfflineSafeListingWrites._();

  /// How long a pre-upload write may wait for the server before the owner is told.
  static Duration offlineTimeout = const Duration(seconds: 20);

  /// Waits for [write] up to [offlineTimeout]. On timeout the write stays queued and, unless the
  /// listing was already public before this save, [hide] queues isPublished false after it, so
  /// the queued write landing after reconnect never makes the listing visible.
  static Future<void> writeOrHide({
    required Future<void> write,
    required bool wasPublic,
    required Future<void> Function() hide,
  }) async {
    try {
      await write.timeout(offlineTimeout);
    } on TimeoutException {
      unawaited(write.then((_) {}, onError: (Object e) => debugPrint('[TAQ-299] queued write failed: $e')));
      if (!wasPublic) {
        unawaited(hide().then((_) {}, onError: (Object e) => debugPrint('[TAQ-299] queued hide failed: $e')));
      }
      debugPrint('[TAQ-299] listing write offline; queued, listing kept hidden=${!wasPublic}');
      throw const ListingSaveOfflineException();
    }
  }

  /// After the photo uploads: [data] is the photo update. When any photo failed it is queued
  /// without waiting (it never sets isPublished) and [ListingPhotoUploadException] is thrown at
  /// once; when all uploaded the update is awaited up to [offlineTimeout] (TAQ-397).
  static Future<void> finishPhotos({
    required Future<void> Function(Map<String, dynamic> data) update,
    required List<String> uploaded,
    required int total,
    required bool publish,
    required Object serverTimestamp,
  }) async {
    final failed = uploaded.where(ListingPhotoUploader.isLocalFile).length;
    final data = <String, dynamic>{
      'imageUrls': uploaded,
      'image': uploaded.first,
      if (failed == 0) 'isPublished': publish,
      'updated_at': serverTimestamp,
    };
    if (failed > 0) {
      unawaited(update(data).then((_) {}, onError: (Object e) => debugPrint('[TAQ-299] queued photo update failed: $e')));
      throw ListingPhotoUploadException(failed: failed, total: total);
    }
    // TAQ-397: the connection can drop between the last upload and this write. The write then stays
    // queued (it publishes by itself after reconnect) and the owner is told within the offline
    // timeout, instead of the button spinning until the network returns.
    final write = update(data);
    try {
      await write.timeout(offlineTimeout);
    } on TimeoutException {
      unawaited(write.then((_) {}, onError: (Object e) => debugPrint('[TAQ-397] queued photo update failed: $e')));
      debugPrint('[TAQ-397] final publish write offline; queued');
      throw const ListingSaveOfflineException();
    }
  }
}
