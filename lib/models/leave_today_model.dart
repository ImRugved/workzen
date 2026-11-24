import 'package:cloud_firestore/cloud_firestore.dart';

/// One approved leave as the "on leave today" card needs it
/// (organization_details/leave_calendar/items/{requestId}): who, which days and
/// full or half day. No reason and no leave type, so it is fine for everyone to
/// read.
class LeaveTodayModel {
  final String requestId;
  final String userId;
  final String userName;

  /// First and last day of the leave, date only.
  final DateTime fromDate;
  final DateTime toDate;

  /// "Full Day", "First Half" or "Second Half".
  final String shift;

  const LeaveTodayModel({
    required this.requestId,
    required this.userId,
    required this.userName,
    required this.fromDate,
    required this.toDate,
    this.shift = 'Full Day',
  });

  bool get isHalfDay => shift == 'First Half' || shift == 'Second Half';

  /// True when [day] is inside the leave.
  bool coversDay(DateTime day) {
    final d = DateTime(day.year, day.month, day.day);
    return !d.isBefore(fromDate) && !d.isAfter(toDate);
  }

  static DateTime? _day(dynamic v) {
    if (v is! Timestamp) return null;
    final d = v.toDate();
    return DateTime(d.year, d.month, d.day);
  }

  /// Null when the document is incomplete.
  static LeaveTodayModel? tryFromJson(Map<String, dynamic> json) {
    final from = _day(json['fromDate']);
    final to = _day(json['toDate']);
    if (from == null || to == null) return null;
    return LeaveTodayModel(
      requestId: (json['requestId'] ?? '').toString(),
      userId: (json['userId'] ?? '').toString(),
      userName: (json['userName'] ?? '').toString(),
      fromDate: from,
      toDate: to,
      shift: (json['shift'] ?? 'Full Day').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
    'requestId': requestId,
    'userId': userId,
    'userName': userName,
    'fromDate': Timestamp.fromDate(fromDate),
    'toDate': Timestamp.fromDate(toDate),
    'shift': shift,
  };
}
