import 'package:flutter/material.dart';

/// TAQ-401: a dialog has no Scaffold of its own, so `ScaffoldMessenger.of(context)` finds the page
/// behind it and its snackbars are drawn under the dialog barrier. This gives the dialog its own
/// messenger and a transparent Scaffold to show them in, so a message is seen where the user is.
class DialogSnackbarScope extends StatelessWidget {
  const DialogSnackbarScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ScaffoldMessenger(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        resizeToAvoidBottomInset: false,
        body: child,
      ),
    );
  }
}
