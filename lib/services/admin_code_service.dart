import 'package:cloud_firestore/cloud_firestore.dart';
import '../constants/firestore_constants.dart';
import '../utils/logger.dart';
import '../utils/secret_hasher.dart';

/// The admin signup code. Only a salted hash of it is stored
/// (organization_details/admin_access), so it can not be read in Firestore, and
/// only an admin can change it. Someone signing up proves they know the code by
/// writing its hash to admin_claims/{uid}; the security rules accept that only
/// when it equals the stored hash, and only then allow an admin user document.
class AdminCodeService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  DocumentReference<Map<String, dynamic>> get _accessDoc => _firestore
      .collection(FirestoreCollections.organizationDetails)
      .doc(FirestoreDocs.adminAccess);

  DocumentReference<Map<String, dynamic>> get _saltDoc => _firestore
      .collection(FirestoreCollections.organizationDetails)
      .doc(FirestoreDocs.adminCodeSalt);

  /// True when an admin code has been set. Admin only (the document is not
  /// readable by anyone else); false when it could not be read.
  Future<bool> isCodeSet() async {
    try {
      final doc = await _accessDoc.get();
      return doc.exists && doc.data()?['codeHash'] is String;
    } catch (e) {
      logDebug('Could not read the admin code: $e');
      return false;
    }
  }

  /// Sets a new admin code for [adminUid]: a new salt and the hash of [code].
  /// Returns false when it could not be saved.
  Future<bool> setCode(String code, String adminUid) async {
    try {
      final salt = SecretHasher.newSalt();
      final batch = _firestore.batch();
      batch.set(_accessDoc, {
        'codeHash': SecretHasher.hash(code, salt),
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': adminUid,
      });
      batch.set(_saltDoc, {'salt': salt});
      await batch.commit();
      return true;
    } catch (e) {
      logDebug('Could not save the admin code: $e');
      return false;
    }
  }

  /// Proves the signed-in user [uid] knows the admin code. True when the
  /// security rules accepted the claim, so an admin user document can be made;
  /// false for a wrong code (or when no code is set yet).
  Future<bool> claimAdmin(String uid, String code) async {
    try {
      final saltDoc = await _saltDoc.get();
      final salt = saltDoc.data()?['salt'];
      if (salt is! String) return false;

      await _firestore
          .collection(FirestoreCollections.adminClaims)
          .doc(uid)
          .set({
            'codeHash': SecretHasher.hash(code, salt),
            'createdAt': FieldValue.serverTimestamp(),
          });
      return true;
    } catch (e) {
      // A wrong code is refused by the rules (permission denied)
      logDebug('Admin code not accepted: $e');
      return false;
    }
  }
}
