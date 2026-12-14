import 'package:flutter/material.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/features/account/account_deletion_service.dart';

String deleteAccountFailureKey(DeleteAccountFailure failure) {
  switch (failure) {
    case DeleteAccountFailure.wrongPassword:
      return 'deleteAccountErrWrongPassword';
    case DeleteAccountFailure.cancelled:
      return 'deleteAccountErrCancelled';
    case DeleteAccountFailure.recentLogin:
      return 'deleteAccountErrRecentLogin';
    case DeleteAccountFailure.protectedAccount:
      return 'deleteAccountErrProtected';
    case DeleteAccountFailure.openLeases:
      return 'deleteAccountErrOpenLeases';
    case DeleteAccountFailure.activeMandates:
      return 'deleteAccountErrMandates';
    case DeleteAccountFailure.agencyAdmin:
      return 'deleteAccountErrAgencyAdmin';
    case DeleteAccountFailure.network:
      return 'deleteAccountErrNetwork';
    case DeleteAccountFailure.googleAccountMismatch:
      return 'deleteAccountErrGoogleMismatch';
    case DeleteAccountFailure.googleUnavailable:
      return 'deleteAccountErrGoogleUnavailable';
    case DeleteAccountFailure.generic:
      return 'deleteAccountErrGeneric';
  }
}

/// «حذف الحساب» (TAQ-347): says what is deleted and what is kept, re-authenticates, asks for a
/// tick, then deletes. Pops `true` once the account is gone.
class DeleteAccountDialog extends StatefulWidget {
  final AccountDeletionBackend backend;

  const DeleteAccountDialog({super.key, required this.backend});

  static Future<bool> show(BuildContext context, AccountDeletionBackend backend) async {
    final deleted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => DeleteAccountDialog(backend: backend),
    );
    return deleted ?? false;
  }

  @override
  State<DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<DeleteAccountDialog> {
  final _password = TextEditingController();
  bool _confirmed = false;
  bool _busy = false;
  DeleteAccountFailure? _failure;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  bool get _needsPassword => widget.backend.method == DeleteAccountMethod.password;

  bool get _ready => _confirmed && !_busy && (!_needsPassword || _password.text.isNotEmpty);

  Future<void> _delete() async {
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      await widget.backend.deleteAccount(password: _needsPassword ? _password.text : null);
      if (mounted) Navigator.of(context).pop(true);
    } on DeleteAccountException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _failure = e.failure;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _failure = DeleteAccountFailure.generic;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final method = widget.backend.method;
    return AlertDialog(
      key: const ValueKey('deleteAccountDialog'),
      icon: Icon(Icons.delete_forever_rounded, color: scheme.error),
      title: Text(loc.tr('deleteAccountTitle')),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(loc.tr('deleteAccountWhatDeleted')),
              const SizedBox(height: 10),
              Text(loc.tr('deleteAccountWhatKept'), style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5)),
              const SizedBox(height: 14),
              Text(loc.tr('deleteAccountReauthNote'), style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              if (method == DeleteAccountMethod.password)
                TextField(
                  key: const ValueKey('deleteAccountPassword'),
                  controller: _password,
                  obscureText: true,
                  enabled: !_busy,
                  autofillHints: const [AutofillHints.password],
                  decoration: InputDecoration(labelText: loc.tr('deleteAccountPassword'), border: const OutlineInputBorder()),
                  onChanged: (_) => setState(() {}),
                )
              else if (method == DeleteAccountMethod.other)
                Text(loc.tr('deleteAccountPhoneNote'), style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5))
              else
                Text(loc.tr('deleteAccountProviderNote'), style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5)),
              const SizedBox(height: 8),
              CheckboxListTile(
                key: const ValueKey('deleteAccountConfirmCheck'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _confirmed,
                onChanged: _busy ? null : (v) => setState(() => _confirmed = v ?? false),
                title: Text(loc.tr('deleteAccountConfirmCheck'), style: const TextStyle(fontSize: 13)),
              ),
              if (_failure != null) ...[
                const SizedBox(height: 6),
                Text(
                  loc.tr(deleteAccountFailureKey(_failure!)),
                  key: const ValueKey('deleteAccountError'),
                  style: TextStyle(color: scheme.error, fontWeight: FontWeight.bold, fontSize: 12.5),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('deleteAccountCancel'),
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: Text(loc.tr('deleteAccountCancel')),
        ),
        FilledButton(
          key: const ValueKey('deleteAccountConfirm'),
          style: FilledButton.styleFrom(backgroundColor: scheme.error, foregroundColor: scheme.onError),
          onPressed: _ready ? _delete : null,
          child: Text(loc.tr(_busy ? 'deleteAccountWorking' : 'deleteAccountConfirmBtn')),
        ),
      ],
    );
  }
}
