import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';

import 'file_export.dart';

Future<FileExportResult> exportFile(Uint8List bytes, {required String name, required String mimeType}) async {
  await SharePlus.instance.share(ShareParams(
    files: [XFile.fromData(bytes, mimeType: mimeType, name: name)],
    fileNameOverrides: [name],
  ));
  return FileExportResult.shared;
}
