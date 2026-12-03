import 'package:cloud_firestore/cloud_firestore.dart';
import '../app_constants.dart';
import '../constants/firestore_constants.dart';
import '../utils/logger.dart';

/// The head of a department. One person per department is made head by an
/// admin; the department document and every user of the department then carry
/// the head's name and id, so each employee's own profile shows who the head is.
///
/// Everything is written in batches, so the department and its people never
/// disagree halfway. Only an admin may write these (see firestore.rules).
class DepartmentHeadService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _users =>
      _firestore.collection(FirestoreCollections.users);
  CollectionReference<Map<String, dynamic>> get _departments =>
      _firestore.collection(FirestoreCollections.departments);

  // The department document with this name, or null
  Future<DocumentReference<Map<String, dynamic>>?> _departmentRef(
    String name,
  ) async {
    final found = await _departments
        .where('name', isEqualTo: name)
        .limit(1)
        .get();
    return found.docs.isEmpty ? null : found.docs.first.reference;
  }

  // Runs [writes] in batches of 400 (a batch holds at most 500)
  Future<void> _commit(
    List<void Function(WriteBatch batch)> writes,
  ) async {
    for (var i = 0; i < writes.length; i += 400) {
      final batch = _firestore.batch();
      for (final write in writes.skip(i).take(400)) {
        write(batch);
      }
      await batch.commit();
    }
  }

  /// Makes [headUserId] the head of [department]: the department document
  /// gets their name and ids, and every user of the department gets them too
  /// (the head also gets isDepartmentHead, everyone else loses it). Whoever was
  /// head before stops being it. Returns null on success, or a message.
  Future<String?> setHead({
    required String headUserId,
    required String department,
  }) async {
    try {
      final head = (await _users.doc(headUserId).get()).data();
      if (head == null) return 'The employee was not found';
      final departmentRef = await _departmentRef(department);
      if (departmentRef == null) return 'The department "$department" was not found';

      final name = (head['name'] ?? '').toString();
      final employeeId = (head['employeeId'] ?? '').toString();
      final headFields = {
        FirestoreFields.departmentHeadName: name,
        FirestoreFields.departmentHeadEmployeeId: employeeId,
        FirestoreFields.departmentHeadId: headUserId,
      };

      final members = await _users
          .where(FirestoreFields.department, isEqualTo: department)
          .get();

      final writes = <void Function(WriteBatch)>[
        (b) => b.update(departmentRef, {
          FirestoreFields.headId: headUserId,
          FirestoreFields.headName: name,
          FirestoreFields.headEmployeeId: employeeId,
        }),
        for (final doc in members.docs)
          (b) => b.update(doc.reference, {
            ...headFields,
            FirestoreFields.isDepartmentHead: doc.id == headUserId,
          }),
      ];
      // The head is in the department even if the list above was cached
      if (!members.docs.any((d) => d.id == headUserId)) {
        writes.add(
          (b) => b.update(_users.doc(headUserId), {
            ...headFields,
            FirestoreFields.isDepartmentHead: true,
          }),
        );
      }
      await _commit(writes);
      return null;
    } catch (e) {
      logDebug('Error making a department head: $e');
      return 'Could not make the department head';
    }
  }

  /// Leaves [department] without a head: the department document and every
  /// user of it lose the head's details.
  Future<String?> removeHead({required String department}) async {
    try {
      final departmentRef = await _departmentRef(department);
      final members = await _users
          .where(FirestoreFields.department, isEqualTo: department)
          .get();

      final writes = <void Function(WriteBatch)>[
        if (departmentRef != null)
          (b) => b.update(departmentRef, {
            FirestoreFields.headId: FieldValue.delete(),
            FirestoreFields.headName: FieldValue.delete(),
            FirestoreFields.headEmployeeId: FieldValue.delete(),
          }),
        for (final doc in members.docs)
          (b) => b.update(doc.reference, {
            FirestoreFields.isDepartmentHead: false,
            FirestoreFields.departmentHeadName: FieldValue.delete(),
            FirestoreFields.departmentHeadEmployeeId: FieldValue.delete(),
            FirestoreFields.departmentHeadId: FieldValue.delete(),
          }),
      ];
      await _commit(writes);
      return null;
    } catch (e) {
      logDebug('Error removing a department head: $e');
      return 'Could not remove the department head';
    }
  }

  /// A person moved from [oldDepartment] to [newDepartment]. If they were the
  /// head of the old one, that department is left without a head. They then
  /// carry the head details of the new department (or none).
  Future<void> onDepartmentChanged({
    required String userId,
    required String? oldDepartment,
    required String? newDepartment,
  }) async {
    try {
      if ((oldDepartment ?? '') == (newDepartment ?? '')) return;

      // Head of the old department: it has no head any more
      if (oldDepartment != null && oldDepartment.isNotEmpty) {
        final oldRef = await _departmentRef(oldDepartment);
        final oldHead = (await oldRef?.get())?.data()?[FirestoreFields.headId];
        if (oldHead == userId) await removeHead(department: oldDepartment);
      }

      // The new department's head, copied onto the person (none = cleared)
      Map<String, dynamic> fields = {
        FirestoreFields.isDepartmentHead: false,
        FirestoreFields.departmentHeadName: FieldValue.delete(),
        FirestoreFields.departmentHeadEmployeeId: FieldValue.delete(),
        FirestoreFields.departmentHeadId: FieldValue.delete(),
      };
      if (newDepartment != null && newDepartment.isNotEmpty) {
        final ref = await _departmentRef(newDepartment);
        final data = (await ref?.get())?.data();
        if (data?[FirestoreFields.headId] != null) {
          fields = {
            FirestoreFields.isDepartmentHead: false,
            FirestoreFields.departmentHeadName: data![FirestoreFields.headName],
            FirestoreFields.departmentHeadEmployeeId:
                data[FirestoreFields.headEmployeeId],
            FirestoreFields.departmentHeadId: data[FirestoreFields.headId],
          };
        }
      }
      await _users.doc(userId).update(fields);

      // Requests still waiting follow the person to the new department, so the
      // new head sees them. Best effort: only an admin may change requests.
      try {
        final pending = await _users
            .doc(userId)
            .collection(FirestoreSubCollections.requests)
            .where('status', isEqualTo: AppConstants.statusPending)
            .get();
        if (pending.docs.isNotEmpty) {
          final batch = _firestore.batch();
          for (final doc in pending.docs) {
            batch.update(doc.reference, {
              FirestoreFields.department: (newDepartment ?? '').isEmpty
                  ? FieldValue.delete()
                  : newDepartment,
            });
          }
          await batch.commit();
        }
      } catch (e) {
        logDebug('Could not move the waiting requests to the new department: $e');
      }
    } catch (e) {
      logDebug('Error moving a person between department heads: $e');
    }
  }

  /// The head's own name or employee id changed: copies the new details to the
  /// department and its people. Does nothing when [userId] is not a head.
  Future<void> refreshIfHead(String userId) async {
    try {
      final user = (await _users.doc(userId).get()).data();
      if (user?[FirestoreFields.isDepartmentHead] != true) return;
      final department = user?[FirestoreFields.department]?.toString();
      if (department == null || department.isEmpty) return;
      await setHead(headUserId: userId, department: department);
    } catch (e) {
      logDebug('Error refreshing a department head: $e');
    }
  }
}
