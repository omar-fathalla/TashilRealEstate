import 'package:flutter/material.dart';
import 'package:tashil_real_estate/core/design_system/dialogs/tashil_dialogs.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';

/// TAQ-268 / TAQ-279: logging out asks first, in every portal, so a stray tap does not sign
/// anyone out. Automatic sign-outs (session expiry) do not go through this.
Future<bool> confirmLogout(BuildContext context) {
  final loc = AppLocalizations.of(context);
  return TashilAlertDialog.showConfirmation(
    context: context,
    title: loc.tr('logoutConfirmTitle'),
    message: loc.tr('logoutConfirmBody'),
    confirmLabel: loc.tr('logout'),
    cancelLabel: loc.tr('cancel'),
    icon: Icons.logout,
    isDestructive: true,
  );
}
