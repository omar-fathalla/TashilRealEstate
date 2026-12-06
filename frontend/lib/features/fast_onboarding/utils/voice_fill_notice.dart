import 'package:flutter/material.dart';
import 'package:tashil_real_estate/core/design_system/snackbars/tashil_snackbars.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';

/// TAQ-374: what the owner is told after the voice dialog filled the form. An AI fill gets the
/// success message. A fill by the on-device parser gets only the warning, because a success
/// message right after it would remove the warning (every snackbar hides the one before it) and
/// would say AI did the work.
void showVoiceFillNotice(BuildContext context, {required bool local}) {
  final loc = AppLocalizations.of(context);
  if (local) {
    TashilSnackBar.showWarning(
      context: context,
      message: loc.tr('aiFillLocalParserNotice'),
      duration: const Duration(seconds: 8),
    );
  } else {
    TashilSnackBar.showSuccess(
      context: context,
      message: loc.tr('voiceAutofillSuccessNotice'),
    );
  }
}
