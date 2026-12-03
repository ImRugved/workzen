import 'dart:async';

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import '../app_constants.dart';
import '../utils/validators.dart';
import '../models/employee_model.dart';
import '../models/department_model.dart';
import '../constants/firestore_constants.dart';
import '../constants/permissions.dart';
import '../utils/logger.dart';
import '../services/auth_account_service.dart';
import '../services/department_head_service.dart';
import '../services/fcm_service.dart';
import '../services/supabase_service.dart';
import 'user_provider.dart';

class EmployeeManagementProvider with ChangeNotifier {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  List<EmployeeModel> _employees = [];
  List<EmployeeModel> _filteredEmployees = [];
  List<DepartmentModel> _departments = [];
  bool _isLoading = false;
  String _searchQuery = '';
  bool? _onboardingFilter;
  String? _departmentFilter;
  String? _errorMessage;
  bool _isSubAdminChecked = false;
  final Set<String> _subAdminPermissions = {}; // chosen on the add screen
  bool _isAddingNewDept = false;
  bool _isAddingNewRole = false;
  String? _selectedDepartment;
  String? _selectedRole;

  // Getters
  List<EmployeeModel> get employees => _filteredEmployees;

  /// Every employee, ignoring the search and status filter.
  List<EmployeeModel> get allEmployees => _employees;

  List<EmployeeModel> _onboardedAdmins = [];

  /// Everyone who has leave: the onboarded employees and sub admins, and the
  /// onboarded admins, by name. What the leave screens (balances, past leave)
  /// list; [allEmployees] stays employees and sub admins only.
  List<EmployeeModel> get leaveEmployees =>
      [..._employees.where((e) => e.isOnboarded), ..._onboardedAdmins]
        ..sort((a, b) => a.name.compareTo(b.name));

  /// Everyone whose attendance an admin may add: employees, sub admins and the
  /// onboarded admins, by name.
  List<EmployeeModel> get attendanceEmployees =>
      [..._employees, ..._onboardedAdmins]
        ..sort((a, b) => a.name.compareTo(b.name));
  List<DepartmentModel> get departments => _departments;
  bool get isLoading => _isLoading;
  String get searchQuery => _searchQuery;

  /// true = onboarded only, false = pending onboarding only, null = everyone
  bool? get onboardingFilter => _onboardingFilter;
  String? get errorMessage => _errorMessage;
  bool get isSubAdminChecked => _isSubAdminChecked;
  Set<String> get subAdminPermissions => _subAdminPermissions;
  bool get isAddingNewDept => _isAddingNewDept;
  bool get isAddingNewRole => _isAddingNewRole;
  String? get selectedDepartment => _selectedDepartment;
  String? get selectedRole => _selectedRole;

  // Set sub admin checkbox state
  void setSubAdminChecked(bool value) {
    _isSubAdminChecked = value;
    notifyListeners();
  }

  void setSubAdminPermission(String permission, bool granted) {
    if (granted) {
      _subAdminPermissions.add(permission);
    } else {
      _subAdminPermissions.remove(permission);
    }
    notifyListeners();
  }

  void setAllSubAdminPermissions(bool all) {
    _subAdminPermissions
      ..clear()
      ..addAll(all ? Permissions.all : const <String>[]);
    notifyListeners();
  }

  // Role given to the new person: employee, intern or freelancer
  String _newEmployeeRole = AppConstants.employeeRole;
  String get newEmployeeRole => _newEmployeeRole;

  void setNewEmployeeRole(String value) {
    _newEmployeeRole = value;
    notifyListeners();
  }

  // Reset add employee form state
  void resetAddEmployeeForm() {
    _newEmployeeRole = AppConstants.employeeRole;
    _isSubAdminChecked = false;
    _subAdminPermissions.clear();
    _isAddingNewDept = false;
    _isAddingNewRole = false;
    _selectedDepartment = null;
    _selectedRole = null;
    notifyListeners();
  }

  void setSelectedDepartment(String? value) {
    _selectedDepartment = value;
    _selectedRole = null;
    _isAddingNewRole = false;
    notifyListeners();
  }

  void setSelectedRole(String? value) {
    _selectedRole = value;
    notifyListeners();
  }

  void setIsAddingNewDept(bool value) {
    _isAddingNewDept = value;
    notifyListeners();
  }

  void setIsAddingNewRole(bool value) {
    _isAddingNewRole = value;
    notifyListeners();
  }

  // Fetch all employees (non-admin users)
  Future<void> fetchAllEmployees() async {
    try {
      _setLoading(true);
      _errorMessage = null;

      QuerySnapshot querySnapshot;

      try {
        // Try the optimized query with ordering first
        querySnapshot = await _firestore
            .collection(FirestoreCollections.users)
            .where('isAdmin', isEqualTo: false)
            .orderBy('name')
            .get();
      } catch (indexError) {
        // If index error occurs, fall back to simple query without ordering
        if (indexError.toString().contains('failed-precondition') ||
            indexError.toString().contains('index')) {
          print('Index not available, using fallback query');
          querySnapshot = await _firestore
              .collection(FirestoreCollections.users)
              .where('isAdmin', isEqualTo: false)
              .get();
        } else {
          // Re-throw if it's not an index error
          rethrow;
        }
      }

      _employees = querySnapshot.docs.map((doc) {
        final data = doc.data() as Map<String, dynamic>;
        data['id'] = doc.id; // Add document ID
        return EmployeeModel.fromJson(data);
      }).toList();

      // Sort manually if we used the fallback query
      _employees.sort((a, b) => a.name.compareTo(b.name));

      // Keeps the search and the filters the admin has set
      _applyFilters();

      // The admins who were onboarded: they have leave like everyone else and
      // show on the leave screens (not in the employee list or its counts)
      try {
        final admins = await _firestore
            .collection(FirestoreCollections.users)
            .where('isAdmin', isEqualTo: true)
            .get();
        _onboardedAdmins = [
          for (final doc in admins.docs)
            if (doc.data()['isOnboarded'] == true)
              EmployeeModel.fromJson({...doc.data(), 'id': doc.id}),
        ];
      } catch (e) {
        print('Error fetching onboarded admins: $e');
        _onboardedAdmins = [];
      }
      notifyListeners();
    } catch (e) {
      _errorMessage = _getUserFriendlyErrorMessage(e);
      print('Error fetching employees: $e');
    } finally {
      _setLoading(false);
    }
  }

  // The list shown: search, status and department filters, all together
  void _applyFilters() {
    final department = _departmentFilter?.toLowerCase();
    _filteredEmployees = _employees.where((employee) {
      if (_onboardingFilter != null &&
          employee.isOnboarded != _onboardingFilter) {
        return false;
      }
      if (department != null &&
          (employee.department ?? '').toLowerCase() != department) {
        return false;
      }
      if (_searchQuery.isEmpty) return true;
      return employee.name.toLowerCase().contains(_searchQuery) ||
          employee.email.toLowerCase().contains(_searchQuery) ||
          (employee.employeeId?.toLowerCase().contains(_searchQuery) ?? false);
    }).toList();
  }

  // Search employees by name or email
  void searchEmployees(String query) {
    _searchQuery = query.toLowerCase();
    _applyFilters();
    notifyListeners();
  }

  // Update employee information
  Future<bool> updateEmployee({
    required String employeeId,
    String? name,
    String? employeeIdValue,
    String? department,
    String? employmentRole,
    String? jobRole,
    String? totalExperience,
    String? emergencyContactNumber,
    DateTime? joiningDate,
    String? address,
    String? mobileNumber,
    String? alternateNumber,
    String? bloodGroup,
    String? aadharNumber,
    String? panCardNumber,
  }) async {
    try {
      _setLoading(true);
      _errorMessage = null;

      Map<String, dynamic> updateData = {};

      if (name != null && name.trim().isNotEmpty) {
        updateData['name'] = name.trim();
      }

      if (employeeIdValue != null) {
        updateData['employeeId'] = employeeIdValue;
      }

      if (department != null) {
        updateData['department'] = department;
      }

      if (employmentRole != null) {
        updateData['role'] = employmentRole;
      }

      if (jobRole != null) {
        updateData['jobRole'] = jobRole;
      }

      if (totalExperience != null) {
        updateData['totalExperience'] = totalExperience;
      }

      if (emergencyContactNumber != null) {
        updateData['emergencyContactNumber'] = emergencyContactNumber;
      }

      if (joiningDate != null) {
        updateData['joiningDate'] = joiningDate.toIso8601String();
      }

      // Personal and Contact info - only update if provided (user manages these)
      // Admin cannot edit these fields, so they should always be null from admin screen
      if (address != null && address.isNotEmpty) {
        updateData['address'] = address;
      }
      if (mobileNumber != null && mobileNumber.isNotEmpty) {
        updateData['mobileNumber'] = mobileNumber;
      }
      if (alternateNumber != null && alternateNumber.isNotEmpty) {
        updateData['alternateNumber'] = alternateNumber;
      }
      if (bloodGroup != null && bloodGroup.isNotEmpty) {
        updateData['bloodGroup'] = bloodGroup;
      }

      // Admin-only fields - always update even if empty
      if (aadharNumber != null) {
        updateData['aadharNumber'] = aadharNumber;
      }
      if (panCardNumber != null) {
        updateData['panCardNumber'] = panCardNumber;
      }

      if (updateData.isNotEmpty) {
        await _firestore
            .collection(FirestoreCollections.users)
            .doc(employeeId)
            .update(updateData);

        // Update local data
        final employeeIndex = _employees.indexWhere(
          (emp) => emp.id == employeeId,
        );
        if (employeeIndex != -1) {
          _employees[employeeIndex] = _employees[employeeIndex].copyWith(
            name: updateData['name'] as String?,
            mobileNumber: updateData['mobileNumber'] as String?,
            employeeId: employeeIdValue ?? _employees[employeeIndex].employeeId,
            department: department ?? _employees[employeeIndex].department,
            role: employmentRole ?? _employees[employeeIndex].role,
            jobRole: jobRole ?? _employees[employeeIndex].jobRole,
            totalExperience:
                totalExperience ?? _employees[employeeIndex].totalExperience,
            emergencyContactNumber:
                emergencyContactNumber ??
                _employees[employeeIndex].emergencyContactNumber,
            joiningDate: joiningDate ?? _employees[employeeIndex].joiningDate,
          );

          // Update filtered list as well
          searchEmployees(_searchQuery);
        }

        return true;
      }

      return false;
    } catch (e) {
      _errorMessage = _getUserFriendlyErrorMessage(e);
      print('Error updating employee: $e');
      return false;
    } finally {
      _setLoading(false);
    }
  }

  // Get employee by ID
  EmployeeModel? getEmployeeById(String id) {
    try {
      return _employees.firstWhere((employee) => employee.id == id);
    } catch (e) {
      return null;
    }
  }

  // Filter employees by onboarding status
  void filterByOnboardingStatus(bool? isOnboarded) {
    _onboardingFilter = isOnboarded;
    _applyFilters();
    notifyListeners();
  }

  // Filter employees by department (null or empty shows every department)
  void filterByDepartment(String? department) {
    _departmentFilter = (department == null || department.isEmpty)
        ? null
        : department;
    _applyFilters();
    notifyListeners();
  }

  /// The department chosen in the list filter, or null for all of them.
  String? get departmentFilter => _departmentFilter;

  /// Department names for the filter: the ones the admin created plus any a
  /// person still has, A to Z.
  List<String> get departmentNames {
    final names = <String>{
      for (final d in _departments) d.name,
      for (final e in _employees)
        if ((e.department ?? '').isNotEmpty) e.department!,
    }.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return names;
  }

  /// True when the search or a filter narrows the list.
  bool get hasActiveFilters =>
      _searchQuery.isNotEmpty ||
      _onboardingFilter != null ||
      _departmentFilter != null;

  // Clear all filters and search
  void clearFilters() {
    _searchQuery = '';
    _onboardingFilter = null;
    _departmentFilter = null;
    _applyFilters();
    notifyListeners();
  }

  // Add new employee
  Future<Map<String, dynamic>> addEmployee({
    required String name,
    required String email,
    required String mobileNumber,
    String? department,
    String? role, // job role (position) from the department
    String employmentRole = AppConstants.employeeRole,
    String password = 'Welcome@2026',
    bool isSubAdmin = false,
    List<String> subAdminPermissions = const [],
  }) async {
    // Employees are created with a company address only
    if (!Validators.isCompanyEmail(email)) {
      return {'success': false, 'error': Validators.companyEmailMessage};
    }

    FirebaseApp? secondaryApp;
    try {
      _setLoading(true);
      _errorMessage = null;

      // Create a secondary Firebase App to create new user without affecting admin session
      secondaryApp = await Firebase.initializeApp(
        name: 'SecondaryApp_${DateTime.now().millisecondsSinceEpoch}',
        options: Firebase.app().options,
      );

      final secondaryAuth = FirebaseAuth.instanceFor(app: secondaryApp);

      // Create new user account using secondary auth instance
      UserCredential result = await secondaryAuth
          .createUserWithEmailAndPassword(email: email, password: password);

      if (result.user == null) {
        return {'success': false, 'error': 'Failed to create user account'};
      }

      final newUserId = result.user!.uid;

      // Sign out from secondary auth and delete the secondary app
      await secondaryAuth.signOut();
      await secondaryApp.delete();
      secondaryApp = null;

      // Generate employee ID
      final userProvider = UserProvider();
      final employeeId = await userProvider.generateNextEmployeeId();

      // Create user document in Firestore
      final userData = {
        'id': newUserId,
        'userId': newUserId,
        'name': name,
        'email': email,
        'mobileNumber': mobileNumber,
        'department': department,
        // role is employee / intern / freelancer; the position goes in jobRole
        'role': employmentRole,
        'jobRole': role,
        'employeeId': employeeId,
        'isAdmin': false,
        'isSubAdmin': isSubAdmin,
        Permissions.field: isSubAdmin ? subAdminPermissions : <String>[],
        'isOnboarded': false,
        // Device is registered on the employee's first login
        'isFirstLogin': false,
        'fcmToken': '',
        'createdAt': FieldValue.serverTimestamp(),
        'joiningDate': DateTime.now().toIso8601String(),
      };

      // A new person in a department that has a head carries the head's details
      for (final d in _departments) {
        if (d.name == department && d.headId != null) {
          userData[FirestoreFields.isDepartmentHead] = false;
          userData[FirestoreFields.departmentHeadName] = d.headName ?? '';
          userData[FirestoreFields.departmentHeadEmployeeId] =
              d.headEmployeeId ?? '';
          userData[FirestoreFields.departmentHeadId] = d.headId!;
        }
      }

      await _firestore
          .collection(FirestoreCollections.users)
          .doc(newUserId)
          .set(userData);

      logDebug('Employee created successfully: $name ($email)');

      // Refresh the employee list
      await fetchAllEmployees();

      return {
        'success': true,
        'message': isSubAdmin
            ? 'Sub Admin added successfully'
            : 'Employee added successfully',
        'employeeId': employeeId,
      };
    } on FirebaseAuthException catch (e) {
      // Clean up secondary app if it exists
      if (secondaryApp != null) {
        try {
          await secondaryApp.delete();
        } catch (_) {}
      }
      logDebug(
        'FirebaseAuthException adding employee: ${e.code} - ${e.message}',
      );
      String errorMessage = 'Failed to add employee.';
      if (e.code == 'email-already-in-use') {
        errorMessage = 'An account with this email already exists.';
      } else if (e.code == 'invalid-email') {
        errorMessage = 'Invalid email address.';
      } else if (e.code == 'weak-password') {
        errorMessage = 'Password is too weak.';
      }
      return {'success': false, 'error': errorMessage};
    } catch (e) {
      // Clean up secondary app if it exists
      if (secondaryApp != null) {
        try {
          await secondaryApp.delete();
        } catch (_) {}
      }
      logDebug('Error adding employee: $e');
      _errorMessage = _getUserFriendlyErrorMessage(e);
      return {
        'success': false,
        'error': _errorMessage ?? 'Failed to add employee. Please try again.',
      };
    } finally {
      _setLoading(false);
    }
  }

  /// Deletes an employee for good: every subcollection of the user (requests,
  /// leaves, attendance summary, security, achievements), their attendance
  /// records, leave calendar entries, birthday, profile picture, their Firebase
  /// Authentication account and finally the user document. The user document and
  /// the sign-in account go last, so a failure half way can be retried.
  /// Returns null when done, or a message saying what failed.
  Future<String?> deleteEmployee(EmployeeModel employee) async {
    final id = employee.id;
    if (id == FirebaseAuth.instance.currentUser?.uid) {
      return 'You can not delete yourself';
    }
    try {
      final userRef = _firestore.collection(FirestoreCollections.users).doc(id);

      // Everything that belongs to the user, found by path or by userId
      final refs = <DocumentReference>[];
      for (final sub in [
        FirestoreSubCollections.requests,
        FirestoreSubCollections.leaves,
        FirestoreSubCollections.attendanceSummary,
        FirestoreSubCollections.security,
        FirestoreSubCollections.achievements,
      ]) {
        refs.addAll((await userRef.collection(sub).get()).docs.map((d) => d.reference));
      }
      final organization = _firestore
          .collection(FirestoreCollections.organizationDetails);
      final records = await Future.wait([
        _firestore
            .collection(FirestoreCollections.attendance)
            .where(FirestoreFields.userId, isEqualTo: id)
            .get(),
        organization
            .doc(FirestoreDocs.leaveCalendar)
            .collection(FirestoreSubCollections.leaveCalendarItems)
            .where(FirestoreFields.userId, isEqualTo: id)
            .get(),
      ]);
      for (final snapshot in records) {
        refs.addAll(snapshot.docs.map((d) => d.reference));
      }
      refs.add(
        organization
            .doc(FirestoreDocs.birthdays)
            .collection(FirestoreSubCollections.birthdayItems)
            .doc(id),
      );

      // Batches of 400 (the limit is 500 writes)
      for (var i = 0; i < refs.length; i += 400) {
        final batch = _firestore.batch();
        for (final ref in refs.skip(i).take(400)) {
          batch.delete(ref);
        }
        await batch.commit();
      }

      if (!await AuthAccountService.deleteAccount(id)) {
        return 'Data removed, but the sign-in account could not be deleted. '
            'Try Delete again.';
      }
      await userRef.delete();
      await SupabaseService.deleteProfileImage(id);

      _employees.removeWhere((e) => e.id == id);
      _filteredEmployees.removeWhere((e) => e.id == id);
      _onboardedAdmins.removeWhere((e) => e.id == id);
      notifyListeners();
      return null;
    } catch (e) {
      logDebug('Error deleting employee: $e');
      return 'Could not delete the employee';
    }
  }

  /// After an employee's details are saved: keeps the department heads right.
  /// [makeHead] is whether they should be head of [newDepartment]; [wasHead]
  /// whether they were head of [oldDepartment]. A person who moves department
  /// stops being head of the old one and takes on the new one's head details;
  /// making someone head puts their name and id on everyone in the department;
  /// taking it off clears them. Returns null on success, or a message.
  Future<String?> applyDepartmentHead({
    required String employeeId,
    required String? oldDepartment,
    required String? newDepartment,
    required bool wasHead,
    required bool makeHead,
  }) async {
    final service = DepartmentHeadService();
    final moved = (oldDepartment ?? '') != (newDepartment ?? '');
    String? error;

    // Who is head of the department now (before this change), and who is
    // making the change, for the messages below
    final previousHeadId = _departments
        .where((d) => d.name == newDepartment)
        .firstOrNull
        ?.headId;
    final employeeName =
        _employees.where((e) => e.id == employeeId).firstOrNull?.name ??
        'The employee';
    final adminName = await _currentUserName();

    if (moved) {
      await service.onDepartmentChanged(
        userId: employeeId,
        oldDepartment: oldDepartment,
        newDepartment: newDepartment,
      );
      // They were head of the department they left
      if (wasHead && oldDepartment != null && oldDepartment.isNotEmpty) {
        unawaited(
          _tellPerson(
            employeeId,
            'Department head',
            'You are no longer the head of $oldDepartment',
          ),
        );
      }
    }

    if (makeHead && newDepartment != null && newDepartment.isNotEmpty) {
      // Also refreshes the details when only the name or employee id changed
      error = await service.setHead(
        headUserId: employeeId,
        department: newDepartment,
      );

      // Told only when this really makes them head (not on a plain refresh)
      if (error == null && previousHeadId != employeeId) {
        unawaited(
          _tellPerson(
            employeeId,
            'You are now a department head',
            '$adminName made you the head of $newDepartment',
          ),
        );
        // The head before them is replaced
        if (previousHeadId != null && previousHeadId.isNotEmpty) {
          unawaited(
            _tellPerson(
              previousHeadId,
              'Department head changed',
              '$adminName made $employeeName the head of $newDepartment. '
                  'You are no longer the head',
            ),
          );
        }
      }
    } else if (wasHead && !makeHead && !moved) {
      final department = oldDepartment;
      if (department != null && department.isNotEmpty) {
        error = await service.removeHead(department: department);
        if (error == null) {
          unawaited(
            _tellPerson(
              employeeId,
              'Department head',
              '$adminName removed you as the head of $department',
            ),
          );
        }
      }
    }

    await fetchDepartments();
    return error;
  }

  // The name of the person signed in (the admin or sub admin making a change)
  Future<String> _currentUserName() async {
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return 'An admin';
      final data =
          (await _firestore.collection(FirestoreCollections.users).doc(uid).get())
              .data();
      final name = (data?['name'] ?? '').toString();
      return name.isEmpty ? 'An admin' : name;
    } catch (_) {
      return 'An admin';
    }
  }

  // A push to one person about their department head role
  Future<void> _tellPerson(String userId, String title, String body) async {
    try {
      await FCMService().sendNotificationToUser(
        userId: userId,
        title: title,
        body: body,
        data: {
          'type': AppConstants.departmentHeadNotification,
          'timestamp': DateTime.now().millisecondsSinceEpoch.toString(),
        },
      );
    } catch (e) {
      logDebug('Could not tell $userId about the department head change: $e');
    }
  }

  // Refresh employee list
  Future<void> refreshEmployees() async {
    // Independent of each other, so they load together
    await Future.wait([fetchAllEmployees(), fetchDepartments()]);
  }

  // --- Department and Role Management ---

  // Fetch all departments
  Future<void> fetchDepartments() async {
    try {
      _setLoading(true);
      _errorMessage = null;

      final snapshot = await _firestore
          .collection(FirestoreCollections.departments)
          .orderBy('name')
          .get();

      _departments = snapshot.docs.map((doc) {
        final data = doc.data();
        data['id'] = doc.id;

        // Handle Firestore Timestamp to DateTime
        if (data['createdAt'] is Timestamp) {
          data['createdAt'] = (data['createdAt'] as Timestamp)
              .toDate()
              .toIso8601String();
        }

        return DepartmentModel.fromJson(data);
      }).toList();

      notifyListeners();
    } catch (e) {
      _errorMessage = 'Failed to fetch departments: $e';
      logDebug('Error fetching departments: $e');
    } finally {
      _setLoading(false);
    }
  }

  // Add new department(s)
  Future<bool> addDepartments(String names) async {
    try {
      _setLoading(true);
      final departmentNames = names
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();

      if (departmentNames.isEmpty) return false;

      final batch = _firestore.batch();
      for (final name in departmentNames) {
        final docRef = _firestore
            .collection(FirestoreCollections.departments)
            .doc();
        final department = DepartmentModel(
          id: docRef.id,
          name: name,
          roles: [],
          createdAt: DateTime.now(),
        );
        batch.set(docRef, {
          ...department.toJson(),
          'createdAt': FieldValue.serverTimestamp(),
        });
      }

      await batch.commit();
      await fetchDepartments();
      return true;
    } catch (e) {
      _errorMessage = 'Failed to add department(s): $e';
      logDebug('Error adding departments: $e');
      return false;
    } finally {
      _setLoading(false);
    }
  }

  // Add role(s) to a department
  Future<bool> addRolesToDepartment(
    String departmentId,
    String roleNames,
  ) async {
    try {
      _setLoading(true);
      final roles = roleNames
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();

      if (roles.isEmpty) return false;

      await _firestore
          .collection(FirestoreCollections.departments)
          .doc(departmentId)
          .update({'roles': FieldValue.arrayUnion(roles)});

      await fetchDepartments();
      return true;
    } catch (e) {
      _errorMessage = 'Failed to add role(s): $e';
      logDebug('Error adding roles: $e');
      return false;
    } finally {
      _setLoading(false);
    }
  }

  // Remove a role from a department
  Future<bool> removeRoleFromDepartment(
    String departmentId,
    String roleName,
  ) async {
    try {
      _setLoading(true);

      await _firestore
          .collection(FirestoreCollections.departments)
          .doc(departmentId)
          .update({
            'roles': FieldValue.arrayRemove([roleName]),
          });

      await fetchDepartments();
      return true;
    } catch (e) {
      _errorMessage = 'Failed to remove role: $e';
      logDebug('Error removing role: $e');
      return false;
    } finally {
      _setLoading(false);
    }
  }

  // Delete a department
  Future<bool> deleteDepartment(String departmentId) async {
    try {
      _setLoading(true);

      await _firestore
          .collection(FirestoreCollections.departments)
          .doc(departmentId)
          .delete();

      await fetchDepartments();
      return true;
    } catch (e) {
      _errorMessage = 'Failed to delete department: $e';
      logDebug('Error deleting department: $e');
      return false;
    } finally {
      _setLoading(false);
    }
  }

  // Update department name
  Future<bool> updateDepartmentName(String departmentId, String newName) async {
    try {
      _setLoading(true);

      await _firestore
          .collection(FirestoreCollections.departments)
          .doc(departmentId)
          .update({'name': newName});

      await fetchDepartments();
      return true;
    } catch (e) {
      _errorMessage = 'Failed to update department: $e';
      logDebug('Error updating department: $e');
      return false;
    } finally {
      _setLoading(false);
    }
  }

  // Update role name in a department
  Future<bool> updateRoleName(
    String departmentId,
    String oldRoleName,
    String newRoleName,
  ) async {
    try {
      _setLoading(true);

      // Get the department's current roles
      final dept = _departments.firstWhere(
        (d) => d.id == departmentId,
        orElse: () => DepartmentModel(id: '', name: '', roles: []),
      );

      if (dept.id.isEmpty) return false;

      // Create updated roles list
      final updatedRoles = dept.roles.map((role) {
        return role == oldRoleName ? newRoleName : role;
      }).toList();

      await _firestore
          .collection(FirestoreCollections.departments)
          .doc(departmentId)
          .update({'roles': updatedRoles});

      await fetchDepartments();
      return true;
    } catch (e) {
      _errorMessage = 'Failed to update role: $e';
      logDebug('Error updating role: $e');
      return false;
    } finally {
      _setLoading(false);
    }
  }

  // Private helper methods
  void _setLoading(bool loading) {
    _isLoading = loading;
    notifyListeners();
  }

  // Clear error message
  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  // Convert Firebase errors to user-friendly messages
  String _getUserFriendlyErrorMessage(dynamic error) {
    String errorString = error.toString().toLowerCase();

    if (errorString.contains('failed-precondition') ||
        errorString.contains('index')) {
      return 'Unable to load employees. Please try again later.';
    } else if (errorString.contains('permission-denied')) {
      return 'You don\'t have permission to access employee data.';
    } else if (errorString.contains('network')) {
      return 'Network error. Please check your internet connection.';
    } else if (errorString.contains('unavailable')) {
      return 'Service temporarily unavailable. Please try again.';
    } else if (errorString.contains('timeout')) {
      return 'Request timed out. Please try again.';
    } else if (errorString.contains('not-found')) {
      return 'Employee data not found.';
    } else if (errorString.contains('already-exists')) {
      return 'Employee ID already exists. Please use a different ID.';
    } else {
      return 'Something went wrong. Please try again.';
    }
  }

  // Get employees count by status
  int get totalEmployees => _employees.length;
  int get onboardedEmployees =>
      _employees.where((emp) => emp.isOnboarded).length;
  int get pendingEmployees =>
      _employees.where((emp) => !emp.isOnboarded).length;
  // Assuming separated employees have a field 'isSeparated' or similar
  // For now, we'll return 0 - you can add this field later
  int get separatedEmployees => 0;

  @override
  void dispose() {
    _employees.clear();
    _filteredEmployees.clear();
    super.dispose();
  }
}
