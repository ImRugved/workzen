// Firestore collection / subcollection / document names and the saved shape of
// each document live in constants/firestore_constants.dart, not here.
class AppConstants {

  // Request types
  static const String requestTypeLeave = "leave";
  static const String requestTypeWFH = "wfh";
  static const String requestTypeBreak = "break";

  // Comp off: an employee asks for credit for a day they worked (holiday /
  // weekly off). On approval the credit is added to their comp off balance.
  static const String requestTypeCompOff = "comp_off";

  // Attendance correction: an employee who forgot to punch (or punched late)
  // sends the real punch in / out times with a reason. On approval the day's
  // attendance is written with those times.
  static const String requestTypeAttendanceCorrection = "attendance_correction";

  // Notification types
  static const String leaveRequestNotification = "LEAVE_REQUEST";
  static const String wfhRequestNotification = "WFH_REQUEST";
  static const String breakRequestNotification = "BREAK_REQUEST";
  static const String leaveStatusUpdateNotification = "LEAVE_STATUS_UPDATE";
  static const String requestStatusUpdateNotification = "REQUEST_STATUS_UPDATE";
  static const String punchInNotification = "PUNCH_IN";
  static const String punchOutNotification = "PUNCH_OUT";
  static const String breakStartNotification = "BREAK_START";
  static const String breakEndNotification = "BREAK_END";
  static const String longBreakNotification = "LONG_BREAK";
  static const String announcementNotification = "ANNOUNCEMENT";
  // A new entry in one of the Info cards an admin added
  static const String infoUpdateNotification = "INFO_UPDATE";
  static const String employeeOfMonthNotification = "EMPLOYEE_OF_MONTH";

  /// A break longer than this many minutes is reported to the admins as a
  /// long break when it ends.
  static const int maxBreakMinutes = 30;

  // Request/Leave status
  static const String statusPending = "pending";
  static const String statusApproved = "approved";
  static const String statusRejected = "rejected";

  // Attendance status
  static const String statusPresent = "present";
  static const String statusAbsent = "absent";
  static const String statusHalfDay = "half-day";
  static const String statusOnLeave = "on-leave";

  // User roles
  static const String adminRole = "admin";
  static const String employeeRole = "employee";
  static const String internRole = "intern";
  static const String freelancerRole = "freelancer";

  /// Roles an admin can give when adding / editing someone (a sub admin is an
  /// employee with isSubAdmin on).
  static const List<String> assignableRoles = [
    employeeRole,
    internRole,
    freelancerRole,
  ];

  /// Leave type filter values and how the dropdowns show them.
  static const Map<String, String> leaveFilterLabels = {
    'All': 'All',
    'PL': 'PL (Privilege Leave)',
    'SL': 'SL (Sick Leave)',
    'CL': 'CL (Casual Leave)',
    'UL': 'UL (Unpaid Leave)',
    'CO': 'CO (Compensatory Off)',
    'AC': 'AC (Attendance Correction)',
  };

  /// Gender options on the profile.
  static const String genderMale = 'Male';
  static const String genderFemale = 'Female';
  static const String genderOther = 'Other';
  static const List<String> genders = [genderMale, genderFemale, genderOther];

  static String roleLabel(String? role) {
    switch (role) {
      case adminRole:
        return 'Admin';
      case internRole:
        return 'Intern';
      case freelancerRole:
        return 'Freelancer';
      case employeeRole:
        return 'Employee';
      default:
        return role == null || role.isEmpty ? 'Employee' : role;
    }
  }

  // Leave types
  static const String leaveTypePL = "pl"; // Privilege Leave / Paid Leave
  static const String leaveTypeSL = "sl"; // Sick Leave
  static const String leaveTypeCL = "cl"; // Casual Leave
  static const String leaveTypeCO = "co"; // Comp Off (taken from earned credit)
  // Unpaid Leave: has no allocation or balance. Taking it only adds to the
  // employee's own unpaid days count (unpaidLeaves.used); their PL, SL, CL and
  // comp off numbers never change.
  static const String leaveTypeUL = "ul";

  /// Only addresses of this domain can sign up, log in or reset a password.
  static const String companyEmailDomain = 'humb.io';

  // Entry in the leave type dropdown that opens the "apply comp off" form.
  // It is never saved as a leave type.
  static const String applyCompOffOption = "apply_comp_off";

  // Notification type for a comp off request
  static const String compOffRequestNotification = "COMP_OFF_REQUEST";

  // Notification type for becoming (or stopping being) a department head
  static const String departmentHeadNotification = "DEPARTMENT_HEAD";

  // Notification type for today's work anniversaries (sent to everyone)
  static const String anniversaryNotification = "WORK_ANNIVERSARY";

  // Notification type for an attendance correction request
  static const String attendanceCorrectionNotification =
      "ATTENDANCE_CORRECTION_REQUEST";
}
