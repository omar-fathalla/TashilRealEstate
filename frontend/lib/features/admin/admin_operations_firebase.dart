import 'package:tashil_real_estate/core/services/signout_listeners.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:tashil_real_estate/features/admin/admin_operations.dart';
import 'package:tashil_real_estate/features/maintenance/models/maintenance_ticket.dart';
import 'package:tashil_real_estate/features/portfolio/models/portfolio_models.dart';

/// TAQ-320: Firestore side of [AdminOperationsSource]. Kept apart from the listing moderation
/// source so each file's writes stay pinned by their own tests. The only writes are Maintenance
/// updates of `status`, `escalated`, `resolution_note` and `updated_at`, which is what
/// firestore.rules allow platform staff; leases are only read.
class FirebaseAdminOperationsSource implements AdminOperationsSource {
  FirebaseAdminOperationsSource({FirebaseFirestore? firestore}) : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _maintenance => _db.collection('Maintenance');

  @override
  Stream<List<MaintenanceTicket>> watchMaintenance() {
    return _maintenance.limit(200).snapshots().untilSignOut(requiresSignIn: true).map(
          (snap) => snap.docs.map((d) => MaintenanceTicket.fromMap(d.id, d.data())).toList(),
        );
  }

  @override
  Future<void> escalateMaintenance(String id) {
    return _maintenance.doc(id).update({
      'status': 'escalated',
      'escalated': true,
      'updated_at': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> resolveMaintenance(String id, {String note = ''}) {
    final text = note.trim();
    return _maintenance.doc(id).update({
      'status': 'resolved',
      if (text.isNotEmpty) 'resolution_note': text.length > 1000 ? text.substring(0, 1000) : text,
      'updated_at': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<bool> canReadContracts() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return false;
    final claims = (await user.getIdTokenResult()).claims ?? const {};
    return claims['role'] == 'SuperAdmin' || claims['role'] == 'Admin'; // TAQ-345
  }

  @override
  Stream<List<PortfolioLease>> watchContracts() {
    return _db.collection('Leases').limit(200).snapshots().untilSignOut(requiresSignIn: true).map(
          (snap) => snap.docs.map((d) => PortfolioLease.fromMap(d.id, d.data())).toList(),
        );
  }
}
