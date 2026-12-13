import 'package:cloud_firestore/cloud_firestore.dart';

/// TAQ-453: the server-written portfolio summary of the owner's own listings
/// (`Users/{uid}/portfolio_summary/{propertyId}` and `_total`, see backend/portfolio_summary.js).
/// The client only reads it; the rules deny every client write.
class PortfolioCurrencyTotal {
  final double rent;
  final int months;
  const PortfolioCurrencyTotal(this.rent, this.months);

  static Map<String, PortfolioCurrencyTotal> parse(Object? raw) {
    final out = <String, PortfolioCurrencyTotal>{};
    if (raw is! Map) return out;
    raw.forEach((code, v) {
      if (code is! String || v is! Map) return;
      out[code] = PortfolioCurrencyTotal(_num(v['rent_paid_12m']) ?? 0, (_num(v['months_paid_12m']) ?? 0).toInt());
    });
    return out;
  }
}

double? _num(Object? v) => v is num && v.isFinite ? v.toDouble() : null;
DateTime? _time(Object? v) => v is Timestamp ? v.toDate() : (v is DateTime ? v : null);

class PortfolioPropertySummary {
  final String propertyId;
  final Map<String, String> titles;
  final String currency;
  final String listingStatus;
  final String state;
  final double rent12m;
  final int months12m;
  final Map<String, PortfolioCurrencyTotal> byCurrency;
  final List<String> otherCurrencies;
  final double occupancyPct;
  final bool hasLiveLease;
  final bool purchasePriceSet;
  final double? grossYieldPct;
  final DateTime? computedAt;

  const PortfolioPropertySummary({
    required this.propertyId,
    this.titles = const {},
    this.currency = 'EGP',
    this.listingStatus = 'unpublished',
    this.state = 'ready',
    this.rent12m = 0,
    this.months12m = 0,
    this.byCurrency = const {},
    this.otherCurrencies = const [],
    this.occupancyPct = 0,
    this.hasLiveLease = false,
    this.purchasePriceSet = false,
    this.grossYieldPct,
    this.computedAt,
  });

  bool get isStale => state == 'stale';
  bool get isPending => state == 'pending';
  bool get isHidden => listingStatus == 'hidden';
  bool get hasPaidRent => byCurrency.values.any((t) => t.rent > 0);

  factory PortfolioPropertySummary.fromMap(String id, Map<String, dynamic> m) {
    final titles = <String, String>{};
    final rawTitles = m['titles'];
    if (rawTitles is Map) rawTitles.forEach((k, v) { if (k is String && v is String) titles[k] = v; });
    return PortfolioPropertySummary(
      propertyId: id,
      titles: titles,
      currency: m['currency'] is String ? m['currency'] as String : 'EGP',
      listingStatus: m['listing_status'] is String ? m['listing_status'] as String : 'unpublished',
      state: m['state'] is String ? m['state'] as String : 'pending',
      rent12m: _num(m['rent_paid_12m']) ?? 0,
      months12m: (_num(m['months_paid_12m']) ?? 0).toInt(),
      byCurrency: PortfolioCurrencyTotal.parse(m['by_currency']),
      otherCurrencies: (m['other_currencies'] is List) ? (m['other_currencies'] as List).whereType<String>().toList() : const [],
      occupancyPct: _num(m['occupancy_pct']) ?? 0,
      hasLiveLease: m['has_live_lease'] == true,
      purchasePriceSet: m['purchase_price_set'] == true,
      grossYieldPct: _num(m['gross_yield_pct']),
      computedAt: _time(m['computed_at']),
    );
  }
}

class PortfolioTotal {
  final int propertiesCount;
  final Map<String, PortfolioCurrencyTotal> byCurrency;
  final double occupancyPct;
  final String state;
  final DateTime? computedAt;
  const PortfolioTotal({this.propertiesCount = 0, this.byCurrency = const {}, this.occupancyPct = 0, this.state = 'ready', this.computedAt});

  factory PortfolioTotal.fromMap(Map<String, dynamic> m) => PortfolioTotal(
        propertiesCount: (_num(m['properties_count']) ?? 0).toInt(),
        byCurrency: PortfolioCurrencyTotal.parse(m['by_currency']),
        occupancyPct: _num(m['occupancy_pct']) ?? 0,
        state: m['state'] is String ? m['state'] as String : 'ready',
        computedAt: _time(m['computed_at']),
      );
}

class OwnerPortfolio {
  final Map<String, PortfolioPropertySummary> properties;
  final PortfolioTotal? total;
  const OwnerPortfolio({this.properties = const {}, this.total});

  static const totalId = '_total';

  factory OwnerPortfolio.fromDocs(Iterable<MapEntry<String, Map<String, dynamic>>> docs) {
    final props = <String, PortfolioPropertySummary>{};
    PortfolioTotal? total;
    for (final d in docs) {
      if (d.key == totalId) {
        total = PortfolioTotal.fromMap(d.value);
      } else if (!d.key.startsWith('_')) {
        // TAQ-460: other "_" docs (e.g. `_heal`, the server's self-heal claim) are bookkeeping, not a listing.
        props[d.key] = PortfolioPropertySummary.fromMap(d.key, d.value);
      }
    }
    return OwnerPortfolio(properties: props, total: total);
  }
}

/// Display rules that never show ∞, NaN or a negative / absurd yield (User Test point 2).
class PortfolioFormat {
  static const dash = '—';
  static const maxYieldPct = 1000.0;

  static String yieldText(double? pct) {
    if (pct == null || !pct.isFinite || pct < 0 || pct > maxYieldPct) return dash;
    return '${pct.toStringAsFixed(2)}%';
  }

  static String money(double amount, String currency) {
    if (!amount.isFinite) return dash;
    final whole = amount.round().abs().toString();
    final buf = StringBuffer();
    for (var i = 0; i < whole.length; i++) {
      if (i > 0 && (whole.length - i) % 3 == 0) buf.write(',');
      buf.write(whole[i]);
    }
    return '${amount < 0 ? '-' : ''}$buf $currency';
  }

  static String percent(double pct) => pct.isFinite ? '${pct.toStringAsFixed(0)}%' : dash;

  static String time(DateTime t) {
    final l = t.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${l.year}-${two(l.month)}-${two(l.day)} ${two(l.hour)}:${two(l.minute)}';
  }
}