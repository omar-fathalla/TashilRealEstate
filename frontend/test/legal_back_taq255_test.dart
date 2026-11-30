import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tashil_real_estate/core/auth/role_session.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/routing/app_router.dart';
import 'package:tashil_real_estate/features/legal/legal_page_screen.dart';

/// TAQ-255: Android Back from the privacy/terms pages returns to the marketplace instead of
/// closing the app, and the sub-page back arrow is labelled «رجوع», not «تصفح كزائر».
void main() {
  late RoleSession session;

  setUp(() => session = RoleSession());
  tearDown(() {
    session.dispose();
    LocaleController.setLocale(const Locale('ar'));
  });

  Widget app(GoRouter router) => MaterialApp.router(
        routerConfig: router,
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
      );

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<GoRouter> start(WidgetTester tester, String location, {bool overrideHome = false}) async {
    tester.view.physicalSize = const Size(1400, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    LocaleController.setLocale(const Locale('ar'));
    session.debugSet(RoleSessionStatus.signedOut);
    final router = buildAppRouter(
      session: session,
      initialLocation: location,
      screenOverride: overrideHome ? (route) => route == '/' ? const Text('screen:/') : null : null,
    );
    await tester.pumpWidget(app(router));
    await settle(tester);
    return router;
  }

  for (final key in ['footerPrivacyLink', 'footerTermsLink']) {
    testWidgets('system Back after $key returns to the marketplace', (tester) async {
      final router = await start(tester, '/');
      final link = find.byKey(ValueKey(key));
      await tester.ensureVisible(link);
      await tester.tap(link);
      await settle(tester);
      expect(find.byType(LegalPageScreen), findsOneWidget);

      final handled = await tester.binding.handlePopRoute();
      await settle(tester);
      expect(handled, isTrue, reason: 'Back is handled in-app, the app does not close');
      expect(router.routerDelegate.currentConfiguration.uri.path, '/');
      expect(find.byType(LegalPageScreen), findsNothing);
    });
  }

  testWidgets('a deep-linked legal page has nothing to pop: Back goes to the marketplace', (tester) async {
    final router = await start(tester, '/privacy', overrideHome: true);
    expect(find.byType(LegalPageScreen), findsOneWidget);
    final handled = await tester.binding.handlePopRoute();
    await settle(tester);
    expect(handled, isTrue);
    expect(router.routerDelegate.currentConfiguration.uri.path, '/');
    expect(find.text('screen:/'), findsOneWidget);
  });

  testWidgets('switching privacy -> terms then Back does not stack pages', (tester) async {
    final router = await start(tester, '/', overrideHome: false);
    final link = find.byKey(const ValueKey('footerPrivacyLink'));
    await tester.ensureVisible(link);
    await tester.tap(link);
    await settle(tester);
    final loc = AppLocalizations(const Locale('ar'));
    final toTerms = find.widgetWithText(TextButton, loc.tr('footerTerms'));
    final target = toTerms.evaluate().isNotEmpty ? toTerms : find.text(loc.tr('footerTerms')).last;
    await tester.ensureVisible(target);
    await tester.tap(target);
    await settle(tester);
    expect(tester.widget<LegalPageScreen>(find.byType(LegalPageScreen)).document, LegalDocument.terms);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(router.routerDelegate.currentConfiguration.uri.path, '/');
    expect(find.byType(LegalPageScreen), findsNothing, reason: 'privacy was replaced, not stacked');
  });

  testWidgets('the sub-page back arrow is labelled Back, not «browse as visitor»', (tester) async {
    await start(tester, '/privacy', overrideHome: true);
    final loc = AppLocalizations(const Locale('ar'));
    expect(find.byTooltip(loc.tr('navBack')), findsOneWidget);
    expect(find.byTooltip(loc.tr('browseAsVisitor')), findsNothing);
  });
}
