// TAQ-336: every role's Firestore listeners are cancelled before FirebaseAuth.signOut, so the
// server never rejects a still-open query (no permission-denied after logout).
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tashil_real_estate/core/services/firebase_auth_service.dart';
import 'package:tashil_real_estate/core/services/signout_listeners.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => FirebaseAuthService.authSignOutOverride = null);

  test('six open listeners are all cancelled before FirebaseAuth.signOut', () async {
    final log = <String>[];
    final done = <Future<void>>[];
    final errors = <Object>[];
    for (var i = 0; i < 6; i++) {
      final source = StreamController<int>(onCancel: () => log.add('cancel $i'));
      final finished = Completer<void>();
      source.stream.untilSignOut().listen((_) {}, onError: errors.add, onDone: finished.complete);
      done.add(finished.future);
    }
    expect(SignOutListeners.activeCount, 6);
    FirebaseAuthService.authSignOutOverride = () async => log.add('auth signOut');

    await FirebaseAuthService().signOut();

    expect(log.last, 'auth signOut');
    expect(log.where((e) => e.startsWith('cancel')).length, 6);
    expect(log.indexOf('auth signOut'), 6, reason: 'all six cancelled first');
    await Future.wait(done).timeout(const Duration(seconds: 1));
    expect(SignOutListeners.activeCount, 0);
    expect(errors, isEmpty, reason: 'no permission-denied reaches a listener');
  });

  test('a listener that ends or is cancelled on its own leaves the registry', () async {
    final a = StreamController<int>();
    final sub = a.stream.untilSignOut().listen((_) {});
    final b = StreamController<int>();
    final seen = <int>[];
    b.stream.untilSignOut().listen(seen.add);
    expect(SignOutListeners.activeCount, 2);
    await sub.cancel();
    b.add(1);
    await b.close();
    await Future<void>.delayed(Duration.zero);
    expect(seen, [1]);
    expect(SignOutListeners.activeCount, 0);
  });

  test('every snapshots() listener in the app (all roles) is cancelled before sign-out', () {
    final missing = <String>[];
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      final text = file.readAsStringSync();
      final all = RegExp(r'\.snapshots\(\)').allMatches(text).length;
      final guarded = RegExp(r'\.snapshots\(\)\.untilSignOut\((requiresSignIn: true)?\)').allMatches(text).length;
      if (all != guarded) missing.add(file.path);
    }
    expect(missing, isEmpty);
  });
}
