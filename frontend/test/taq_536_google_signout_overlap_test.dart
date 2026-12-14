import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/services/native_google_sign_in.dart';

/// TAQ-536: a fresh Google sign-in must not overlap the fire-and-forget sign-out of the last one.
class _OrderedSource implements GoogleTokenSource {
  final List<String> log = [];
  Completer<void> signOutDone = Completer<void>();

  @override
  Future<GoogleTokens?> fetch() async {
    log.add('fetch');
    return const GoogleTokens(idToken: 'id-token');
  }

  @override
  Future<void> signOut() {
    log.add('signOut:start');
    return signOutDone.future.then((_) => log.add('signOut:end'));
  }
}

void main() {
  final originalWait = NativeGoogleSignIn.signOutWait;
  tearDown(() => NativeGoogleSignIn.signOutWait = originalWait);

  test('credential() waits for a sign-out that is still running before it opens the picker', () async {
    final source = _OrderedSource();
    final signIn = NativeGoogleSignIn(source: source);
    unawaited(signIn.signOutQuietly());
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(NativeGoogleSignIn.signOutPending, isTrue);

    final credential = signIn.credential();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(source.log, ['signOut:start'], reason: 'the picker has not opened while the sign-out runs');

    source.signOutDone.complete();
    expect((await credential)!.idToken, 'id-token');
    expect(source.log, ['signOut:start', 'signOut:end', 'fetch']);
    expect(NativeGoogleSignIn.signOutPending, isFalse);
  });

  test('a sign-out that never finishes delays the picker only up to the timeout', () async {
    NativeGoogleSignIn.signOutWait = const Duration(milliseconds: 300);
    final source = _OrderedSource();
    final signIn = NativeGoogleSignIn(source: source);
    unawaited(signIn.signOutQuietly());
    final stopwatch = Stopwatch()..start();
    final credential = await signIn.credential();
    expect(credential, isNotNull);
    expect(stopwatch.elapsed, lessThan(const Duration(seconds: 2)));
    expect(source.log, ['signOut:start', 'fetch']);
  });

  test('with no sign-out running the picker opens at once', () async {
    final source = _OrderedSource();
    final signIn = NativeGoogleSignIn(source: source);
    expect(NativeGoogleSignIn.signOutPending, isFalse);
    await signIn.credential();
    expect(source.log, ['fetch']);
  });

  test('a failed sign-out does not block or break the next sign-in', () async {
    final source = _OrderedSource();
    final signIn = NativeGoogleSignIn(source: source);
    unawaited(signIn.signOutQuietly());
    final credential = signIn.credential();
    source.signOutDone.completeError(StateError('boom'));
    expect((await credential)!.idToken, 'id-token');
    expect(NativeGoogleSignIn.signOutPending, isFalse);
  });
}
