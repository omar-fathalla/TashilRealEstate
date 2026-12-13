import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/utils/currency_formatter.dart';
import 'package:tashil_real_estate/features/lease_builder/models/lease_contract_model.dart';

/// TAQ-479 (Retest 24 L-mixsum): the Contracts screen total of active monthly rent, one line per
/// currency. A lease in another currency than the selected country's is never added into the country's
/// currency (12,000 EGP + 4,000 AED used to read "16,000 AED").
///
/// [entries] are (currencyCode, monthlyAmount) pairs; a blank code counts in [countryCurrency]. The
/// country's currency comes first and is dropped only when it is 0 and another currency has a total.
Map<String, double> groupMonthlyRentByCurrency(
  Iterable<(String, double)> entries, {
  required String countryCurrency,
}) {
  final totals = <String, double>{countryCurrency: 0};
  for (final (code, amount) in entries) {
    final key = code.trim().isEmpty ? countryCurrency : code.trim().toUpperCase();
    totals[key] = (totals[key] ?? 0) + amount;
  }
  if (totals.length > 1 && totals[countryCurrency] == 0) totals.remove(countryCurrency);
  return totals;
}

/// Active leases of [contracts] grouped by their own currency (see [groupMonthlyRentByCurrency]).
Map<String, double> activeMonthlyRentByCurrency(
  Iterable<LeaseContractModel> contracts, {
  required String countryCurrency,
}) =>
    groupMonthlyRentByCurrency(
      contracts
          .where((c) => c.status == 'active')
          .map((c) => (c.financialTerms.currencyCode, c.financialTerms.monthlyRentEquivalent)),
      countryCurrency: countryCurrency,
    );

/// The shown currency of a lease amount: the app's AED/EGP labels, any other code as it is.
String leaseCurrencyLabel(AppLocalizations loc, String code, {required String fallback}) {
  switch (code.trim().toUpperCase()) {
    case 'AED':
      return loc.tr('currency_ae');
    case 'EGP':
      return loc.tr('currency_eg');
    case '':
      return fallback;
    default:
      return code.trim().toUpperCase();
  }
}

/// "12,000 EGP · 4,000 AED": one amount per currency, in the map's order.
String formatRentByCurrency(
  Map<String, double> totals, {
  required String lang,
  required String Function(String code) label,
}) =>
    totals.entries
        .map((e) => '${CurrencyFormatter.formatAmount(e.value, langCode: lang)} ${label(e.key)}')
        .join(' · ');
