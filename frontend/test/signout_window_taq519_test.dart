import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/services/signout_listeners.dart';

// TAQ-519 (Retest 28 L4): a screen that rebuilds while sign-out runs must not open a new Firestore
// listener that the server then rejects with permission-denied once auth is cleared.
void main() {
  tearDown(SignOutListeners.endSignOut);

  test('a guarded stream listened to during sign-out ends at once and never listens', () async {
    var listened = 0;
    final source = StreamController<int>(onListen: () => listened++);
    await SignOutListeners.cancelAll();
    expect(SignOutListeners.signingOut, isTrue);
    final done = Completer<void>();
    SignOutListeners.guard(source.stream).listen((_) {}, onDone: done.complete);
    await done.future.timeout(const Duration(seconds: 1));
    expect(listened, 0);
    expect(SignOutListeners.activeCount, 0);
    unawaited(source.close());
  });

  test('after endSignOut guarded streams listen and deliver again', () async {
    await SignOutListeners.cancelAll();
    SignOutListeners.endSignOut();
    expect(SignOutListeners.signingOut, isFalse);
    final source = StreamController<int>();
    final got = <int>[];
    final sub = SignOutListeners.guard(source.stream).listen(got.add);
    expect(SignOutListeners.activeCount, 1);
    source.add(7);
    await Future<void>.delayed(Duration.zero);
    expect(got, [7]);
    await sub.cancel();
    unawaited(source.close());
  });
}
