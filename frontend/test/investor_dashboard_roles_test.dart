import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/design_system/buttons/tashil_buttons.dart';
import 'package:tashil_real_estate/core/widgets/public_header_navbar.dart';
import 'package:tashil_real_estate/features/owner_portal/owner_dashboard.dart';
import 'package:tashil_real_estate/features/agency_workspace/agency_dashboard.dart';
import 'package:tashil_real_estate/features/super_admin/super_admin_dashboard.dart';
import 'package:tashil_real_estate/features/dynamic_pricing/views/pricing_view.dart';
import 'package:tashil_real_estate/features/dynamic_pricing/widgets/dynamic_pricing_tab_view.dart';
import 'package:tashil_real_estate/features/dynamic_pricing/widgets/dynamic_yield_curve_tab_view.dart';
import 'package:tashil_real_estate/features/image_moderation/widgets/ai_image_moderator_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Widget wrapWithApp(Widget child, {Locale locale = const Locale('ar')}) {
    return MaterialApp(
      locale: locale,
      supportedLocales: const [
        Locale('ar'),
        Locale('en'),
        Locale('hi'),
      ],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0F172A),
          primary: const Color(0xFF0F172A),
          secondary: const Color(0xFF3B82F6),
          tertiary: const Color(0xFFF59E0B),
        ),
      ),
      home: Material(
        child: child,
      ),
    );
  }

  group('Investor Dashboard Role Scoping & M3 Architecture Tests', () {
    testWidgets('PublicHeaderNavbar does NOT expose Investor Dashboard in dropdown or drawer', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: ThemeData(useMaterial3: true),
        home: const Scaffold(
          appBar: PublicHeaderNavbar(),
          body: SizedBox(),
        ),
      ));
      await tester.pumpAndSettle();

      // Ensure investor dashboard title is NOT in the public navbar
      expect(find.text('لوحة المستثمر وتحليلات المحفظة العقارية'), findsNothing);
      expect(find.text('Investor & Portfolio Analytics'), findsNothing);
    });

    testWidgets('TAQ-460: OwnerDashboard shows Overview, Portfolio and Pricing; no Analytics or investor dashboard', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(wrapWithApp(const OwnerDashboard()));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ownerNavPortfolio')), findsOneWidget);
      expect(find.byKey(const Key('ownerNavPricing')), findsOneWidget);
      expect(find.text('نظرة عامة'), findsWidgets);
      expect(find.text('المحفظة'), findsWidgets);
      expect(find.text('التسعير'), findsWidgets);
      expect(find.text('التحليلات'), findsNothing);
      expect(find.text('لوحة المستثمر وتحليلات المحفظة العقارية'), findsNothing);

      await tester.tap(find.byKey(const Key('ownerNavPricing')));
      await tester.pumpAndSettle();
      expect(find.byType(PricingView), findsOneWidget);
      expect(find.byType(DynamicPricingTabView), findsOneWidget);
    });

    testWidgets('TAQ-460: /owner?tab=portfolio and ?tab=pricing open those views', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      expect(OwnerDashboard.viewForTab('portfolio'), OwnerDashboard.portfolioViewIndex);
      expect(OwnerDashboard.viewForTab('pricing'), OwnerDashboard.pricingViewIndex);
      expect(OwnerDashboard.viewForTab('nope'), 0);
      expect(OwnerDashboard.viewForTab(null), 0);
      await tester.pumpWidget(wrapWithApp(const OwnerDashboard(initialView: OwnerDashboard.pricingViewIndex)));
      await tester.pumpAndSettle();
      expect(find.byType(PricingView), findsOneWidget);
    });

    testWidgets('TAQ-460: AgencyDashboard has Pricing (not a mock tab) and no investor dashboard', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(wrapWithApp(const AgencyDashboard()));
      await tester.pumpAndSettle();
      expect(find.text('لوحة المستثمر وتحليلات المحفظة العقارية'), findsNothing);
      expect(find.byKey(const Key('agencyNavPricing')), findsOneWidget);
      await tester.tap(find.byKey(const Key('agencyNavPricing')));
      await tester.pumpAndSettle();
      expect(find.byType(PricingView), findsOneWidget);
    });

    testWidgets('TAQ-460: SuperAdminDashboard renders Pricing at index 5', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(wrapWithApp(const SuperAdminDashboard(initialIndex: 5)));
      await tester.pumpAndSettle();
      expect(find.byType(PricingView), findsOneWidget);
      expect(find.byType(DynamicPricingTabView), findsOneWidget);
      expect(find.byKey(const Key('adminNavPricing')), findsOneWidget);
      expect(find.text('لوحة المستثمر وتحليلات المحفظة العقارية'), findsNothing);
    });

    testWidgets('TAQ-460: PricingView switches between the optimizer and the full curve, in AR, EN and HI', (tester) async {
      tester.view.physicalSize = const Size(1600, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      for (final locale in const [Locale('ar'), Locale('en'), Locale('hi')]) {
        await tester.pumpWidget(wrapWithApp(PricingView(key: ValueKey(locale.languageCode)), locale: locale));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('pricingSampleNotice')), findsOneWidget);
        expect(find.byType(TashilConnectedButtonGroup<int>), findsOneWidget);
        expect(find.byType(DynamicPricingTabView), findsOneWidget);
      }
      await tester.tap(find.descendant(of: find.byType(TashilConnectedButtonGroup<int>), matching: find.byIcon(Icons.show_chart_rounded)).first);
      await tester.pumpAndSettle();
      expect(find.byType(DynamicYieldCurveTabView), findsOneWidget);
    });

    testWidgets('PublicHeaderNavbar does NOT expose AI Image Moderation in dropdown or drawer', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: ThemeData(useMaterial3: true),
        home: const Scaffold(
          appBar: PublicHeaderNavbar(),
          body: SizedBox(),
        ),
      ));
      await tester.pumpAndSettle();

      // Ensure AI Image Moderation title is NOT in the public navbar
      expect(find.text('فحص وتدقيق الصور بالذكاء الاصطناعي'), findsNothing);
      expect(find.text('AI Property Image Moderation'), findsNothing);
    });

    testWidgets('SuperAdminDashboard includes AI Image Moderation and opens dialog', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(wrapWithApp(const SuperAdminDashboard()));
      await tester.pumpAndSettle();

      // Verify AI Image Moderation destination is in Super Admin rail/menu
      expect(find.text('فحص وتدقيق الصور بالذكاء الاصطناعي'), findsWidgets);

      // Tap on AI Image Moderation in Rail
      await tester.tap(find.text('فحص وتدقيق الصور بالذكاء الاصطناعي').first);
      await tester.pumpAndSettle();

      // Verify dialog is opened
      expect(find.byType(AiImageModeratorDialog), findsOneWidget);

      // Verify M3 shaded close button exists in dialog
      expect(find.byIcon(Icons.close_rounded), findsOneWidget);

      // Verify TashilConnectedButtonGroup<String> is used for filter tabs
      expect(find.byType(TashilConnectedButtonGroup<String>), findsOneWidget);
    });
  });
}
