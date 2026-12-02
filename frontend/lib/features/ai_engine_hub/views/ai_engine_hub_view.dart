import 'package:flutter/material.dart';
import '../../../core/design_system/buttons/tashil_buttons.dart';
import '../../../core/design_system/cards/tashil_cards.dart';
import '../../../core/localization/app_localizations.dart';
import '../../../core/localization/locale_controller.dart';
import '../../../core/utils/responsive_layout.dart';
import '../models/ai_model_definition.dart';
import '../../../core/widgets/active_ai_model_text.dart';
import '../services/ai_engine_config_controller.dart';

/// Full-featured Material Design 3 AI Models & Engine Hub View for Super Admin.
/// TAQ-300: read-only overview of where each AI feature is used. The model is set on the server;
/// token consumption, latency, and budget expenditure insights.
class AiEngineHubView extends StatefulWidget {
  const AiEngineHubView({super.key});

  @override
  State<AiEngineHubView> createState() => _AiEngineHubViewState();
}

class _AiEngineHubViewState extends State<AiEngineHubView> {
  final AiEngineConfigController _controller = AiEngineConfigController();
  String _activeCategoryFilter = 'ALL';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final loc = AppLocalizations.of(context);
    final isMobile = ResponsiveLayout.isMobile(context);
    final isTablet = ResponsiveLayout.isTablet(context);
    final lang = LocaleController.languageCode;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final categories = _getFilteredCategories();

        return SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: isMobile ? 12 : (isTablet ? 20 : 28),
            vertical: 24,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1300),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. Top Header Banner & Insights
                  _buildHeaderSection(context, loc, colorScheme, isMobile),

                  const SizedBox(height: 24),

                  // 2. Filter Category Bar (TashilConnectedButtonGroup)
                  _buildFilterBar(context, loc, colorScheme, isMobile),

                  const SizedBox(height: 20),

                  // 3. Service cards (read-only; the server picks the model)
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: categories.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 20),
                    itemBuilder: (context, index) {
                      final category = categories[index];
                      return _buildServiceCard(context, category, loc, colorScheme, isMobile, lang);
                    },
                  ),

                  const SizedBox(height: 40),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  List<AiServiceCategory> _getFilteredCategories() {
    final all = _controller.categories;
    switch (_activeCategoryFilter) {
      case 'TEXT':
        return all
            .where((c) =>
                c.serviceType == AiServiceType.propertyIngestion ||
                c.serviceType == AiServiceType.marketingCopywriting)
            .toList();
      case 'VALUATION_SEARCH':
        return all
            .where((c) =>
                c.serviceType == AiServiceType.smartValuation ||
                c.serviceType == AiServiceType.semanticSearch)
            .toList();
      case 'LEGAL_VISION':
        return all
            .where((c) =>
                c.serviceType == AiServiceType.legalAdvisor ||
                c.serviceType == AiServiceType.virtualStaging)
            .toList();
      default:
        return all;
    }
  }

  /// Section 1: Hero KPI Header Card
  Widget _buildHeaderSection(
    BuildContext context,
    AppLocalizations loc,
    ColorScheme colorScheme,
    bool isMobile,
  ) {
    return Container(
      padding: EdgeInsets.all(isMobile ? 16 : 24),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.6)),
        boxShadow: [
          BoxShadow(
            color: colorScheme.shadow.withValues(alpha: 0.05),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Title & Reset Action Row
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(Icons.smart_toy_rounded, color: colorScheme.onPrimaryContainer, size: 28),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          loc.tr('aiEngineHubTitle'),
                          style: TextStyle(
                            fontSize: isMobile ? 18 : 22,
                            fontWeight: FontWeight.bold,
                            color: colorScheme.onSurface,
                            letterSpacing: -0.5,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: colorScheme.tertiaryContainer,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'Gemini AI',
                            style: TextStyle(
                              color: colorScheme.onTertiaryContainer,
                              fontSize: 10.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      loc.tr('aiEngineHubSubtitle'),
                      style: TextStyle(
                        fontSize: isMobile ? 12 : 13.5,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Section 2: Category Connected Button Group Filter
  Widget _buildFilterBar(
    BuildContext context,
    AppLocalizations loc,
    ColorScheme colorScheme,
    bool isMobile,
  ) {
    return TashilConnectedButtonGroup<String>(
      selectedValue: _activeCategoryFilter,
      onSelectionChanged: (val) => setState(() => _activeCategoryFilter = val),
      segments: [
        TashilConnectedButtonSegment<String>(
          value: 'ALL',
          label: loc.tr('allAiServicesFilter'),
          icon: Icons.apps_rounded,
        ),
        TashilConnectedButtonSegment<String>(
          value: 'TEXT',
          label: loc.tr('textAndIngestionFilter'),
          icon: Icons.edit_note_rounded,
        ),
        TashilConnectedButtonSegment<String>(
          value: 'VALUATION_SEARCH',
          label: loc.tr('valuationAndSearchFilter'),
          icon: Icons.query_stats_rounded,
        ),
        TashilConnectedButtonSegment<String>(
          value: 'LEGAL_VISION',
          label: loc.tr('legalAndVisionFilter'),
          icon: Icons.gavel_rounded,
        ),
      ],
    );
  }

  /// Section 3: one AI service card (read-only)
  Widget _buildServiceCard(
    BuildContext context,
    AiServiceCategory category,
    AppLocalizations loc,
    ColorScheme colorScheme,
    bool isMobile,
    String lang,
  ) {
    final title = lang == 'ar'
        ? category.titleAr
        : (lang == 'hi' ? category.titleHi : category.titleEn);
    final usedFor = lang == 'ar'
        ? category.usedForAr
        : (lang == 'hi' ? category.usedForHi : category.usedForEn);
    final locationInApp = lang == 'ar'
        ? category.locationInAppAr
        : (lang == 'hi' ? category.locationInAppHi : category.locationInAppEn);

    return TashilCard.outlined(
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: EdgeInsets.all(isMobile ? 14 : 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Header. TAQ-300: the title has the full card width (up to 3 lines); the badge and
            // the server's model chip wrap below it.
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(category.icon, color: colorScheme.primary, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    key: ValueKey('aiHubCardTitle-${category.serviceType.name}'),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: isMobile ? 15 : 17,
                      fontWeight: FontWeight.bold,
                      color: colorScheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    category.featureBadge == 'demoSimulated' ? loc.tr('demoSimulated') : category.featureBadge,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: colorScheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: colorScheme.primary.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.check_circle_rounded, color: colorScheme.primary, size: 14),
                      const SizedBox(width: 5),
                      Flexible(
                        child: ActiveAiModelText(
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            color: colorScheme.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            const SizedBox(height: 14),

            // 2. Exact Use Case & Location in Platform ("بيستخدم في إيه")
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.4)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.info_outline_rounded, size: 15, color: colorScheme.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: RichText(
                          text: TextSpan(
                            style: TextStyle(fontSize: 12, color: colorScheme.onSurface, height: 1.4),
                            children: [
                              TextSpan(
                                text: '${loc.tr('whatIsItUsedForLabel')}: ',
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                              TextSpan(text: usedFor),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.place_outlined, size: 15, color: colorScheme.secondary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: RichText(
                          text: TextSpan(
                            style: TextStyle(fontSize: 11.5, color: colorScheme.onSurfaceVariant, height: 1.3),
                            children: [
                              TextSpan(
                                text: '${loc.tr('locationInWebsiteLabel')}: ',
                                style: TextStyle(fontWeight: FontWeight.bold, color: colorScheme.onSurface),
                              ),
                              TextSpan(text: locationInApp),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // TAQ-296: the model is set on the server for every feature; the app cannot switch it,
            // so no per-feature model options or generation badges are shown.
            Text(
              loc.tr('serverConfiguredModelNote'),
              key: const ValueKey('aiHubServerModelNote'),
              style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
