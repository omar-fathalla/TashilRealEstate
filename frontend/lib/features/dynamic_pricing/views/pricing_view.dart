import 'package:flutter/material.dart';
import 'package:tashil_real_estate/core/design_system/buttons/tashil_buttons.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/utils/responsive_layout.dart';
import 'package:tashil_real_estate/features/dynamic_pricing/widgets/dynamic_pricing_tab_view.dart';
import 'package:tashil_real_estate/features/dynamic_pricing/widgets/dynamic_yield_curve_tab_view.dart';

/// TAQ-460 (Retest 23 O2): Dynamic Pricing as its own "Pricing" item in the Owner, Agency and
/// SuperAdmin portals. It used to be a tab of the sample investor dashboard, which is gone.
/// Two views: the optimizer and the full yield curve.
class PricingView extends StatefulWidget {
  const PricingView({super.key});

  @override
  State<PricingView> createState() => _PricingViewState();
}

class _PricingViewState extends State<PricingView> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isMobile = ResponsiveLayout.isMobile(context);
    return SingleChildScrollView(
      key: const Key('pricingView'),
      padding: EdgeInsets.all(isMobile ? 16 : 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(loc.tr('navPricing'), style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Container(
            key: const Key('pricingSampleNotice'),
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: scheme.tertiaryContainer, borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              Icon(Icons.info_outline_rounded, size: 20, color: scheme.onTertiaryContainer),
              const SizedBox(width: 10),
              Expanded(child: Text(loc.tr('pricingSampleNotice'), style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onTertiaryContainer))),
            ]),
          ),
          const SizedBox(height: 16),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: TashilConnectedButtonGroup<int>(
              selectedValue: _tab,
              onSelectionChanged: (t) => setState(() => _tab = t),
              segments: [
                TashilConnectedButtonSegment<int>(value: 0, label: loc.tr('dynamicYieldOptimizerTitle'), icon: Icons.bolt_rounded),
                TashilConnectedButtonSegment<int>(value: 1, label: loc.tr('fullInteractiveCurveTab'), icon: Icons.show_chart_rounded),
              ],
            ),
          ),
          const SizedBox(height: 20),
          KeyedSubtree(
            key: ValueKey<int>(_tab),
            child: _tab == 0
                ? DynamicPricingTabView(onOpenFullYieldCurve: () => setState(() => _tab = 1))
                : const DynamicYieldCurveTabView(),
          ),
        ],
      ),
    );
  }
}
