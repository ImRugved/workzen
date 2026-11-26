import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../app_constants.dart';
import '../constants/firestore_constants.dart';
import '../models/attendance_model.dart';
import '../models/employee_model.dart';
import '../services/attendance_summary_service.dart';
import '../utils/logger.dart';

/// What happened when an admin tried to save a missed attendance.
enum AddAttendanceStatus { saved, needsConfirm, failed }

/// Screen-local state of "Add Missed Attendance": the employee, the day and the
/// punch in / out times an admin enters for someone who forgot to punch.
/// Scoped to that screen.
class AddAttendanceProvider with ChangeNotifier {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  EmployeeModel? _employee;
  DateTime? _date;
  TimeOfDay? _punchIn;
  TimeOfDay? _punchOut;
  bool _isSaving = false;

  EmployeeModel? get employee => _employee;
  DateTime? get date => _date;
  TimeOfDay? get punchIn => _punchIn;
  TimeOfDay? get punchOut => _punchOut;
  bool get isSaving => _isSaving;

  void setEmployee(EmployeeModel? value) {
    _employee = value;
    notifyListeners();
  }

  void setDate(DateTime value) {
    _date = DateTime(value.year, value.month, value.day);
    notifyListeners();
  }

  void setPunchIn(TimeOfDay value) {
    _punchIn = value;
    notifyListeners();
  }

  void setPunchOut(TimeOfDay value) {
    _punchOut = value;
    notifyListeners();
  }

  /// Clears the times and the day (the employee stays, to add the next day).
  void _clearEntry() {
    _date = null;
    _punchIn = null;
    _punchOut = null;
  }

  DateTime _at(DateTime day, TimeOfDay time) =>
      DateTime(day.year, day.month, day.day, time.hour, time.minute);

  /// Saves the attendance of the chosen employee and day. When that day already
  /// has a punch in, nothing is changed unless [replace] is true (the screen
  /// asks the admin first). Nobody is notified: the record is written to
  /// attendance/{id} and the employee's month summary is rebuilt, so every
  /// attendance screen, calendar and export shows it. Returns the outcome and a
  /// message for the admin.
  Future<(AddAttendanceStatus, String)> save({bool replace = false}) async {
    final employee = _employee;
    final day = _date;
    final inTime = _punchIn;
    final outTime = _punchOut;
    if (employee == null || day == null) {
      return (AddAttendanceStatus.failed, 'Choose the employee and the date');
    }
    if (inTime == null && outTime == null) {
      return (
        AddAttendanceStatus.failed,
        'Give the punch in time, the punch out time, or both',
      );
    }
    // Only the time(s) entered; the other one stays as the day's record has it
    final askedIn = inTime == null ? null : _at(day, inTime);
    final askedOut = outTime == null ? null : _at(day, outTime);
    if (askedIn != null && askedOut != null && !askedOut.isAfter(askedIn)) {
      return (AddAttendanceStatus.failed, 'Punch out must be after punch in');
    }

    _isSaving = true;
    notifyListeners();
    try {
      final collection = _firestore.collection(FirestoreCollections.attendance);
      final existing = await collection
          .where(FirestoreFields.userId, isEqualTo: employee.id)
          .where('date', isGreaterThanOrEqualTo: day)
          .where('date', isLessThan: day.add(const Duration(days: 1)))
          .get();
      final old = existing.docs.isEmpty
          ? null
          : AttendanceModel.fromJson(existing.docs.first.data());

      final punchIn = askedIn ?? old?.punchInTime;
      final punchOut = askedOut ?? old?.punchOutTime;
      if (punchIn == null) {
        _isSaving = false;
        notifyListeners();
        return (
          AddAttendanceStatus.failed,
          '${employee.name} has no punch in on this day. Give the punch in time too.',
        );
      }
      if (punchOut != null && !punchOut.isAfter(punchIn)) {
        _isSaving = false;
        notifyListeners();
        return (
          AddAttendanceStatus.failed,
          'Punch out must be after the punch in '
              '(${DateFormat('hh:mm a').format(punchIn)})',
        );
      }

      // Ask before replacing a time that is already there
      final replacesIn = askedIn != null && old?.punchInTime != null;
      final replacesOut = askedOut != null && old?.punchOutTime != null;
      if ((replacesIn || replacesOut) && !replace) {
        _isSaving = false;
        notifyListeners();
        return (
          AddAttendanceStatus.needsConfirm,
          '${employee.name} already has ${[
            if (replacesIn) 'a punch in',
            if (replacesOut) 'a punch out',
          ].join(' and ')} on this day',
        );
      }

      final id = old?.id.isNotEmpty == true ? old!.id : const Uuid().v4();
      final record = AttendanceModel(
        id: id,
        userId: employee.id,
        userName: employee.name,
        date: day,
        punchInTime: punchIn,
        punchOutTime: punchOut,
        status: AppConstants.statusPresent,
        // A record made by an admin has no phone location
        location: old?.location,
        breaks: old?.breaks ?? const [],
        halfDayLeave: old?.halfDayLeave,
      );
      await collection.doc(id).set(record.toJson());

      // The calendar and the month tables read this summary
      await AttendanceSummaryService().rebuildMonthById(employee.id, day);

      _clearEntry();
      _isSaving = false;
      notifyListeners();
      return (AddAttendanceStatus.saved, 'Attendance added for ${employee.name}');
    } catch (e) {
      logDebug('Error adding attendance: $e');
      _isSaving = false;
      notifyListeners();
      return (AddAttendanceStatus.failed, 'Could not save the attendance');
    }
  }
}
