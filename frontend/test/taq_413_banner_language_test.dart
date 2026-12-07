// TAQ-413 (Retest 16 LOW-T): the inline publish/offline-save error follows a language switch.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/features/fast_onboarding/widgets/photo_upload_error_banner.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final key in ['listingSaveOfflineEditError', 'listingSaveOfflineError']) {
    testWidgets('$key banner is retranslated when the language changes', (tester) async {
      LocaleController.setLocale(const Locale('en'));
      addTearDown(() => LocaleController.setLocale(const Locale('ar')));
      // Like the app root: the tree below rebuilds when the locale notifier changes.
      await tester.pumpWidget(ValueListenableBuilder<Locale>(
        valueListenable: LocaleController.currentLocale,
        builder: (context, locale, _) => MaterialApp(
          locale: locale,
          home: Scaffold(body: PhotoUploadErrorBanner(messageKey: key)),
        ),
      ));
      final en = AppLocalizations(const Locale('en')).tr(key);
      final hi = AppLocalizations(const Locale('hi')).tr(key);
      final ar = AppLocalizations(const Locale('ar')).tr(key);
      expect({en, hi, ar}.length, 3);
      expect(find.text(en), findsOneWidget);
      LocaleController.setLocale(const Locale('hi'));
      await tester.pumpAndSettle();
      expect(find.text(hi), findsOneWidget);
      expect(find.text(en), findsNothing);
      LocaleController.setLocale(const Locale('ar'));
      await tester.pumpAndSettle();
      expect(find.text(ar), findsOneWidget);
      expect(find.byKey(const ValueKey('photoUploadErrorBanner')), findsOneWidget);
    });
  }
}
