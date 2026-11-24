import 'dart:developer';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:workzen/utils/logger.dart';
import '../app_constants.dart';
import '../constants/firestore_constants.dart';
import '../models/user_model.dart';

class UserProvider extends ChangeNotifier {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  bool _isLoading = false;
  List<UserModel> _employees = [];

  bool get isLoading => _isLoading;
  List<UserModel> get employees => _employees;

  // Get all employees
  Future<List<UserModel>> getEmployees({bool silent = false}) async {
    try {
      _isLoading = true;
      if (!silent) notifyListeners();

      final snapshot = await _firestore
          .collection(FirestoreCollections.users)
          // Everyone who is not an admin: employees, interns, freelancers
          .where('isAdmin', isEqualTo: false)
          .get();

      _employees = snapshot.docs
          .map((doc) => UserModel.fromJson(doc.data()))
          .toList();

      _isLoading = false;
      if (!silent) notifyListeners();

      return _employees;
    } catch (e) {
      _isLoading = false;
      if (!silent) notifyListeners();
      logDebug('Error getting employees: $e');
      return [];
    }
  }

  // Get employee by ID
  Future<UserModel?> getEmployeeById(String id) async {
    try {
      final doc = await _firestore
          .collection(FirestoreCollections.users)
          .doc(id)
          .get();

      if (doc.exists) {
        return UserModel.fromJson(doc.data()!);
      }

      return null;
    } catch (e) {
      logDebug('Error getting employee by ID: $e');
      return null;
    }
  }

  // Get all admins
  Future<List<UserModel>> getAdmins() async {
    try {
      final snapshot = await _firestore
          .collection(FirestoreCollections.users)
          .where('role', isEqualTo: AppConstants.adminRole)
          .get();

      return snapshot.docs
          .map((doc) => UserModel.fromJson(doc.data()))
          .toList();
    } catch (e) {
      logDebug('Error getting admins: $e');
      return [];
    }
  }

  // Update user FCM token
  Future<bool> updateUserFcmToken(String userId, String token) async {
    try {
      // Validate token
      if (token.isEmpty) {
        logDebug('Cannot update FCM token: Token is empty');
        return false;
      }

      logDebug('Updating FCM token for user $userId: $token');

      // Update in Firestore only
      await FirebaseFirestore.instance
          .collection(FirestoreCollections.users)
          .doc(userId)
          .update({'fcmToken': token});

      logDebug('FCM token updated successfully in Firestore');
      return true;
    } catch (e) {
      logDebug('Error updating FCM token: $e');
      return false;
    }
  }

  // Get user FCM token
  Future<String?> getUserFcmToken(String userId) async {
    try {
      logDebug('Getting FCM token for user $userId');

      // Get from Firestore only
      final docSnapshot = await _firestore
          .collection(FirestoreCollections.users)
          .doc(userId)
          .get();

      if (docSnapshot.exists && docSnapshot.data()!.containsKey('fcmToken')) {
        final token = docSnapshot.data()!['fcmToken'] as String;
        logDebug('Found FCM token in Firestore: $token');
        return token;
      }

      logDebug('FCM token not found for user $userId');
      return null;
    } catch (e) {
      logDebug('Error getting FCM token: $e');
      return null;
    }
  }

  // Update user data
  Future<bool> updateUserData(String userId, Map<String, dynamic> data) async {
    try {
      _isLoading = true;
      notifyListeners();

      logDebug('Updating user data for $userId');
      await _firestore
          .collection(FirestoreCollections.users)
          .doc(userId)
          .update(data);

      _isLoading = false;
      notifyListeners();

      logDebug('User data updated successfully');
      return true;
    } catch (e) {
      logDebug('Error updating user data: $e');
      return false;
    }
  }

  // Remove user FCM token (for logout)
  Future<bool> removeUserFcmToken(String userId) async {
    try {
      logDebug('Removing FCM token for user $userId');

      // Remove from Firestore only
      await FirebaseFirestore.instance
          .collection(FirestoreCollections.users)
          .doc(userId)
          .update({'fcmToken': FieldValue.delete()});

      logDebug('FCM token removed successfully from Firestore');
      return true;
    } catch (e) {
      logDebug('Error removing user FCM token: $e');
      return false;
    }
  }

  // Get all users (for onboarding)
  Future<List<UserModel>> getAllUsers() async {
    try {
      final snapshot = await _firestore
          .collection(FirestoreCollections.users)
          .get();

      return snapshot.docs.map((doc) {
        final data = doc.data();
        // Do not override missing joiningDate; let onboarding default to current date
        return UserModel.fromJson(data);
      }).toList();
    } catch (e) {
      logDebug('Error getting all users: $e');
      return [];
    }
  }

  // Generate next employee ID
  Future<String> generateNextEmployeeId() async {
    try {
      final QuerySnapshot querySnapshot = await _firestore
          .collection(FirestoreCollections.users)
          .orderBy('employeeId', descending: true)
          .limit(1)
          .get();

      if (querySnapshot.docs.isEmpty) {
        return '001'; // First employee
      }

      final lastEmployeeId =
          querySnapshot.docs.first.data() as Map<String, dynamic>;
      final lastId = lastEmployeeId['employeeId'];

      // Handle both string and int types for employeeId
      String? lastIdString;
      if (lastId is int) {
        lastIdString = lastId.toString();
      } else if (lastId is String) {
        lastIdString = lastId;
      }

      if (lastIdString == null || lastIdString.isEmpty) {
        return '001';
      }

      // Extract number and increment
      final lastNumber = int.tryParse(lastIdString) ?? 0;
      final nextNumber = lastNumber + 1;

      // Format as 3-digit string with leading zeros
      return nextNumber.toString().padLeft(3, '0');
    } catch (e) {
      logDebug('Error generating employee ID: $e');
      return '001'; // Fallback to first ID
    }
  }

  // Check if user is onboarded (has leaves subcollection)
  /// The users who still have to be onboarded: not admins, and without this
  /// year's leave document. One read gets every user; a user who was never
  /// onboarded (no `isOnboarded` flag) needs no further read, and only the
  /// flagged ones have their leave document checked, ten at a time instead of
  /// one after another.
  Future<List<UserModel>> getUsersToOnboard() async {
    try {
      final snapshot = await _firestore
          .collection(FirestoreCollections.users)
          .get();

      // The candidates, in the order of the query: (user, was flagged onboarded)
      final candidates = <(UserModel, bool)>[];
      for (final doc in snapshot.docs) {
        final data = doc.data();
        final user = UserModel.fromJson(data);
        // Admins and sub admins are onboarded like employees: they get the
        // same leave setup, so they can apply for leave too
        candidates.add((user, data['isOnboarded'] == true));
      }

      const parallel = 10;
      final result = <UserModel>[];
      for (var i = 0; i < candidates.length; i += parallel) {
        final end = i + parallel > candidates.length
            ? candidates.length
            : i + parallel;
        final chunk = candidates.sublist(i, end);
        final needs = await Future.wait(
          chunk.map(
            (c) async => c.$2 ? !await isUserOnboarded(c.$1.userId) : true,
          ),
        );
        for (var j = 0; j < chunk.length; j++) {
          if (needs[j]) result.add(chunk[j].$1);
        }
      }
      return result;
    } catch (e) {
      logDebug('Error getting users to onboard: $e');
      return [];
    }
  }

  Future<bool> isUserOnboarded(String userId) async {
    try {
      final currentYear = DateTime.now().year;
      final leaveDoc = await _firestore
          .collection(FirestoreCollections.users)
          .doc(userId)
          .collection(FirestoreSubCollections.leaves)
          .doc(FirestoreDocs.annualLeave(currentYear))
          .get();

      return leaveDoc.exists;
    } catch (e) {
      logDebug('Error checking if user is onboarded: $e');
      return false;
    }
  }
}
