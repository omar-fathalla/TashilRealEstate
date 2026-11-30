import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/auth/role_session.dart';
import 'package:tashil_real_estate/core/routing/app_router.dart';

void main() {
  test('TAQ-274: a signed-in cold start on the marketplace lands on the role home', () {
    expect(launchLandingFor(RoleSessionStatus.signedIn, 'Admin', '/'), '/admin');
    expect(launchLandingFor(RoleSessionStatus.signedIn, 'Owner', '/'), '/owner');
    expect(launchLandingFor(RoleSessionStatus.signedIn, 'Tenant', '/'), '/tenant');
    expect(launchLandingFor(RoleSessionStatus.signedIn, 'AgencyAdmin', '/'), '/agency');
  });

  test('TAQ-274: visitors, investors and users who already moved stay put', () {
    expect(launchLandingFor(RoleSessionStatus.signedOut, '', '/'), isNull);
    expect(launchLandingFor(RoleSessionStatus.loading, 'Admin', '/'), isNull);
    expect(launchLandingFor(RoleSessionStatus.signedIn, 'Investor', '/'), isNull);
    expect(launchLandingFor(RoleSessionStatus.signedIn, 'Admin', '/valuation'), isNull);
  });
}