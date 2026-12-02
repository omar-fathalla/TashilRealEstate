import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tashil_real_estate/core/auth/role_session.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/widgets/app_settings_dialog.dart';
import 'package:tashil_real_estate/features/account/account_deletion_service.dart';

class _SignedInBackend implements AccountDeletionBackend {
  @override
  bool get canDelete => true;

  @override
  DeleteAccountMethod get method => DeleteAccountMethod.password;

  @override
  Future<void> deleteAccount({String? password}) async {}
}

// TAQ-365: an Admin sees only the Settings items valid for an Admin. TAQ-369: Settings links to the
// privacy policy and the terms.
void main() {
  setUp(() => AppSettingsDialog.deletionBackend = _SignedInBackend());
  tearDown(() {
    AppSettingsDialog.deletionBackend = const FirebaseAccountDeletionBackend();
    RoleSession.instance.debugSet(RoleSessionStatus.signedOut);
    LocaleController.setLocale(const Locale('ar'));
  });

  GoRouter router() => GoRouter(routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => Scaffold(
            body: Center(
              child: TextButton(onPressed: () => AppSettingsDialog.show(context), child: const Text('open settings')),
            ),
          ),
        ),
        GoRoute(path: '/privacy', builder: (_, __) => const Scaffold(body: Text('page:/privacy'))),
        GoRoute(path: '/terms', builder: (_, __) => const Scaffold(body: Text('page:/terms'))),
      ]);

  Future<void> openSettings(WidgetTester tester, String role, {String lang = 'en', Size size = const Size(1280, 900)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    LocaleController.setLocale(Locale(lang));
    RoleSession.instance.debugSet(RoleSessionStatus.signedIn, role);
    await tester.pumpWidget(MaterialApp.router(
      routerConfig: router(),
      locale: Locale(lang),
      supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('open settings'));
    await tester.pumpAndSettle();
  }

  const superAdminOnly = ['settingsDesignStandardsSection', 'settingsAiEngineSection'];

  testWidgets('TAQ-365: Admin gets the personal settings and the legal links, nothing SuperAdmin-only', (tester) async {
    await openSettings(tester, 'Admin');
    expect(find.byIcon(Icons.flag_rounded), findsWidgets, reason: 'country');
    expect(find.byIcon(Icons.translate_rounded), findsWidgets, reason: 'language');
    expect(find.byKey(const ValueKey('settingsLegalSection')), findsOneWidget);
    for (final key in superAdminOnly) {
      expect(find.byKey(ValueKey(key)), findsNothing, reason: key);
    }
    // No roles, licences, staff management, AI model or developer tools either.
    for (final text in ['Firebase', 'Material 3', 'Gemini', 'Role', 'Licence', 'License', 'Staff']) {
      expect(find.textContaining(text), findsNothing, reason: text);
    }
    // deleteMyAccount refuses staff accounts, so Admin is not offered it.
    expect(find.byKey(const ValueKey('deleteAccountSection')), findsNothing);
  });

  testWidgets('TAQ-365 control: SuperAdmin still sees its tools; another role keeps Delete account', (tester) async {
    await openSettings(tester, 'SuperAdmin');
    for (final key in superAdminOnly) {
      expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
    }
    expect(find.byKey(const ValueKey('deleteAccountSection')), findsNothing, reason: 'staff role');
    Navigator.of(tester.element(find.byType(AppSettingsDialog))).pop();
    await tester.pumpAndSettle();

    RoleSession.instance.debugSet(RoleSessionStatus.signedIn, 'AgencyAdmin');
    await tester.tap(find.text('open settings'));
    await tester.pumpAndSettle();
    for (final key in superAdminOnly) {
      expect(find.byKey(ValueKey(key)), findsNothing, reason: key);
    }
    expect(find.byKey(const ValueKey('deleteAccountSection')), findsOneWidget);
  });

  for (final lang in ['ar', 'en', 'hi']) {
    for (final document in ['privacy', 'terms']) {
      for (final mobile in [false, true]) {
        testWidgets('TAQ-369 $lang ${mobile ? 'phone' : 'desktop'}: Settings opens the $document page', (tester) async {
          await openSettings(tester, 'Admin', lang: lang, size: mobile ? const Size(400, 900) : const Size(1280, 900));
          final loc = AppLocalizations(Locale(lang));
          final tile = find.byKey(ValueKey('settingsLegal_$document'));
          await tester.ensureVisible(tile);
          await tester.pumpAndSettle();
          expect(
            find.descendant(of: tile, matching: find.text(loc.tr(document == 'privacy' ? 'footerPrivacy' : 'footerTerms'))),
            findsOneWidget,
          );
          expect(find.text(loc.tr('settingsLegalTitle')), findsOneWidget);
          await tester.tap(tile);
          await tester.pumpAndSettle();
          expect(find.text('page:/$document'), findsOneWidget);
          expect(find.byType(AppSettingsDialog), findsNothing, reason: 'Settings closes first');
          final context = tester.element(find.text('page:/$document'));
          GoRouter.of(context).pop();
          await tester.pumpAndSettle();
          expect(find.text('open settings'), findsOneWidget, reason: 'Back returns to where Settings was opened');
        });
      }
    }
  }
}
