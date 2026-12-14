import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

/// TAQ-336: Firestore listeners that must stop before the user signs out. Closing them after
/// sign-out lets the server reject the still-open query first, which logs a permission-denied
/// for each one. Every role's `snapshots()` stream goes through [UntilSignOut.untilSignOut], and
/// `FirebaseAuthService.signOut` calls [cancelAll] before `FirebaseAuth.signOut`.
class SignOutListeners {
  SignOutListeners._();

  static final Set<Future<void> Function()> _active = {};

  /// TAQ-519: true from [cancelAll] until [endSignOut]. A screen that rebuilds while the sign-out
  /// runs (its stream just ended) must not open a new listener that the server then rejects with
  /// permission-denied once auth is cleared, so a guarded stream listened to in that window ends at
  /// once instead.
  static bool _signingOut = false;

  /// Whether a sign-out is in progress (TAQ-519).
  static bool get signingOut => _signingOut;

  /// TAQ-528: whether a user is signed in. Every guarded stream is a signed-in role's query, so one
  /// opened after sign-out can only be rejected with permission-denied. [endSignOut] runs as soon as
  /// FirebaseAuth.signOut returns, but a screen (the admin and moderator dashboards) can still
  /// rebuild a moment later and listen again. Without a Firebase app (unit tests) it counts as signed in.
  @visibleForTesting
  static bool Function() isSignedIn = _firebaseSignedIn;

  static bool _firebaseSignedIn() {
    try {
      return FirebaseAuth.instance.currentUser != null;
    } catch (_) {
      return true;
    }
  }

  /// Open guarded listeners right now.
  static int get activeCount => _active.length;

  static Stream<T> guard<T>(Stream<T> source) => Stream<T>.multi((controller) {
        if (_signingOut || !isSignedIn()) {
          controller.closeSync();
          return;
        }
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
    _signingOut = true;
    for (final stop in List.of(_active)) {
      try {
        await stop();
      } catch (_) {}
    }
  }

  /// Ends the sign-out window opened by [cancelAll]; guarded streams can listen again (TAQ-519).
  static void endSignOut() => _signingOut = false;
}

extension UntilSignOut<T> on Stream<T> {
  /// TAQ-336: this listener is cancelled before sign-out.
  Stream<T> untilSignOut() => SignOutListeners.guard(this);
}
