import 'package:tashil_real_estate/features/maintenance/models/maintenance_ticket.dart';
import 'package:tashil_real_estate/features/portfolio/models/portfolio_models.dart';

/// TAQ-320: maintenance and contracts for the platform staff workspace (`/admin`), on mobile too.
///
/// Optional, like the other "source" interfaces: a data source without it shows no such tabs. Every
/// write here is one firestore.rules already allow: platform staff read every Maintenance request
/// and an Admin may change only `status`, `escalated`, `resolution_note` and `updated_at`. Leases are
/// readable by platform staff, Admin included since TAQ-345, but only SuperAdmin and the parties
/// write them, so the contracts tab is read-only and offered when [canReadContracts] says so.
abstract class AdminOperationsSource {
  Stream<List<MaintenanceTicket>> watchMaintenance();

  /// Hands an open request to platform staff: status `escalated`, `escalated: true`.
  Future<void> escalateMaintenance(String id);

  /// Closes an escalated request: status `resolved`, with an optional note the parties see.
  Future<void> resolveMaintenance(String id, {String note = ''});

  /// Whether the signed-in account may read leases (Admin or SuperAdmin, TAQ-345).
  Future<bool> canReadContracts();

  Stream<List<PortfolioLease>> watchContracts();
}

/// What the Admin may do with a request: escalate it while the owner or agency still has it,
/// and resolve it once it is escalated. Cancelled and resolved requests have no action.
enum AdminMaintenanceAction { escalate, resolve }

AdminMaintenanceAction? adminActionFor(MaintenanceTicket ticket) => switch (ticket.status) {
      'pending' || 'in_progress' => AdminMaintenanceAction.escalate,
      'escalated' => AdminMaintenanceAction.resolve,
      _ => null,
    };
