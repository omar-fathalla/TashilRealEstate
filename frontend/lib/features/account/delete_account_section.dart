import 'package:flutter/material.dart';
import 'package:tashil_real_estate/core/design_system/buttons/tashil_buttons.dart';
import 'package:tashil_real_estate/core/design_system/cards/tashil_cards.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/features/account/account_deletion_service.dart';
import 'package:tashil_real_estate/features/account/delete_account_dialog.dart';

/// The «حذف الحساب» block in Settings and on the public deletion page (TAQ-347). Shows nothing for
/// a signed-out or anonymous visitor.
class DeleteAccountSection extends StatelessWidget {
  final AccountDeletionBackend backend;

  /// Runs after the account is deleted (the user is already signed out).
  final VoidCallback? onDeleted;

  const DeleteAccountSection({super.key, this.backend = const FirebaseAccountDeletionBackend(), this.onDeleted});

  Future<void> _start(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final message = AppLocalizations.of(context).tr('deleteAccountDone');
    final deleted = await DeleteAccountDialog.show(context, backend);
    if (!deleted) return;
    messenger?.showSnackBar(SnackBar(content: Text(message)));
    onDeleted?.call();
  }

  @override
  Widget build(BuildContext context) {
    if (!backend.canDelete) return const SizedBox.shrink(key: ValueKey('deleteAccountHidden'));
    final scheme = Theme.of(context).colorScheme;
    final loc = AppLocalizations.of(context);
    return Column(
      key: const ValueKey('deleteAccountSection'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.delete_outline_rounded, size: 20, color: scheme.error),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                loc.tr('deleteAccountTitle'),
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold, color: scheme.onSurface),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TashilCard.outlined(
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(loc.tr('deleteAccountSectionDesc'), style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                const SizedBox(height: 12),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TashilButton.outlined(
                    key: const ValueKey('deleteAccountOpen'),
                    icon: Icons.delete_forever_outlined,
                    label: loc.tr('deleteAccountBtn'),
                    customColor: scheme.error,
                    onPressed: () => _start(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
