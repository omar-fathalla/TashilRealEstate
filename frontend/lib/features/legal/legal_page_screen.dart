import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:tashil_real_estate/core/design_system/buttons/tashil_buttons.dart';
import 'package:tashil_real_estate/core/design_system/cards/tashil_cards.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/widgets/public_header_navbar.dart';
import 'package:tashil_real_estate/features/legal/legal_markdown.dart';
import 'package:tashil_real_estate/features/legal/legal_texts.dart';

enum LegalDocument {
  privacy('/privacy', 'footerPrivacy'),
  terms('/terms', 'footerTerms');

  const LegalDocument(this.route, this.titleKey);

  final String route;
  final String titleKey;

  /// TAQ-344: the legal texts exist in Arabic and English (`docs/legal`). Hindi readers get the
  /// English text with a short notice; Arabic readers get the Arabic text.
  String textFor(String languageCode) {
    final arabic = languageCode == 'ar';
    switch (this) {
      case LegalDocument.privacy:
        return arabic ? legalPrivacyAr : legalPrivacyEn;
      case LegalDocument.terms:
        return arabic ? legalTermsAr : legalTermsEn;
    }
  }
}

/// TAQ-239 / TAQ-344: the public privacy policy and terms pages, at `/#/privacy` and `/#/terms`
/// (and the plain `/privacy` and `/terms` addresses, see `initialLocationFor` in app_router.dart).
///
/// The text is the reviewed v1.0 in `docs/legal`, embedded by `tool/gen_legal_texts.dart`. To
/// change it, edit the markdown, rerun the tool, and bump the version line in the text.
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
        final language = locale.languageCode;
        final englishText = language != 'ar';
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
                    if (language == 'hi') ...[
                      TashilCard.outlined(
                        key: const ValueKey('legalHindiNotice'),
                        padding: const EdgeInsetsDirectional.all(16),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.info_outline_rounded, color: scheme.primary),
                            const SizedBox(width: 12),
                            Expanded(child: Text(loc.tr('legalHindiNotice'), style: theme.textTheme.bodyMedium)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    Semantics(
                      header: true,
                      child: Text(
                        loc.tr(document.titleKey),
                        style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ),
                    const SizedBox(height: 12),
                    // The English text stays left-to-right even when the app is set to Hindi.
                    Directionality(
                      textDirection: englishText ? TextDirection.ltr : TextDirection.rtl,
                      child: SelectionArea(
                        child: KeyedSubtree(
                          key: ValueKey('legalText-${document.name}-${englishText ? 'en' : 'ar'}'),
                          child: LegalTextView(source: document.textFor(language), showTitle: false),
                        ),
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
