import 'dart:async';
import 'dart:developer';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:get_storage/get_storage.dart';
import 'package:workzen/utils/logger.dart';
import '../app_constants.dart';
import '../utils/validators.dart';
import '../constants/firestore_constants.dart';
import '../models/birthday_model.dart';
import '../models/personal_info_model.dart';
import '../models/user_model.dart';
import '../services/admin_code_service.dart';
import '../services/badge_service.dart';
import '../services/device_service.dart';
import '../services/fcm_service.dart';
import '../services/punch_out_reminder_service.dart';
import 'user_provider.dart';

class AuthProvider with ChangeNotifier, WidgetsBindingObserver {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final GetStorage _storage = GetStorage();

  User? _user;
  UserModel? _userModel;
  bool _isLoading = false;

  User? get user => _user;
  UserModel? get userModel => _userModel;
  bool get isLoading => _isLoading;
  bool get isLoggedIn => _user != null;
  bool get isAdmin => _userModel?.isAdmin ?? false;
  bool get isSubAdmin => _userModel?.isSubAdmin ?? false;

  /// The person an admin made head of their department: they get the requests
  /// and the notifications of the people in it and decide their requests.
  bool get isDepartmentHead => _userModel?.isDepartmentHead ?? false;

  /// Admin or sub admin: may open the admin area at all.
  bool get isAdminArea => isAdmin || isSubAdmin;

  /// Admins can do everything; a sub admin only what the admin granted.
  bool can(String permission) {
    if (isAdmin) return true;
    if (!isSubAdmin) return false;
    return _userModel?.subAdminPermissions.contains(permission) ?? false;
  }

  AuthProvider() {
    _init();
  }

  Future<void> _init() async {
    _user = _auth.currentUser;
    if (_user != null) {
      await _fetchUserData();
      _listenToUserDoc();
      await _updateFcmToken();
    }
  }

  // The signed-in user's own document, kept live. Access the admin grants a
  // sub admin (subAdminPermissions) is stored here, so a change reaches that
  // sub admin's screens immediately instead of after the next login.
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _userDocSub;

  void _listenToUserDoc() {
    final uid = _user?.uid;
    if (uid == null) return;

    _userDocSub?.cancel();
    _userDocSub = _firestore
        .collection(FirestoreCollections.users)
        .doc(uid)
        .snapshots()
        .listen((doc) {
          final data = doc.data();
          if (data == null) return;
          _userModel = UserModel.fromJson(data);
          notifyListeners();
          // A push that arrives while the app is open has been seen
          if (WidgetsBinding.instance.lifecycleState ==
              AppLifecycleState.resumed) {
            _clearUnreadNotifications();
          }
        }, onError: (Object e) => logDebug('User document listener error: $e'));

    // Opening the app again (from the background) clears the count too
    if (!_observingLifecycle) {
      WidgetsBinding.instance.addObserver(this);
      _observingLifecycle = true;
    }
  }

  void _stopListeningToUserDoc() {
    _userDocSub?.cancel();
    _userDocSub = null;
    if (_observingLifecycle) {
      WidgetsBinding.instance.removeObserver(this);
      _observingLifecycle = false;
    }
  }

  bool _observingLifecycle = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      BadgeService.clear();
      _clearUnreadNotifications();
    }
  }

  // Sets the user's unread push count (the number on the app icon) back to 0.
  // The phone's own icon badge is cleared natively in AppDelegate.swift.
  Future<void> _clearUnreadNotifications() async {
    final uid = _user?.uid;
    if ((_userModel?.unreadNotifications ?? 0) <= 0 || uid == null) return;
    try {
      await _firestore.collection(FirestoreCollections.users).doc(uid).update({
        FirestoreFields.unreadNotifications: 0,
      });
    } catch (e) {
      logDebug('Could not clear the unread notification count: $e');
    }
  }

  @override
  void dispose() {
    _stopListeningToUserDoc();
    super.dispose();
  }

  Future<void> _fetchUserData() async {
    try {
      DocumentSnapshot userDoc = await _firestore
          .collection(FirestoreCollections.users)
          .doc(_user!.uid)
          .get();

      if (userDoc.exists) {
        Map<String, dynamic> userData = userDoc.data() as Map<String, dynamic>;
        logDebug(
          "User data from Firestore - profileImageUrl: ${userData['profileImageUrl']}",
        );
        logDebug(
          "User data from Firestore - profileImageUrl type: ${userData['profileImageUrl'].runtimeType}",
        );
        logDebug(
          "User data from Firestore - all keys: ${userData.keys.toList()}",
        );
        _userModel = UserModel.fromJson(userData);
        logDebug("User data fetched successfully: ${_userModel?.name}");
        logDebug(
          "User role: ${_userModel?.isAdmin == true
              ? 'Admin'
              : _userModel?.isSubAdmin == true
              ? 'Sub Admin'
              : 'User'}",
        );
        logDebug(
          "UserModel - id: ${_userModel?.id}, email: ${_userModel?.email}, employeeId: ${_userModel?.employeeId}, department: ${_userModel?.department}, role: ${_userModel?.role}, isAdmin: ${_userModel?.isAdmin}, isSubAdmin: ${_userModel?.isSubAdmin}",
        );
        logDebug(
          "UserModel profileImageUrl after parsing: ${_userModel?.profileImageUrl}",
        );
        logDebug(
          "UserModel profileImageUrl type after parsing: ${_userModel?.profileImageUrl.runtimeType}",
        );
      } else {
        logDebug("User document does not exist in Firestore");
      }
    } catch (e) {
      logDebug("Error fetching user data: $e");

      // Handle specific Firestore errors
      if (e.toString().contains('permission-denied')) {
        logDebug(
          'Permission denied for Firestore access - rules may need time to propagate',
        );
      } else if (e.toString().contains('not-found')) {
        logDebug('User document not found in Firestore');
      }
    }
  }

  // Binds the account to this device when none is saved yet: on the first login,
  // after the admin resets the device, or when isFirstLogin is set but the
  // device details are missing. Attendance punches are later checked against
  // the registered deviceId.
  // Why the last device registration did not happen, or null when it did (or
  // was not needed). Shown after login because release builds print no logs.
  String? _deviceRegistrationError;
  String? get deviceRegistrationError => _deviceRegistrationError;

  Future<void> _registerDeviceIfNeeded() async {
    _deviceRegistrationError = null;
    final user = _user;
    final model = _userModel;
    if (user == null || model == null) {
      logDebug(
        'Device registration skipped: user ${user?.uid}, model loaded: ${model != null}',
      );
      return;
    }

    try {
      final service = DeviceService();
      // isFirstLogin alone is not proof: the device details must be saved too
      final hasDevice = await service.hasRegisteredDevice(user.uid);
      logDebug(
        'Device registration check for ${user.uid}: isFirstLogin ${model.isFirstLogin}, device saved: $hasDevice',
      );
      if (model.isFirstLogin && hasDevice) return;

      final error = await service.registerDevice(user.uid);
      if (error != null) {
        logDebug('Device not registered at login: $error');
        _deviceRegistrationError = error;
        return;
      }
      await _fetchUserData();
    } catch (e) {
      logDebug('Error registering device: $e');
      _deviceRegistrationError = 'Device registration failed: $e';
    }
  }

  // Public method to refresh user data
  Future<void> refreshUserData() async {
    if (_user != null) {
      logDebug("refreshUserData called for user: ${_user!.uid}");
      await _fetchUserData();
      logDebug(
        "After _fetchUserData - _userModel profileImageUrl: ${_userModel?.profileImageUrl}",
      );
      notifyListeners();
      logDebug("notifyListeners() called");
    } else {
      logDebug("refreshUserData called but _user is null");
    }
  }

  Future<bool> login(String email, String password) async {
    // Only the company's addresses log in
    if (!Validators.isCompanyEmail(email)) return false;

    _isLoading = true;
    notifyListeners();

    try {
      UserCredential result = await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      _user = result.user;
      await _fetchUserData();
      _listenToUserDoc();
      // Device check and the fresh FCM token do not depend on each other (both
      // handle their own errors), so they run together
      await Future.wait([
        _registerDeviceIfNeeded(),
        _getFreshFcmTokenAndUpdate(),
      ]);

      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      logDebug("Login error: $e");
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<Map<String, dynamic>> signup(
    String name,
    String email,
    String password,
    String secretCode,
  ) async {
    // Only the company's addresses can sign up
    if (!Validators.isCompanyEmail(email)) {
      return {'success': false, 'error': Validators.companyEmailMessage};
    }

    _isLoading = true;
    notifyListeners();

    try {
      UserCredential result = await _auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      _user = result.user;

      // An admin code was typed: the security rules check it against the one
      // the admin saved (see AdminCodeService). A wrong code leaves no account.
      var isAdminSignup = false;
      if (secretCode.trim().isNotEmpty) {
        isAdminSignup = await AdminCodeService().claimAdmin(
          _user!.uid,
          secretCode.trim(),
        );
        if (!isAdminSignup) {
          try {
            await _user!.delete();
          } catch (e) {
            logDebug('Could not remove the account after a wrong code: $e');
          }
          _user = null;
          _isLoading = false;
          notifyListeners();
          return {'success': false, 'error': 'Invalid admin code'};
        }
      }

      // Get FCM token
      String fcmToken = _storage.read('fcmtoken') ?? '';

      // Generate employee ID for admin users
      String? employeeId;
      if (isAdminSignup) {
        final userProvider = UserProvider();
        employeeId = await userProvider.generateNextEmployeeId();
      }

      // Create user model
      UserModel newUser = UserModel(
        id: _user!.uid,
        name: name,
        email: email,
        fcmToken: fcmToken,
        isAdmin: isAdminSignup,
        employeeId: employeeId,
        department: isAdminSignup ? 'HR' : null,
        role: isAdminSignup ? 'admin' : 'employee',
        createdAt: DateTime.now(),
        userId: _user!.uid,
      );

      // Save to Firestore with error handling
      try {
        await _firestore
            .collection(FirestoreCollections.users)
            .doc(_user!.uid)
            .set(newUser.toJson());
        print('User data saved to Firestore successfully');
      } catch (firestoreError) {
        // logDebug("Firestore error during signup: $firestoreError");

        // Handle specific Firestore errors
        if (firestoreError.toString().contains('permission-denied')) {
          _isLoading = false;
          notifyListeners();
          return {
            'success': false,
            'error':
                'Database permissions not configured. Please contact the administrator to set up Firestore security rules.',
            'errorType': 'permission_denied',
          };
        } else if (firestoreError.toString().contains('does not exist') ||
            firestoreError.toString().contains('NOT_FOUND') ||
            firestoreError.toString().contains('not-found')) {
          _isLoading = false;
          notifyListeners();
          return {
            'success': false,
            'error':
                'Database not found. Please contact the administrator to create the Firestore database.',
            'errorType': 'database_not_found',
          };
        }

        // For other Firestore errors, still try to continue
        //logDebug('Continuing signup despite Firestore error');
      }

      // FCM token already saved to Firestore above
      // logDebug('FCM token saved for new user: ${_user!.uid}');

      _userModel = newUser;

      // Bind this phone to the new account now, as a login would
      await _registerDeviceIfNeeded();

      _isLoading = false;
      notifyListeners();
      return {'success': true, 'message': 'Account created successfully!'};
    } catch (e) {
      // logDebug("Signup error: $e");
      _isLoading = false;
      notifyListeners();

      // Handle specific Firebase Auth errors
      String errorMessage = 'Signup failed. Please try again.';
      if (e.toString().contains('email-already-in-use')) {
        errorMessage =
            'This email is already registered. Please use a different email.';
      } else if (e.toString().contains('weak-password')) {
        errorMessage =
            'Password is too weak. Please choose a stronger password.';
      } else if (e.toString().contains('invalid-email')) {
        errorMessage = 'Invalid email address. Please check and try again.';
      }

      return {
        'success': false,
        'error': errorMessage,
        'errorType': 'auth_error',
      };
    }
  }

  Future<void> logout() async {
    // Waits until the listener on the user's own document is really closed,
    // so it cannot fail with "permission denied" once the sign out happens
    await _userDocSub?.cancel();
    _stopListeningToUserDoc();
    try {
      if (_user != null) {
        // logDebug('Logging out user: ${_user!.uid}');

        // A logged-out phone gets no "punch out" reminder
        await PunchOutReminderService.cancel();

        // Only clear from local storage to force fresh token on next login
        await _storage.remove('fcmtoken');

        // Delete the FCM token from Firebase Messaging to ensure fresh token on next login
        try {
          await FirebaseMessaging.instance.deleteToken();
          //  logDebug('FCM token deleted from Firebase Messaging');
        } catch (e) {
          ////   logDebug('Error deleting FCM token from Firebase Messaging: $e');
        }

        // Keep the FCM token in Firestore and Realtime Database for the user
        //  logDebug('FCM token preserved in databases for user: ${_user!.uid}');
      }

      // Tell the app first, so every live listener (requests, organization,
      // company info ...) stops while the person is still signed in. Signing
      // out first made them fail with "permission denied" in the gap.
      _user = null;
      _userModel = null;
      notifyListeners();
      await WidgetsBinding.instance.endOfFrame.timeout(
        const Duration(milliseconds: 500),
        onTimeout: () {},
      );

      await _auth.signOut();
      logDebug('User logged out successfully');
    } catch (e) {
      logDebug("Logout error: $e");
    }
  }

  Future<void> _updateFcmToken() async {
    if (_user != null) {
      try {
        // Try to get fresh FCM token from Firebase Messaging
        String? fcmToken = await FCMService.getFcmToken();

        if (fcmToken != null && fcmToken.isNotEmpty) {
          logDebug('Fresh FCM token obtained: $fcmToken');
          // Store in local storage for future use
          await _storage.write('fcmtoken', fcmToken);
          // Update in databases
          await updateFcmToken(fcmToken);
        } else {
          // Fallback to stored token
          String storedToken = _storage.read('fcmtoken') ?? '';
          if (storedToken.isNotEmpty) {
            logDebug('Using stored FCM token: $storedToken');
            await updateFcmToken(storedToken);
          } else {
            logDebug('No FCM token available - notifications may not work');
          }
        }
      } catch (e) {
        logDebug('Error getting FCM token: $e');
        // Try fallback to stored token
        String storedToken = _storage.read('fcmtoken') ?? '';
        if (storedToken.isNotEmpty) {
          logDebug('Using stored FCM token as fallback: $storedToken');
          await updateFcmToken(storedToken);
        }
      }
    }
  }

  // New method to always get fresh FCM token for login
  Future<void> _getFreshFcmTokenAndUpdate() async {
    if (_user != null) {
      try {
        logDebug('Getting fresh FCM token for user login: ${_user!.uid}');

        // Force get a fresh FCM token from Firebase Messaging
        String? fcmToken = await FCMService.getFcmToken();

        if (fcmToken != null && fcmToken.isNotEmpty) {
          logDebug('Fresh FCM token obtained for login: $fcmToken');
          // Store in local storage
          await _storage.write('fcmtoken', fcmToken);
          // Update in databases immediately
          await updateFcmToken(fcmToken);
        } else {
          logDebug('Failed to get fresh FCM token - trying to delete token');
          // If we can't get a token, try to delete the old token
          await FirebaseMessaging.instance.deleteToken();
          // Try again after deletion
          fcmToken = await FCMService.getFcmToken();
          if (fcmToken != null && fcmToken.isNotEmpty) {
            logDebug('Fresh FCM token obtained after deletion: $fcmToken');
            await _storage.write('fcmtoken', fcmToken);
            await updateFcmToken(fcmToken);
          } else {
            logDebug(
              'Still no FCM token available after deletion - notifications may not work',
            );
          }
        }
      } catch (e) {
        logDebug('Error getting fresh FCM token for login: $e');
        // As a last resort, clear any stored token to force refresh
        await _storage.remove('fcmtoken');
      }
    }
  }

  /// Saves the personal details the employee edits on the profile screen.
  /// The live listener on the user document refreshes [userModel]. Returns an
  /// error message, or null on success.
  Future<String?> updatePersonalInfo(PersonalInfoModel info) async {
    if (_user == null) return 'You are not logged in';
    try {
      final uid = _user!.uid;
      final batch = _firestore.batch();
      batch.update(
        _firestore.collection(FirestoreCollections.users).doc(uid),
        info.toJson(),
      );
      // Month and day of the birthday go to the organization details too, so
      // every user can see today's birthdays without reading user documents
      final dateOfBirth = info.dateOfBirth;
      if (dateOfBirth != null) {
        batch.set(
          _firestore
              .collection(FirestoreCollections.organizationDetails)
              .doc(FirestoreDocs.birthdays)
              .collection(FirestoreSubCollections.birthdayItems)
              .doc(uid),
          BirthdayModel.fromDate(
            userId: uid,
            name: _userModel?.name ?? '',
            dateOfBirth: dateOfBirth,
            gender: info.gender ?? _userModel?.gender,
          ).toJson(),
        );
      }
      await batch.commit();
      return null;
    } catch (e) {
      logDebug('Error updating personal info: $e');
      return 'Failed to update: $e';
    }
  }

  Future<bool> updateFcmToken(String token) async {
    try {
      if (_user == null) {
        logDebug('Cannot update FCM token: User not logged in');
        return false;
      }

      logDebug('Updating FCM token for user ${_user!.uid}: $token');

      // Update in Firestore with error handling
      try {
        await _firestore
            .collection(FirestoreCollections.users)
            .doc(_user!.uid)
            .update({'fcmToken': token});
        logDebug('FCM token updated successfully in Firestore');
      } catch (firestoreError) {
        logDebug('Error updating FCM token in Firestore: $firestoreError');

        // Handle specific Firestore errors
        if (firestoreError.toString().contains('permission-denied')) {
          logDebug(
            'Permission denied for Firestore token update - rules may need time to propagate',
          );
        } else if (firestoreError.toString().contains('not-found')) {
          logDebug('User document not found in Firestore for token update');
        }
      }

      // Update local user model
      if (_userModel != null) {
        // Same user with the new token; going through JSON keeps every field,
        // including ones added to the model later
        _userModel = UserModel.fromJson({
          ..._userModel!.toJson(),
          'fcmToken': token,
        });
        notifyListeners();
      }

      return true;
    } catch (e) {
      logDebug('Error updating FCM token: $e');
      return false;
    }
  }

  Future<void> checkAuthState() async {
    _isLoading = true;
    notifyListeners();

    try {
      // Check if user is logged in
      _user = _auth.currentUser;
      if (_user != null) {
        await _fetchUserData();
        _listenToUserDoc();
        await _registerDeviceIfNeeded();
        await _updateFcmToken();
      }
    } catch (e) {
      logDebug("Error checking auth state: $e");
    }

    _isLoading = false;
    notifyListeners();
  }

  /// Changes the signed-in person's password. The current password is checked
  /// first (Firebase asks for a recent sign-in before it changes a password).
  Future<Map<String, dynamic>> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final user = _auth.currentUser;
    final email = user?.email;
    if (user == null || email == null) {
      return {'success': false, 'error': 'You are not signed in'};
    }
    if (currentPassword == newPassword) {
      return {
        'success': false,
        'error': 'The new password must be different from the current one',
      };
    }
    try {
      await user.reauthenticateWithCredential(
        EmailAuthProvider.credential(email: email, password: currentPassword),
      );
      await user.updatePassword(newPassword);
      return {'success': true};
    } on FirebaseAuthException catch (e) {
      logDebug('changePassword error: ${e.code}');
      final message = switch (e.code) {
        'wrong-password' ||
        'invalid-credential' => 'The current password is not correct',
        'weak-password' => 'The new password is too weak',
        'too-many-requests' => 'Too many attempts. Try again later',
        'network-request-failed' => 'No internet connection',
        _ => 'Could not change the password',
      };
      return {'success': false, 'error': message};
    } catch (e) {
      logDebug('changePassword error: $e');
      return {'success': false, 'error': 'Could not change the password'};
    }
  }

  Future<Map<String, dynamic>> resetPassword(String email) async {
    logDebug("resetPassword called with email: $email");
    // Only the company's addresses get a reset link
    if (!Validators.isCompanyEmail(email)) {
      return {'success': false, 'error': Validators.companyEmailMessage};
    }
    // The same answer whether or not the address has an account, so the form
    // does not tell a stranger who works here
    const sentMessage =
        'If this email is registered, a password reset link has been sent. '
        'Check your inbox and spam folder.';
    try {
      logDebug("Calling sendPasswordResetEmail...");
      await _auth.sendPasswordResetEmail(email: email);
      logDebug("sendPasswordResetEmail completed successfully");
      return {'success': true, 'message': sentMessage};
    } on FirebaseAuthException catch (e) {
      logDebug("FirebaseAuthException: code=${e.code}, message=${e.message}");
      // No account for this address: same answer as a sent link
      if (e.code == 'user-not-found') {
        return {'success': true, 'message': sentMessage};
      }
      String errorMessage = 'Failed to send reset email.';
      if (e.code == 'invalid-email') {
        errorMessage = 'Invalid email address.';
      }
      return {'success': false, 'error': errorMessage};
    } catch (e) {
      logDebug("Reset password error: $e");
      logDebug("Error type: ${e.runtimeType}");
      return {
        'success': false,
        'error': 'An error occurred. Please try again.',
      };
    }
  }
}
