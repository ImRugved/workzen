import 'dart:async';

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../constants/firestore_constants.dart';
import '../models/leave_balance_model.dart';
import '../models/leave_config_model.dart';
import '../models/leave_statistics_model.dart';
import '../services/fcm_service.dart';
import '../models/user_model.dart';
import 'user_provider.dart';

class OnboardingProvider extends ChangeNotifier {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FCMService _fcmService = FCMService();

  // State variables
  List<UserModel> _allUsers = [];
  List<UserModel> _filteredUsers = [];
  List<String> _selectedUserIds = [];
  bool _isLoading = true;
  String _searchQuery = '';
  String? _editingUserId; // Track which user is being edited

  // Leave configuration (values come from organization_details/leave_config)
  int _privilegeLeaves = 0;
  int _sickLeaves = 0;
  int _casualLeaves = 0;
  bool _enablePrivilegeLeaves = false;
  bool _enableCasualLeaves = true; // sick and casual leave are on by default
  // Sick leave was always on, so it stays on unless the admin turns it off
  bool _enableSickLeaves = true;

  // Stored defaults from Firestore (used by resetToDefaultLeaves and calculateLeaves)
  int _defaultPL = 0;
  int _defaultSL = 0;
  int _defaultCL = 0;

  // What happens to unused days when next year's leave is assigned
  // (organization_details/leave_config). Off means the days reset to 0.
  bool _carryForwardPL = false;
  bool _carryForwardCompOff = false;

  bool get carryForwardPL => _carryForwardPL;
  bool get carryForwardCompOff => _carryForwardCompOff;

  /// Privilege leave is part of the leave setup only when the admin set a
  /// count above 0 (Leave Configuration).
  bool get isPrivilegeLeaveOffered => _defaultPL > 0;

  // False until leave_config has been loaded from Firestore
  bool _isLeaveConfigured = false;
  bool get isLeaveConfigured => _isLeaveConfigured;

  // Individual user leave configurations
  Map<String, Map<String, int>> _individualUserLeaves = {};

  // Track which users have manually modified leaves (to prevent auto-calculation override)
  Set<String> _manuallyModifiedUsers = {};

  // Leave calculation results
  Map<String, Map<String, dynamic>> _calculatedLeaves = {};

  // Auto-sync flag to prevent continuous slider resets
  bool _hasAutoSynced = false;

  // Getters
  List<UserModel> get allUsers => _allUsers;
  List<UserModel> get filteredUsers => _filteredUsers;
  List<String> get selectedUserIds => _selectedUserIds;
  bool get isLoading => _isLoading;
  String get searchQuery => _searchQuery;
  String? get editingUserId => _editingUserId;

  int get privilegeLeaves => _privilegeLeaves;
  int get sickLeaves => _sickLeaves;
  int get casualLeaves => _casualLeaves;
  bool get enablePrivilegeLeaves => _enablePrivilegeLeaves;
  bool get enableCasualLeaves => _enableCasualLeaves;
  bool get enableSickLeaves => _enableSickLeaves;
  // Auto-sync status getter
  bool get hasAutoSynced => _hasAutoSynced;
  Map<String, Map<String, dynamic>> get calculatedLeaves => _calculatedLeaves;

  // Setters
  void setPrivilegeLeaves(int value) {
    _privilegeLeaves = value;
    notifyListeners();
  }

  void setSickLeaves(int value) {
    _sickLeaves = value;
    notifyListeners();
  }

  void setCasualLeaves(int value) {
    _casualLeaves = value;
    notifyListeners();
  }

  /// Back to the defaults: sick and casual leave on, privilege leave off.
  void resetLeaveToggles() {
    _enablePrivilegeLeaves = false;
    _enableSickLeaves = true;
    _enableCasualLeaves = true;
    notifyListeners();
  }

  void setEnablePrivilegeLeaves(bool value) {
    _enablePrivilegeLeaves = value;
    notifyListeners();
  }

  void setEnableSickLeaves(bool value) {
    _enableSickLeaves = value;
    notifyListeners();
  }

  void setEnableCasualLeaves(bool value) {
    _enableCasualLeaves = value;
    notifyListeners();
  }

  /// Receives the live leave counts from [OrganizationProvider]. The defaults
  /// always follow the admin's latest setting; the slider values are only
  /// reset while nobody is selected, so an edit in progress is never lost.
  void setLeaveConfig(LeaveConfigModel? config) {
    _isLeaveConfigured = config != null;
    _defaultPL = config?.privilegeLeaves ?? 0;
    _defaultSL = config?.sickLeaves ?? 0;
    _defaultCL = config?.casualLeaves ?? 0;
    _carryForwardPL = config?.carryForwardPL ?? false;
    _carryForwardCompOff = config?.carryForwardCompOff ?? false;

    if (_selectedUserIds.isEmpty) {
      _privilegeLeaves = _defaultPL;
      _sickLeaves = _defaultSL;
      _casualLeaves = _defaultCL;
    }

    // Runs while the provider tree is updating, so notify afterwards
    Future.microtask(notifyListeners);
  }

  // Reset to default leave values
  void resetToDefaultLeaves() {
    _privilegeLeaves = _defaultPL;
    _sickLeaves = _defaultSL;
    _casualLeaves = _defaultCL;
    notifyListeners();
  }

  // Mark auto-sync as complete to prevent continuous resets
  void markAutoSyncComplete() {
    _hasAutoSynced = true;
  }

  // Individual user leave management
  Map<String, int> getIndividualUserLeaves(String userId) {
    return _individualUserLeaves[userId] ??
        {
          'privilegeLeaves': _privilegeLeaves,
          'sickLeaves': _sickLeaves,
          'casualLeaves': _casualLeaves,
        };
  }

  // Check if user has individual leaves set (not just default values)
  bool hasIndividualUserLeaves(String userId) {
    return _manuallyModifiedUsers.contains(userId);
  }

  void setIndividualUserPrivilegeLeaves(String userId, int value) {
    _individualUserLeaves[userId] ??= {
      'privilegeLeaves': _privilegeLeaves,
      'sickLeaves': _sickLeaves,
      'casualLeaves': _casualLeaves,
    };
    _individualUserLeaves[userId]!['privilegeLeaves'] = value;

    // Mark this user as manually modified
    _manuallyModifiedUsers.add(userId);

    print('DEBUG: Increased privilegeLeaves for user $userId to $value');
    notifyListeners();
  }

  void setIndividualUserSickLeaves(String userId, int value) {
    _individualUserLeaves[userId] ??= {
      'privilegeLeaves': _privilegeLeaves,
      'sickLeaves': _sickLeaves,
      'casualLeaves': _casualLeaves,
    };
    _individualUserLeaves[userId]!['sickLeaves'] = value;

    // Mark this user as manually modified
    _manuallyModifiedUsers.add(userId);

    print('DEBUG: Increased sickLeaves for user $userId to $value');
    notifyListeners();
  }

  void setIndividualUserCasualLeaves(String userId, int value) {
    _individualUserLeaves[userId] ??= {
      'privilegeLeaves': _privilegeLeaves,
      'sickLeaves': _sickLeaves,
      'casualLeaves': _casualLeaves,
    };
    _individualUserLeaves[userId]!['casualLeaves'] = value;

    // Mark this user as manually modified
    _manuallyModifiedUsers.add(userId);

    print('DEBUG: Increased casualLeaves for user $userId to $value');
    notifyListeners();
  }

  void clearIndividualUserLeaves() {
    _individualUserLeaves.clear();
    _calculatedLeaves.clear();
    _manuallyModifiedUsers.clear(); // Clear manual modification tracking
    notifyListeners();
  }

  // Calculate remaining months from joining date to December
  double calculateRemainingMonths(DateTime joiningDate) {
    final joiningMonth = joiningDate.month;
    final joiningDay = joiningDate.day;

    // For January (month 1), always return 12 months
    if (joiningMonth == 1 && joiningDay <= 15) {
      return 12.0;
    }

    // Calculate remaining months in the year from joining month to December
    double remainingMonths = 12 - joiningMonth + 1; // Include joining month

    // If joining date is after 15th, count only half month for the joining month
    if (joiningDay >= 15) {
      remainingMonths -= 0.5;
    }

    // Ensure minimum 1 month (even if joining in December, they get December allocation)
    remainingMonths = remainingMonths < 1 ? 1 : remainingMonths;

    return remainingMonths;
  }

  // Calculate leaves for a user based on joining date
  void calculateLeaves(String userId, {bool notify = true}) {
    // Don't override manually modified users
    if (_manuallyModifiedUsers.contains(userId)) {
      print(
        'EMPLOYEE ONBOARDING - Skipping calculation for manually modified user: $userId',
      );
      return;
    }

    final user = _allUsers.firstWhere((u) => u.userId == userId);
    final joiningDate = user.joiningDate ?? user.createdAt ?? DateTime.now();
    final remainingMonths = calculateRemainingMonths(joiningDate);
    final userLeaves = getIndividualUserLeaves(userId);

    // Use stored defaults from Firestore (falls back to 12/6/5 if not loaded)
    final int originalPL = _defaultPL;
    final int originalSL = _defaultSL;
    final int originalCL = _defaultCL;

    print('EMPLOYEE ONBOARDING - User: ${user.name}');
    print('EMPLOYEE ONBOARDING - Joining Date: $joiningDate');
    print('EMPLOYEE ONBOARDING - Remaining Months: $remainingMonths');
    print('EMPLOYEE ONBOARDING - User Leaves: $userLeaves');
    print(
      'EMPLOYEE ONBOARDING - Using original defaults for calculation: PL=$originalPL, SL=$originalSL, CL=$originalCL',
    );

    int finalPL;
    int finalSL;
    int casualLeaves;

    // For full year (12 remaining months), use full default allocation
    if (remainingMonths >= 12) {
      finalPL = originalPL;
      finalSL = originalSL;
      casualLeaves = originalCL;
    } else {
      // Pro-rated calculation based on remaining months
      finalPL = (originalPL * remainingMonths / 12).round();

      // SL pro-rated
      finalSL = (originalSL * remainingMonths / 12).round();
      if (finalSL < 1 && remainingMonths >= 1) finalSL = 1;

      // CL pro-rated
      casualLeaves = (originalCL * remainingMonths / 12).round();
    }

    finalPL = _enablePrivilegeLeaves ? finalPL : 0;
    finalSL = _enableSickLeaves ? finalSL : 0;
    final finalCL = _enableCasualLeaves ? casualLeaves : 0;

    print(
      'EMPLOYEE ONBOARDING - Calculated Leaves: PL=$finalPL, SL=$finalSL, CL=$finalCL',
    );

    _calculatedLeaves[userId] = {
      'finalPL': finalPL,
      'finalSL': finalSL,
      'finalCL': finalCL,
      'remainingMonths': remainingMonths,
    };

    // Update individual user leaves with calculated values so UI sliders show correct amounts
    _individualUserLeaves[userId] = {
      'privilegeLeaves': finalPL,
      'sickLeaves': finalSL,
      'casualLeaves': finalCL,
    };

    print(
      'EMPLOYEE ONBOARDING - Updated individual user leaves: $_individualUserLeaves[userId]',
    );
    print(
      'EMPLOYEE ONBOARDING - Calculated leaves stored: $_calculatedLeaves[userId]',
    );

    // Only notify listeners if explicitly requested
    if (notify) {
      notifyListeners();
    }
  }

  // Calculate leaves for all selected users
  void calculateLeavesForSelectedUsers() {
    for (final userId in _selectedUserIds) {
      calculateLeaves(userId);
    }
  }

  // Update joining date for a specific user
  void updateUserJoiningDate(String userId, DateTime newDate) {
    final userIndex = _allUsers.indexWhere((user) => user.userId == userId);
    if (userIndex != -1) {
      final user = _allUsers[userIndex];
      _allUsers[userIndex] = UserModel(
        id: user.id,
        name: user.name,
        email: user.email,
        fcmToken: user.fcmToken,
        isAdmin: user.isAdmin,
        profileImageUrl: user.profileImageUrl,
        employeeId: user.employeeId,
        department: user.department,
        createdAt: user.createdAt,
        joiningDate: newDate,
      );

      // Update filtered users as well
      final filteredIndex = _filteredUsers.indexWhere(
        (user) => user.userId == userId,
      );
      if (filteredIndex != -1) {
        _filteredUsers[filteredIndex] = _allUsers[userIndex];
      }

      // Recalculate leaves for this user
      if (_selectedUserIds.contains(userId)) {
        calculateLeaves(userId);
      }

      notifyListeners();
    }
  }

  void _setLoading(bool loading) {
    _isLoading = loading;
    notifyListeners();
  }

  // Load users method
  Future<void> loadUsers(UserProvider userProvider) async {
    try {
      _isLoading = true;
      notifyListeners();

      // Not yet onboarded (no leave for this year): one read of the users plus
      // a few parallel checks, not one read per user in turn. Admins and sub
      // admins are onboarded like employees, but never by themselves: someone
      // else onboards them.
      final myId = FirebaseAuth.instance.currentUser?.uid;
      _allUsers = (await userProvider.getUsersToOnboard())
          .where((u) => u.userId != myId && u.id != myId)
          .toList();

      _filteredUsers = List.from(_allUsers);
      _isLoading = false;
      notifyListeners();
    } catch (e) {
      debugPrint('Error loading users: $e');
      _isLoading = false;
      notifyListeners();
    }
  }

  // Filter users method
  void filterUsers(String query) {
    _searchQuery = query;
    if (query.isEmpty) {
      _filteredUsers = List.from(_allUsers);
    } else {
      _filteredUsers = _allUsers.where((user) {
        return user.name.toLowerCase().contains(query.toLowerCase()) ||
            user.email.toLowerCase().contains(query.toLowerCase());
      }).toList();
    }
    notifyListeners();
  }

  void setEditingUserId(String? userId) {
    _editingUserId = userId;

    // When starting to edit a user, ensure their leaves are calculated if not already set
    if (userId != null && !hasIndividualUserLeaves(userId)) {
      calculateLeaves(userId, notify: false);
    }

    notifyListeners();
  }

  // Toggle user selection
  void toggleUserSelection(String userId) {
    if (_selectedUserIds.contains(userId)) {
      _selectedUserIds.remove(userId);
      _calculatedLeaves.remove(userId);
    } else {
      _selectedUserIds.add(userId);
      calculateLeaves(userId);
    }
    _hasAutoSynced = false; // Reset flag when selection changes
    notifyListeners();
  }

  // Select all users
  void selectAllUsers() {
    _selectedUserIds = _filteredUsers.map((user) => user.userId).toList();
    _hasAutoSynced = false; // Reset flag when selection changes
    notifyListeners();
  }

  // Clear selection
  void clearSelection() {
    _selectedUserIds.clear();
    clearIndividualUserLeaves();
    _hasAutoSynced = false; // Reset flag when selection changes
    notifyListeners();
  }

  // Get selected users
  List<UserModel> getSelectedUsers() {
    return _allUsers
        .where((user) => _selectedUserIds.contains(user.userId))
        .toList();
  }

  /// Calculate pro-rated leaves based on joining month (from edited joining date or createdAt)
  Map<String, int> calculateProRatedLeaves({
    required int joiningMonth,
    int? privilegeLeaves,
    int? sickLeaves,
    int? casualLeaves,
  }) {
    // Use instance variables if not provided
    final pl = privilegeLeaves ?? _privilegeLeaves;
    final sl = sickLeaves ?? _sickLeaves;
    final cl = casualLeaves ?? _casualLeaves;

    final currentMonth = DateTime.now().month;

    // Calculate remaining months in the year from joining month to December
    // Exclude current month if joining in the same month
    int remainingMonths;
    if (joiningMonth == currentMonth) {
      // If joining in current month, exclude current month from calculation
      // Start from next month to December
      remainingMonths = 12 - joiningMonth;
    } else {
      // If joining in future or past month, include all months from joining to December
      remainingMonths = 12 - joiningMonth + 1;
    }

    // Ensure minimum 0 months (in case joining in December and it's December)
    remainingMonths = remainingMonths < 0 ? 0 : remainingMonths;

    // Calculate pro-rated leaves based on remaining months
    // Example: If annual PL is 12 and joining in October (current month), remainingMonths = 2 (Nov, Dec)
    // Pro-rated PL = (12 / 12) * 2 = 2 leaves
    return {
      'privilegeLeaves': _enablePrivilegeLeaves && pl > 0 && remainingMonths > 0
          ? ((pl / 12) * remainingMonths).round()
          : 0,
      'sickLeaves': _enableSickLeaves && remainingMonths > 0
          ? ((sl / 12) * remainingMonths).round()
          : 0,
      'casualLeaves': _enableCasualLeaves && cl > 0 && remainingMonths > 0
          ? ((cl / 12) * remainingMonths).round()
          : 0,
    };
  }

  /// Onboard selected users with leave allocation
  Future<bool> onboardUsers() async {
    if (_selectedUserIds.isEmpty) return false;

    // Nobody onboards themselves, even if their id got into the selection
    final myId = FirebaseAuth.instance.currentUser?.uid;
    if (myId != null && _selectedUserIds.contains(myId)) {
      debugPrint('Onboarding refused: a person can not onboard themselves');
      return false;
    }

    try {
      _setLoading(true);

      final batch = _firestore.batch();
      final currentDate = DateTime.now();
      // Who is welcomed with a notification once the batch is saved
      final welcome = <(UserModel, Map<String, int>)>[];

      for (final userId in _selectedUserIds) {
        final user = _allUsers.firstWhere((u) => u.userId == userId);
        // Use edited joining date if available, otherwise use createdAt (signup date)
        final joiningDate = user.joiningDate ?? user.createdAt ?? currentDate;
        final joiningMonth = joiningDate.month;

        // Generate employee ID if user doesn't have one
        String? employeeId = user.employeeId;
        if (employeeId == null || employeeId.isEmpty) {
          final userProvider = UserProvider();
          employeeId = await userProvider.generateNextEmployeeId();
        }

        // Get individual user leave values or use defaults
        final userLeaves = getIndividualUserLeaves(userId);

        // Use the individual user leaves directly instead of recalculating
        // This ensures the values shown in the UI are the same ones saved to Firestore
        final leavesToSave = {
          'privilegeLeaves': userLeaves['privilegeLeaves']!,
          // A leave type switched off for this onboarding gets no allocation
          'sickLeaves': _enableSickLeaves ? userLeaves['sickLeaves']! : 0,
          'casualLeaves': userLeaves['casualLeaves']!,
        };

        // Update user document with onboarding status
        final userRef = _firestore
            .collection(FirestoreCollections.users)
            .doc(userId);
        batch.update(userRef, {
          'isOnboarded': true,
          'onboardingDate': FieldValue.serverTimestamp(),
          'joiningDate': joiningDate, // Add/update joiningDate
          'joiningMonth': joiningMonth,
          'joiningYear': joiningDate.year,
          'employeeId': employeeId, // Add/update employeeId
          'role': user.role ?? 'employee', // Set role if not already set
          'isPrivilegeLeave':
              _enablePrivilegeLeaves, // Set privilege leave preference
          'isCasualLeave': _enableCasualLeaves, // Set casual leave preference
          'isSickLeave': _enableSickLeaves, // Set sick leave preference
        });

        // Create leaves subcollection for the user
        final leavesRef = userRef
            .collection(FirestoreSubCollections.leaves)
            .doc(FirestoreDocs.annualLeave(currentDate.year));

        final leaveData = {
          'year': currentDate.year,
          'joiningMonth': joiningMonth,
          'privilegeLeaves': {
            'allocated': leavesToSave['privilegeLeaves'],
            'carryForward': 0,
            'used': 0,
            'balance': leavesToSave['privilegeLeaves'],
          },
          'sickLeaves': {
            'allocated': leavesToSave['sickLeaves'],
            'used': 0,
            'balance': leavesToSave['sickLeaves'],
          },
          'casualLeaves': {
            'allocated': leavesToSave['casualLeaves'],
            'used': 0,
            'balance': leavesToSave['casualLeaves'],
          },
          'totalAllocated':
              leavesToSave['privilegeLeaves']! +
              leavesToSave['sickLeaves']! +
              leavesToSave['casualLeaves']!,
          'totalUsed': 0,
          // Unpaid leave days taken: counted on their own, never part of the
          // totals
          'unpaidLeaves': {'used': 0},
          'totalBalance':
              leavesToSave['privilegeLeaves']! +
              leavesToSave['sickLeaves']! +
              leavesToSave['casualLeaves']!,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        };

        batch.set(leavesRef, leaveData);

        // Told once everything is saved (below), not one after another here
        welcome.add((user, leavesToSave));
      }

      // Commit the batch
      await batch.commit();

      // The welcome notifications go out together in the background: the
      // onboarding is saved, so the admin does not wait for them
      unawaited(
        Future.wait([
          for (final (user, leaves) in welcome)
            _sendOnboardingNotification(user, leaves),
        ]),
      );

      // Clear selection and reload users
      _selectedUserIds.clear();
      _setLoading(false);

      return true;
    } catch (e) {
      _setLoading(false);
      debugPrint('Error onboarding users: $e');
      return false;
    }
  }

  /// Send onboarding notification to a user
  Future<void> _sendOnboardingNotification(
    UserModel user,
    Map<String, int> calculatedLeaves,
  ) async {
    try {
      final title = 'Welcome to the Team! 🎉';
      final body =
          'You have been successfully onboarded. Your leave allocation: '
          'PL: ${calculatedLeaves['privilegeLeaves']}, '
          'SL: ${calculatedLeaves['sickLeaves']}'
          '${calculatedLeaves['casualLeaves']! > 0 ? ', CL: ${calculatedLeaves['casualLeaves']}' : ''}';

      await _fcmService.sendNotificationToUser(
        userId: user.userId,
        title: title,
        body: body,
        data: {
          'type': 'onboarding',
          'privilegeLeaves': calculatedLeaves['privilegeLeaves'].toString(),
          'sickLeaves': calculatedLeaves['sickLeaves'].toString(),
          'casualLeaves': calculatedLeaves['casualLeaves'].toString(),
          'onboardingDate': DateTime.now().toIso8601String(),
        },
      );
    } catch (e) {
      debugPrint('Error sending onboarding notification: $e');
      // Don't throw error for notification failures
    }
  }

  /// Get user's leave allocation of [year] (this year when not given)
  Future<Map<String, dynamic>?> getUserLeaveAllocation(
    String userId, {
    int? year,
  }) async {
    try {
      final currentYear = year ?? DateTime.now().year;
      final leaveDoc = await _firestore
          .collection(FirestoreCollections.users)
          .doc(userId)
          .collection(FirestoreSubCollections.leaves)
          .doc(FirestoreDocs.annualLeave(currentYear))
          .get();

      if (leaveDoc.exists) {
        return leaveDoc.data();
      }
      return null;
    } catch (e) {
      debugPrint('Error getting user leave allocation: $e');
      return null;
    }
  }

  /// Update leave balance when leave is approved/rejected
  Future<void> updateLeaveBalance({
    required String userId,
    required String leaveType,
    required int days,
    required bool isApproved,
  }) async {
    try {
      final currentYear = DateTime.now().year;
      final leaveRef = _firestore
          .collection(FirestoreCollections.users)
          .doc(userId)
          .collection(FirestoreSubCollections.leaves)
          .doc(FirestoreDocs.annualLeave(currentYear));

      await _firestore.runTransaction((transaction) async {
        final leaveDoc = await transaction.get(leaveRef);

        if (!leaveDoc.exists) {
          throw Exception('Leave allocation not found for user');
        }

        final data = leaveDoc.data()!;
        final leaveTypeData = data[leaveType] as Map<String, dynamic>;

        if (isApproved) {
          // Deduct from balance and add to used
          final newUsed = (leaveTypeData['used'] as int) + days;
          final newBalance = (leaveTypeData['balance'] as int) - days;

          if (newBalance < 0) {
            throw Exception('Insufficient leave balance');
          }

          transaction.update(leaveRef, {
            '$leaveType.used': newUsed,
            '$leaveType.balance': newBalance,
            'totalUsed': FieldValue.increment(days),
            'totalBalance': FieldValue.increment(-days),
            'updatedAt': FieldValue.serverTimestamp(),
          });
        }
      });
    } catch (e) {
      throw Exception('Failed to update leave balance: $e');
    }
  }

  /// Get leave statistics for admin dashboard
  Future<LeaveStatisticsModel> getLeaveStatistics() async {
    try {
      final currentYear = DateTime.now().year;
      final usersSnapshot = await _firestore
          .collection(FirestoreCollections.users)
          .where('isOnboarded', isEqualTo: true)
          .get();

      int totalUsers = 0;
      int totalAllocatedLeaves = 0;
      int totalUsedLeaves = 0;
      int totalBalanceLeaves = 0;
      int totalPLAllocated = 0;
      int totalSLAllocated = 0;
      int totalCLAllocated = 0;

      for (final userDoc in usersSnapshot.docs) {
        final leaveDoc = await userDoc.reference
            .collection(FirestoreSubCollections.leaves)
            .doc(FirestoreDocs.annualLeave(currentYear))
            .get();

        final data = leaveDoc.data();
        if (data != null) {
          // Typed read: tolerates half-day (fractional) values
          final balance = LeaveBalanceModel.fromFirestore(data);
          totalUsers++;
          totalAllocatedLeaves += balance.totalAllocated.toInt();
          totalUsedLeaves += balance.totalUsed.toInt();
          totalBalanceLeaves += balance.totalBalance.toInt();
          totalPLAllocated += balance.plTotal.toInt();
          totalSLAllocated += balance.slTotal.toInt();
          totalCLAllocated += balance.clTotal.toInt();
        }
      }

      return LeaveStatisticsModel(
        totalUsers: totalUsers,
        totalAllocatedLeaves: totalAllocatedLeaves,
        totalUsedLeaves: totalUsedLeaves,
        totalBalanceLeaves: totalBalanceLeaves,
        totalPLAllocated: totalPLAllocated,
        totalSLAllocated: totalSLAllocated,
        totalCLAllocated: totalCLAllocated,
      );
    } catch (e) {
      debugPrint('Error getting leave statistics: $e');
      return const LeaveStatisticsModel();
    }
  }

  /// Renew leaves for a new year for all onboarded users.
  /// - PL: carry forward unused balance (no cap, no expiry) + fresh allocation
  /// - SL: fresh allocation (no carry forward)
  /// - CL: fresh allocation (no carry forward)
  Future<int> renewYearlyLeaves({required int newYear}) async {
    try {
      final previousYear = newYear - 1;
      int renewedCount = 0;

      final usersSnapshot = await _firestore
          .collection(FirestoreCollections.users)
          .where('isOnboarded', isEqualTo: true)
          .get();

      // Renews one employee; true when a new year document was made. The
      // employees do not depend on each other, so ten are renewed at the same
      // time instead of one after another.
      Future<bool> renewOne(
        QueryDocumentSnapshot<Map<String, dynamic>> userDoc,
      ) async {
        final leaves = userDoc.reference.collection(
          FirestoreSubCollections.leaves,
        );
        final compOffRef = leaves.doc(FirestoreDocs.compOffBalance);

        // The reads of an employee do not depend on each other, so they run
        // together: this year's document (already renewed?), the previous
        // year's, and the comp off credit when it is to be reset
        final reads = await Future.wait([
          leaves.doc(FirestoreDocs.annualLeave(newYear)).get(),
          leaves.doc(FirestoreDocs.annualLeave(previousYear)).get(),
          if (!_carryForwardCompOff) compOffRef.get(),
        ]);
        final newYearDoc = reads[0];
        final prevYearDoc = reads[1];

        if (newYearDoc.exists) return false; // Already renewed

        // Leave types switched on for this employee at onboarding (sick leave
        // was always on, so a missing flag counts as on)
        final userData = userDoc.data();
        final plOn = userData['isPrivilegeLeave'] == true;
        final clOn = userData['isCasualLeave'] == true;
        final slOn = userData['isSickLeave'] != false;

        // Unused PL moves to the new year only when the admin enabled carry
        // forward; otherwise it resets to 0
        int carryForwardPL = 0;
        if (_carryForwardPL && plOn && prevYearDoc.exists) {
          final prevData = prevYearDoc.data()!;
          final plData = prevData['privilegeLeaves'] as Map<String, dynamic>?;
          carryForwardPL = ((plData?['balance'] ?? 0) as num).toInt();
          if (carryForwardPL < 0) carryForwardPL = 0;
        }

        // Comp off credit is not tied to a year: kept when carry forward is on,
        // reset to 0 otherwise
        Future<void> compOffReset = Future.value();
        if (!_carryForwardCompOff) {
          final compOffDoc = reads[2];
          final compOffBalance = ((compOffDoc.data()?['balance'] ?? 0) as num)
              .toDouble();
          if (compOffBalance != 0) {
            compOffReset = compOffRef.set({
              'balance': 0,
              'lastResetYear': newYear,
              'updatedAt': FieldValue.serverTimestamp(),
            }, SetOptions(merge: true));
          }
        }

        // Fresh annual allocation (full year for existing employees), only for
        // the leave types enabled for this employee
        final freshPL = plOn ? _defaultPL : 0;
        final freshSL = slOn ? _defaultSL : 0;
        final freshCL = clOn ? _defaultCL : 0;

        final totalPL = freshPL + carryForwardPL;

        final leaveData = {
          'year': newYear,
          'joiningMonth': 1,
          'privilegeLeaves': {
            'allocated': freshPL,
            'carryForward': carryForwardPL,
            'used': 0,
            'balance': totalPL,
          },
          'sickLeaves': {'allocated': freshSL, 'used': 0, 'balance': freshSL},
          'casualLeaves': {'allocated': freshCL, 'used': 0, 'balance': freshCL},
          'totalAllocated': totalPL + freshSL + freshCL,
          'totalUsed': 0,
          'unpaidLeaves': {'used': 0},
          'totalBalance': totalPL + freshSL + freshCL,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        };

        // The new document and the comp off reset are written together
        await Future.wait([
          leaves.doc(FirestoreDocs.annualLeave(newYear)).set(leaveData),
          compOffReset,
        ]);

        return true;
      }

      final docs = usersSnapshot.docs;
      const parallel = 10;
      for (var i = 0; i < docs.length; i += parallel) {
        final end = i + parallel > docs.length ? docs.length : i + parallel;
        final results = await Future.wait(docs.sublist(i, end).map(renewOne));
        renewedCount += results.where((renewed) => renewed).length;
      }

      return renewedCount;
    } catch (e) {
      debugPrint('Error renewing yearly leaves: $e');
      return 0;
    }
  }
}
