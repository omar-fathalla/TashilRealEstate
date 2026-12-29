import 'dart:typed_data';

import 'file_export_share.dart' if (dart.library.js_interop) 'file_export_web.dart' as platform;

enum FileExportResult {
  /// The browser saved the file.
  downloaded,

  /// The device's share sheet was shown; the user chose what to do with the file, or closed it.
  shared,

  failed,
}

/// Hands a generated file to the user (TAQ-543): a download on web, the share sheet elsewhere.
class FileExport {
  FileExport._();

  /// Replaceable in tests.
  static Future<FileExportResult> Function(Uint8List bytes, {required String name, required String mimeType}) save =
      _save;

  static Future<FileExportResult> _save(Uint8List bytes, {required String name, required String mimeType}) async {
    try {
      return await platform.exportFile(bytes, name: name, mimeType: mimeType);
    } catch (_) {
      return FileExportResult.failed;
    }
  }
}
