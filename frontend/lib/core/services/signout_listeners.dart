import 'dart:async';

/// TAQ-336: Firestore listeners that must stop before the user signs out. Closing them after
/// sign-out lets the server reject the still-open query first, which logs a permission-denied
/// for each one. Every role's `snapshots()` stream goes through [UntilSignOut.untilSignOut], and
/// `FirebaseAuthService.signOut` calls [cancelAll] before `FirebaseAuth.signOut`.
class SignOutListeners {
  SignOutListeners._();

  static final Set<Future<void> Function()> _active = {};

  /// Open guarded listeners right now.
  static int get activeCount => _active.length;

  static Stream<T> guard<T>(Stream<T> source) => Stream<T>.multi((controller) {
        late final Future<void> Function() stop;
        final subscription = source.listen(
          controller.addSync,
          onError: controller.addErrorSync,
          onDone: () {
            _active.remove(stop);
            controller.closeSync();
          },
        );
        stop = () async {
          _active.remove(stop);
          await subscription.cancel();
          controller.closeSync();
        };
        _active.add(stop);
        controller
          ..onPause = subscription.pause
          ..onResume = subscription.resume
          ..onCancel = () {
            _active.remove(stop);
            return subscription.cancel();
          };
      });

  /// Cancels every open guarded listener; their streams end (done).
  static Future<void> cancelAll() async {
    for (final stop in List.of(_active)) {
      try {
        await stop();
      } catch (_) {}
    }
  }
}

extension UntilSignOut<T> on Stream<T> {
  /// TAQ-336: this listener is cancelled before sign-out.
  Stream<T> untilSignOut() => SignOutListeners.guard(this);
}
