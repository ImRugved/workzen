import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../constants/firestore_constants.dart';
import '../models/leave_today_model.dart';
import '../services/leave_calendar_service.dart';
import '../utils/logger.dart';

/// Who is on leave today, for the card under the welcome card of every
/// dashboard. One live query on the leave calendar (approved leave that has
/// not ended yet), started at login and stopped at logout, so an approval
/// reaches every phone by itself.
class OnLeaveTodayProvider with ChangeNotifier {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  // The calendar holds leave that has not ended: a few at a time in practice
  static const int _limit = 200;

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _sub;
  List<LeaveTodayModel> _upcoming = [];
  bool _isStarted = false;
  bool _backfilled = false;

  void start() {
    if (_isStarted) return;
    _isStarted = true;
    final today = DateTime.now();
    final startOfToday = DateTime(today.year, today.month, today.day);

    _sub = _firestore
        .collection(FirestoreCollections.organizationDetails)
        .doc(FirestoreDocs.leaveCalendar)
        .collection(FirestoreSubCollections.leaveCalendarItems)
        .where('toDate', isGreaterThanOrEqualTo: Timestamp.fromDate(startOfToday))
        .limit(_limit)
        .snapshots()
        .listen(
          (snapshot) {
            _upcoming = [
              for (final doc in snapshot.docs)
                ?LeaveTodayModel.tryFromJson(doc.data()),
            ];
            notifyListeners();
          },
          onError: (Object e) {
            logDebug('Leave calendar listener stopped: $e');
          },
        );
  }

  void stop() {
    _sub?.cancel();
    _sub = null;
    _isStarted = false;
    _backfilled = false;
    if (_upcoming.isNotEmpty) {
      _upcoming = [];
      notifyListeners();
    }
  }

  /// Fills in leave approved before the calendar existed, once per session.
  /// For an admin or a sub admin who can read all requests.
  void backfillOnce() {
    if (_backfilled) return;
    _backfilled = true;
    unawaited(LeaveCalendarService().backfill());
  }

  /// The people on leave today (a half day counts), sorted by name, one entry
  /// per person.
  List<LeaveTodayModel> get today {
    final now = DateTime.now();
    final byUser = <String, LeaveTodayModel>{};
    for (final entry in _upcoming) {
      if (!entry.coversDay(now)) continue;
      // A person with two half days shows once; the full day wins
      final existing = byUser[entry.userId];
      if (existing == null || (existing.isHalfDay && !entry.isHalfDay)) {
        byUser[entry.userId] = entry;
      }
    }
    return byUser.values.toList()
      ..sort((a, b) => a.userName.compareTo(b.userName));
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
