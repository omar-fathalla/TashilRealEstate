import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/auth/role_session.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/widgets/public_header_navbar.dart';

class _FakeUser implements User {
  @override
  String? get email => 'someone@x.com';

  @override
  String? get displayName => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => RoleSession.instance.debugSet(RoleSessionStatus.signedOut));
  final loc = AppLocalizations(const Locale('ar'));

  test('TAQ-273: investor has no "back to dashboard" entry', () {
    RoleSession.instance.debugSet(RoleSessionStatus.signedIn, 'Investor');
    final info = PublicHeaderNavbar.debugResolveUserInfo(_FakeUser(), loc);
    expect(info.dashboardRoute, '/');
    expect(info.hasDashboard, isFalse);
  });

  test('TAQ-273: portal roles keep it', () {
    for (final role in ['Owner', 'Tenant', 'AgencyAdmin', 'Admin']) {
      RoleSession.instance.debugSet(RoleSessionStatus.signedIn, role);
      expect(PublicHeaderNavbar.debugResolveUserInfo(_FakeUser(), loc).hasDashboard, isTrue, reason: role);
    }
  });
}