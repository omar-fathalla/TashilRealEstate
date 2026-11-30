import 'package:flutter/material.dart';
import 'package:tashil_real_estate/core/design_system/cards/tashil_cards.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/utils/responsive_layout.dart';
import 'package:tashil_real_estate/features/requests/models/request_models.dart';
import 'package:tashil_real_estate/features/requests/services/requests_service.dart';

import '../widgets/tenant_ui.dart';

/// TAQ-267: «طلباتي», a tab of its own for the tenant's viewing requests and rental applications,
/// with their status, the date they were sent and the owner's note. Read-only: the server owns these
/// records (firestore.rules deny client writes), so there is no withdraw action here.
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
                  for (final v in items) _tile(context, loc, v.titleFor(lang), v.status, v.createdAt, v.preferredDate, v.responseNote),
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
                  for (final a in items) _tile(context, loc, a.titleFor(lang), a.status, a.createdAt, a.moveInDate, a.responseNote),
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

  Widget _tile(BuildContext context, AppLocalizations loc, String title, String status, DateTime? sent, String date, String note) {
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