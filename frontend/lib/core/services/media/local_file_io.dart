import 'dart:io';

import 'package:flutter/material.dart';

/// Reads a photo the picker left on the device (TAQ-283).
Future<List<int>?> readLocalFile(String ref) async {
  final file = File(localFilePath(ref));
  if (!await file.exists()) return null;
  return file.readAsBytes();
}

String localFilePath(String ref) => ref.startsWith('file://') ? Uri.parse(ref).toFilePath() : ref;

/// Shows a photo that is still on the device, before it has been uploaded.
Widget? localFileImage(
  String ref, {
  double? width,
  double? height,
  BoxFit fit = BoxFit.cover,
  int? cacheWidth,
  int? cacheHeight,
  required ImageErrorWidgetBuilder errorBuilder,
}) {
  return Image.file(
    File(localFilePath(ref)),
    width: width,
    height: height,
    fit: fit,
    cacheWidth: cacheWidth,
    cacheHeight: cacheHeight,
    errorBuilder: errorBuilder,
  );
}
