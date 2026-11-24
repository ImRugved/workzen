import 'package:cloud_firestore/cloud_firestore.dart';
import '../app_constants.dart';
import '../constants/firestore_constants.dart';
import '../models/leave_today_model.dart';
import '../models/request_model.dart';
import '../utils/logger.dart';

/// Keeps organization_details/leave_calendar/items in step with the approved
/// leave, so every dashboard can say who is on leave today. Everything here is
/// best effort: a failure is logged and never blocks approving or adding
/// leave.
class LeaveCalendarService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _items => _firestore
      .collection(FirestoreCollections.organizationDetails)
      .doc(FirestoreDocs.leaveCalendar)
      .collection(FirestoreSubCollections.leaveCalendarItems);

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  // The copy of an approved leave request, or null when it is not one that
  // still matters (not leave, not approved, or already over)
  static LeaveTodayModel? _entryOf(RequestModel request, {DateTime? today}) {
    if (!request.isLeaveRequest) return null;
    final from = request.fromDate;
    final to = request.toDate;
    if (from == null || to == null) return null;
    if (_day(to).isBefore(today ?? _day(DateTime.now()))) return null;
    return LeaveTodayModel(
      requestId: request.id,
      userId: request.userId,
      userName: request.userName,
      fromDate: _day(from),
      toDate: _day(to),
      shift: request.shift ?? 'Full Day',
    );
  }

  /// Saves the copies of these approved leave requests (those that have not
  /// ended yet). [justApproved] is for a request that is being approved right
  /// now and still says pending in the object in hand.
  Future<void> save(
    Iterable<RequestModel> requests, {
    bool justApproved = false,
  }) async {
    try {
      final entries = [
        for (final r in requests)
          if (justApproved || r.status == AppConstants.statusApproved)
            _entryOf(r),
      ].whereType<LeaveTodayModel>().toList();
      await _write(entries);
    } catch (e) {
      logDebug('Could not update the leave calendar: $e');
    }
  }

  Future<void> _write(List<LeaveTodayModel> entries) async {
    for (var i = 0; i < entries.length; i += 400) {
      final batch = _firestore.batch();
      for (final entry in entries.sublist(
        i,
        i + 400 > entries.length ? entries.length : i + 400,
      )) {
        batch.set(_items.doc(entry.requestId), entry.toJson());
      }
      await batch.commit();
    }
  }

  /// Removes the copies of these requests (deleted, or reset).
  Future<void> remove(Iterable<String> requestIds) async {
    try {
      final ids = requestIds.toList();
      for (var i = 0; i < ids.length; i += 400) {
        final batch = _firestore.batch();
        for (final id in ids.sublist(
          i,
          i + 400 > ids.length ? ids.length : i + 400,
        )) {
          batch.delete(_items.doc(id));
        }
        await batch.commit();
      }
    } catch (e) {
      logDebug('Could not remove from the leave calendar: $e');
    }
  }

  /// Copies the approved leave that has not ended yet and is not there already
  /// (leave approved before this list existed). Done by an admin or a sub admin
  /// who can read all requests; the writes are the same as a normal approval.
  Future<void> backfill() async {
    try {
      final snapshot = await _firestore
          .collectionGroup(FirestoreSubCollections.requests)
          .where('type', isEqualTo: AppConstants.requestTypeLeave)
          .orderBy('appliedOn', descending: true)
          .limit(500)
          .get();
      final today = _day(DateTime.now());
      final entries = [
        for (final doc in snapshot.docs)
          _entryOf(RequestModel.fromJson(doc.data()), today: today),
      ];
      final approved = <LeaveTodayModel>[];
      for (var i = 0; i < snapshot.docs.length; i++) {
        final entry = entries[i];
        if (entry != null &&
            snapshot.docs[i].data()['status'] == AppConstants.statusApproved) {
          approved.add(entry);
        }
      }
      await _write(approved);
      await _removeStale({for (final e in approved) e.requestId}, today);
    } catch (e) {
      logDebug('Could not fill in the leave calendar: $e');
    }
  }

  // Removes entries whose leave no longer exists or is no longer approved, for
  // example a request deleted in the database console instead of the app. Only
  // entries missing from [knownIds] are looked up, one read each.
  Future<void> _removeStale(Set<String> knownIds, DateTime today) async {
    final current = await _items
        .where('toDate', isGreaterThanOrEqualTo: Timestamp.fromDate(today))
        .get();
    final stale = <String>[];
    for (final doc in current.docs) {
      if (knownIds.contains(doc.id)) continue;
      final entry = LeaveTodayModel.tryFromJson(doc.data());
      if (entry == null) {
        stale.add(doc.id);
        continue;
      }
      final request = await _firestore
          .collection(FirestoreCollections.users)
          .doc(entry.userId)
          .collection(FirestoreSubCollections.requests)
          .doc(entry.requestId)
          .get();
      final status = request.data()?['status'];
      if (!request.exists || status != AppConstants.statusApproved) {
        stale.add(doc.id);
      }
    }
    if (stale.isNotEmpty) {
      logDebug('Removing ${stale.length} stale leave calendar entries');
      await remove(stale);
    }
  }
}
