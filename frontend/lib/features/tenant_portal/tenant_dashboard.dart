import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/country_controller.dart';
import 'package:tashil_real_estate/core/localization/country_switcher.dart';
import 'package:tashil_real_estate/core/localization/language_switcher.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/design_system/dialogs/tashil_dialogs.dart';
import 'package:tashil_real_estate/core/services/user_profile_service.dart';
import 'package:tashil_real_estate/core/utils/user_avatar_utils.dart';
import 'package:tashil_real_estate/core/utils/responsive_layout.dart';
import 'package:tashil_real_estate/core/services/firebase_auth_service.dart';
import 'package:tashil_real_estate/core/widgets/app_settings_dialog.dart';
import 'models/tenant_models.dart';
import 'services/tenant_lease_service.dart';
import 'views/tenant_home_view.dart';
import 'views/tenant_notifications_view.dart';
import 'views/tenant_payments_view.dart';
import 'views/tenant_requests_view.dart';
import 'views/tenant_support_view.dart';

/// TAQ-268: logging out asks first, so a stray tap on the header does not sign the tenant out.
Future<bool> confirmLogout(BuildContext context) {
  final loc = AppLocalizations.of(context);
  return TashilAlertDialog.showConfirmation(
    context: context,
    title: loc.tr('logoutConfirmTitle'),
    message: loc.tr('logoutConfirmBody'),
    confirmLabel: loc.tr('logout'),
    cancelLabel: loc.tr('cancel'),
    icon: Icons.logout,
    isDestructive: true,
  );
}

class TenantDashboard extends StatefulWidget {
  const TenantDashboard({super.key});

  @override
  State<TenantDashboard> createState() => _TenantDashboardState();
}

class _TenantDashboardState extends State<TenantDashboard> {
  int _selectedIndex = 0;

  // TAQ-267: «طلباتي» has its own tab. TAQ-266: notifications open the tab they are about.
  late final List<Widget> _views = [
    const TenantHomeView(),
    const TenantPaymentsView(),
    const TenantSupportView(),
    const TenantRequestsView(),
    TenantNotificationsView(onOpen: (tab) => setState(() => _selectedIndex = tab)),
  ];

  late final Stream<List<TenantNotification>> _notifications = TenantLeaseService.instance.watchNotifications();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Locale>(
      valueListenable: LocaleController.currentLocale,
      builder: (context, locale, _) {
        return ValueListenableBuilder<String>(
          valueListenable: CountryController.currentCountry,
          builder: (context, country, _) {
            final loc = AppLocalizations.of(context);
            final colorScheme = Theme.of(context).colorScheme;

            Widget body = _views[_selectedIndex];

            // Constrain width on desktop
            if (!ResponsiveLayout.isMobile(context)) {
              body = Center(
                child: Container(
                  width: 860,
                  margin: const EdgeInsets.symmetric(vertical: 24),
                  decoration: BoxDecoration(
                    color: colorScheme.surface,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                        color: colorScheme.shadow.withValues(alpha: 0.05),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                    border: Border.all(color: colorScheme.outlineVariant),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: body,
                ),
              );
            }

            return Scaffold(
              backgroundColor: ResponsiveLayout.isMobile(context)
                  ? colorScheme.surface
                  : colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              appBar: AppBar(
                // TAQ-268: the header names the signed-in tenant and the role.
                title: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: colorScheme.primary,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(Icons.person_pin_rounded, color: colorScheme.onPrimary, size: 18),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: ValueListenableBuilder<UserProfileData>(
                        valueListenable: UserProfileService().profileNotifier,
                        builder: (context, profile, _) {
                          final name = profile.hasFullName
                              ? profile.fullName
                              : UserAvatarUtils.getDisplayName(UserAvatarUtils.safeCurrentUser, '');
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (name.isNotEmpty)
                                Text(name, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: colorScheme.onSurface)),
                              Text(
                                loc.tr('roleTenant'),
                                style: name.isNotEmpty
                                    ? TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant)
                                    : TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: colorScheme.onSurface),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
                centerTitle: false,
                leading: IconButton(
                  icon: const Icon(Icons.travel_explore),
                  // TAQ-267: browsing keeps the tenant signed in; the label no longer suggests leaving.
                  tooltip: loc.tr('tnBrowseMarket'),
                  onPressed: () => context.go('/'),
                ),
                actions: [
                  // TAQ-268: dark mode and palettes live in Settings, not in the tenant's header.
                  const CountrySwitcher(isCompact: true, showLabel: false),
                  const SizedBox(width: 4),
                  const LanguageSwitcher(isCompact: true, showLabel: false),
                  const SizedBox(width: 4),
                  IconButton(
                    icon: const Icon(Icons.settings_rounded),
                    tooltip: loc.tr('settings'),
                    onPressed: () => AppSettingsDialog.show(context),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    icon: Icon(Icons.logout, color: colorScheme.error),
                    tooltip: loc.tr('logout'),
                    onPressed: () async {
                      if (!await confirmLogout(context)) return;
                      await FirebaseAuthService().signOut();
                      if (context.mounted) context.go('/login');
                    },
                  ),
                  const SizedBox(width: 8),
                ],
              ),
              body: body,
              bottomNavigationBar: NavigationBar(
                selectedIndex: _selectedIndex,
                onDestinationSelected: (index) {
                  setState(() {
                    _selectedIndex = index;
                  });
                },
                destinations: [
                  NavigationDestination(
                    icon: const Icon(Icons.home_outlined),
                    selectedIcon: const Icon(Icons.home),
                    label: loc.tr('navOverview'),
                  ),
                  NavigationDestination(
                    icon: const Icon(Icons.payment_outlined),
                    selectedIcon: const Icon(Icons.payment),
                    label: loc.tr('navFinancials'),
                  ),
                  NavigationDestination(
                    icon: const Icon(Icons.handyman_outlined),
                    selectedIcon: const Icon(Icons.handyman),
                    label: loc.tr('navMaintenance'),
                  ),
                  NavigationDestination(
                    icon: const Icon(Icons.assignment_outlined),
                    selectedIcon: const Icon(Icons.assignment),
                    label: loc.tr('tnMyRequests'),
                  ),
                  NavigationDestination(
                    icon: StreamBuilder<List<TenantNotification>>(
                      stream: _notifications,
                      builder: (context, snapshot) {
                        final unread = (snapshot.data ?? const <TenantNotification>[]).where((n) => !n.read).length;
                        return Badge(
                          isLabelVisible: unread > 0,
                          label: Text('$unread'),
                          child: const Icon(Icons.notifications_outlined),
                        );
                      },
                    ),
                    selectedIcon: const Icon(Icons.notifications),
                    label: loc.tr('tnNotifications'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
