import 'dart:async';

import 'package:flutter/material.dart';
import 'package:tashil_real_estate/core/design_system/buttons/tashil_buttons.dart';
import 'package:tashil_real_estate/core/design_system/cards/tashil_cards.dart';
import 'package:tashil_real_estate/core/design_system/chips/tashil_chips.dart';
import 'package:tashil_real_estate/core/design_system/dialogs/tashil_dialogs.dart';
import 'package:tashil_real_estate/core/design_system/empty_state/tashil_empty_state.dart';
import 'package:tashil_real_estate/core/design_system/loading/tashil_loading.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/features/admin/admin_data_source.dart';
import 'package:tashil_real_estate/features/agency_mandates/widgets/agency_application_widgets.dart';

/// Counts for the agencies tab, all taken from the `Agencies` documents the panel reads (TAQ-250).
class SuperAdminAgencyCounts {
  const SuperAdminAgencyCounts({required this.total, required this.verified, required this.pending, required this.rejected});

  factory SuperAdminAgencyCounts.of(List<AdminAgencyRow> agencies) => SuperAdminAgencyCounts(
        total: agencies.length,
        verified: agencies.where((a) => a.licenceStatus == 'verified').length,
        pending: agencies.where((a) => a.licenceStatus == 'pending').length,
        rejected: agencies.where((a) => a.licenceStatus == 'rejected').length,
      );

  final int total;
  final int verified;
  final int pending;
  final int rejected;
}

/// The SuperAdmin agencies tab on real data (TAQ-250).
///
/// Lists the `Agencies` collection through [AdminDataSource.watchAgencies]; firestore.rules let anyone
/// read it. The licence check uses the same write as the platform Admin dashboard,
/// [AdminDataSource.setAgencyLicence] (TAQ-154): `licence_status` verified/rejected and
/// `verified_badge`, which the rules allow to a SuperAdmin only. Agency registration requests are
/// reviewed in [AgencyApplicationsReviewPanel] (the `reviewAgencyApplication` callable), shown on top.
class SuperAdminAgenciesPanel extends StatefulWidget {
  const SuperAdminAgenciesPanel({super.key, this.data, this.agencies, this.applicationsPanel, this.isMobile = false});

  /// Tests pass a fake. By default the panel reads Firestore.
  final AdminDataSource? data;

  /// The agencies list to show, per language. [SuperAdminDashboard] passes its own subscription to
  /// [AdminDataSource.watchAgencies] here, so the sidebar badge and this panel read one query and
  /// cannot disagree (TAQ-250). Without it the panel calls [data]'s `watchAgencies` itself.
  final Stream<List<AdminAgencyRow>> Function(String langCode)? agencies;

  /// Tests may replace the registration-requests panel; by default it is [AgencyApplicationsReviewPanel].
  final Widget? applicationsPanel;
  final bool isMobile;

  @override
  State<SuperAdminAgenciesPanel> createState() => _SuperAdminAgenciesPanelState();
}

class _SuperAdminAgenciesPanelState extends State<SuperAdminAgenciesPanel> {
  late final AdminDataSource _data = widget.data ?? FirebaseAdminDataSource();
  Stream<List<AdminAgencyRow>>? _stream;
  String? _streamLang;
  String _country = 'ALL';
  bool _canVerify = false;
  final Set<String> _busy = {};

  @override
  void initState() {
    super.initState();
    unawaited(_loadCanVerify());
  }

  Future<void> _loadCanVerify() async {
    var can = false;
    try {
      can = await _data.canVerifyAgencies();
    } catch (_) {
      can = false;
    }
    if (mounted) setState(() => _canVerify = can);
  }

  Stream<List<AdminAgencyRow>> _agencies(String lang) {
    if (_stream == null || _streamLang != lang) {
      _streamLang = lang;
      try {
        _stream = widget.agencies?.call(lang) ?? _data.watchAgencies(lang);
      } catch (e) {
        // No Firebase app (or no access): show the error state rather than failing the build.
        _stream = Stream<List<AdminAgencyRow>>.error(e);
      }
    }
    return _stream!;
  }

  static int _order(String status) => switch (status) { 'pending' => 0, 'unverified' => 1, 'rejected' => 2, _ => 3 };

  Future<void> _setLicence(AdminAgencyRow agency, String status) async {
    final loc = AppLocalizations.of(context);
    final navigator = Navigator.of(context, rootNavigator: true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final verify = status == 'verified';
    final ok = await TashilAlertDialog.show<bool>(
      context: context,
      iconData: verify ? Icons.verified_outlined : Icons.block_outlined,
      title: loc.tr(verify ? 'saAgencyVerifyConfirmTitle' : 'saAgencyRejectConfirmTitle'),
      contentText: loc.tr(verify ? 'saAgencyVerifyConfirmBody' : 'saAgencyRejectConfirmBody').replaceAll('{name}', agency.name),
      actions: [
        TashilButton.text(
          key: const Key('sa-agency-confirm-cancel'),
          label: loc.tr('cancel'),
          onPressed: () => navigator.pop(false),
        ),
        TashilButton(
          key: const Key('sa-agency-confirm-ok'),
          label: loc.tr(verify ? 'adminAgencyVerify' : 'adminAgencyReject'),
          customColor: verify ? null : Theme.of(context).colorScheme.error,
          onPressed: () => navigator.pop(true),
        ),
      ],
    );
    if (ok != true || !mounted) return;
    setState(() => _busy.add(agency.id));
    String message;
    try {
      await _data.setAgencyLicence(agency.id, status);
      message = loc.tr('saAgencyLicenceUpdated');
    } catch (_) {
      message = loc.tr('saAgencyLicenceFailed');
    }
    if (!mounted) return;
    setState(() => _busy.remove(agency.id));
    messenger?.showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    return StreamBuilder<List<AdminAgencyRow>>(
      stream: _agencies(lang),
      builder: (context, snapshot) {
        final all = snapshot.data;
        return SingleChildScrollView(
          padding: EdgeInsets.all(widget.isMobile ? 16 : 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _header(loc, all),
              const SizedBox(height: 20),
              widget.applicationsPanel ?? const AgencyApplicationsReviewPanel(),
              if (snapshot.hasError)
                TashilEmptyState(
                  key: const Key('sa-agencies-error'),
                  icon: Icons.error_outline_rounded,
                  title: loc.tr('saAgenciesLoadError'),
                  message: '',
                )
              else if (all == null)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: TashilLoadingIndicator(size: 48.0)),
                )
              else ...[
                _counts(loc, SuperAdminAgencyCounts.of(all)),
                const SizedBox(height: 20),
                _countryFilter(loc),
                const SizedBox(height: 16),
                _list(loc, all),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _header(AppLocalizations loc, List<AdminAgencyRow>? all) {
    final scheme = Theme.of(context).colorScheme;
    final counts = all == null ? null : SuperAdminAgencyCounts.of(all);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          loc.tr('agenciesAndTenantsTab'),
          style: TextStyle(fontSize: widget.isMobile ? 18 : 22, fontWeight: FontWeight.bold, color: scheme.onSurface),
        ),
        if (counts != null) ...[
          const SizedBox(height: 4),
          Text(
            '${counts.total} ${loc.tr('saAgenciesTotalWord')} | ${counts.verified} ${loc.tr('saAgenciesVerifiedWord')}',
            key: const Key('sa-agencies-summary'),
            style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
          ),
        ],
      ],
    );
  }

  Widget _counts(AppLocalizations loc, SuperAdminAgencyCounts counts) {
    final items = [
      ('total', counts.total, 'saAgenciesTotalWord', Icons.business_rounded),
      ('verified', counts.verified, 'saAgenciesVerifiedWord', Icons.verified_outlined),
      ('pending', counts.pending, 'saAgenciesPendingWord', Icons.schedule_outlined),
      ('rejected', counts.rejected, 'saAgenciesRejectedWord', Icons.block_outlined),
    ];
    final scheme = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        for (final (id, value, label, icon) in items)
          SizedBox(
            width: widget.isMobile ? 150 : 200,
            child: TashilCard.outlined(
              key: Key('sa-agencies-count-$id'),
              padding: const EdgeInsetsDirectional.all(14),
              child: Row(
                children: [
                  Icon(icon, color: scheme.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('$value', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                        Text(loc.tr(label), style: Theme.of(context).textTheme.bodySmall),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _countryFilter(AppLocalizations loc) {
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: TashilConnectedButtonGroup<String>(
        selectedValue: _country,
        onSelectionChanged: (val) => setState(() => _country = val),
        segments: [
          TashilConnectedButtonSegment<String>(value: 'ALL', label: loc.tr('allAgencies'), icon: Icons.domain_rounded),
          TashilConnectedButtonSegment<String>(value: 'EG', label: loc.tr('country_eg')),
          TashilConnectedButtonSegment<String>(value: 'AE', label: loc.tr('country_ae')),
        ],
      ),
    );
  }

  Widget _list(AppLocalizations loc, List<AdminAgencyRow> all) {
    if (all.isEmpty) {
      return TashilEmptyState(
        key: const Key('sa-agencies-empty'),
        icon: Icons.business_rounded,
        title: loc.tr('adminNoAgencies'),
        message: loc.tr('saAgenciesEmptyBody'),
      );
    }
    final shown = (_country == 'ALL' ? all : all.where((a) => a.countryCode == _country)).toList()
      ..sort((a, b) {
        final byStatus = _order(a.licenceStatus).compareTo(_order(b.licenceStatus));
        return byStatus != 0 ? byStatus : a.name.compareTo(b.name);
      });
    if (shown.isEmpty) {
      return TashilEmptyState(
        key: const Key('sa-agencies-empty-country'),
        icon: Icons.public_rounded,
        title: loc.tr('saAgenciesNoneInCountry'),
        message: '',
      );
    }
    return Column(
      children: [
        for (final agency in shown) ...[
          _card(loc, agency),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  Widget _card(AppLocalizations loc, AdminAgencyRow agency) {
    final theme = Theme.of(context);
    final busy = _busy.contains(agency.id);
    final licence = [
      if (agency.orn.isNotEmpty) '${loc.tr('adminAgencyOrn')}: ${agency.orn}',
      if (agency.rera.isNotEmpty) '${loc.tr('adminAgencyRera')}: ${agency.rera}',
    ].join('  ·  ');
    final place = [
      if (agency.city.isNotEmpty) agency.city,
      if (agency.countryCode == 'EG') loc.tr('country_eg'),
      if (agency.countryCode == 'AE') loc.tr('country_ae'),
    ].join(' · ');
    final status = agency.licenceStatus;
    return TashilCard.outlined(
      key: Key('sa-agency-${agency.id}'),
      padding: const EdgeInsetsDirectional.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(agency.name, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
                    if (place.isNotEmpty) Text(place, style: theme.textTheme.bodySmall),
                    if (licence.isNotEmpty)
                      Text(licence, key: Key('sa-agency-licence-${agency.id}'), style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              TashilAssistChip(
                key: Key('sa-agency-status-${agency.id}'),
                label: loc.tr(switch (status) {
                  'verified' => 'adminLicenceVerified',
                  'pending' => 'adminLicencePending',
                  'rejected' => 'adminLicenceRejected',
                  _ => 'adminLicenceUnverified',
                }),
                icon: status == 'verified'
                    ? Icons.verified_outlined
                    : (status == 'rejected' ? Icons.block_outlined : Icons.schedule_outlined),
              ),
            ],
          ),
          if (_canVerify) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                TashilButton.tonal(
                  key: Key('sa-agency-verify-${agency.id}'),
                  label: loc.tr('adminAgencyVerify'),
                  icon: Icons.verified_outlined,
                  isLoading: busy,
                  onPressed: busy || status == 'verified' ? null : () => _setLicence(agency, 'verified'),
                ),
                TashilButton.outlined(
                  key: Key('sa-agency-reject-${agency.id}'),
                  label: loc.tr('adminAgencyReject'),
                  icon: Icons.block_outlined,
                  onPressed: busy || status == 'rejected' ? null : () => _setLicence(agency, 'rejected'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
