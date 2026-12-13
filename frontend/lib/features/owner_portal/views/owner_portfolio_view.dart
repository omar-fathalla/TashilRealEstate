import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/utils/latin_digits_formatter.dart';
import 'package:tashil_real_estate/core/utils/listing_numbers.dart';
import 'package:tashil_real_estate/features/owner_portal/models/managed_property_model.dart';
import 'package:tashil_real_estate/features/owner_portal/models/owner_portfolio.dart';
import 'package:tashil_real_estate/features/owner_portal/services/owner_portfolio_service.dart';
import 'package:tashil_real_estate/features/owner_portal/services/property_lifecycle_service.dart';

/// TAQ-453 (TAQ-192 option B): the portfolio dashboard inside the Owner portal. An investor uses an Owner
/// account, so this shows the owner's OWN listings with the real figures the server computed
/// (`Users/{uid}/portfolio_summary`). No sample data. A card exists only for a listing the owner still
/// has; a listing without a summary yet is pending; a stale summary keeps its last values.
/// Writes (or, with null, clears) the private purchase price of one of the owner's listings.
typedef PurchasePriceWriter = Future<void> Function(String propertyId, double? price);

/// The server's cap on a purchase price (backend MAX_PURCHASE_PRICE, firestore.rules).
const double maxPurchasePrice = 1e11;

final RegExp _mockListingId = RegExp(r'^prop-(eg|ae)-10\d$');

/// The owner's listings the portfolio covers: demo ids excluded (the server's own rule).
List<ManagedPropertyModel> portfolioListings(List<ManagedPropertyModel> all) =>
    all.where((p) => !_mockListingId.hasMatch(p.id)).toList();

/// True while the total cannot be trusted yet: no total, a listing without a ready summary, or a
/// total that covers a different number of listings (TAQ-460, Retest 23 O1). Shown as "calculating",
/// never as 0%.
bool portfolioTotalPending(List<ManagedPropertyModel> listings, OwnerPortfolio portfolio) {
  final total = portfolio.total;
  if (total == null || total.state == 'pending') return true;
  if (total.propertiesCount != listings.length) return true;
  return listings.any((p) => portfolio.properties[p.id] == null || portfolio.properties[p.id]!.isPending);
}

class OwnerPortfolioView extends StatefulWidget {
  const OwnerPortfolioView({super.key, this.properties, this.portfolio, this.onAdd, this.writePrice});

  /// The owner's listings (defaults to the Owner portal's own list).
  final ValueListenable<List<ManagedPropertyModel>>? properties;

  /// The server summary (defaults to [OwnerPortfolioService.watch] for the signed-in owner).
  final Stream<OwnerPortfolio>? portfolio;

  /// "Add" opens the normal listing flow (defaults to /fast-onboarding).
  final VoidCallback? onAdd;

  /// Saves the purchase price (defaults to a price-only update of the owner's private listing doc).
  final PurchasePriceWriter? writePrice;

  /// The default writer: `{purchasePrice, updatedAt}` only, as firestore.rules require; clearing
  /// deletes the field. Status, moderation and the public listing are not touched.
  static Future<void> savePurchasePrice(String propertyId, double? price) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) throw StateError('signed out');
    await FirebaseFirestore.instance.collection('Users').doc(uid).collection('properties').doc(propertyId).update({
      'purchasePrice': price ?? FieldValue.delete(),
      'updatedAt': DateTime.now().toIso8601String(),
    });
  }

  @override
  State<OwnerPortfolioView> createState() => _OwnerPortfolioViewState();
}

class _OwnerPortfolioViewState extends State<OwnerPortfolioView> {
  late final Stream<OwnerPortfolio> _stream;

  @override
  void initState() {
    super.initState();
    _stream = widget.portfolio ?? _defaultStream();
  }

  static Stream<OwnerPortfolio> _defaultStream() {
    String? uid;
    try {
      uid = FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      uid = null;
    }
    return uid == null ? const Stream.empty() : OwnerPortfolioService().watch(uid);
  }

  void _add() => widget.onAdd != null ? widget.onAdd!() : context.push('/fast-onboarding');

  @override
  Widget build(BuildContext context) {
    final listings = widget.properties ?? PropertyLifecycleService().propertiesNotifier;
    return ValueListenableBuilder<List<ManagedPropertyModel>>(
      valueListenable: listings,
      builder: (context, props, _) => StreamBuilder<OwnerPortfolio>(
        stream: _stream,
        builder: (context, snap) => _body(context, props, snap.data ?? const OwnerPortfolio()),
      ),
    );
  }

  Widget _body(BuildContext context, List<ManagedPropertyModel> all, OwnerPortfolio portfolio) {
    final props = portfolioListings(all);
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final updated = portfolio.total?.computedAt;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(loc.tr('ownerPortfolioTitle'), style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text(loc.tr('ownerPortfolioSubtitle'), style: theme.textTheme.bodySmall),
                  if (updated != null)
                    Text(loc.tr('ownerPortfolioLastUpdated').replaceAll('{time}', PortfolioFormat.time(updated)),
                        key: const Key('portfolioLastUpdated'), style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            FilledButton.icon(
              key: const Key('portfolioAdd'),
              onPressed: _add,
              icon: const Icon(Icons.add_home_outlined),
              label: Text(loc.tr('ownerPortfolioAddProperty')),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (props.isEmpty)
          Card(
            key: const Key('portfolioEmpty'),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(children: [
                const Icon(Icons.apartment_outlined, size: 40),
                const SizedBox(height: 8),
                Text(loc.tr('ownerPortfolioEmpty'), textAlign: TextAlign.center),
              ]),
            ),
          )
        else ...[
          _totals(context, loc, props.length, portfolioTotalPending(props, portfolio) ? null : portfolio.total),
          const SizedBox(height: 12),
          for (final p in props) _card(context, loc, p, portfolio.properties[p.id]),
        ],
      ],
    );
  }

  Widget _totals(BuildContext context, AppLocalizations loc, int count, PortfolioTotal? total) {
    final rows = <Widget>[
      _metric(loc.tr('ownerPortfolioListings'), '$count'),
    ];
    if (total == null) {
      rows.add(Text(loc.tr('ownerPortfolioPending'), key: const Key('portfolioTotalPending')));
    } else {
      final paid = total.byCurrency.entries.where((e) => e.value.rent > 0).toList()..sort((a, b) => a.key.compareTo(b.key));
      if (paid.isEmpty) {
        rows.add(Text(loc.tr('ownerPortfolioNoPaidRent'), key: const Key('portfolioTotalNoPaid')));
      } else {
        for (final e in paid) {
          rows.add(_metric(loc.tr('ownerPortfolioRent12m'), PortfolioFormat.money(e.value.rent, e.key)));
        }
      }
      rows.add(_metric(loc.tr('ownerPortfolioOccupancy'), PortfolioFormat.percent(total.occupancyPct)));
    }
    return Card(
      key: const Key('portfolioTotals'),
      child: Padding(padding: const EdgeInsets.all(16), child: Wrap(spacing: 24, runSpacing: 12, children: rows)),
    );
  }

  Widget _metric(String label, String value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [Text(label, style: const TextStyle(fontSize: 12)), Text(value, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))],
      );

  Widget _card(BuildContext context, AppLocalizations loc, ManagedPropertyModel p, PortfolioPropertySummary? s) {
    final lang = loc.locale.languageCode;
    final title = (s?.titles[lang] ?? s?.titles['en'] ?? p.titles[lang] ?? p.titles['en'] ?? p.titles.values.firstOrNull ?? p.id);
    final theme = Theme.of(context);
    final children = <Widget>[
      Row(children: [
        Expanded(child: Text(title, style: theme.textTheme.titleMedium, overflow: TextOverflow.ellipsis)),
        if (s != null && s.isHidden) Chip(label: Text(loc.tr('ownerPortfolioHidden')), visualDensity: VisualDensity.compact),
        if (s != null && s.isStale)
          Chip(key: Key('portfolioStale-${p.id}'), label: Text(loc.tr('ownerPortfolioStale')), visualDensity: VisualDensity.compact),
      ]),
      const SizedBox(height: 8),
    ];
    if (s == null || s.isPending) {
      children.add(Text(loc.tr('ownerPortfolioPending'), key: Key('portfolioPending-${p.id}')));
    } else {
      children.add(Wrap(spacing: 24, runSpacing: 8, children: [
        s.rent12m > 0
            ? _metric(loc.tr('ownerPortfolioRent12m'), PortfolioFormat.money(s.rent12m, s.currency))
            : Text(loc.tr('ownerPortfolioNoPaidRent'), key: Key('portfolioNoPaid-${p.id}')),
        KeyedSubtree(key: Key('portfolioYield-${p.id}'), child: _metric(loc.tr('ownerPortfolioYield'), PortfolioFormat.yieldText(s.grossYieldPct))),
        _metric(loc.tr('ownerPortfolioOccupancy'), PortfolioFormat.percent(s.occupancyPct)),
      ]));
      if (!s.purchasePriceSet) children.add(Text(loc.tr('ownerPortfolioNoPurchasePrice'), style: theme.textTheme.bodySmall));
      final others = s.otherCurrencies.where((c) => (s.byCurrency[c]?.rent ?? 0) > 0).toList();
      if (others.isNotEmpty) {
        children.add(Text(
            '${loc.tr('ownerPortfolioOtherCurrencies')}: ${others.map((c) => PortfolioFormat.money(s.byCurrency[c]!.rent, c)).join(' · ')}',
            style: theme.textTheme.bodySmall));
      }
      if (s.computedAt != null) {
        children.add(Text(loc.tr('ownerPortfolioLastUpdated').replaceAll('{time}', PortfolioFormat.time(s.computedAt!)),
            style: theme.textTheme.bodySmall));
      }
    }
    children.add(Align(
      alignment: AlignmentDirectional.centerEnd,
      child: TextButton.icon(
        key: Key('portfolioPrice-${p.id}'),
        onPressed: () => _editPrice(context, p),
        icon: const Icon(Icons.edit_outlined, size: 18),
        label: Text(loc.tr('ownerPortfolioEditPrice')),
      ),
    ));
    return Card(
      key: ValueKey('portfolio-card-${p.id}'),
      child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children)),
    );
  }

  /// The listing country's currency; the owner never picks one (TAQ-460).
  static String currencyFor(ManagedPropertyModel p) => p.countryCode == 'AE' ? 'AED' : 'EGP';

  Future<void> _editPrice(BuildContext context, ManagedPropertyModel p) async {
    final loc = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final result = await showDialog<_PriceResult>(
      context: context,
      builder: (_) => PurchasePriceDialog(initial: p.purchasePrice, currency: currencyFor(p)),
    );
    if (result == null || !mounted) return;
    try {
      await (widget.writePrice ?? OwnerPortfolioView.savePurchasePrice)(p.id, result.price);
      messenger?.showSnackBar(SnackBar(content: Text(loc.tr('ownerPortfolioPriceSaved'))));
    } catch (_) {
      messenger?.showSnackBar(SnackBar(content: Text(loc.tr('ownerPortfolioPriceFailed'))));
    }
  }
}

class _PriceResult {
  final double? price;
  const _PriceResult(this.price);
}

/// TAQ-460 (Retest 23 F2): sets the private purchase price on its own, without the listing form (whose
/// required fields blocked the save). The currency is the listing country's and is only shown.
class PurchasePriceDialog extends StatefulWidget {
  const PurchasePriceDialog({super.key, required this.currency, this.initial});
  final String currency;
  final double? initial;

  /// The price typed, or null when it is not a number in (0, [maxPurchasePrice]].
  static double? parse(String text) {
    final t = text.trim();
    if (t.startsWith('-') || t.startsWith('−')) return null;
    final v = ListingNumbers.amount(t);
    if (v == null || !v.isFinite || v <= 0 || v > maxPurchasePrice) return null;
    return v;
  }

  /// TAQ-475 (Retest 24 L2): the message for [text], or null when it is a valid price. A number
  /// above [maxPurchasePrice] says so instead of asking for "a number above 0".
  static String? errorKey(String text) {
    if (parse(text) != null) return null;
    final t = text.trim();
    final v = (t.startsWith('-') || t.startsWith('−')) ? null : ListingNumbers.amount(t);
    if (v != null && (v.isInfinite || v > maxPurchasePrice)) return 'ownerPortfolioPriceTooLarge';
    return 'ownerPortfolioPriceInvalid';
  }

  @override
  State<PurchasePriceDialog> createState() => _PurchasePriceDialogState();
}

class _PurchasePriceDialogState extends State<PurchasePriceDialog> {
  late final TextEditingController _ctrl;
  String? _error;

  @override
  void initState() {
    super.initState();
    final v = widget.initial;
    _ctrl = TextEditingController(text: v != null && v > 0 ? (v == v.roundToDouble() ? v.toInt().toString() : '$v') : '');
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _save() {
    final loc = AppLocalizations.of(context);
    final price = PurchasePriceDialog.parse(_ctrl.text);
    if (price == null) {
      setState(() => _error = loc.tr(PurchasePriceDialog.errorKey(_ctrl.text)!));
      return;
    }
    Navigator.of(context).pop(_PriceResult(price));
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final hasPrice = (widget.initial ?? 0) > 0;
    return AlertDialog(
      title: Text(loc.tr('ownerPortfolioEditPrice')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(loc.tr('ownerPortfolioPricePrivate'), style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 12),
          TextField(
            key: const Key('purchasePriceDialogField'),
            controller: _ctrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: const [LatinDigitsFormatter()],
            onSubmitted: (_) => _save(),
            decoration: InputDecoration(
              labelText: loc.tr('purchasePrice'),
              hintText: loc.tr('ownerPurchasePriceHint'),
              suffixText: widget.currency,
              errorText: _error,
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        if (hasPrice)
          TextButton(
            key: const Key('purchasePriceDialogClear'),
            onPressed: () => Navigator.of(context).pop(const _PriceResult(null)),
            child: Text(loc.tr('ownerPortfolioPriceClear')),
          ),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(loc.tr('cancel'))),
        FilledButton(key: const Key('purchasePriceDialogSave'), onPressed: _save, child: Text(loc.tr('save'))),
      ],
    );
  }
}
