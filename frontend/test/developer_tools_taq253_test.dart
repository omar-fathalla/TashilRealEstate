import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/auth/developer_tools_access.dart';
import 'package:tashil_real_estate/core/auth/role_session.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/services/app_check_service.dart';
import 'package:tashil_real_estate/core/widgets/app_settings_dialog.dart';
import 'package:tashil_real_estate/core/widgets/public_header_navbar.dart';
import 'package:tashil_real_estate/features/ai_engine_hub/widgets/ai_engine_hub_dialog.dart';

Widget _app(Widget home, {Locale locale = const Locale('ar')}) => MaterialApp(
      locale: locale,
      supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(useMaterial3: true),
      home: home,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final ar = AppLocalizations(const Locale('ar'));

  tearDown(() => RoleSession.instance.debugSet(RoleSessionStatus.signedOut));

  group('TAQ-253: developer tools are SuperAdmin only', () {
    test('only the SuperAdmin role sees them', () {
      expect(DeveloperToolsAccess.visibleFor('SuperAdmin'), isTrue);
      for (final role in ['', 'Admin', 'AgencyAdmin', 'AgencyAgent', 'Owner', 'Tenant', 'Investor']) {
        expect(DeveloperToolsAccess.visibleFor(role), isFalse, reason: role);
      }
    });

    Future<void> openMenu(WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(_app(const Scaffold(appBar: PublicHeaderNavbar(), body: SizedBox())));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.menu_rounded));
      await tester.pumpAndSettle();
    }

    testWidgets('a visitor does not get the Firebase services hub in the mobile menu', (tester) async {
      LocaleController.setLanguage('ar');
      await openMenu(tester);
      expect(find.text(ar.tr('firebaseHubTitle')), findsNothing);
      expect(find.text(ar.tr('settings')), findsOneWidget);
    });

    testWidgets('the SuperAdmin still gets the hub in the mobile menu', (tester) async {
      LocaleController.setLanguage('ar');
      RoleSession.instance.debugSet(RoleSessionStatus.signedIn, 'SuperAdmin');
      await openMenu(tester);
      expect(find.text(ar.tr('firebaseHubTitle')), findsOneWidget);
    });

    Future<void> openSettings(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(_app(Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => AppSettingsDialog.show(context),
            child: const Text('open'),
          ),
        ),
      )));
      await tester.pumpAndSettle();
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('settings hide the Material 3 standards and the Firebase button from a visitor', (tester) async {
      await openSettings(tester);
      expect(find.text(ar.tr('m3DesignSystemTab')), findsNothing);
      expect(find.text(ar.tr('firebaseHubButton')), findsNothing);
      expect(find.text(ar.tr('colorThemesTitle')), findsOneWidget);
    });

    testWidgets('settings keep them for the SuperAdmin', (tester) async {
      RoleSession.instance.debugSet(RoleSessionStatus.signedIn, 'SuperAdmin');
      await openSettings(tester);
      expect(find.text(ar.tr('m3DesignSystemTab')), findsOneWidget);
      expect(find.text(ar.tr('openAiEngineHubBtn')), findsOneWidget);
    });

    // TAQ-253 retest / TAQ-276: the AI models center (tokens, costs, model switching) is SuperAdmin only.
    for (final role in ['', 'Owner', 'Tenant', 'Investor', 'Admin', 'AgencyAdmin']) {
      testWidgets('settings do not offer the AI models center to "${role.isEmpty ? 'visitor' : role}"', (tester) async {
        if (role.isNotEmpty) RoleSession.instance.debugSet(RoleSessionStatus.signedIn, role);
        await openSettings(tester);
        expect(find.text(ar.tr('openAiEngineHubBtn')), findsNothing);
        expect(find.text(ar.tr('colorThemesTitle')), findsOneWidget);
      });
    }

    testWidgets('the AI models center does not open for a non-SuperAdmin even if called directly', (tester) async {
      RoleSession.instance.debugSet(RoleSessionStatus.signedIn, 'Tenant');
      await tester.pumpWidget(_app(Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => AiEngineHubDialog.show(context),
            child: const Text('open'),
          ),
        ),
      )));
      await tester.pumpAndSettle();
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(AiEngineHubDialog), findsNothing);
    });
  });

  group('TAQ-254: App Check status is honest', () {
    test('a release Android build attests with Play Integrity, not the debug provider', () {
      expect(
        AppCheckService.providerLabel(debug: false, web: false, platform: TargetPlatform.android),
        'Play Integrity',
      );
      expect(AppCheckService.providerLabel(debug: true, web: false, platform: TargetPlatform.android), 'Debug Provider');
      expect(AppCheckService.providerLabel(debug: false, web: true, platform: TargetPlatform.android, siteKey: ''),
          contains('Not active'));
    });

    test('a 403 from the token exchange is reported as a failure, without the token', () {
      final reason = AppCheckService.describeTokenError(Exception(
          'com.google.firebase.FirebaseException: Error returned from API. code: 403 body: Permission denied on the service.'));
      expect(reason, '403 Permission denied');
    });

    test('the card no longer claims success when no token came back', () {
      for (final lang in ['ar', 'en', 'hi']) {
        final loc = AppLocalizations(Locale(lang));
        expect(loc.tr('appCheckFailedStatus'), isNot(loc.tr('appCheckVerified')));
        expect(loc.tr('appCheckNotChecked'), isNotEmpty);
      }
      expect(ar.tr('appCheckVerified'), isNot('محمي وموثق سحابياً'));
    });
  });
}
