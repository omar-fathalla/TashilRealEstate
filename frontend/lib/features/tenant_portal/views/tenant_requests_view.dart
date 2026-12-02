import 'package:flutter/material.dart';
import 'package:tashil_real_estate/core/design_system/buttons/tashil_button.dart';
import 'package:tashil_real_estate/core/design_system/cards/tashil_cards.dart';
import 'package:tashil_real_estate/core/design_system/dialogs/tashil_dialogs.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/utils/responsive_layout.dart';
import 'package:tashil_real_estate/features/requests/models/request_models.dart';
import 'package:tashil_real_estate/features/requests/services/requests_service.dart';

import '../widgets/tenant_ui.dart';

/// TAQ-267: «طلباتي», a tab of its own for the tenant's viewing requests and rental applications,
/// with their status, the date they were sent and the owner's note. TAQ-319: a pending item can be
/// withdrawn after a confirmation; the rules allow only that write, and only by the requester.
class TenantRequestsView extends StatefulWidget {
  final RequestsService? requests;
  const TenantRequestsView({super.key, this.requests});

  @override
  State<TenantRequestsView> createState() => _TenantRequestsViewState();
}

class _TenantRequestsViewState extends State<TenantRequestsView> {
  late final RequestsService _requests = widget.requests ?? RequestsService.instance;
  late final Stream<List<ViewingRequestItem>> _viewings = _requests.watchMyViewings();
  late final Stream<List<RentalApplicationItem>> _applications = _requests.watchMyApplications();
  final Set<String> _busy = {};

  Future<void> _withdraw(String key, Future<void> Function() send) async {
    final loc = AppLocalizations.of(context);
    final ok = await TashilAlertDialog.showConfirmation(
      context: context,
      title: loc.tr('tnWithdrawConfirmTitle'),
      message: loc.tr('tnWithdrawConfirmBody'),
      confirmLabel: loc.tr('tnWithdraw'),
      cancelLabel: loc.tr('cancel'),
      icon: Icons.undo_rounded,
      isDestructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy.add(key));
    String message;
    try {
      await send();
      message = loc.tr('tnWithdrawDone');
    } catch (_) {
      message = loc.tr('tnWithdrawFailed');
    }
    if (!mounted) return;
    setState(() => _busy.remove(key));
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(message)));
  }

  VoidCallback? _withdrawAction(String key, bool pending, Future<void> Function() send) {
    if (!pending || !_requests.canWithdraw) return null;
    return () => _withdraw(key, send);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Locale>(
      valueListenable: LocaleController.currentLocale,
      builder: (context, locale, _) {
        final loc = AppLocalizations.of(context);
        final theme = Theme.of(context);
        final lang = locale.languageCode;
        final padding = ResponsiveLayout.isMobile(context) ? 16.0 : 24.0;
        return ListView(
          padding: EdgeInsetsDirectional.all(padding),
          children: [
            Text(loc.tr('tnMyRequests'), style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(loc.tr('tnMyRequestsIntro'), style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
            TenantSectionTitle(loc.tr('tnMyViewings')),
            StreamBuilder<List<ViewingRequestItem>>(
              key: const ValueKey('tnRequestsViewings'),
              stream: _viewings,
              builder: (context, snapshot) {
                final items = [...?snapshot.data]..sort((a, b) => (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)));
                if (items.isEmpty) return _hint(context, loc.tr('tnNoViewings'));
                return Column(children: [
                  for (final v in items)
                    _tile(context, loc, v.titleFor(lang), v.status, v.createdAt, v.preferredDate, v.responseNote,
                        key: 'v:${v.id}', onWithdraw: _withdrawAction('v:${v.id}', v.isPending, () => _requests.withdrawViewing(v.id))),
                ]);
              },
            ),
            TenantSectionTitle(loc.tr('tnMyApplications')),
            StreamBuilder<List<RentalApplicationItem>>(
              key: const ValueKey('tnRequestsApplications'),
              stream: _applications,
              builder: (context, snapshot) {
                final items = [...?snapshot.data]..sort((a, b) => (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)));
                if (items.isEmpty) return _hint(context, loc.tr('tnNoApplications'));
                return Column(children: [
                  for (final a in items)
                    _tile(context, loc, a.titleFor(lang), a.status, a.createdAt, a.moveInDate, a.responseNote,
                        key: 'a:${a.id}', onWithdraw: _withdrawAction('a:${a.id}', a.isPending, () => _requests.withdrawApplication(a.id))),
                ]);
              },
            ),
          ],
        );
      },
    );
  }

  Widget _hint(BuildContext context, String text) => Padding(
        padding: const EdgeInsetsDirectional.symmetric(vertical: 8),
        child: Text(text, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
      );

  Widget _tile(BuildContext context, AppLocalizations loc, String title, String status, DateTime? sent, String date, String note,
      {required String key, VoidCallback? onWithdraw}) {
    final scheme = Theme.of(context).colorScheme;
    final small = TextStyle(color: scheme.onSurfaceVariant, fontSize: 12);
    return Padding(
      padding: const EdgeInsetsDirectional.only(bottom: 8),
      child: TashilCard.outlined(
        padding: const EdgeInsetsDirectional.all(14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title.isEmpty ? '—' : title, style: const TextStyle(fontWeight: FontWeight.bold)),
                  if (sent != null) Text('${loc.tr('tnSentOn')} ${MaterialLocalizations.of(context).formatMediumDate(sent.toLocal())} ${sent.toLocal().year}', style: small),
                  if (date.isNotEmpty) Text(date, style: small),
                  if (note.isNotEmpty) Text(note, style: small),
                  if (onWithdraw != null)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(top: 8),
                      child: TashilButton(
                        key: ValueKey('tnWithdraw:$key'),
                        label: loc.tr('tnWithdraw'),
                        icon: Icons.undo_rounded,
                        variant: TashilButtonVariant.outlined,
                        isLoading: _busy.contains(key),
                        onPressed: _busy.contains(key) ? null : onWithdraw,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            TenantChip(label: loc.tr('rqStatus_$status'), tone: toneForStatus(status)),
          ],
        ),
      ),
    );
  }
}