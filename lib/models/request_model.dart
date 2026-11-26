import '../app_constants.dart';

class RequestModel {
  final String id;
  final String userId;
  final String userName;
  final String type; // leave, wfh, break
  final DateTime? fromDate; // For leave and wfh requests
  final DateTime? toDate; // For leave and wfh requests
  final DateTime? date; // For single-day requests or break requests
  final String? shift; // For leave requests
  final String reason;
  final String status;
  final String? adminRemark;
  final DateTime appliedOn;
  final Map<String, dynamic>? additionalData; // For future extensibility

  RequestModel({
    required this.id,
    required this.userId,
    required this.userName,
    required this.type,
    this.fromDate,
    this.toDate,
    this.date,
    this.shift,
    required this.reason,
    required this.status,
    this.adminRemark,
    required this.appliedOn,
    this.additionalData,
  });

  // Factory constructor for leave requests
  factory RequestModel.leave({
    required String id,
    required String userId,
    required String userName,
    required DateTime fromDate,
    required DateTime toDate,
    required String shift,
    required String reason,
    String status = AppConstants.statusPending,
    String? adminRemark,
    required DateTime appliedOn,
    Map<String, dynamic>? additionalData,
  }) {
    return RequestModel(
      id: id,
      userId: userId,
      userName: userName,
      type: AppConstants.requestTypeLeave,
      fromDate: fromDate,
      toDate: toDate,
      shift: shift,
      reason: reason,
      status: status,
      adminRemark: adminRemark,
      appliedOn: appliedOn,
      additionalData: additionalData,
    );
  }

  // Factory constructor for WFH requests
  factory RequestModel.wfh({
    required String id,
    required String userId,
    required String userName,
    required DateTime fromDate,
    required DateTime toDate,
    required String reason,
    String status = AppConstants.statusPending,
    String? adminRemark,
    required DateTime appliedOn,
  }) {
    return RequestModel(
      id: id,
      userId: userId,
      userName: userName,
      type: AppConstants.requestTypeWFH,
      fromDate: fromDate,
      toDate: toDate,
      reason: reason,
      status: status,
      adminRemark: adminRemark,
      appliedOn: appliedOn,
    );
  }

  // Factory constructor for comp off requests (credit for a day worked).
  // [date] is the day worked; additionalData holds days (1 or 0.5) and, for a
  // half day, the fromTime / toTime that were worked ("HH:mm").
  factory RequestModel.compOff({
    required String id,
    required String userId,
    required String userName,
    required DateTime date,
    required String shift,
    required String reason,
    String status = AppConstants.statusPending,
    String? adminRemark,
    required DateTime appliedOn,
    required Map<String, dynamic> additionalData,
  }) {
    return RequestModel(
      id: id,
      userId: userId,
      userName: userName,
      type: AppConstants.requestTypeCompOff,
      date: date,
      shift: shift,
      reason: reason,
      status: status,
      adminRemark: adminRemark,
      appliedOn: appliedOn,
      additionalData: additionalData,
    );
  }

  // Factory constructor for break requests
  factory RequestModel.breakRequest({
    required String id,
    required String userId,
    required String userName,
    required DateTime date,
    required String reason,
    String status = AppConstants.statusPending,
    String? adminRemark,
    required DateTime appliedOn,
    Map<String, dynamic>? additionalData,
  }) {
    return RequestModel(
      id: id,
      userId: userId,
      userName: userName,
      type: AppConstants.requestTypeBreak,
      date: date,
      reason: reason,
      status: status,
      adminRemark: adminRemark,
      appliedOn: appliedOn,
      additionalData: additionalData,
    );
  }

  // Factory constructor for attendance correction requests. [date] is the day
  // to fix; [punchIn] and [punchOut] are the real times ("HH:mm"), at least one
  // of them.
  factory RequestModel.attendanceCorrection({
    required String id,
    required String userId,
    required String userName,
    required DateTime date,
    String? punchIn,
    String? punchOut,
    required String reason,
    String status = AppConstants.statusPending,
    String? adminRemark,
    required DateTime appliedOn,
  }) {
    return RequestModel(
      id: id,
      userId: userId,
      userName: userName,
      type: AppConstants.requestTypeAttendanceCorrection,
      date: date,
      reason: reason,
      status: status,
      adminRemark: adminRemark,
      appliedOn: appliedOn,
      // Only the time(s) the employee gave; the other one stays as it is
      additionalData: {
        if (punchIn != null) 'punchIn': punchIn,
        if (punchOut != null) 'punchOut': punchOut,
      },
    );
  }

  factory RequestModel.fromJson(Map<String, dynamic> json) {
    return RequestModel(
      id: json['id'] ?? '',
      userId: json['userId'] ?? '',
      userName: json['userName'] ?? '',
      type: json['type'] ?? AppConstants.requestTypeLeave,
      fromDate: json['fromDate']?.toDate(),
      toDate: json['toDate']?.toDate(),
      date: json['date']?.toDate(),
      shift: json['shift'],
      reason: json['reason'] ?? '',
      status: json['status'] ?? AppConstants.statusPending,
      adminRemark: json['adminRemark'],
      appliedOn: json['appliedOn']?.toDate() ?? DateTime.now(),
      additionalData: json['additionalData'] as Map<String, dynamic>?,
    );
  }

  Map<String, dynamic> toJson() {
    final Map<String, dynamic> data = {
      'id': id,
      'userId': userId,
      'userName': userName,
      'type': type,
      'reason': reason,
      'status': status,
      'appliedOn': appliedOn,
    };

    // Add optional fields only if they exist
    if (fromDate != null) data['fromDate'] = fromDate;
    if (toDate != null) data['toDate'] = toDate;
    if (date != null) data['date'] = date;
    if (shift != null) data['shift'] = shift;
    if (adminRemark != null) data['adminRemark'] = adminRemark;
    if (additionalData != null) data['additionalData'] = additionalData;

    return data;
  }

  // Helper methods
  bool get isLeaveRequest => type == AppConstants.requestTypeLeave;
  bool get isWFHRequest => type == AppConstants.requestTypeWFH;
  bool get isBreakRequest => type == AppConstants.requestTypeBreak;
  bool get isCompOffRequest => type == AppConstants.requestTypeCompOff;
  bool get isAttendanceCorrection =>
      type == AppConstants.requestTypeAttendanceCorrection;

  /// The punch in / out times ("HH:mm") an attendance correction asks for.
  String? get correctionPunchIn => additionalData?['punchIn']?.toString();
  String? get correctionPunchOut => additionalData?['punchOut']?.toString();

  /// [date] with the "HH:mm" [time] on it, or null when it is not a time.
  DateTime? correctionTime(String? time) {
    final day = date;
    final parts = (time ?? '').split(':');
    if (day == null || parts.length != 2) return null;
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null || minute == null) return null;
    return DateTime(day.year, day.month, day.day, hour, minute);
  }

  /// Days of credit a comp off request asks for (1 or 0.5).
  double get compOffDays => ((additionalData?['days'] ?? 1) as num).toDouble();

  /// Days a leave request takes (0.5 for a half day, otherwise the inclusive
  /// number of days); for a comp off request the credit asked.
  double get requestedDays {
    if (isCompOffRequest) return compOffDays;
    final from = fromDate;
    final to = toDate;
    if (from == null || to == null) return 0;
    if ((shift ?? '').toLowerCase().contains('half')) return 0.5;
    return (DateTime(
              to.year,
              to.month,
              to.day,
            ).difference(DateTime(from.year, from.month, from.day)).inDays +
            1)
        .toDouble();
  }

  /// Matches a leave type filter value ('All', 'PL', 'SL', 'CL', 'UL', 'CO'). CO
  /// covers both leave taken from comp off and requests to earn comp off.
  bool matchesLeaveTypeFilter(String filter) {
    if (filter == 'All') return true;
    if (filter == 'CO') return isCompOffRequest || leaveType == 'co';
    if (filter == 'AC') return isAttendanceCorrection;
    return leaveType?.toLowerCase() == filter.toLowerCase();
  }

  /// True for a record HR added for days the employee already took (past
  /// leave), saved approved at once.
  bool get addedByHr => additionalData?['addedByHr'] == true;

  /// Leave type of a leave request ('pl', 'sl', 'cl', 'ul', 'co'), or null.
  String? get leaveType => additionalData?['leaveType'] as String?;

  /// The day the employee wants off in return for the comp off request (date
  /// only), or null for older requests that only asked for credit.
  DateTime? get compOffDate {
    final value = additionalData?['compOffDate'];
    if (value is! String) return null;
    final parsed = DateTime.tryParse(value);
    return parsed == null
        ? null
        : DateTime(parsed.year, parsed.month, parsed.day);
  }

  /// Time worked on a half day comp off request, or null.
  String? get fromTime => additionalData?['fromTime']?.toString();
  String? get toTime => additionalData?['toTime']?.toString();

  bool get isPending => status == AppConstants.statusPending;
  bool get isApproved => status == AppConstants.statusApproved;
  bool get isRejected => status == AppConstants.statusRejected;

  // Get display date based on request type
  String get displayDate {
    if ((isBreakRequest || isCompOffRequest || isAttendanceCorrection) &&
        date != null) {
      return '${date!.day}/${date!.month}/${date!.year}';
    } else if ((isLeaveRequest || isWFHRequest) &&
        fromDate != null &&
        toDate != null) {
      if (fromDate!.day == toDate!.day &&
          fromDate!.month == toDate!.month &&
          fromDate!.year == toDate!.year) {
        return '${fromDate!.day}/${fromDate!.month}/${fromDate!.year}';
      } else {
        return '${fromDate!.day}/${fromDate!.month}/${fromDate!.year} - ${toDate!.day}/${toDate!.month}/${toDate!.year}';
      }
    }
    return 'N/A';
  }

  /// Full name of a leave type code: 'pl' is 'Privilege Leave' and so on.
  static String leaveTypeFullName(String? code) {
    switch ((code ?? '').toLowerCase()) {
      case AppConstants.leaveTypePL:
        return 'Privilege Leave';
      case AppConstants.leaveTypeSL:
        return 'Sick Leave';
      case AppConstants.leaveTypeCL:
        return 'Casual Leave';
      case AppConstants.leaveTypeCO:
        return 'Compensatory Off Leave';
      case AppConstants.leaveTypeUL:
        return 'Unpaid Leave';
      default:
        return 'Leave';
    }
  }

  /// Name of this request in full, for messages: 'Privilege Leave',
  /// 'Compensatory Off' (credit request), 'Work From Home'.
  String get fullTypeName {
    if (isLeaveRequest) return leaveTypeFullName(leaveType);
    if (isCompOffRequest) return 'Compensatory Off';
    return typeDisplayName;
  }

  // Get request type display name
  String get typeDisplayName {
    switch (type) {
      case AppConstants.requestTypeLeave:
        return 'Leave';
      case AppConstants.requestTypeWFH:
        return 'Work From Home';
      case AppConstants.requestTypeBreak:
        return 'Break';
      case AppConstants.requestTypeCompOff:
        return 'Comp Off';
      case AppConstants.requestTypeAttendanceCorrection:
        return 'Attendance Correction';
      default:
        return type.toUpperCase();
    }
  }
}
