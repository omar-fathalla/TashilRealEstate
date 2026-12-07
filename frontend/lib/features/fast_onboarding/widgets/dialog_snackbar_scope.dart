import 'package:flutter/material.dart';

/// TAQ-401: a dialog has no Scaffold of its own, so `ScaffoldMessenger.of(context)` finds the page
/// behind it and its snackbars are drawn under the dialog barrier. This gives the dialog its own
/// messenger and a transparent Scaffold to show them in, so a message is seen where the user is.
class DialogSnackbarScope extends StatelessWidget {
  const DialogSnackbarScope({super.key, required this.child, this.onContext});

  final Widget child;

  /// TAQ-401: called with a context that sits UNDER this scope's messenger. A State that lives above
  /// the dialog (its own `context` finds the page behind) shows its snackbars with this one.
  final ValueChanged<BuildContext>? onContext;

  @override
  Widget build(BuildContext context) {
    return ScaffoldMessenger(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        resizeToAvoidBottomInset: false,
        body: Builder(builder: (inner) {
          onContext?.call(inner);
          return child;
        }),
      ),
    );
  }
}
