import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tashil_real_estate/core/auth/role_session.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/routing/app_router.dart';
import 'package:tashil_real_estate/core/routing/route_access.dart';
import 'package:tashil_real_estate/features/legal/legal_page_screen.dart';

/// TAQ-239: /#/privacy and /#/terms are real public pages (no GoException), and the plain
/// /privacy and /terms addresses open them too.
void main() {
  late RoleSession session;

  setUp(() => session = RoleSession());
  tearDown(() {
    session.dispose();
    LocaleController.setLocale(const Locale('ar'));
  });

  Widget app(GoRouter router, Locale locale) => MaterialApp.router(
        routerConfig: router,
        locale: locale,
        supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
      );

  Future<GoRouter> start(WidgetTester tester, String location, {Locale locale = const Locale('en')}) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    LocaleController.setLocale(locale);
    session.debugSet(RoleSessionStatus.signedOut);
    final router = buildAppRouter(
      session: session,
      initialLocation: location,
      screenOverride: (route) => route == '/' ? Text('screen:$route') : null,
    );
    await tester.pumpWidget(app(router, locale));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    return router;
  }

  group('routes', () {
    test('both pages are public', () {
      for (final route in ['/privacy', '/terms']) {
        expect(RouteAccess.table.containsKey(route), isTrue, reason: route);
        expect(RouteAccess.isProtected(route), isFalse, reason: route);
        expect(guardRedirect(Uri(path: route), RoleSessionStatus.signedOut, ''), isNull, reason: route);
        expect(guardRedirect(Uri(path: route), RoleSessionStatus.signedIn, 'Tenant'), isNull, reason: route);
      }
    });

    for (final lang in ['ar', 'en', 'hi']) {
      for (final document in LegalDocument.values) {
        testWidgets('[$lang] ${document.route} renders its page, not a GoException', (tester) async {
          final locale = Locale(lang);
          await start(tester, document.route, locale: locale);
          final loc = AppLocalizations(locale);
          expect(find.byType(LegalPageScreen), findsOneWidget);
          expect(find.text(loc.tr(document.titleKey)), findsWidgets);
          expect(find.byKey(ValueKey('legalText-${document.name}-${lang == 'ar' ? 'ar' : 'en'}')), findsOneWidget);
          expect(find.byKey(const ValueKey('legalHindiNotice')), lang == 'hi' ? findsOneWidget : findsNothing);
          expect(find.byKey(const ValueKey('legalTextPending')), findsNothing);
          expect(find.textContaining('GoException'), findsNothing);
          expect(find.textContaining('no routes for location'), findsNothing);
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('the page links to the other legal page and back to the marketplace', (tester) async {
      final router = await start(tester, '/privacy');
      final loc = AppLocalizations(const Locale('en'));
      // The text is long now, so the buttons sit below the fold.
      await tester.ensureVisible(find.text(loc.tr('footerTerms')));
      await tester.tap(find.text(loc.tr('footerTerms')));
      await tester.pumpAndSettle();
      expect(router.routerDelegate.currentConfiguration.uri.path, '/terms');
      expect(find.byType(LegalPageScreen), findsOneWidget);
      await tester.ensureVisible(find.text(loc.tr('legalBackToMarketplace')));
      await tester.tap(find.text(loc.tr('legalBackToMarketplace')));
      await tester.pumpAndSettle();
      expect(find.text('screen:/'), findsOneWidget);
    });
  });

  group('marketplace footer', () {
    for (final entry in {'footerPrivacyLink': LegalDocument.privacy, 'footerTermsLink': LegalDocument.terms}.entries) {
      testWidgets('${entry.key} opens ${entry.value.route}', (tester) async {
        tester.view.physicalSize = const Size(1400, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        LocaleController.setLocale(const Locale('ar'));
        session.debugSet(RoleSessionStatus.signedOut);
        final router = buildAppRouter(session: session, initialLocation: '/');
        await tester.pumpWidget(app(router, const Locale('ar')));
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
        expect(find.text(AppLocalizations(const Locale('ar')).tr(entry.value.titleKey)), findsOneWidget);
        final link = find.byKey(ValueKey(entry.key));
        await tester.ensureVisible(link);
        await tester.tap(link);
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
        // TAQ-255: the page is pushed over the marketplace (so Back returns there).
        expect(tester.widget<LegalPageScreen>(find.byType(LegalPageScreen)).document, entry.value);
        expect(router.canPop(), isTrue);
      });
    }
  });

  group('initialLocationFor (plain /privacy and /terms addresses)', () {
    test('a plain legal path with no hash opens that page', () {
      expect(initialLocationFor(Uri.parse('https://tashilaqar.com/privacy')), '/privacy');
      expect(initialLocationFor(Uri.parse('https://tashilaqar.com/terms')), '/terms');
      expect(initialLocationFor(Uri.parse('https://tashilaqar.com/privacy/')), '/privacy');
      expect(initialLocationFor(Uri.parse('https://tashilaqar.com/terms?lang=en')), '/terms');
    });

    test('anything else keeps the normal start, and a hash always wins', () {
      expect(initialLocationFor(Uri.parse('https://tashilaqar.com/')), '/');
      expect(initialLocationFor(Uri.parse('https://tashilaqar.com/#/tenant')), '/');
      expect(initialLocationFor(Uri.parse('https://tashilaqar.com/privacy#/')), '/');
      expect(initialLocationFor(Uri.parse('https://tashilaqar.com/privacy#/login')), '/');
      expect(initialLocationFor(Uri.parse('https://tashilaqar.com/listing/abc')), '/');
      expect(initialLocationFor(Uri.parse('https://tashilaqar.com/privacy-old')), '/');
    });
  });
}
