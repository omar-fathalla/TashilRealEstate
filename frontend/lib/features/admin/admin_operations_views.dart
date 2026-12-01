import 'package:flutter/material.dart';
import 'package:tashil_real_estate/core/design_system/buttons/tashil_buttons.dart';
import 'package:tashil_real_estate/core/design_system/cards/tashil_cards.dart';
import 'package:tashil_real_estate/core/design_system/dialogs/tashil_dialogs.dart';
import 'package:tashil_real_estate/core/design_system/empty_state/tashil_empty_state.dart';
import 'package:tashil_real_estate/core/design_system/loading/tashil_loading.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/utils/currency_formatter.dart';
import 'package:tashil_real_estate/features/admin/admin_operations.dart';
import 'package:tashil_real_estate/features/maintenance/models/maintenance_ticket.dart';
import 'package:tashil_real_estate/features/maintenance/widgets/maintenance_ticket_card.dart';
import 'package:tashil_real_estate/features/portfolio/models/portfolio_models.dart';

List<T> _newestFirst<T>(List<T> items, DateTime? Function(T) at) =>
    [...items]..sort((a, b) => (at(b) ?? DateTime(0)).compareTo(at(a) ?? DateTime(0)));

/// TAQ-320: every maintenance request on the platform, newest first, with a status filter. The Admin
/// escalates an open request or resolves an escalated one, after a confirmation.
class AdminMaintenancePanel extends StatefulWidget {
  const AdminMaintenancePanel({super.key, required this.source});

  final AdminOperationsSource source;

  @override
  State<AdminMaintenancePanel> createState() => _AdminMaintenancePanelState();
}

class _AdminMaintenancePanelState extends State<AdminMaintenancePanel> {
  late final Stream<List<MaintenanceTicket>> _stream = widget.source.watchMaintenance();
  final Set<String> _busy = {};
  String _filter = 'open';

  static const _filters = ['open', 'escalated', 'resolved', 'all'];

  bool _matches(MaintenanceTicket t) => switch (_filter) {
        'open' => t.status == 'pending' || t.status == 'in_progress' || t.status == 'escalated',
        'escalated' => t.status == 'escalated',
        'resolved' => t.status == 'resolved',
        _ => true,
      };

  Future<void> _act(MaintenanceTicket t, AdminMaintenanceAction action) async {
    final loc = AppLocalizations.of(context);
    final escalate = action == AdminMaintenanceAction.escalate;
    final label = loc.tr(escalate ? 'adminMtEscalate' : 'adminMtResolve');
    final ok = await TashilAlertDialog.showConfirmation(
      context: context,
      title: label,
      message: loc.tr(escalate ? 'adminMtEscalateBody' : 'adminMtResolveBody'),
      confirmLabel: label,
      cancelLabel: loc.tr('cancel'),
      icon: escalate ? Icons.priority_high_rounded : Icons.check_circle_outline,
    );
    if (!ok || !mounted) return;
    setState(() => _busy.add(t.id));
    try {
      await (escalate ? widget.source.escalateMaintenance(t.id) : widget.source.resolveMaintenance(t.id));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(loc.tr('adminActionFailed'))));
    } finally {
      if (mounted) setState(() => _busy.remove(t.id));
    }
  }

  Widget? _actions(MaintenanceTicket t, AppLocalizations loc) {
    final action = adminActionFor(t);
    if (action == null) return null;
    final busy = _busy.contains(t.id);
    final escalate = action == AdminMaintenanceAction.escalate;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: TashilButton(
        key: Key('admin-mt-${escalate ? 'escalate' : 'resolve'}-${t.id}'),
        label: loc.tr(escalate ? 'adminMtEscalate' : 'adminMtResolve'),
        icon: escalate ? Icons.priority_high_rounded : Icons.check_circle_outline,
        variant: escalate ? TashilButtonVariant.outlined : TashilButtonVariant.tonal,
        isLoading: busy,
        onPressed: busy ? null : () => _act(t, action),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return StreamBuilder<List<MaintenanceTicket>>(
      stream: _stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return TashilEmptyState(icon: Icons.error_outline_rounded, title: loc.tr('adminLoadError'), message: '');
        }
        final all = snapshot.data;
        if (all == null) return const Center(child: TashilLoadingIndicator(size: 48.0));
        final items = _newestFirst(all.where(_matches).toList(), (t) => t.createdAt);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final f in _filters)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: ChoiceChip(
                        key: Key('admin-mt-filter-$f'),
                        label: Text(loc.tr('adminMtFilter_$f')),
                        selected: _filter == f,
                        onSelected: (_) => setState(() => _filter = f),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: items.isEmpty
                  ? TashilEmptyState(icon: Icons.build_circle_outlined, title: loc.tr('adminMtEmpty'), message: '')
                  : ListView(
                      children: [
                        for (final t in items)
                          MaintenanceTicketCard(key: ValueKey('admin-mt-${t.id}'), ticket: t, showTenant: true, actions: _actions(t, loc)),
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }
}

/// TAQ-320: every lease on the platform, read-only (SuperAdmin; the rules give an Admin no lease data).
class AdminContractsPanel extends StatefulWidget {
  const AdminContractsPanel({super.key, required this.source, required this.langCode});

  final AdminOperationsSource source;
  final String langCode;

  @override
  State<AdminContractsPanel> createState() => _AdminContractsPanelState();
}

class _AdminContractsPanelState extends State<AdminContractsPanel> {
  late final Stream<List<PortfolioLease>> _stream = widget.source.watchContracts();

  static const _knownStatuses = {'draft', 'pending_tenant_approval', 'active', 'rejected', 'expired', 'terminated'};

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return StreamBuilder<List<PortfolioLease>>(
      stream: _stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return TashilEmptyState(icon: Icons.error_outline_rounded, title: loc.tr('adminLoadError'), message: '');
        }
        final all = snapshot.data;
        if (all == null) return const Center(child: TashilLoadingIndicator(size: 48.0));
        if (all.isEmpty) return TashilEmptyState(icon: Icons.description_outlined, title: loc.tr('adminContractsEmpty'), message: '');
        final items = _newestFirst(all, (l) => l.updatedAt ?? l.createdAt);
        return ListView.separated(
          itemCount: items.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (context, i) {
            final l = items[i];
            final status = _knownStatuses.contains(l.status) ? l.status : 'other';
            final details = [
              if (l.tenantName.isNotEmpty) l.tenantName,
              if (l.startDate.isNotEmpty || l.endDate.isNotEmpty) '${l.startDate} → ${l.endDate}',
            ].join(' · ');
            return TashilCard.outlined(
              key: ValueKey('admin-contract-${l.id}'),
              padding: const EdgeInsetsDirectional.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(l.propertyTitle.isEmpty ? '—' : l.propertyTitle,
                            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsetsDirectional.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: status == 'active' ? scheme.primaryContainer : scheme.secondaryContainer,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          loc.tr('adminLeaseStatus_$status'),
                          style: TextStyle(
                            color: status == 'active' ? scheme.onPrimaryContainer : scheme.onSecondaryContainer,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (details.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(details, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                  ],
                  if (l.monthlyRent > 0) ...[
                    const SizedBox(height: 4),
                    Text(
                      '${CurrencyFormatter.formatPriceWithCurrency(amount: l.monthlyRent, currencyCode: l.currencyCode, langCode: widget.langCode)} ${loc.tr('adminPerMonth')}',
                      style: theme.textTheme.bodyMedium,
                    ),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }
}
