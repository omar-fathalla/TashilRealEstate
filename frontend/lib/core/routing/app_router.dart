import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:tashil_real_estate/core/auth/role_session.dart';
import 'package:tashil_real_estate/core/routing/navigation_lock.dart';
import 'package:tashil_real_estate/core/routing/role_gate.dart';
import 'package:tashil_real_estate/core/routing/route_access.dart';
import 'package:tashil_real_estate/core/routing/browser_address_stub.dart'
    if (dart.library.js_interop) 'package:tashil_real_estate/core/routing/browser_address_web.dart';
import 'package:tashil_real_estate/features/public_marketplace/public_marketplace_screen.dart';
import 'package:tashil_real_estate/features/public_marketplace/widgets/property_link_opener.dart';
import 'package:tashil_real_estate/features/auth/login_screen.dart';
import 'package:tashil_real_estate/features/super_admin/super_admin_dashboard.dart';
import 'package:tashil_real_estate/features/agency_workspace/agency_dashboard.dart';
import 'package:tashil_real_estate/features/owner_portal/owner_dashboard.dart';
import 'package:tashil_real_estate/features/tenant_portal/tenant_dashboard.dart';
import 'package:tashil_real_estate/features/smart_valuation/smart_valuation_screen.dart';
import 'package:tashil_real_estate/features/lease_builder/lease_builder_screen.dart';
import 'package:tashil_real_estate/features/rent_collection/rent_collection_screen.dart';
import 'package:tashil_real_estate/features/image_moderation/image_moderation_screen.dart';
import 'package:tashil_real_estate/features/market_index/market_index_screen.dart';
import 'package:tashil_real_estate/features/fast_onboarding/fast_onboarding_screen.dart';
import 'package:tashil_real_estate/features/fast_onboarding/models/property_onboarding_model.dart';
import 'package:tashil_real_estate/features/rent_collection/tenant_checkout_screen.dart';
import 'package:tashil_real_estate/features/admin/admin_dashboard.dart';
import 'package:tashil_real_estate/features/owner_portal/payment_schedule_screen.dart';
import 'package:tashil_real_estate/features/account/account_deletion_screen.dart';
import 'package:tashil_real_estate/features/legal/legal_page_screen.dart';

/// TAQ-460: where the retired `/investor-dashboard` link goes (the owner's real portfolio).
const String investorDashboardRedirect = '/owner?tab=portfolio';

/// TAQ-546: where the retired `/financial-dashboard` link goes. That page showed sample figures to
/// anyone; the real ones are inside each role's own workspace. An owner lands on Financials, other
/// roles on their home, and a visitor signs in first and then follows the same link.
String financialDashboardRedirect(RoleSessionStatus status, String role) {
  const path = '/financial-dashboard';
  switch (status) {
    case RoleSessionStatus.loading:
      return Uri(path: RouteAccess.authCheck, queryParameters: {'from': path}).toString();
    case RoleSessionStatus.signedOut:
      return Uri(path: RouteAccess.login, queryParameters: {'redirect': path}).toString();
    case RoleSessionStatus.signedIn:
      final home = RouteAccess.homeFor(role);
      return home == '/owner' ? '/owner?tab=financials' : home;
  }
}

/// Decides where a navigation to [uri] should go, using [RouteAccess]:
/// - protected routes wait on `/auth-check` while the role is still loading,
/// - signed-out users go to `/login?redirect=<route>`,
/// - signed-in users without an allowed role go to their own home.
/// Returns null to allow the navigation.
String? guardRedirect(Uri uri, RoleSessionStatus status, String role) {
  final path = uri.path.isEmpty ? '/' : uri.path;

  if (path == RouteAccess.authCheck) {
    if (status == RoleSessionStatus.loading) return null;
    final from = Uri.tryParse(uri.queryParameters['from'] ?? '');
    final safe = from != null &&
        !from.hasScheme &&
        !from.hasAuthority &&
        from.path.startsWith('/') &&
        from.path != RouteAccess.authCheck;
    final target = safe ? from : Uri(path: '/');
    return guardRedirect(target, status, role) ?? target.toString();
  }

  if (!RouteAccess.isProtected(path)) return null;
  switch (status) {
    case RoleSessionStatus.loading:
      return Uri(path: RouteAccess.authCheck, queryParameters: {'from': uri.toString()}).toString();
    case RoleSessionStatus.signedOut:
      return Uri(path: RouteAccess.login, queryParameters: {'redirect': uri.toString()}).toString();
    case RoleSessionStatus.signedIn:
      return RouteAccess.canAccess(path, role) ? null : RouteAccess.homeFor(role);
  }
}

/// TAQ-239: where the router starts for the address the browser opened.
///
/// The app uses hash URLs (`/#/privacy`), but `/privacy`, `/terms` and `/delete-account` are the plain addresses
/// people, signup consent links and app stores use. Hosting answers every path with index.html,
/// so those arrive with an empty hash and would open the marketplace. Start on the matching legal
/// page instead. Only an empty fragment counts: after navigating, the URL becomes `/privacy#/...`
/// and a reload must follow the hash, not the path.
///
/// TAQ-321: a shared listing link (`/property/<id>`) starts on that listing the same way.
String initialLocationFor(Uri browserUrl) {
  if (browserUrl.fragment.isNotEmpty) return '/';
  var path = browserUrl.path;
  if (path.length > 1 && path.endsWith('/')) path = path.substring(0, path.length - 1);
  for (final document in LegalDocument.values) {
    if (path == document.route) return document.route;
  }
  if (path == AccountDeletionScreen.route) return AccountDeletionScreen.route; // TAQ-347
  // TAQ-475 (Retest 24 O2b): the plain retired address opens the portfolio too, not the marketplace.
  if (path == '/investor-dashboard') return investorDashboardRedirect;
  return listingRouteForPath(path) ?? '/';
}

GoRouter buildAppRouter({
  required RoleSession session,
  String initialLocation = '/',
  /// Replaces a route's screen in tests; return null to keep the real one.
  @visibleForTesting Widget? Function(String route)? screenOverride,
}) {
  GoRoute route(String path, Widget Function(GoRouterState state) screen) {
    return GoRoute(
      path: path,
      // TAQ-190: browser Back on web can't leave a page while a request is being sent.
      onExit: (context, state) => !NavigationLock.held,
      builder: (context, state) {
        final page = screenOverride?.call(path) ?? screen(state);
        final gated = RouteAccess.isProtected(path) ? RoleGate(route: path, session: session, child: page) : page;
        return _BackToMarketplace(path: path, child: gated);
      },
    );
  }

  return GoRouter(
    initialLocation: initialLocation,
    refreshListenable: session,
    redirect: (context, state) => guardRedirect(state.uri, session.status, session.role),
    routes: [
      route('/', (_) => const PublicMarketplaceScreen()),
      // TAQ-321: share links open the listing itself, on top of the marketplace.
      // TAQ-339: an empty or malformed share link shows "listing not available" over the marketplace.
      route(unavailableListingRoute, (_) => const PropertyLinkOpener(
            key: ValueKey('listing-link-unavailable-route'),
            propertyId: '',
            child: PublicMarketplaceScreen(),
          )),
      route('/property/:id', (state) => PropertyLinkOpener(
            key: ValueKey('listing-link-${state.pathParameters['id']}'),
            propertyId: state.pathParameters['id'] ?? '',
            child: const PublicMarketplaceScreen(),
          )),
      route('/valuation', (_) => const SmartValuationScreen()),
      route('/lease-builder', (_) => const LeaseBuilderScreen()),
      route('/rent-collection', (_) => const RentCollectionScreen()),
      route('/checkout', (state) => TenantCheckoutScreen(invoiceId: state.uri.queryParameters['invoice'])),
      route('/payment-schedule', (state) => PaymentScheduleScreen(propertyId: state.uri.queryParameters['property'])),
      route('/image-moderation', (_) => const ImageModerationScreen()),
      // TAQ-460 (Retest 23 O2): the sample investor dashboard is gone; old links open the owner's
      // real portfolio (the Owner portal's own role gate applies there).
      GoRoute(path: '/investor-dashboard', redirect: (context, state) => investorDashboardRedirect),
      route('/market-index', (_) => const MarketIndexScreen()),
      route('/fast-onboarding', (state) {
        final extra = state.extra as Map<String, dynamic>?;
        return FastOnboardingScreen(
          initialDraft: extra?['initialDraft'] as FastPropertyDraft?,
          existingPropertyId: extra?['existingPropertyId'] as String?,
        );
      }),
      // TAQ-546: the page with sample figures is gone; old links open the role's real workspace.
      GoRoute(path: '/financial-dashboard', redirect: (context, state) => financialDashboardRedirect(session.status, session.role)),
      route(LegalDocument.privacy.route, (_) => const LegalPageScreen(document: LegalDocument.privacy)),
      route(LegalDocument.terms.route, (_) => const LegalPageScreen(document: LegalDocument.terms)),
      route(AccountDeletionScreen.route, (_) => const AccountDeletionScreen()), // TAQ-347
      route(RouteAccess.login, (_) => const LoginScreen()),
      route(RouteAccess.authCheck, (_) => const RoleCheckingView()),
      route('/super-admin', (_) => const SuperAdminDashboard()),
      route('/admin', (state) => AdminDashboard(initialView: state.uri.queryParameters['view'])),
      route('/agency', (_) => const AgencyDashboard()),
      route('/owner', (state) => OwnerDashboard(initialView: OwnerDashboard.viewForTab(state.uri.queryParameters['tab']))),
      route('/tenant', (_) => const TenantDashboard()),
    ],
  );
}

/// TAQ-274: where a cold start should land once the saved session is known. A signed-in staff,
/// owner, tenant or agency account that opens on the marketplace goes to its own workspace; a
/// visitor, an investor (home is `/`) or a user who already navigated somewhere stays put.
String? launchLandingFor(RoleSessionStatus status, String role, String currentPath) {
  if (status != RoleSessionStatus.signedIn || currentPath != '/') return null;
  final home = RouteAccess.homeFor(role);
  return home == '/' ? null : home;
}

final GoRouter appRouter = _buildMainRouter();

GoRouter _buildMainRouter() {
  final start = kIsWeb ? initialLocationFor(Uri.base) : '/';
  if (start != '/') showHashRouteInAddressBar(start);
  final router = buildAppRouter(session: RoleSession.instance, initialLocation: start);
  // The native app always starts on `/`; the web keeps the address the user opened.
  if (!kIsWeb) _landOnRoleHomeOnce(router, RoleSession.instance);
  return router;
}

void _landOnRoleHomeOnce(GoRouter router, RoleSession session) {
  late final VoidCallback listener;
  bool settle() {
    if (session.status == RoleSessionStatus.loading) return false;
    final target = launchLandingFor(session.status, session.role, router.routerDelegate.currentConfiguration.uri.path);
    if (target != null) router.go(target);
    return true;
  }

  listener = () {
    if (settle()) session.removeListener(listener);
  };
  if (session.status == RoleSessionStatus.loading) {
    session.addListener(listener);
  } else {
    WidgetsBinding.instance.addPostFrameCallback((_) => settle());
  }
}

/// TAQ-255: Android Back on a public sub-page that was opened with `go` (nothing to pop) returns
/// to the marketplace instead of closing the app. The marketplace and the role portals keep the
/// normal behaviour (Back leaves the app); pages pushed on top pop as usual.
class _BackToMarketplace extends StatelessWidget {
  const _BackToMarketplace({required this.path, required this.child});

  static const Set<String> _roots = {'/', '/owner', '/tenant', '/agency', '/admin', '/super-admin', '/auth-check'};

  final String path;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (_roots.contains(path)) return child;
    final router = GoRouter.maybeOf(context);
    if (router == null || router.canPop()) return child;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) router.go('/');
      },
      child: child,
    );
  }
}
