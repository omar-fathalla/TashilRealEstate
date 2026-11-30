import 'package:flutter/material.dart';
import 'package:tashil_real_estate/core/design_system/buttons/tashil_buttons.dart';
import 'package:tashil_real_estate/core/design_system/cards/tashil_cards.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';

import '../models/tenant_models.dart';
import '../services/tenant_lease_service.dart';

/// TAQ-266: the tenant-portal tab a notification opens, or null when it has nowhere to go.
/// Tabs: 0 overview (lease offers and leases), 1 payments, 2 maintenance, 3 my requests.
int? tenantTabForNotification(String type) {
  if (type.startsWith('lease_')) return 0;
  if (type.startsWith('rent') || type == 'refund_required' || type.startsWith('payment')) return 1;
  if (type.startsWith('maintenance')) return 2;
  if (type.startsWith('viewing_') || type.startsWith('application_')) return 3;
  return null;
}

/// TAQ-266: when a notification was sent, in the interface language.
String notificationTimeLabel(BuildContext context, DateTime when) {
  final material = MaterialLocalizations.of(context);
  final local = when.toLocal();
  return '${material.formatFullDate(local)} · ${material.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
}

/// Reminders, receipts and lease offers sent to the tenant, with a read state. Tapping one marks it
/// read and opens the related tab through [onOpen] (TAQ-266).
class TenantNotificationsView extends StatefulWidget {
  final TenantLeaseService? service;
  final ValueChanged<int>? onOpen;
  const TenantNotificationsView({super.key, this.service, this.onOpen});

  @override
  State<TenantNotificationsView> createState() => _TenantNotificationsViewState();
}

class _TenantNotificationsViewState extends State<TenantNotificationsView> {
  late final TenantLeaseService _service = widget.service ?? TenantLeaseService.instance;
  late final Stream<List<TenantNotification>> _stream = _service.watchNotifications();

  Future<void> _markRead(TenantNotification item) async {
    if (item.read) return;
    try {
      await _service.markRead(item.id);
    } catch (_) {}
  }

  void _open(TenantNotification item) {
    _markRead(item);
    final tab = tenantTabForNotification(item.type);
    if (tab != null) widget.onOpen?.call(tab);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Locale>(
      valueListenable: LocaleController.currentLocale,
      builder: (context, locale, _) {
        final loc = AppLocalizations.of(context);
        final theme = Theme.of(context);
        final lang = locale.languageCode;
        return StreamBuilder<List<TenantNotification>>(
          stream: _stream,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            final items = snapshot.data ?? const <TenantNotification>[];
            final unread = items.where((n) => !n.read).length;
            return ListView(
              padding: const EdgeInsetsDirectional.all(24),
              children: [
                Row(
                  children: [
                    Expanded(child: Text(loc.tr('tnNotifications'), style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold))),
                    if (unread > 0)
                      TashilButton(label: loc.tr('tnMarkAllRead'), icon: Icons.done_all_rounded, variant: TashilButtonVariant.tonal, onPressed: () => _service.markAllRead(items)),
                  ],
                ),
                const SizedBox(height: 16),
                if (items.isEmpty)
                  Padding(
                    padding: const EdgeInsetsDirectional.all(32),
                    child: Center(child: Text(loc.tr('tnNoNotifications'), style: TextStyle(color: theme.colorScheme.onSurfaceVariant))),
                  )
                else
                  for (final n in items)
                    Padding(
                      key: ValueKey(n.id),
                      padding: const EdgeInsetsDirectional.only(bottom: 8),
                      child: TashilCard.outlined(
                        padding: const EdgeInsetsDirectional.all(14),
                        onTap: () => _open(n),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(n.read ? Icons.notifications_none_rounded : Icons.notifications_active_rounded, color: n.read ? theme.colorScheme.onSurfaceVariant : theme.colorScheme.primary),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(n.titleFor(lang), style: TextStyle(fontWeight: n.read ? FontWeight.w500 : FontWeight.bold)),
                                  const SizedBox(height: 2),
                                  Text(n.bodyFor(lang), style: TextStyle(color: theme.colorScheme.onSurfaceVariant, fontSize: 13)),
                                  if (n.listingTitleFor(lang).isNotEmpty && !n.bodyFor(lang).contains(n.listingTitleFor(lang)))
                                    Text(n.listingTitleFor(lang), style: TextStyle(color: theme.colorScheme.onSurfaceVariant, fontSize: 13, fontWeight: FontWeight.w600)),
                                  if (n.createdAt != null) ...[
                                    const SizedBox(height: 4),
                                    Text(notificationTimeLabel(context, n.createdAt!), style: TextStyle(color: theme.colorScheme.onSurfaceVariant, fontSize: 12)),
                                  ],
                                ],
                              ),
                            ),
                            if (!n.read) Icon(Icons.circle, size: 10, color: theme.colorScheme.primary),
                            if (tenantTabForNotification(n.type) != null && widget.onOpen != null)
                              Icon(Icons.chevron_right_rounded, color: theme.colorScheme.onSurfaceVariant, textDirection: Directionality.of(context)),
                          ],
                        ),
                      ),
                    ),
              ],
            );
          },
        );
      },
    );
  }
}
