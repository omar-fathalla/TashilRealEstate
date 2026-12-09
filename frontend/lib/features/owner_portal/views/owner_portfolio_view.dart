import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/features/owner_portal/models/managed_property_model.dart';
import 'package:tashil_real_estate/features/owner_portal/models/owner_portfolio.dart';
import 'package:tashil_real_estate/features/owner_portal/services/owner_portfolio_service.dart';
import 'package:tashil_real_estate/features/owner_portal/services/property_lifecycle_service.dart';

/// TAQ-453 (TAQ-192 option B): the portfolio dashboard inside the Owner portal. An investor uses an Owner
/// account, so this shows the owner's OWN listings with the real figures the server computed
/// (`Users/{uid}/portfolio_summary`). No sample data. A card exists only for a listing the owner still
/// has; a listing without a summary yet is pending; a stale summary keeps its last values.
class OwnerPortfolioView extends StatefulWidget {
  const OwnerPortfolioView({super.key, this.properties, this.portfolio, this.onAdd});

  /// The owner's listings (defaults to the Owner portal's own list).
  final ValueListenable<List<ManagedPropertyModel>>? properties;

  /// The server summary (defaults to [OwnerPortfolioService.watch] for the signed-in owner).
  final Stream<OwnerPortfolio>? portfolio;

  /// "Add" opens the normal listing flow (defaults to /fast-onboarding).
  final VoidCallback? onAdd;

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

  Widget _body(BuildContext context, List<ManagedPropertyModel> props, OwnerPortfolio portfolio) {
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
          _totals(context, loc, props.length, portfolio.total),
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
    return Card(
      key: ValueKey('portfolio-card-${p.id}'),
      child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children)),
    );
  }
}