import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:tashil_real_estate/core/design_system/buttons/tashil_buttons.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/widgets/public_header_navbar.dart';
import 'package:tashil_real_estate/features/account/account_deletion_service.dart';
import 'package:tashil_real_estate/features/account/delete_account_section.dart';
import 'package:tashil_real_estate/features/legal/legal_markdown.dart';
import 'package:tashil_real_estate/features/legal/legal_texts.dart';

/// TAQ-347: the public page that explains how to delete an account, at `/#/delete-account` and the
/// plain `/delete-account` address (the URL given to Google Play's data-deletion form). Anyone can
/// read it; a signed-in user gets the delete button at the bottom.
class AccountDeletionScreen extends StatelessWidget {
  static const String route = '/delete-account';

  final AccountDeletionBackend backend;

  const AccountDeletionScreen({super.key, this.backend = const FirebaseAccountDeletionBackend()});

  /// Arabic readers get the Arabic text; English and Hindi readers get the English text.
  static String textFor(String languageCode) => languageCode == 'ar' ? accountDeletionAr : accountDeletionEn;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Locale>(
      valueListenable: LocaleController.currentLocale,
      builder: (context, locale, _) {
        final loc = AppLocalizations.of(context);
        final theme = Theme.of(context);
        final language = locale.languageCode;
        final englishText = language != 'ar';
        return Scaffold(
          appBar: const PublicHeaderNavbar(isSubPage: true, currentRoute: route),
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
                        loc.tr('deleteAccountPageTitle'),
                        style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Directionality(
                      textDirection: englishText ? TextDirection.ltr : TextDirection.rtl,
                      child: SelectionArea(
                        child: KeyedSubtree(
                          key: ValueKey('accountDeletionText-${englishText ? 'en' : 'ar'}'),
                          child: LegalTextView(source: textFor(language), showTitle: false),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    if (backend.canDelete)
                      DeleteAccountSection(backend: backend, onDeleted: () => context.go('/'))
                    else ...[
                      Text(loc.tr('deleteAccountPageSignedOut'), key: const ValueKey('deleteAccountSignedOut')),
                      const SizedBox(height: 12),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TashilButton.tonal(
                          key: const ValueKey('deleteAccountSignIn'),
                          label: loc.tr('deleteAccountPageSignIn'),
                          icon: Icons.login_rounded,
                          onPressed: () => context.push('/login'),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TashilButton(
                        label: loc.tr('deleteAccountPageBack'),
                        icon: Icons.home_outlined,
                        variant: TashilButtonVariant.text,
                        onPressed: () => context.canPop() ? context.pop() : context.go('/'),
                      ),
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
