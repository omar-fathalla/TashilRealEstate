import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/services/media/listing_photo_uploader.dart';

/// TAQ-405: a stalled upload is given up when the stall timer fires, not when the cancelled task ends.
void main() {
  test('a task that never ends is given up at the stall', () async {
    final never = Completer<Object?>();
    final stalled = Completer<void>();
    final sw = Stopwatch()..start();
    Timer(const Duration(milliseconds: 80), stalled.complete);
    expect(await finishedBeforeStall(never.future, stalled.future), isFalse);
    expect(sw.elapsedMilliseconds, lessThan(1000));
  });

  test('a task that finishes first is uploaded', () async {
    final stalled = Completer<void>();
    expect(await finishedBeforeStall(Future<Object?>.value(1), stalled.future), isTrue);
  });

  test('a task that fails is not uploaded, and a late error is swallowed', () async {
    final stalled = Completer<void>();
    expect(await finishedBeforeStall(Future<Object?>.error(StateError('x')), stalled.future), isFalse);
    final late = Completer<Object?>();
    final s2 = Completer<void>()..complete();
    expect(await finishedBeforeStall(late.future, s2.future), isFalse);
    late.completeError(StateError('late')); // must not become an uncaught error
    await Future<void>.delayed(const Duration(milliseconds: 20));
  });
}
