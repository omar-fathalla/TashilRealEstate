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

  static Completer<void>? _windowEnd;

  /// TAQ-532: completes when the sign-out window ends ([endSignOut]); already complete when none is
  /// open. A listener that ended inside the window waits on this instead of guessing how long the
  /// sign-out takes.
  static Future<void> get windowEnded => _signingOut ? (_windowEnd ??= Completer<void>()).future : Future<void>.value();

  /// TAQ-528: whether a user is signed in. Used only by streams guarded with `requiresSignIn: true`
  /// (role-scoped staff queries such as the admin and moderator dashboards): one opened after
  /// sign-out can only be rejected with permission-denied. [endSignOut] runs as soon as
  /// FirebaseAuth.signOut returns, but such a screen can still rebuild a moment later and listen
  /// again. Public streams (the marketplace feed) never use it: visitors read them signed out, and on
  /// a web cold start currentUser is null until the saved session loads. Without a Firebase app
  /// (unit tests) it counts as signed in.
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

  static Stream<T> guard<T>(Stream<T> source, {bool requiresSignIn = false}) => Stream<T>.multi((controller) {
        if (_signingOut || (requiresSignIn && !isSignedIn())) {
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
  static void endSignOut() {
    _signingOut = false;
    final end = _windowEnd;
    _windowEnd = null;
    if (end != null && !end.isCompleted) end.complete();
  }
}

extension UntilSignOut<T> on Stream<T> {
  /// TAQ-336: this listener is cancelled before sign-out. With [requiresSignIn] (TAQ-528, role-scoped
  /// queries only) it also ends at once when it is listened to while nobody is signed in.
  Stream<T> untilSignOut({bool requiresSignIn = false}) => SignOutListeners.guard(this, requiresSignIn: requiresSignIn);
}
