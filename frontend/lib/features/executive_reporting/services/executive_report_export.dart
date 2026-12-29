import 'dart:convert';
import 'dart:typed_data';

import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/utils/currency_formatter.dart';

import '../models/executive_report_model.dart';

/// The executive report as a CSV file and as a WhatsApp message (TAQ-543). Both carry exactly the
/// figures on screen.
class ExecutiveReportExport {
  final ExecutiveFinancialReport report;
  final ReportPeriod period;
  final String countryCode;
  final AppLocalizations loc;
  final String lang;

  const ExecutiveReportExport({
    required this.report,
    required this.period,
    required this.countryCode,
    required this.loc,
    required this.lang,
  });

  String get _currency => countryCode == 'EG' ? 'EGP' : 'AED';

  String get fileName => 'tashil-executive-report-$countryCode-${period.label.replaceAll(' ', '-')}.csv';

  /// UTF-8 with a byte order mark: without it Excel shows Arabic and Hindi as garbage.
  Uint8List csvBytes({required DateTime now}) => Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(csv(now: now))]);

  String csv({required DateTime now}) {
    final rate = report.collectionRate;
    final rows = <List<Object>>[
      [loc.tr('executiveReportTitle')],
      [loc.tr('execPeriod'), period.label],
      [loc.tr('currencyLabel'), _currency],
      [loc.tr('execReportDate'), _day(now)],
      [],
      [loc.tr('execRentDue'), _Money(report.rentDue)],
      [loc.tr('grossRentalCollected'), _Money(report.rentCollected)],
      [loc.tr('execFeesWithheld'), _Money(report.fees)],
      [loc.tr('execNetToOwners'), _Money(report.netToOwners)],
      [loc.tr('totalOverdueArrearsKpi'), _Money(report.overdue)],
      ['${loc.tr('rentCollectionEfficiency')} (%)', if (rate != null) rate.toStringAsFixed(1)],
      [loc.tr('activeLeases'), report.activeLeases],
      [loc.tr('expectedMonthlyRent'), _Money(report.monthlyRent)],
      [],
      [loc.tr('execMonth'), loc.tr('execRentDue'), loc.tr('grossRentalCollected')],
      for (final m in report.months) [m.label(lang), _Money(m.due), _Money(m.collected)],
      [],
      [loc.tr('leaseExpirationAlertsTitle')],
      [loc.tr('unit'), loc.tr('tenantLabel'), loc.tr('leaseEndDate'), loc.tr('daysRemaining'), loc.tr('monthlyRent')],
      for (final e in report.expiringLeases)
        [
          e.lease.propertyTitle.isEmpty ? e.lease.id : e.lease.propertyTitle,
          e.lease.tenantName,
          _day(e.endDate),
          e.daysRemaining,
          _Money(e.lease.monthlyRent),
        ],
    ];
    return rows.map((row) => '${row.map(_cell).join(',')}\r\n').join();
  }

  /// Totals only: a message is easily forwarded, so it names no tenant or property.
  String whatsAppMessage() {
    final currency = loc.tr(countryCode == 'EG' ? 'currency_eg' : 'currency_ae');
    String money(double value) => '${CurrencyFormatter.formatAmount(value, langCode: lang)} $currency';
    final rate = report.collectionRate;
    return [
      '*${loc.tr('executiveReportTitle')}*',
      '${loc.tr('execPeriod')}: ${period.label}',
      '',
      '${loc.tr('execRentDue')}: ${money(report.rentDue)}',
      '${loc.tr('grossRentalCollected')}: ${money(report.rentCollected)}',
      '${loc.tr('execNetToOwners')}: ${money(report.netToOwners)}',
      '${loc.tr('totalOverdueArrearsKpi')}: ${money(report.overdue)}',
      if (rate != null) '${loc.tr('rentCollectionEfficiency')}: ${rate.toStringAsFixed(1)}%',
      '${loc.tr('activeLeases')}: ${report.activeLeases}',
    ].join('\n');
  }

  Uri whatsAppLink() => Uri.parse('https://wa.me/?text=${Uri.encodeComponent(whatsAppMessage())}');

  static String _day(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String _cell(Object value) {
    if (value is _Money) return value.amount.toStringAsFixed(2);
    if (value is num) return '$value';
    var text = value as String;
    // Names are typed by users: a spreadsheet would run one that starts like a formula.
    if (RegExp(r'^\s*[=+\-@]|^[\t\r\n]').hasMatch(text)) text = "'$text";
    return RegExp('[",\r\n]').hasMatch(text) ? '"${text.replaceAll('"', '""')}"' : text;
  }
}

/// Marks an amount: on web an int is also a double, so the type alone cannot tell 2 leases from 2.00.
class _Money {
  final double amount;

  const _Money(this.amount);
}
