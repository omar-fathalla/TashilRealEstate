// TAQ-326: the server picks the Gemini model. No client file may send a model field, and the
// unused model catalog (token and cost figures, model switching) is gone.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Iterable<File> _dartFiles() =>
    Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'));

void main() {
  test('no client file sends a model field to the AI gateway', () {
    final modelKey = RegExp(r'''['"]model['"]\s*:''');
    final modelArg = RegExp(r'GeminiGateway\.generate\([^;]*?\bmodel\s*:', dotAll: true);
    final hits = <String>[];
    for (final file in _dartFiles()) {
      final src = file.readAsStringSync();
      if (modelKey.hasMatch(src)) hits.add('${file.path}: model key');
      if (modelArg.hasMatch(src)) hits.add('${file.path}: model argument');
    }
    expect(hits, isEmpty);
    final gateway = File('lib/core/services/gemini_gateway.dart').readAsStringSync();
    expect(RegExp(r'String\?\s+model').hasMatch(gateway), isFalse);
  });

  test('the unused model catalog is gone', () {
    final banned = RegExp(r'\b(top3Models|typicalTokensPerCall|costPerThousandCalls|getModelName|getActiveModel|AiModelOption|TokenConsumptionLevel)\b');
    final hits = [
      for (final file in _dartFiles())
        if (banned.hasMatch(file.readAsStringSync())) file.path,
    ];
    expect(hits, isEmpty);
  });
}
