import 'package:flutter/material.dart';
import 'package:tashil_real_estate/core/widgets/confirm_logout.dart';
import 'package:go_router/go_router.dart';
import 'package:tashil_real_estate/core/design_system/buttons/tashil_buttons.dart';
import 'package:tashil_real_estate/core/design_system/cards/tashil_cards.dart';
import 'package:tashil_real_estate/core/design_system/chips/tashil_chips.dart';
import 'package:tashil_real_estate/core/design_system/dialogs/tashil_dialogs.dart';
import 'package:tashil_real_estate/core/design_system/empty_state/tashil_empty_state.dart';
import 'package:tashil_real_estate/core/design_system/loading/tashil_loading.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/services/firebase_auth_service.dart';
import 'package:tashil_real_estate/core/utils/currency_formatter.dart';
import 'package:tashil_real_estate/core/widgets/app_settings_dialog.dart';
import 'package:tashil_real_estate/features/admin/admin_data_source.dart';
import 'package:tashil_real_estate/features/admin/admin_operations.dart';
import 'package:tashil_real_estate/features/admin/admin_operations_firebase.dart';
import 'package:tashil_real_estate/features/admin/admin_operations_views.dart';
import 'package:tashil_real_estate/features/auth/widgets/second_factor_dialogs.dart';

enum _AdminView { listings, users, agencies, maintenance, contracts }

/// Workspace for the platform Admin role (`/admin`): moderate listings, read users and agencies,
/// and (TAQ-320/345) follow maintenance requests and read contracts. It is deliberately smaller than the SuperAdmin dashboard: no roles, payments,
/// platform settings or lease data (TAQ-365: the personal Settings dialog is there). The server enforces the same limits (firestore.rules,
/// `listUsersForAdmin`), so hiding a control here is never the only protection.
class AdminDashboard extends StatefulWidget {
  const AdminDashboard({super.key, this.dataSource, this.operations, this.onSignOut, this.initialView});

  final AdminDataSource? dataSource;

  /// TAQ-320: maintenance and contracts. Null with a test [dataSource] means no such tabs, unless
  /// that data source implements [AdminOperationsSource] itself; the real app uses Firestore.
  final AdminOperationsSource? operations;

  /// `users` or `agencies` opens that view first (TAQ-275: SuperAdmin's "users & roles" link).
  final String? initialView;
  final Future<void> Function()? onSignOut;

  @override
  State<AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<AdminDashboard> {
  late final AdminDataSource _data = widget.dataSource ?? FirebaseAdminDataSource();
  _AdminView _view = _AdminView.listings;
  final List<AdminUserRow> _users = [];
  String? _usersNext;
  bool _usersStarted = false;
  bool _usersLoading = false;
  bool _usersFailed = false;
  final Set<String> _busy = {};
  bool _canVerifyAgencies = false;
  bool _canReadContracts = false;

  // TAQ-528: the live Firestore streams are built once per view and language, not on every build.
  // A new stream per rebuild opened a fresh Properties listener each time the dashboard rebuilt,
  // including the rebuild right after sign-out, which the server rejected with permission-denied.
  String? _streamKey;
  Stream<List<AdminListing>>? _listingsStream;
  Stream<List<AdminAgencyRow>>? _agenciesStream;

  void _selectStream(String key) {
    if (_streamKey == key) return;
    _streamKey = key;
    _listingsStream = null;
    _agenciesStream = null;
  }

  late final AdminOperationsSource? _ops = widget.operations ??
      (widget.dataSource is AdminOperationsSource
          ? widget.dataSource as AdminOperationsSource
          : (widget.dataSource == null ? FirebaseAdminOperationsSource() : null));

  @override
  void initState() {
    super.initState();
    if (widget.initialView == 'users') {
      _view = _AdminView.users;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadUsers();
      });
    } else if (widget.initialView == 'agencies') {
      _view = _AdminView.agencies;
    } else if (widget.initialView == 'maintenance' && _ops != null) {
      _view = _AdminView.maintenance;
    }
    _ops?.canReadContracts().then((value) {
      if (mounted && value) setState(() => _canReadContracts = true);
    }).catchError((Object _) {});
    _data.canVerifyAgencies().then((value) {
      if (mounted && value) setState(() => _canVerifyAgencies = true);
    }).catchError((Object _) {});
  }

  Future<void> _run(String listingId, Future<void> Function() action, AppLocalizations loc) async {
    setState(() => _busy.add(listingId));
    try {
      await action();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(loc.tr('adminActionFailed'))));
      }
    } finally {
      if (mounted) setState(() => _busy.remove(listingId));
    }
  }

  Future<void> _signOut() async {
    if (!await confirmLogout(context)) return;
    await (widget.onSignOut ?? FirebaseAuthService().signOut)();
    if (mounted) context.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Locale>(
      valueListenable: LocaleController.currentLocale,
      builder: (context, locale, _) {
        final loc = AppLocalizations.of(context);
        final colorScheme = Theme.of(context).colorScheme;
        return Scaffold(
          backgroundColor: colorScheme.surfaceContainerLow,
          appBar: AppBar(
            backgroundColor: colorScheme.surfaceContainerLowest,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(loc.tr('appName'), style: const TextStyle(fontWeight: FontWeight.bold)),
                Text(
                  loc.tr('adminWorkspaceTitle'),
                  style: TextStyle(fontSize: 12, color: colorScheme.primary, fontWeight: FontWeight.w600),
                ),
              ],
            ),
            actions: [
              // TAQ-365: language, country, theme and the legal pages. SuperAdmin-only tools stay
              // hidden there (DeveloperToolsAccess), and staff cannot delete their account.
              TashilIconButton.tonal(
                key: const ValueKey('adminSettingsButton'),
                icon: Icons.settings_outlined,
                size: 38,
                iconSize: 20,
                tooltip: loc.tr('settings'),
                onPressed: () => AppSettingsDialog.show(context),
              ),
              const SizedBox(width: 8),
              // TAQ-185: platform Admin can add an authenticator app as a second factor.
              TashilIconButton.tonal(
                icon: Icons.verified_user_outlined,
                size: 38,
                iconSize: 20,
                tooltip: loc.tr('mfaTitle'),
                onPressed: () => SecondFactorSetupDialog.show(context),
              ),
              const SizedBox(width: 8),
              TashilIconButton.tonal(
                icon: Icons.logout_rounded,
                size: 38,
                iconSize: 20,
                tooltip: loc.tr('logout'),
                onPressed: _signOut,
              ),
              const SizedBox(width: 12),
            ],
          ),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 960),
              child: Padding(
                padding: const EdgeInsetsDirectional.symmetric(horizontal: 16, vertical: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _tabs(
                      (narrow) => TashilConnectedButtonGroup<_AdminView>(
                      isFullWidth: !narrow,
                      selectedValue: _view,
                      onSelectionChanged: (value) {
                        setState(() => _view = value);
                        if (value == _AdminView.users) _loadUsers();
                      },
                      segments: [
                        TashilConnectedButtonSegment(
                          value: _AdminView.listings,
                          label: loc.tr('adminTabListings'),
                          icon: Icons.apartment_rounded,
                        ),
                        TashilConnectedButtonSegment(
                          value: _AdminView.users,
                          label: loc.tr('adminTabUsers'),
                          icon: Icons.people_alt_outlined,
                        ),
                        TashilConnectedButtonSegment(
                          value: _AdminView.agencies,
                          label: loc.tr('adminTabAgencies'),
                          icon: Icons.business_rounded,
                        ),
                        if (_ops != null)
                          TashilConnectedButtonSegment(
                            value: _AdminView.maintenance,
                            label: loc.tr('adminTabMaintenance'),
                            icon: Icons.build_circle_outlined,
                          ),
                        if (_ops != null && _canReadContracts)
                          TashilConnectedButtonSegment(
                            value: _AdminView.contracts,
                            label: loc.tr('adminTabContracts'),
                            icon: Icons.description_outlined,
                          ),
                      ],
                    ),
                    ),
                    if (_view == _AdminView.users || _view == _AdminView.agencies || _view == _AdminView.contracts) ...[
                      const SizedBox(height: 8),
                      Text(
                        loc.tr('adminReadOnlyNote'),
                        key: const Key('admin-read-only-note'),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Expanded(child: _body(loc, locale.languageCode)),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// TAQ-320: on a phone the tabs keep their full labels and scroll sideways instead of truncating.
  Widget _tabs(Widget Function(bool narrow) group) => LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 600;
          return narrow
              ? SingleChildScrollView(key: const Key('admin-tabs-scroll'), scrollDirection: Axis.horizontal, child: group(true))
              : group(false);
        },
      );

  Widget _body(AppLocalizations loc, String lang) {
    switch (_view) {
      case _AdminView.listings:
        return _listings(loc, lang);
      case _AdminView.users:
        return _usersList(loc);
      case _AdminView.agencies:
        return _agencies(loc, lang);
      case _AdminView.maintenance:
        final ops = _ops;
        return ops == null ? _listings(loc, lang) : AdminMaintenancePanel(source: ops);
      case _AdminView.contracts:
        final ops = _ops;
        return ops == null || !_canReadContracts ? _listings(loc, lang) : AdminContractsPanel(source: ops, langCode: lang);
    }
  }

  Widget _loading() => const Center(child: TashilLoadingIndicator(size: 48.0));

  Widget _empty(AppLocalizations loc, IconData icon, String key) =>
      TashilEmptyState(icon: icon, title: loc.tr(key), message: '');

  Widget _error(AppLocalizations loc) =>
      TashilEmptyState(icon: Icons.error_outline_rounded, title: loc.tr('adminLoadError'), message: '');

  Widget _listings(AppLocalizations loc, String lang) {
    _selectStream('listings|$lang');
    return StreamBuilder<List<AdminListing>>(
      stream: _listingsStream ??= _data.watchListings(lang),
      builder: (context, snapshot) {
        if (snapshot.hasError) return _error(loc);
        final items = snapshot.data;
        if (items == null) return _loading();
        if (items.isEmpty) return _empty(loc, Icons.apartment_rounded, 'adminNoListings');
        return ListView.separated(
          itemCount: items.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (context, index) => _listingCard(items[index], loc, lang),
        );
      },
    );
  }

  /// TAQ-274: hiding takes a live listing off the marketplace, so it needs a confirm and a reason.
  Future<void> _confirmHide(AdminListing item, AppLocalizations loc) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => AdminHideReasonDialog(title: item.title),
    );
    if (reason == null || !mounted) return;
    await _run(item.id, () => _data.hide(item, reason: reason), loc);
  }

  Future<void> _confirmRestore(AdminListing item, AppLocalizations loc) async {
    final ok = await TashilAlertDialog.showConfirmation(
      context: context,
      title: loc.tr('adminRestoreConfirmTitle'),
      message: loc.tr('adminRestoreConfirmBody').replaceAll('{title}', item.title),
      confirmLabel: loc.tr('adminRestore'),
      cancelLabel: loc.tr('cancel'),
      icon: Icons.visibility_outlined,
    );
    if (!ok || !mounted) return;
    await _run(item.id, () => _data.restore(item), loc);
  }

  Widget _listingCard(AdminListing item, AppLocalizations loc, String lang) {
    final theme = Theme.of(context);
    final busy = _busy.contains(item.id);
    final price = CurrencyFormatter.formatPriceWithCurrency(
      amount: item.pricePerMonth,
      currencyCode: item.currencyCode,
      langCode: lang,
    );
    return TashilCard.outlined(
      key: Key('admin-listing-${item.id}'),
      padding: const EdgeInsetsDirectional.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(item.title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
          if (item.location.isNotEmpty)
            Text(item.location, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 4),
          Text(price, style: theme.textTheme.bodyMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              TashilAssistChip(
                label: item.hidden
                    ? loc.tr('adminStatusHidden')
                    : (item.isPublished ? loc.tr('adminStatusLive') : loc.tr('adminStatusOffline')),
                icon: item.hidden
                    ? Icons.visibility_off_outlined
                    : (item.isPublished ? Icons.public_rounded : Icons.cloud_off_outlined),
              ),
              if (item.verified) TashilAssistChip(label: loc.tr('adminStatusVerified'), icon: Icons.verified_outlined),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              TashilButton.tonal(
                key: Key('admin-verify-${item.id}'),
                label: item.verified ? loc.tr('adminUnverify') : loc.tr('adminVerify'),
                icon: Icons.verified_outlined,
                isLoading: busy,
                onPressed: busy ? null : () => _run(item.id, () => _data.setVerified(item.id, !item.verified), loc),
              ),
              if (item.hidden)
                TashilButton.outlined(
                  key: Key('admin-restore-${item.id}'),
                  label: loc.tr('adminRestore'),
                  icon: Icons.visibility_outlined,
                  onPressed: busy || !item.canRestore ? null : () => _confirmRestore(item, loc),
                )
              else
                TashilButton.outlined(
                  key: Key('admin-hide-${item.id}'),
                  label: loc.tr('adminHide'),
                  icon: Icons.visibility_off_outlined,
                  onPressed: busy ? null : () => _confirmHide(item, loc),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// Loads the first page, or the next one after the last user already shown. Pages are appended,
  /// so the directory can be read past the server's 100-user page size.
  Future<void> _loadUsers({bool more = false}) async {
    if (_usersLoading) return;
    if (!more && _usersStarted && !_usersFailed) return;
    final startAfter = more ? _usersNext : null;
    if (more && startAfter == null) return;
    setState(() {
      _usersStarted = true;
      _usersLoading = true;
      _usersFailed = false;
    });
    try {
      final page = await _data.loadUsers(startAfter: startAfter);
      if (!mounted) return;
      setState(() {
        _users.addAll(page.users);
        _usersNext = page.nextPageToken;
      });
    } catch (_) {
      if (mounted) setState(() => _usersFailed = true);
    } finally {
      if (mounted) setState(() => _usersLoading = false);
    }
  }

  Widget _usersList(AppLocalizations loc) {
    if (!_usersStarted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadUsers();
      });
      return _loading();
    }
    if (_usersFailed && _users.isEmpty) return _error(loc);
    if (_users.isEmpty) return _usersLoading ? _loading() : _empty(loc, Icons.people_alt_outlined, 'adminNoUsers');
    final hasMore = _usersNext != null;
    return ListView.separated(
      itemCount: _users.length + (hasMore || _usersFailed ? 1 : 0),
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        if (index == _users.length) {
          return Center(
            child: TashilButton.tonal(
              key: const Key('admin-users-load-more'),
              label: _usersFailed ? loc.tr('adminLoadError') : loc.tr('adminLoadMore'),
              icon: Icons.expand_more_rounded,
              isLoading: _usersLoading,
              onPressed: _usersLoading ? null : () => _loadUsers(more: true),
            ),
          );
        }
        final user = _users[index];
        return TashilCard.outlined(
          key: Key('admin-user-${user.uid}'),
          padding: const EdgeInsetsDirectional.all(14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(user.fullName.isEmpty ? user.email : user.fullName,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
                    if (user.fullName.isNotEmpty) Text(user.email, style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (user.effectiveRole.isNotEmpty)
                    TashilAssistChip(key: Key('admin-user-role-${user.uid}'), label: _roleLabel(loc, user.effectiveRole)),
                  if (user.rolesDiffer)
                    TashilAssistChip(
                      key: Key('admin-user-profile-role-${user.uid}'),
                      label: '${loc.tr('adminProfileRole')}: ${_roleLabel(loc, user.role)}',
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _agencies(AppLocalizations loc, String lang) {
    _selectStream('agencies|$lang');
    return StreamBuilder<List<AdminAgencyRow>>(
      stream: _agenciesStream ??= _data.watchAgencies(lang),
      builder: (context, snapshot) {
        if (snapshot.hasError) return _error(loc);
        final items = snapshot.data;
        if (items == null) return _loading();
        if (items.isEmpty) return _empty(loc, Icons.business_rounded, 'adminNoAgencies');
        return ListView.separated(
          itemCount: items.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final agency = items[index];
            final busy = _busy.contains('agency-${agency.id}');
            final licence = [
              if (agency.orn.isNotEmpty) '${loc.tr('adminAgencyOrn')}: ${agency.orn}',
              if (agency.rera.isNotEmpty) '${loc.tr('adminAgencyRera')}: ${agency.rera}',
            ].join('  ·  ');
            return TashilCard.outlined(
              key: Key('admin-agency-${agency.id}'),
              padding: const EdgeInsetsDirectional.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(agency.name,
                                style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
                            if (agency.city.isNotEmpty) Text(agency.city, style: Theme.of(context).textTheme.bodySmall),
                            if (licence.isNotEmpty)
                              Text(licence, key: Key('admin-agency-licence-${agency.id}'), style: Theme.of(context).textTheme.bodySmall),
                          ],
                        ),
                      ),
                      TashilAssistChip(
                        key: Key('admin-agency-status-${agency.id}'),
                        label: loc.tr(_licenceStatusKey(agency.licenceStatus)),
                        icon: agency.licenceStatus == 'verified'
                            ? Icons.verified_outlined
                            : (agency.licenceStatus == 'rejected' ? Icons.block_outlined : Icons.schedule_outlined),
                      ),
                    ],
                  ),
                  if (_canVerifyAgencies) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        TashilButton.tonal(
                          key: Key('admin-agency-verify-${agency.id}'),
                          label: loc.tr('adminAgencyVerify'),
                          icon: Icons.verified_outlined,
                          isLoading: busy,
                          onPressed: busy || agency.licenceStatus == 'verified'
                              ? null
                              : () => _run('agency-${agency.id}', () => _data.setAgencyLicence(agency.id, 'verified'), loc),
                        ),
                        TashilButton.outlined(
                          key: Key('admin-agency-reject-${agency.id}'),
                          label: loc.tr('adminAgencyReject'),
                          icon: Icons.block_outlined,
                          onPressed: busy || agency.licenceStatus == 'rejected'
                              ? null
                              : () => _run('agency-${agency.id}', () => _data.setAgencyLicence(agency.id, 'rejected'), loc),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }

  static String _licenceStatusKey(String status) {
    switch (status) {
      case 'verified':
        return 'adminLicenceVerified';
      case 'pending':
        return 'adminLicencePending';
      case 'rejected':
        return 'adminLicenceRejected';
      default:
        return 'adminLicenceUnverified';
    }
  }

  String _roleLabel(AppLocalizations loc, String role) {
    switch (role) {
      case 'SuperAdmin':
        return loc.tr('roleSuperAdmin');
      case 'Admin':
        return loc.tr('roleAdmin');
      case 'AgencyAdmin':
        return loc.tr('roleAgency');
      case 'Owner':
        return loc.tr('roleOwner');
      case 'Tenant':
        return loc.tr('roleTenant');
      case 'Investor':
        return loc.tr('roleInvestor');
      default:
        return role;
    }
  }
}


/// Confirm + required reason before an admin hides a listing (TAQ-274). Pops the trimmed reason,
/// or null when cancelled.
class AdminHideReasonDialog extends StatefulWidget {
  final String title;
  const AdminHideReasonDialog({super.key, required this.title});

  @override
  State<AdminHideReasonDialog> createState() => _AdminHideReasonDialogState();
}

class _AdminHideReasonDialogState extends State<AdminHideReasonDialog> {
  final _reason = TextEditingController();
  bool _showError = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _reason.text.trim();
    if (text.isEmpty) {
      setState(() => _showError = true);
      return;
    }
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return AlertDialog(
      icon: const Icon(Icons.visibility_off_outlined),
      title: Text(loc.tr('adminHideConfirmTitle')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(loc.tr('adminHideConfirmBody').replaceAll('{title}', widget.title)),
          const SizedBox(height: 12),
          TextField(
            key: const Key('admin-hide-reason'),
            controller: _reason,
            maxLength: 300,
            maxLines: 3,
            minLines: 1,
            autofocus: true,
            onChanged: (_) {
              if (_showError) setState(() => _showError = false);
            },
            decoration: InputDecoration(
              labelText: loc.tr('adminHideReason'),
              errorText: _showError ? loc.tr('adminHideReasonRequired') : null,
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(loc.tr('cancel'))),
        FilledButton(key: const Key('admin-hide-confirm'), onPressed: _submit, child: Text(loc.tr('adminHide'))),
      ],
    );
  }
}
