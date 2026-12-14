import 'package:tashil_real_estate/core/services/signout_listeners.dart';
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

/// Where a signed-in user's saved listings live (TAQ-249).
abstract class FavoritesBackend {
  /// The saved property ids of [uid], kept current.
  Stream<Set<String>> watch(String uid);
  Future<void> add(String uid, String propertyId);
  Future<void> remove(String uid, String propertyId);
}

/// `Users/{uid}/favorites/{propertyId}` with `property_id` and a server `created_at`, the only
/// fields firestore.rules accept. The rules let only that user read, add or remove them.
class FirestoreFavoritesBackend implements FavoritesBackend {
  FirestoreFavoritesBackend({FirebaseFirestore? firestore}) : _firestore = firestore;

  FirebaseFirestore? _firestore;
  FirebaseFirestore get _db => _firestore ??= FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> _col(String uid) => _db.collection('Users').doc(uid).collection('favorites');

  @override
  Stream<Set<String>> watch(String uid) =>
      _col(uid).limit(FavoritesController.maxSaved).snapshots().untilSignOut(requiresSignIn: true).map((s) => s.docs.map((d) => d.id).toSet());

  @override
  Future<void> add(String uid, String propertyId) =>
      _col(uid).doc(propertyId).set({'property_id': propertyId, 'created_at': FieldValue.serverTimestamp()});

  @override
  Future<void> remove(String uid, String propertyId) => _col(uid).doc(propertyId).delete();
}

/// The heart on listing cards and the saved list (TAQ-249).
///
/// Signed in (not anonymous): hearts are saved to the account through [FavoritesBackend], so they
/// show on every device and survive a reload. Signed out or anonymous: hearts stay in memory on this
/// page only and are never sent to the server. Signing in or out starts from that account's own list.
class FavoritesController extends ChangeNotifier {
  FavoritesController({FavoritesBackend? backend, Stream<String?> Function()? userIds})
      : _backendOverride = backend,
        _userIds = userIds;

  /// The app-wide controller. Tests replace it.
  static FavoritesController instance = FavoritesController();

  static const int maxSaved = 200;

  /// How many saved listings the compare view takes at once.
  static const int maxCompare = 3;

  final FavoritesBackend? _backendOverride;
  FavoritesBackend? _backend;
  final Stream<String?> Function()? _userIds;
  StreamSubscription<String?>? _userSub;
  StreamSubscription<Set<String>>? _favSub;
  bool _started = false;
  String? _uid;
  Set<String> _ids = <String>{};

  FavoritesBackend get _store => _backend ??= _backendOverride ?? FirestoreFavoritesBackend();

  Set<String> get ids => Set.unmodifiable(_ids);
  int get count => _ids.length;
  bool isSaved(String propertyId) => _ids.contains(propertyId);

  /// The signed-in account the hearts are saved to, or null when they are local to this page.
  String? get uid => _uid;
  bool get savesToAccount => _uid != null;

  static Stream<String?> _firebaseUserIds() =>
      FirebaseAuth.instance.authStateChanges().map((u) => u == null || u.isAnonymous ? null : u.uid);

  /// Starts following the signed-in user. Safe to call many times; without Firebase (tests,
  /// harnesses) the hearts simply stay local.
  void ensureStarted() {
    if (_started) return;
    _started = true;
    try {
      _userSub = (_userIds ?? _firebaseUserIds)().listen(_onUser, onError: (Object e) {
        debugPrint('Favorites: auth stream error: $e');
      });
    } catch (e) {
      debugPrint('Favorites: staying local: $e');
    }
  }

  void _onUser(String? uid) {
    if (uid == _uid) return;
    _favSub?.cancel();
    _favSub = null;
    _uid = uid;
    _ids = <String>{};
    notifyListeners();
    if (uid == null) return;
    _favSub = _store.watch(uid).listen((ids) {
      if (_uid != uid) return;
      _ids = {...ids};
      notifyListeners();
    }, onError: (Object e) {
      debugPrint('Favorites: could not read saved listings: $e');
    });
  }

  /// Saves or un-saves [propertyId] and returns whether it is saved afterwards. The heart changes
  /// at once; if the account write fails the change is undone and the error rethrown.
  Future<bool> toggle(String propertyId) async {
    final uid = _uid;
    final saving = !_ids.contains(propertyId);
    _set(propertyId, saving);
    if (uid == null) return saving;
    try {
      if (saving) {
        await _store.add(uid, propertyId);
      } else {
        await _store.remove(uid, propertyId);
      }
    } catch (_) {
      if (_uid == uid) _set(propertyId, !saving);
      rethrow;
    }
    return saving;
  }

  void _set(String propertyId, bool saved) {
    _ids = saved ? {..._ids, propertyId} : ({..._ids}..remove(propertyId));
    notifyListeners();
  }

  @override
  void dispose() {
    _userSub?.cancel();
    _favSub?.cancel();
    super.dispose();
  }
}
