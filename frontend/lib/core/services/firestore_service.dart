import 'package:tashil_real_estate/core/services/signout_listeners.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:tashil_real_estate/core/services/media/listing_photo_uploader.dart';
import 'package:tashil_real_estate/features/owner_portal/models/managed_property_model.dart';
import 'package:tashil_real_estate/features/public_marketplace/models/property_item.dart';

class FirestoreService {
  final FirebaseFirestore _db;

  FirestoreService() : _db = FirebaseFirestore.instance {
    try {
      _db.settings = const Settings(
        persistenceEnabled: true,
        cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
      );
    } catch (_) {
      // Ignore if already configured in platform
    }
  }

  // --- 1. User & Role Management ---

  Future<String?> getUserRole(String uid) async {
    try {
      DocumentSnapshot doc = await _db.collection('Users').doc(uid).get();
      if (doc.exists && doc.data() != null) {
        return (doc.data() as Map<String, dynamic>)['role'] as String?;
      }
      return null;
    } catch (e) {
      debugPrint('Error getting user role from Firestore: $e');
      return null;
    }
  }

  /// The profile fields a first sign-in writes. `full_name` is the name the person gave, or left
  /// out: it is never made up from the email address (TAQ-172).
  static Map<String, dynamic> userRoleProfile({
    required String uid,
    required String email,
    required String role,
    String? fullName,
    String? photoUrl,
  }) {
    final name = fullName?.trim() ?? '';
    final photo = photoUrl?.trim() ?? '';
    return {
      'user_id': uid,
      'email': email,
      'role': role,
      if (name.isNotEmpty) 'full_name': name,
      if (photo.isNotEmpty) 'photo_url': photo,
    };
  }

  Future<void> setUserRole({
    required String uid,
    required String email,
    required String role,
    String? fullName,
    String? photoUrl,
  }) async {
    try {
      final data = <String, dynamic>{
        ...userRoleProfile(uid: uid, email: email, role: role, fullName: fullName, photoUrl: photoUrl),
        'updated_at': FieldValue.serverTimestamp(),
      };
      await _db.collection('Users').doc(uid).set(data, SetOptions(merge: true));
    } catch (e) {
      debugPrint('Error setting user role in Firestore: $e');
    }
  }

  Future<void> updateUserPhoto({
    required String uid,
    required String photoUrl,
  }) async {
    try {
      await _db.collection('Users').doc(uid).set({
        'photo_url': photoUrl.trim(),
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      debugPrint('Error updating user photo in Firestore: $e');
    }
  }

  // --- 2. Dedicated Owner Property Tree (Users/{ownerId}/properties/{propertyId}) ---

  /// Saves or updates a property in the owner's dedicated Firestore tree
  /// and automatically synchronizes to the Public Marketplace (/Properties)
  Future<bool> saveOwnerProperty({
    required String ownerId,
    required ManagedPropertyModel property,
    /// TAQ-293: called with the listing's photo refs once device photos are uploaded.
    void Function(List<String> imageUrls)? onPhotosUploaded,
  }) async {
    try {
      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser == null) {
        debugPrint('⚠️ Skip Firestore write: user is unauthenticated');
        return false;
      }
      // TAQ-460: the purchase price is written only by the portfolio price dialog (a price-only update
      // the rules require), never by the listing form, so a full save leaves it as it is.
      final propData = property.toMap()..remove('purchasePrice');
      propData['owner_id'] = ownerId;
      propData['updated_at'] = FieldValue.serverTimestamp();
      // Lease functions accept an agency lease only when the property doc names the agency too.
      if (currentUser.uid == ownerId) {
        final claims = (await currentUser.getIdTokenResult()).claims ?? const {};
        final agencyId = claims['agency_id'];
        if (claims['role'] == 'AgencyAdmin' && agencyId is String && agencyId.isNotEmpty) {
          propData['agency_id'] = agencyId;
        }
      }


      // TAQ-292: a listing whose photos are still files on this device stays hidden from the
      // marketplace until every photo is uploaded, so it is never public with missing photos.
      final uploadsPhotos =
          currentUser.uid == ownerId && _photoRefs(property).any(ListingPhotoUploader.isLocalFile);
      if (uploadsPhotos) propData['isPublished'] = false;

      // 1. Save to Owner's Dedicated Private Tree
      final propertyRef = _db.collection('Users').doc(ownerId).collection('properties').doc(property.id);
      // TAQ-299: offline, these writes stay queued; the owner hears about it within
      // [OfflineSafeListingWrites.offlineTimeout] and the listing stays hidden until a later save.
      final wasPublic = await _cachedIsPublished(propertyRef);
      final userWrite = _db.collection('Users').doc(ownerId).set({
        'user_id': ownerId,
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      final propWrite = propertyRef.set(propData, SetOptions(merge: true));
      await OfflineSafeListingWrites.writeOrHide(
        write: Future.wait([userWrite, propWrite]).then((_) {}),
        wasPublic: wasPublic,
        hide: () => propertyRef.update({'isPublished': false}),
      );

      // 2. TAQ-283: upload photos that are still files on this device. storage.rules need the
      // private doc above to exist first. The sync trigger then publishes the download URLs.
      if (uploadsPhotos) {
        final urls = await _uploadLocalPhotos(propertyRef, ownerId, property);
        onPhotosUploaded?.call(urls);
      }

      // The public marketplace copy (Properties/{propertyId}) is written only by the
      // syncOwnerPropertyToMarketplace trigger; clients cannot create or edit it.
      debugPrint('✅ Property [${property.id}] successfully persisted to owner [$ownerId] tree.');
      return true;
    } catch (e) {
      debugPrint('❌ Error saving owner property to Firestore: $e');
      rethrow;
    }
  }

  static List<String> _photoRefs(ManagedPropertyModel property) =>
      property.imageUrls.isNotEmpty ? property.imageUrls : [property.image];

  /// Uploads the device photos, then publishes the download URLs. Any failure keeps the listing
  /// hidden and throws [ListingPhotoUploadException]; saving again retries the upload.
  Future<List<String>> _uploadLocalPhotos(
    DocumentReference<Map<String, dynamic>> propertyRef,
    String ownerId,
    ManagedPropertyModel property,
  ) async {
    final refs = _photoRefs(property);
    final total = refs.where(ListingPhotoUploader.isLocalFile).length;
    final uploaded = await ListingPhotoUploader().uploadLocal(
      ownerId: ownerId,
      propertyId: property.id,
      refs: refs,
    );
    await OfflineSafeListingWrites.finishPhotos(
      update: (data) => propertyRef.update(data),
      uploaded: uploaded,
      total: total,
      publish: property.isPublished,
      serverTimestamp: FieldValue.serverTimestamp(),
    );
    return uploaded;
  }

  /// TAQ-299: whether this listing was already public before this save, from the local cache
  /// only (no network wait). Unknown counts as not public, so an offline save keeps it hidden.
  static Future<bool> _cachedIsPublished(DocumentReference<Map<String, dynamic>> ref) async {
    try {
      final snap = await ref.get(const GetOptions(source: Source.cache));
      return snap.data()?['isPublished'] == true;
    } catch (_) {
      return false;
    }
  }

  /// Fetches all properties belonging to an owner's dedicated tree
  Future<List<ManagedPropertyModel>> getOwnerProperties(String ownerId) async {
    try {
      if (FirebaseAuth.instance.currentUser == null) {
        return [];
      }
      final snapshot = await _db
          .collection('Users')
          .doc(ownerId)
          .collection('properties')
          .get();

      if (snapshot.docs.isEmpty) {
        return [];
      }

      return snapshot.docs.map((doc) {
        return ManagedPropertyModel.fromMap(doc.data(), docId: doc.id);
      }).toList();
    } catch (e) {
      debugPrint('Error getting owner properties from Firestore: $e');
      return [];
    }
  }

  /// TAQ-446: the owner's `public_text_filtered` notice of one listing, read from the server (never the
  /// local cache) so the edit form shows the current state, also right after a save and the sync. Null
  /// when the doc cannot be read (offline, signed out); callers then keep what they already have.
  Future<List<String>?> fetchPublicTextFiltered(String ownerId, String propertyId) async {
    try {
      if (FirebaseAuth.instance.currentUser == null || ownerId.isEmpty) return null;
      final snap = await _db
          .collection('Users')
          .doc(ownerId)
          .collection('properties')
          .doc(propertyId)
          .get(const GetOptions(source: Source.server));
      if (!snap.exists) return null;
      return ManagedPropertyModel.parsePublicTextFiltered(snap.data()?['public_text_filtered']);
    } catch (e) {
      debugPrint('Could not read the public text notice: $e');
      return null;
    }
  }

  /// Real-time stream of an owner's dedicated properties tree
  Stream<List<ManagedPropertyModel>> streamOwnerProperties(String ownerId) {
    if (FirebaseAuth.instance.currentUser == null) {
      return const Stream.empty();
    }
    return _db
        .collection('Users')
        .doc(ownerId)
        .collection('properties')
        .snapshots().untilSignOut(requiresSignIn: true)
        .map((snapshot) {
      return snapshot.docs.map((doc) {
        return ManagedPropertyModel.fromMap(doc.data(), docId: doc.id);
      }).toList();
    });
  }

  /// Purges any legacy mock starter properties (e.g. prop-eg-101, prop-eg-102, SIM-*) from the owner's Firestore tree
  Future<void> purgeMockPropertiesForOwner(String ownerId) async {
    try {
      if (FirebaseAuth.instance.currentUser == null) return;
      final snapshot = await _db
          .collection('Users')
          .doc(ownerId)
          .collection('properties')
          .get();

      final batch = _db.batch();
      bool hasDeletions = false;
      for (final doc in snapshot.docs) {
        final id = doc.id;
        final isMock = id.startsWith('prop-eg-') ||
            id.startsWith('prop-ae-') ||
            id.startsWith('SIM-');
        if (isMock) {
          batch.delete(doc.reference);
          hasDeletions = true;
        }
      }
      if (hasDeletions) {
        await batch.commit();
        debugPrint('✅ Cleaned legacy mock properties from owner [$ownerId] Firestore tree.');
      }
    } catch (e) {
      debugPrint('Note: Purging mock properties note: $e');
    }
  }

  /// Real user accounts must NEVER be polluted with mock sample data.
  Future<void> seedDefaultOwnerPropertiesIfEmpty(
    String ownerId,
    List<ManagedPropertyModel> sampleProperties,
  ) async {
    // Intentionally no-op: new owner accounts must always start with a clean slate.
  }

  /// Sets or clears the owner's private property value (TAQ-164). It lives only in the owner's tree.
  Future<void> setOwnerPropertyValue({
    required String ownerId,
    required String propertyId,
    double? value,
  }) async {
    await _db
        .collection('Users')
        .doc(ownerId)
        .collection('properties')
        .doc(propertyId)
        .update({
      'propertyValue': value ?? FieldValue.delete(),
      'updated_at': FieldValue.serverTimestamp(),
    });
  }

  /// TAQ-492: whether the owner's doc says moderation holds the listing, read from the server. null when it
  /// cannot be read (offline, denied, missing), so the caller never guesses "not held".
  Future<bool?> fetchOwnerModerationHidden({required String ownerId, required String propertyId}) async {
    try {
      final snap = await _db
          .collection('Users')
          .doc(ownerId)
          .collection('properties')
          .doc(propertyId)
          .get(const GetOptions(source: Source.server));
      if (!snap.exists) return null;
      return snap.data()?['moderation_hidden'] == true;
    } catch (e) {
      debugPrint('Could not read the moderation state: $e');
      return null;
    }
  }

  /// Deletes a property from owner tree and marketplace.
  /// Throws when the delete fails, so the caller can tell the owner (TAQ-245).
  Future<void> deleteOwnerProperty({
    required String ownerId,
    required String propertyId,
  }) async {
    try {
      await _db
          .collection('Users')
          .doc(ownerId)
          .collection('properties')
          .doc(propertyId)
          .delete();
      // The sync trigger removes the public listing once the private doc is gone.
    } catch (e) {
      debugPrint('Error deleting property from Firestore: $e');
      rethrow;
    }
  }

  // --- 4. Public Marketplace Retrieval ---

  /// TAQ-278: the published listings as they change, so hiding or showing a listing reaches the
  /// marketplace without restarting the app.
  Stream<List<PropertyItem>> watchMarketplaceProperties() {
    return _db
        .collection('Properties')
        .where('is_published', isEqualTo: true)
        .snapshots().untilSignOut()
        .map((s) => s.docs.map((d) => PropertyItem.fromMap(d.data(), docId: d.id)).toList());
  }

  /// Fetches public marketplace properties from Firestore
  Future<List<PropertyItem>> getMarketplaceProperties({String? countryCode}) async {
    try {
      Query query = _db.collection('Properties').where('is_published', isEqualTo: true);
      if (countryCode != null) {
        query = query.where('countryCode', isEqualTo: countryCode);
      }
      final snapshot = await query.get();
      return snapshot.docs.map((doc) {
        return PropertyItem.fromMap(doc.data() as Map<String, dynamic>, docId: doc.id);
      }).toList();
    } catch (e) {
      debugPrint('Error getting marketplace properties: $e');
      return [];
    }
  }
}

