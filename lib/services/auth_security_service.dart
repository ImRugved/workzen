import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:local_auth/local_auth.dart';
import 'package:workzen/utils/logger.dart';
import '../constants/firestore_constants.dart';
import '../models/security_settings_model.dart';
import '../utils/secret_hasher.dart';

class AuthSecurityService {
  final LocalAuthentication _localAuth = LocalAuthentication();
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  // Check if device supports biometric authentication
  Future<bool> isDeviceSupported() async {
    try {
      return await _localAuth.isDeviceSupported();
    } catch (e) {
      logDebug('Error checking device support: $e');
      return false;
    }
  }

  // Check available biometric types
  Future<List<BiometricType>> getAvailableBiometrics() async {
    try {
      return await _localAuth.getAvailableBiometrics();
    } catch (e) {
      logDebug('Error getting available biometrics: $e');
      return [];
    }
  }

  // Check if biometrics are available
  Future<bool> canCheckBiometrics() async {
    try {
      return await _localAuth.canCheckBiometrics;
    } catch (e) {
      logDebug('Error checking biometrics: $e');
      return false;
    }
  }

  // Authenticate with biometrics
  Future<bool> authenticateWithBiometrics({
    String reason = 'Please authenticate to continue',
    bool biometricOnly = false,
  }) async {
    try {
      final bool didAuthenticate = await _localAuth.authenticate(
        localizedReason: reason,
        biometricOnly: biometricOnly,
        persistAcrossBackgrounding: true,
      );
      return didAuthenticate;
    } catch (e) {
      logDebug('Error authenticating with biometrics: $e');
      // Check error type and handle accordingly
      final errorString = e.toString().toLowerCase();
      if (errorString.contains('no biometric hardware') ||
          errorString.contains('notavailable')) {
        logDebug('No biometric hardware available');
      } else if (errorString.contains('lockout') ||
          errorString.contains('temporarily locked')) {
        logDebug('Biometric temporarily locked out');
      } else if (errorString.contains('cancel') ||
          errorString.contains('user canceled')) {
        logDebug('User canceled authentication');
      }
      return false;
    }
  }

  // Get security settings from Firestore
  Future<SecuritySettingsModel?> getSecuritySettings(String userId) async {
    try {
      final doc = await _firestore
          .collection(FirestoreCollections.users)
          .doc(userId)
          .collection(FirestoreSubCollections.security)
          .doc(FirestoreDocs.securitySettings)
          .get();

      final data = doc.data();
      return data == null ? null : SecuritySettingsModel.fromJson(data);
    } catch (e) {
      logDebug('Error getting security settings: $e');
      return null;
    }
  }

  // Save security settings to Firestore
  Future<bool> saveSecuritySettings(
    String userId,
    Map<String, dynamic> settings,
  ) async {
    try {
      await _firestore
          .collection(FirestoreCollections.users)
          .doc(userId)
          .collection(FirestoreSubCollections.security)
          .doc(FirestoreDocs.securitySettings)
          .set(settings, SetOptions(merge: true));
      return true;
    } catch (e) {
      logDebug('Error saving security settings: $e');
      return false;
    }
  }

  // Update biometric enabled status
  Future<bool> updateBiometricEnabled(String userId, bool enabled) async {
    try {
      await _firestore
          .collection(FirestoreCollections.users)
          .doc(userId)
          .collection(FirestoreSubCollections.security)
          .doc(FirestoreDocs.securitySettings)
          .set({
            'biometricEnabled': enabled,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
      return true;
    } catch (e) {
      logDebug('Error updating biometric enabled: $e');
      return false;
    }
  }

  // Save App Unlock PIN (6 digits - mandatory)
  Future<bool> saveAppUnlockPIN(String userId, String pin) async {
    try {
      // Only a salted hash is stored, never the PIN
      final salt = SecretHasher.newSalt();
      await _firestore
          .collection(FirestoreCollections.users)
          .doc(userId)
          .collection(FirestoreSubCollections.security)
          .doc(FirestoreDocs.securitySettings)
          .set({
            'appUnlockPinHash': SecretHasher.hash(pin, salt),
            'appUnlockPinSalt': salt,
            // Removes a PIN saved earlier as plain text
            'appUnlockPin': FieldValue.delete(),
            'hasAppUnlockPin': true,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
      return true;
    } catch (e) {
      logDebug('Error saving app unlock PIN: $e');
      return false;
    }
  }

  // Verify App Unlock PIN
  Future<bool> verifyAppUnlockPIN(String userId, String pin) async {
    try {
      final settings = await getSecuritySettings(userId);
      if (settings == null) return false;

      final hash = settings.appUnlockPinHash;
      final salt = settings.appUnlockPinSalt;
      if (hash != null && salt != null) {
        return SecretHasher.matches(pin, salt, hash);
      }

      // A PIN saved before hashing existed: accept it once, and replace it
      // with a hash right away so it is no longer readable in the database
      if (settings.appUnlockPin != null && settings.appUnlockPin == pin) {
        await saveAppUnlockPIN(userId, pin);
        return true;
      }
      return false;
    } catch (e) {
      logDebug('Error verifying app unlock PIN: $e');
      return false;
    }
  }

  // Check if app unlock PIN exists
  Future<bool> hasAppUnlockPIN(String userId) async {
    try {
      final settings = await getSecuritySettings(userId);
      return settings != null && settings.hasAppUnlockPin;
    } catch (e) {
      logDebug('Error checking app unlock PIN: $e');
      return false;
    }
  }

  // Get biometric type name
  String getBiometricTypeName(BiometricType type) {
    switch (type) {
      case BiometricType.face:
        return 'Face ID';
      case BiometricType.fingerprint:
        return 'Fingerprint';
      case BiometricType.iris:
        return 'Iris';
      case BiometricType.strong:
        return 'Strong Biometric';
      case BiometricType.weak:
        return 'Weak Biometric';
    }
  }
}
