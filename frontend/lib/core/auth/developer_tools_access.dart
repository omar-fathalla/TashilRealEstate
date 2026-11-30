import 'package:tashil_real_estate/core/auth/role_session.dart';
import 'package:tashil_real_estate/core/auth/trusted_role.dart';

/// TAQ-253: the Firebase services hub, the Material 3 showcases and the motion picker are
/// developer and platform tools. Visitors, owners, tenants, investors, agencies and admins do
/// not see them; only the SuperAdmin does (its dashboard already links to them).
class DeveloperToolsAccess {
  DeveloperToolsAccess._();

  static bool visibleFor(String role) => role == TrustedRole.superAdmin;

  static bool get visible => visibleFor(RoleSession.instance.role);
}
