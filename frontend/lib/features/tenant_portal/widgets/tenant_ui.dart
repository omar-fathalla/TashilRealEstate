import 'package:flutter/material.dart';

import '../../../core/localization/app_localizations.dart';
import '../../../core/localization/locale_controller.dart';
import '../../../core/utils/currency_formatter.dart';

/// "8,500 د.إ" in the active language. The currency comes from the record, never from a switcher.
String formatMoney(BuildContext context, double amount, String currencyCode) {
  final loc = AppLocalizations.of(context);
  final word = loc.tr(currencyCode.toUpperCase() == 'EGP' ? 'currency_eg' : 'currency_ae');
  return '${CurrencyFormatter.formatAmount(amount, langCode: LocaleController.languageCode)} $word';
}

/// TAQ-244: one date of a lease period, in its own left-to-right isolate (U+2066 … U+2069) so the
/// bidi algorithm can never reorder its digits. A missing date shows as "—".
String _isolatedDate(String date) => date.isEmpty ? '—' : '\u2066$date\u2069';

/// TAQ-244: the one-line lease period for left-to-right layouts: "From 2026-12-01 to 2027-11-30",
/// "2026-12-01 से 2027-11-30 तक". The start date paints left of the end date; no arrows.
String leasePeriodText(AppLocalizations loc, String start, String end) => loc
    .tr('leasePeriodRange')
    .replaceAll('{0}', _isolatedDate(start))
    .replaceAll('{1}', _isolatedDate(end));

/// TAQ-244: the two lines of the lease period for right-to-left layouts, start line first:
/// ("من 2026-12-01", "إلى 2027-11-30"). Each line is a natural RTL line; only the date is isolated.
(String, String) leasePeriodLines(AppLocalizations loc, String start, String end) => (
      loc.tr('leasePeriodFrom').replaceAll('{0}', _isolatedDate(start)),
      loc.tr('leasePeriodTo').replaceAll('{0}', _isolatedDate(end)),
    );

/// TAQ-244: the logical sentence screen readers get, "من 2026-12-01 إلى 2027-11-30" (no isolates).
String leasePeriodSemantics(AppLocalizations loc, String start, String end) => loc
    .tr('leasePeriodRange')
    .replaceAll('{0}', start.isEmpty ? '—' : start)
    .replaceAll('{1}', end.isEmpty ? '—' : end);

/// TAQ-244: the value of the «مدة العقد» / "Lease Period" row.
///
/// In RTL (Arabic) it is two natural right-to-left lines, "من start" above "إلى end". A
/// left-to-right scan of the screen then meets the start before the end (top to bottom), and an
/// Arabic reader reads each line in its natural order. Forcing one Arabic sentence LTR was rejected:
/// read right to left it meets the end date first. In LTR it is one line, start left of end.
class LeasePeriodValue extends StatelessWidget {
  final String start;
  final String end;
  const LeasePeriodValue({super.key, required this.start, required this.end});

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final Widget value;
    if (Directionality.of(context) == TextDirection.rtl) {
      final (from, to) = leasePeriodLines(loc, start, end);
      value = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(from, textAlign: TextAlign.end, style: TenantDetailRow.valueStyle),
          Text(to, textAlign: TextAlign.end, style: TenantDetailRow.valueStyle),
        ],
      );
    } else {
      value = Text(leasePeriodText(loc, start, end), textAlign: TextAlign.end, style: TenantDetailRow.valueStyle);
    }
    return Semantics(
      container: true,
      label: leasePeriodSemantics(loc, start, end),
      excludeSemantics: true,
      child: value,
    );
  }
}

enum TenantTone { good, warn, bad, neutral }

class TenantChip extends StatelessWidget {
  final String label;
  final TenantTone tone;
  const TenantChip({super.key, required this.label, this.tone = TenantTone.neutral});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (background, foreground) = switch (tone) {
      TenantTone.good => (scheme.primaryContainer, scheme.onPrimaryContainer),
      TenantTone.warn => (scheme.tertiaryContainer, scheme.onTertiaryContainer),
      TenantTone.bad => (scheme.errorContainer, scheme.onErrorContainer),
      TenantTone.neutral => (scheme.secondaryContainer, scheme.onSecondaryContainer),
    };
    return Container(
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(20)),
      child: Text(label, style: TextStyle(color: foreground, fontSize: 11, fontWeight: FontWeight.bold)),
    );
  }
}

TenantTone toneForStatus(String status) {
  switch (status) {
    case 'active':
    case 'paid':
    case 'confirmed':
    case 'approved':
      return TenantTone.good;
    case 'pending':
    case 'pending_tenant_approval':
      return TenantTone.warn;
    case 'failed':
    case 'rejected':
    case 'declined':
    case 'terminated':
      return TenantTone.bad;
    default:
      return TenantTone.neutral;
  }
}

class TenantSectionTitle extends StatelessWidget {
  final String text;
  const TenantSectionTitle(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(top: 24, bottom: 12),
      child: Text(text, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
    );
  }
}

class TenantDetailRow extends StatelessWidget {
  final String label;
  final String value;

  /// Replaces the [value] text when set (TAQ-244: the two-line lease period).
  final Widget? valueWidget;

  static const valueStyle = TextStyle(fontWeight: FontWeight.bold, fontSize: 13);

  const TenantDetailRow(this.label, this.value, {super.key}) : valueWidget = null;
  const TenantDetailRow.custom(this.label, Widget this.valueWidget, {super.key}) : value = '';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13)),
          const SizedBox(width: 12),
          Flexible(child: valueWidget ?? Text(value, textAlign: TextAlign.end, style: valueStyle)),
        ],
      ),
    );
  }
}
