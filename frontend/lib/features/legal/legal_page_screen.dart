import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:tashil_real_estate/core/design_system/buttons/tashil_buttons.dart';
import 'package:tashil_real_estate/core/design_system/cards/tashil_cards.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/widgets/public_header_navbar.dart';

enum LegalDocument {
  privacy('/privacy', 'footerPrivacy'),
  terms('/terms', 'footerTerms');

  const LegalDocument(this.route, this.titleKey);

  final String route;
  final String titleKey;
}

/// TAQ-239: the public privacy policy and terms pages, at `/#/privacy` and `/#/terms` (and the
/// plain `/privacy` and `/terms` addresses, see `initialLocationFor` in app_router.dart).
///
/// The approved legal text is not in the repository yet. Until it is, each page says so plainly
/// (`legalTextPending`) rather than showing invented policy wording. Put the approved text in the
/// localization dictionary (ar, en, hi) and render it here when it exists.
class LegalPageScreen extends StatelessWidget {
  final LegalDocument document;

  const LegalPageScreen({super.key, required this.document});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Locale>(
      valueListenable: LocaleController.currentLocale,
      builder: (context, locale, _) {
        final loc = AppLocalizations.of(context);
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final other = document == LegalDocument.privacy ? LegalDocument.terms : LegalDocument.privacy;
        return Scaffold(
          appBar: PublicHeaderNavbar(isSubPage: true, currentRoute: document.route),
          body: SingleChildScrollView(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 16, vertical: 32),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        loc.tr(document.titleKey),
                        style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ),
                    const SizedBox(height: 20),
                    TashilCard.outlined(
                      key: const ValueKey('legalTextPending'),
                      padding: const EdgeInsetsDirectional.all(20),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.info_outline_rounded, color: scheme.primary),
                          const SizedBox(width: 12),
                          Expanded(child: Text(loc.tr('legalTextPending'), style: theme.textTheme.bodyLarge)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        TashilButton.tonal(
                          label: loc.tr(other.titleKey),
                          icon: Icons.description_outlined,
                          // TAQ-255: swap pages without growing the back stack.
                          onPressed: () => context.canPop() ? context.pushReplacement(other.route) : context.go(other.route),
                        ),
                        TashilButton(
                          label: loc.tr('legalBackToMarketplace'),
                          icon: Icons.home_outlined,
                          variant: TashilButtonVariant.text,
                          onPressed: () => context.canPop() ? context.pop() : context.go('/'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
