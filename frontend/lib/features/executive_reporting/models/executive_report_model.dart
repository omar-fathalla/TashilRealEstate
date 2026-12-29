import 'package:tashil_real_estate/features/financial_kpi_dashboard/services/financial_kpi_service.dart';
import 'package:tashil_real_estate/features/portfolio/models/portfolio_models.dart';
import 'package:tashil_real_estate/features/portfolio/services/portfolio_controller.dart';
import 'package:tashil_real_estate/features/portfolio/services/rent_schedule_builder.dart';

/// The months a report covers: a quarter, or a whole year when [quarter] is null.
class ReportPeriod {
  final int year;
  final int? quarter;

  const ReportPeriod(this.year, [this.quarter]);

  String get label => quarter == null ? '$year' : 'Q$quarter $year';

  int get firstMonth => quarter == null ? 1 : (quarter! - 1) * 3 + 1;
  int get lastMonth => quarter == null ? 12 : quarter! * 3;

  /// The current quarter first, then the three before it, then the current year. Rent rows go back
  /// 12 months, so an older period would be incomplete.
  static List<ReportPeriod> availableAt(DateTime now) {
    final periods = <ReportPeriod>[];
    var year = now.year;
    var quarter = (now.month - 1) ~/ 3 + 1;
    for (var i = 0; i < 4; i++) {
      periods.add(ReportPeriod(year, quarter));
      quarter--;
      if (quarter == 0) {
        quarter = 4;
        year--;
      }
    }
    return [...periods, ReportPeriod(now.year)];
  }

  @override
  bool operator ==(Object other) => other is ReportPeriod && other.year == year && other.quarter == quarter;

  @override
  int get hashCode => Object.hash(year, quarter);
}

/// The rent that fell due in one month, and how much of it is paid.
class ReportMonth {
  final int year;
  final int month;
  final double due;
  final double collected;

  const ReportMonth({required this.year, required this.month, required this.due, required this.collected});

  String label(String lang) => '${FinancialKpiService.monthName(month, lang)} $year';
}

/// An active lease that ends within [ExecutiveFinancialReport.expiryWindowDays].
class ExpiringLease {
  final PortfolioLease lease;
  final DateTime endDate;
  final int daysRemaining;

  const ExpiringLease({required this.lease, required this.endDate, required this.daysRemaining});
}

/// The executive report (TAQ-542), computed only from the manager's real leases and payments, with
/// the same rent rows as the financial dashboard. What the platform holds no data for (valuation,
/// expenses, cap rate, forecasts) is left out, never estimated.
class ExecutiveFinancialReport {
  static const int expiryWindowDays = 90;

  /// Rent due in the period, paid or not.
  final double rentDue;
  final double rentCollected;
  final double overdue;

  /// The collected rent less the fees the server withheld.
  final double netToOwners;

  /// The leases active now, and their monthly rent.
  final int activeLeases;
  final double monthlyRent;
  final List<ReportMonth> months;
  final List<ExpiringLease> expiringLeases;

  const ExecutiveFinancialReport({
    required this.rentDue,
    required this.rentCollected,
    required this.overdue,
    required this.netToOwners,
    required this.activeLeases,
    required this.monthlyRent,
    required this.months,
    required this.expiringLeases,
  });

  double get fees => rentCollected - netToOwners;

  /// Percent of the period's due rent that is paid, or null when nothing was due.
  double? get collectionRate => rentDue <= 0 ? null : rentCollected / rentDue * 100;

  factory ExecutiveFinancialReport.compute(
    PortfolioSnapshot snapshot, {
    required String countryCode,
    required ReportPeriod period,
    required DateTime now,
  }) {
    final rows = RentScheduleBuilder.build(snapshot, now: now).where((r) => r.countryCode == countryCode).toList();

    var rentDue = 0.0, rentCollected = 0.0, overdue = 0.0, netToOwners = 0.0;
    final months = <ReportMonth>[];
    for (var month = period.firstMonth; month <= period.lastMonth; month++) {
      final key = RentScheduleBuilder.periodOf(DateTime(period.year, month));
      final inMonth = rows.where((r) => r.monthKey == key).toList();
      final isFuture = DateTime(period.year, month).isAfter(now);
      if (isFuture && inMonth.isEmpty) continue;
      var due = 0.0, collected = 0.0;
      for (final row in inMonth) {
        due += row.baseAmount;
        if (row.status == 'paid') {
          collected += row.baseAmount;
          netToOwners += row.netPayoutToOwner;
        } else if (row.status == 'overdue') {
          overdue += row.baseAmount;
        }
      }
      rentDue += due;
      rentCollected += collected;
      months.add(ReportMonth(year: period.year, month: month, due: due, collected: collected));
    }

    final active = snapshot.leases.where((l) => l.isActive && l.countryCode == countryCode).toList();
    final today = DateTime.utc(now.year, now.month, now.day);
    final expiring = <ExpiringLease>[];
    for (final lease in active) {
      final end = DateTime.tryParse(lease.endDate.length >= 10 ? lease.endDate.substring(0, 10) : '');
      if (end == null) continue;
      // Counted in UTC, so a clock change does not shorten a day.
      final days = DateTime.utc(end.year, end.month, end.day).difference(today).inDays;
      if (days < 0 || days > expiryWindowDays) continue;
      expiring.add(ExpiringLease(lease: lease, endDate: end, daysRemaining: days));
    }
    expiring.sort((a, b) => a.daysRemaining.compareTo(b.daysRemaining));

    return ExecutiveFinancialReport(
      rentDue: rentDue,
      rentCollected: rentCollected,
      overdue: overdue,
      netToOwners: netToOwners,
      activeLeases: active.length,
      monthlyRent: active.fold(0.0, (sum, l) => sum + l.monthlyRent),
      months: months,
      expiringLeases: expiring,
    );
  }
}
