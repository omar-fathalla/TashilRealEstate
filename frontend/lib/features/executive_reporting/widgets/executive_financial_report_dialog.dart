import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/design_system/buttons/tashil_buttons.dart';
import '../../../core/design_system/dividers/tashil_dividers.dart';
import '../../../core/design_system/empty_state/tashil_empty_state.dart';
import '../../../core/design_system/loading/tashil_loading.dart';
import '../../../core/design_system/motion/tashil_motion.dart';
import '../../../core/design_system/snackbars/tashil_snackbars.dart';
import '../../../core/localization/app_localizations.dart';
import '../../../core/localization/country_controller.dart';
import '../../../core/localization/locale_controller.dart';
import '../../../core/services/files/file_export.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/responsive_layout.dart';
import '../../portfolio/services/portfolio_controller.dart';
import '../models/executive_report_model.dart';
import '../services/executive_report_export.dart';

/// The executive report over [portfolio]'s real leases and payments (TAQ-542).
class ExecutiveFinancialReportDialog extends StatefulWidget {
  final PortfolioController portfolio;

  /// The day the report is made; today when null.
  final DateTime? now;

  const ExecutiveFinancialReportDialog({super.key, required this.portfolio, this.now});

  /// Opens the WhatsApp link; false when nothing could open it. Replaceable in tests.
  @visibleForTesting
  static Future<bool> Function(Uri uri) openLink = _openExternally;

  static Future<bool> _openExternally(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  static Future<void> show(BuildContext context, PortfolioController portfolio, {DateTime? now}) {
    return TashilTransitions.showM3Dialog(
      context: context,
      barrierDismissible: true,
      builder: (_) => ExecutiveFinancialReportDialog(portfolio: portfolio, now: now),
    );
  }

  @override
  State<ExecutiveFinancialReportDialog> createState() =>
      _ExecutiveFinancialReportDialogState();
}

class _ExecutiveFinancialReportDialogState
    extends State<ExecutiveFinancialReportDialog> {
  late final DateTime _now = widget.now ?? DateTime.now();
  late final List<ReportPeriod> _periods = ReportPeriod.availableAt(_now);
  late ReportPeriod _selectedPeriod = _periods.first;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context);
    final isMobile = ResponsiveLayout.isMobile(context);
    final lang = LocaleController.languageCode;

    return Dialog(
      backgroundColor: theme.colorScheme.surface,
      insetPadding: EdgeInsets.all(isMobile ? 12 : 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Container(
        width: 1040,
        height: 780,
        padding: EdgeInsets.all(isMobile ? 16 : 24),
        child: ListenableBuilder(
          listenable: Listenable.merge([widget.portfolio, CountryController.currentCountry]),
          builder: (context, _) {
            final snapshot = widget.portfolio.snapshot;
            return Column(
              children: [
                // Top Header
                _buildHeader(loc),
                const SizedBox(height: 8),
                const TashilDivider.fullWidth(),
                const SizedBox(height: 14),

                // Content Area
                Expanded(
                  child: snapshot.isReady
                      ? _buildReportContent(snapshot, loc, lang)
                      : snapshot.isLoading
                          ? const Center(child: TashilLoadingIndicator(size: 48.0))
                          : TashilEmptyState(
                              icon: Icons.cloud_off_outlined,
                              title: loc.tr('ovLoadFailedTitle'),
                              message: loc.tr('ovLoadFailedMessage'),
                            ),
                ),
                const TashilDivider.cardAction(),
                const SizedBox(height: 12),

                // Bottom Multi-Format Export Actions
                if (snapshot.isReady) _buildBottomActionToolbar(snapshot, loc, lang),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildHeader(AppLocalizations loc) {
    final theme = Theme.of(context);

    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: theme.colorScheme.primary,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(Icons.analytics_rounded, color: theme.colorScheme.onPrimary, size: 22),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                loc.tr('executiveReportTitle'),
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                loc.tr('executiveReportSubtitle'),
                style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),

        // Period Selector dropdown / pills
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(10),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<ReportPeriod>(
              value: _selectedPeriod,
              dropdownColor: theme.colorScheme.surface,
              items: _periods
                  .map((p) => DropdownMenuItem(
                        value: p,
                        child: Text(
                          p.label,
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: theme.colorScheme.onSurface),
                        ),
                      ))
                  .toList(),
              onChanged: (val) {
                if (val != null) setState(() => _selectedPeriod = val);
              },
            ),
          ),
        ),
        const SizedBox(width: 8),
        TashilIconButton.close(
          onPressed: () => Navigator.of(context).pop(),
          tooltip: loc.tr('close'),
        ),
      ],
    );
  }

  ExecutiveFinancialReport _reportOf(PortfolioSnapshot snapshot) => ExecutiveFinancialReport.compute(
        snapshot,
        countryCode: CountryController.countryCode,
        period: _selectedPeriod,
        now: _now,
      );

  Widget _buildReportContent(PortfolioSnapshot snapshot, AppLocalizations loc, String lang) {
    final countryCode = CountryController.countryCode;
    final currency = countryCode == 'AE' ? loc.tr('currency_ae') : loc.tr('currency_eg');
    final report = _reportOf(snapshot);

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildExecutiveKpiCards(report, loc, lang, currency),
          const SizedBox(height: 18),
          _buildMonthlyBreakdownSection(report, loc, lang, currency),
          const SizedBox(height: 18),
          _buildExpiringLeasesSection(report, loc, lang, currency),
        ],
      ),
    );
  }

  Widget _buildExecutiveKpiCards(
    ExecutiveFinancialReport report,
    AppLocalizations loc,
    String lang,
    String currency,
  ) {
    final theme = Theme.of(context);
    final rate = report.collectionRate;
    String amount(double value) => CurrencyFormatter.formatAmount(value, langCode: lang);
    return LayoutBuilder(builder: (context, constraints) {
      final isCompact = constraints.maxWidth < 650;
      final cardWidth = isCompact ? (constraints.maxWidth - 12) / 2 : (constraints.maxWidth - 36) / 4;

      return Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          _buildKpiCard(
            title: loc.tr('grossRentalCollected'),
            value: '${amount(report.rentCollected)} $currency',
            subtitle: '${loc.tr('execRentDue')}: ${amount(report.rentDue)}',
            icon: Icons.account_balance_wallet_rounded,
            accentColor: theme.colorScheme.primary,
            width: cardWidth,
          ),
          _buildKpiCard(
            title: loc.tr('execNetToOwners'),
            value: '${amount(report.netToOwners)} $currency',
            subtitle: '${loc.tr('execFeesWithheld')}: ${amount(report.fees)}',
            icon: Icons.payments_rounded,
            accentColor: theme.colorScheme.secondary,
            width: cardWidth,
          ),
          _buildKpiCard(
            title: loc.tr('rentCollectionEfficiency'),
            value: rate == null ? '—' : '${rate.toStringAsFixed(1)}%',
            subtitle: '${loc.tr('totalOverdueArrearsKpi')}: ${amount(report.overdue)}',
            icon: Icons.verified_user_rounded,
            accentColor: theme.colorScheme.tertiary,
            width: cardWidth,
          ),
          _buildKpiCard(
            title: loc.tr('activeLeases'),
            value: '${report.activeLeases}',
            subtitle: '${loc.tr('expectedMonthlyRent')}: ${amount(report.monthlyRent)}',
            icon: Icons.description_rounded,
            accentColor: theme.colorScheme.primary,
            width: cardWidth,
          ),
        ],
      );
    });
  }

  Widget _buildKpiCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color accentColor,
    required double width,
  }) {
    final theme = Theme.of(context);
    return Container(
      width: width,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 16, color: accentColor),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // Shrinks instead of cutting digits off a large amount.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: theme.colorScheme.onSurface,
              ),
              maxLines: 1,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: TextStyle(fontSize: 10.5, color: theme.colorScheme.onSurfaceVariant),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildMonthlyBreakdownSection(
    ExecutiveFinancialReport report,
    AppLocalizations loc,
    String lang,
    String currency,
  ) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          loc.tr('execMonthlyRent'),
          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold, color: theme.colorScheme.onSurface),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: theme.colorScheme.outlineVariant),
          ),
          child: Column(
            children: report.months.map((item) {
              final month = Text(
                item.label(lang),
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: theme.colorScheme.onSurface),
              );
              final amounts = Text(
                '${CurrencyFormatter.formatAmount(item.collected, langCode: lang)} / ${CurrencyFormatter.formatAmount(item.due, langCode: lang)} $currency',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: theme.colorScheme.onSurface),
              );
              final bar = ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: item.due <= 0 ? 0 : (item.collected / item.due).clamp(0.0, 1.0),
                  minHeight: 8,
                  backgroundColor: theme.colorScheme.surfaceContainerHighest,
                  valueColor: AlwaysStoppedAnimation<Color>(theme.colorScheme.primary),
                ),
              );
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                // On a phone the bar goes under the amounts, so large ones still fit.
                child: ResponsiveLayout.isMobile(context)
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            spacing: 12,
                            children: [month, amounts],
                          ),
                          const SizedBox(height: 6),
                          bar,
                        ],
                      )
                    : Row(
                        children: [
                          SizedBox(width: 100, child: month),
                          Expanded(child: bar),
                          const SizedBox(width: 16),
                          amounts,
                        ],
                      ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  Widget _buildExpiringLeasesSection(
    ExecutiveFinancialReport report,
    AppLocalizations loc,
    String lang,
    String currency,
  ) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.warning_amber_rounded, size: 18, color: theme.colorScheme.error),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                loc.tr('leaseExpirationAlertsTitle'),
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold, color: theme.colorScheme.error),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (report.expiringLeases.isEmpty)
          Text(
            loc.tr('execNoExpiringLeases'),
            style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
          ),
        ...report.expiringLeases.map((item) {
          final lease = item.lease;
          final isMobile = ResponsiveLayout.isMobile(context);
          final rent = Text(
            '${CurrencyFormatter.formatAmount(lease.monthlyRent, langCode: lang)} $currency / ${loc.tr('perMonth')}',
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: theme.colorScheme.error),
          );
          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.errorContainer.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: theme.colorScheme.error.withValues(alpha: 0.4)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.error,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '${item.daysRemaining} ${loc.tr('daysRemaining')}',
                    style: TextStyle(color: theme.colorScheme.onError, fontSize: 10.5, fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        [
                          lease.propertyTitle.isEmpty ? lease.id : lease.propertyTitle,
                          if (lease.tenantName.isNotEmpty) '${loc.tr('tenantLabel')}: ${lease.tenantName}',
                        ].join(' • '),
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: theme.colorScheme.error),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        // Isolated left to right, or Arabic shows the date reversed.
                        '${loc.tr('leaseEndDate')}: \u2066${lease.endDate.substring(0, 10)}\u2069',
                        style: TextStyle(fontSize: 11, color: theme.colorScheme.onErrorContainer),
                      ),
                      if (isMobile) ...[const SizedBox(height: 2), rent],
                    ],
                  ),
                ),
                if (!isMobile) rent,
              ],
            ),
          );
        }),
      ],
    );
  }

  ExecutiveReportExport _exportOf(PortfolioSnapshot snapshot, AppLocalizations loc, String lang) => ExecutiveReportExport(
        report: _reportOf(snapshot),
        period: _selectedPeriod,
        countryCode: CountryController.countryCode,
        loc: loc,
        lang: lang,
      );

  Future<void> _exportCsv(ExecutiveReportExport export, AppLocalizations loc) async {
    final result = await FileExport.save(export.csvBytes(now: _now), name: export.fileName, mimeType: 'text/csv');
    if (!mounted) return;
    switch (result) {
      case FileExportResult.downloaded:
        TashilSnackBar.showSuccess(context: context, message: loc.tr('csvExportedNotification'));
      case FileExportResult.shared:
        break; // The share sheet was the answer.
      case FileExportResult.failed:
        TashilSnackBar.showError(context: context, message: loc.tr('execExportFailed'));
    }
  }

  Future<void> _shareOnWhatsApp(ExecutiveReportExport export, AppLocalizations loc) async {
    final opened = await ExecutiveFinancialReportDialog.openLink(export.whatsAppLink());
    if (!opened && mounted) {
      TashilSnackBar.showError(context: context, message: loc.tr('settingsAboutOpenFailed'));
    }
  }

  Widget _buildBottomActionToolbar(PortfolioSnapshot snapshot, AppLocalizations loc, String lang) {
    final csv = TashilButton(
      onPressed: () => _exportCsv(_exportOf(snapshot, loc, lang), loc),
      icon: Icons.table_chart_outlined,
      label: loc.tr('exportCsvBtn'),
      variant: TashilButtonVariant.filled,
    );
    final whatsApp = TashilButton.tonal(
      onPressed: () => _shareOnWhatsApp(_exportOf(snapshot, loc, lang), loc),
      icon: Icons.share_rounded,
      label: loc.tr('shareWhatsAppDigestBtn'),
    );
    // Side by side the labels are cut off on a phone.
    if (ResponsiveLayout.isMobile(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [csv, const SizedBox(height: 8), whatsApp],
      );
    }
    return Row(
      children: [
        Expanded(child: csv),
        const SizedBox(width: 8),
        Expanded(child: whatsApp),
      ],
    );
  }
}
