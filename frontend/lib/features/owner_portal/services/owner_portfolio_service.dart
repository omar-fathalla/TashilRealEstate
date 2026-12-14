import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:tashil_real_estate/core/services/signout_listeners.dart';
import 'package:tashil_real_estate/features/owner_portal/models/owner_portfolio.dart';

/// TAQ-453: streams the owner's own server-written portfolio summary. Read only.
class OwnerPortfolioService {
  OwnerPortfolioService({FirebaseFirestore? db}) : _db = db;
  final FirebaseFirestore? _db;

  Stream<OwnerPortfolio> watch(String uid) {
    if (uid.isEmpty || FirebaseAuth.instance.currentUser == null) return const Stream.empty();
    return (_db ?? FirebaseFirestore.instance)
        .collection('Users')
        .doc(uid)
        .collection('portfolio_summary')
        .snapshots().untilSignOut(requiresSignIn: true)
        .map((s) => OwnerPortfolio.fromDocs(s.docs.map((d) => MapEntry(d.id, d.data()))));
  }
}