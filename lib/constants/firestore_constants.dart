// =============================================================================
// FIRESTORE STRUCTURE: single source of truth
//
// Every collection, subcollection and fixed document name used in code comes
// from this file. Never type a Firestore path string in a provider, service or
// screen. This file also records what each document looks like when saved.
//
// KEEP IN SYNC: whenever code adds, renames or removes a collection, document
// or field, update this file in the same change (the tree and the JSON below),
// then firestore.rules and firestore.indexes.json if access or queries changed.
// See CLAUDE.md.
// =============================================================================
//
// TREE
//
// users/{uid}
//   ├─ requests/{requestId}            leave / WFH / break requests
//   ├─ leaves/annual_{year}            yearly leave allocation and balances
//   ├─ leaves/comp_off                 comp off credit (earned / used / balance), not reset yearly
//   ├─ security/settings               app-unlock PIN, biometric flag, registered device
//   ├─ attendance_summary/{yyyy-MM}    one document per month: day lists, counts, per-day detail
//   └─ achievements/{id}               recognitions the employee earned (employee of the month ...)
// attendance/{attendanceId}            one punch record per user per day, with its breaks
// departments/{departmentId}           departments and their roles
// organization_details                 org-wide settings, readable by every signed-in user
//   ├─ leave_config                    default PL / SL / CL allocation
//   ├─ office_hours                    start / end time and late / half-day rules
//   ├─ office_location                 where the office is; punches are checked against it
//   ├─ holidays/items/{holidayId}      holiday calendar
//   ├─ announcements/items/{id}        messages (with an optional picture) from the admin to everyone
//   ├─ newsletter/items/{id}           company news: visits, milestones, achievements, updates
//   ├─ employee_of_month/items/{yyyy-MM}   the employee chosen for a month, one per month
//   ├─ company_rules                   the company rules, as a list
//   ├─ birthdays/items/{uid}           month and day of each employee's birthday (no year),
//   │                                  written by the employee when they save their date of birth
//   └─ anniversaries/days/{yyyy-MM-dd} who completes a work anniversary that day (AnniversaryService);
//                                      created once a day by the first phone that opens the app
// notifications                       reserved, not used yet
//
// organization_details/anniversaries/days/{yyyy-MM-dd}          (AnniversaryService)
// { "day": "2026-11-26",
//   "people": [ { "userId": "uid", "name": "Rugved", "years": 1, "date": Timestamp } ],  // today
//   "past":   [ { "userId": "uid", "name": "Sonal", "years": 2, "date": Timestamp } ],   // latest first, max 50
//   "createdAt": Timestamp }
//   people is empty when nobody has an anniversary (the document still exists, so the users are
//   read only once a day). past lists everyone with a joining date who completed a year earlier,
//   with the day of their latest anniversary. Any signed-in user may create it, never change it. When people is not
//   empty, the phone that created it also sends everyone a push (type WORK_ANNIVERSARY).
//
// attendance/{id} can also be written by an admin, or a sub admin with view_attendance:
// Admin settings > Add Missed Attendance (AddAttendanceProvider) saves a "present" record with
// the punch in / out times entered, no location and no notification, then rebuilds the month
// in users/{uid}/attendance_summary. An existing day is replaced only after a confirmation.
//
// Deleting an employee (Employee Management > Delete, EmployeeManagementProvider.deleteEmployee)
// removes users/{uid} with every subcollection above, the attendance records whose userId is
// the uid, the leave_calendar entries of the uid, birthdays/items/{uid}, the profile picture
// in Supabase and the Firebase Authentication account (Identity Toolkit API with the service
// account). An admin deletes anyone but themselves; a sub admin with manage_employees only a
// plain employee. The employee of the month history is kept.
//
// =============================================================================
// DOCUMENT SHAPES (JSON as saved)
//
// users/{uid}                                   (UserModel, EmployeeManagementProvider.addEmployee)
// {
//   "id": "uid", "userId": "uid",
//   "name": "Rugved", "email": "a@b.com", "mobileNumber": "9876543210",
//   "fcmToken": "device push token or ''",
//   "unreadNotifications": 0,                    // badge number on the app icon: +1 per push sent to
//                                                // this user, back to 0 when they open the app
//   "isAdmin": false,
//   "isSubAdmin": false,
//   "isManager": false,                          // true for the admin / sub admin chosen as the reporting
//                                                // manager: every dashboard shows their name. Only an admin
//                                                // writes it (Employee Details, or Admin profile > Reporting manager)
//   "subAdminPermissions": ["add_employee", "office_hours"],   // see Permissions; only an admin writes it
//   "isFirstLogin": false,                       // false until first login registers the device
//   "profileImageUrl": "https://... or null",
//   "employeeId": "002", "department": "HR", "role": "employee",
//   "jobRole": "Recruiter",                      // position picked from departments/{id}.roles
//                                                // (Mobile Dev, Backend Dev ...)
//                                                // role above is the employment type: "admin",
//                                                // "employee", "intern" or "freelancer"
//                                                // (a sub admin is isSubAdmin: true)
//   "createdAt": Timestamp, "joiningDate": "ISO-8601 string" | Timestamp,
//   "isOnboarded": false,                        // true after leave allocation is created
//   "onboardingDate": Timestamp, "joiningMonth": 2, "joiningYear": 2026,
//   "isPrivilegeLeave": true, "isCasualLeave": true,
//   "isSickLeave": true,                         // leave types enabled at onboarding; a type
//                                                // that is off is not in the apply-leave list
//                                                // (missing means on for sick leave)
//   "totalExperience": "3", "emergencyContactNumber": "98...",
//   "address": "...", "alternateNumber": "...", "bloodGroup": "O+",
//   "dateOfBirth": Timestamp,                    // date only, set by the employee on the profile
//   "gender": "Male" | "Female" | "Other",       // set by the employee; words the birthday greeting
//   "aadharNumber": "...", "panCardNumber": "...",              // admin-only details
//   "isDepartmentHead": false,                   // true for the one person an admin made head of the
//                                                // department; only an admin writes it
//   "departmentHeadName": "B", "departmentHeadEmployeeId": "012", "departmentHeadId": "uid",
//                                                // the head of the person's department, on everyone in
//                                                // it (the head too); removed when there is no head.
//                                                // Only an admin writes these (DepartmentHeadService)
//   // the office is not stored per user: see organization_details/office_location
// }
//
// users/{uid}/requests/{requestId}              (RequestModel)
// {
//   "id": "uuid", "userId": "uid", "userName": "Rugved",
//   // A request an admin adds for leave already taken (Update Employee Leaves) is saved
//   // approved at once with "adminRemark": "Added by HR" and additionalData.addedByHr: true
//   "type": "leave" | "wfh" | "break" | "comp_off" | "attendance_correction",
//   "reason": "...", "status": "pending" | "approved" | "rejected",
//   "appliedOn": Timestamp,
//   "fromDate": Timestamp, "toDate": Timestamp,  // leave and wfh
//   "date": Timestamp,                           // break; for comp_off the day worked
//   "shift": "Full Day" | "Half Day" | "First Half" | "Second Half",
//   "adminRemark": "...",
//   "additionalData": { "leaveType": "pl" | "sl" | "cl" | "ul" | "co" }   // type leave ("co" = taken from comp off;
//                                               // "ul" = unpaid leave: no allocation or balance. Approving or
//                                               // adding it only adds its days to unpaidLeaves.used in
//                                               // leaves/annual_{year}; PL, SL, CL and comp off never change)
//   // type comp_off: "additionalData": { "days": 1 | 0.5,
//   //   "fromTime": "10:00", "toTime": "14:00" }   (fromTime/toTime only for a half day).
//   //   "date" is the day worked (a holiday or weekly off). Approving it adds "days" to the
//   //   earned and the balance of leaves/comp_off; the employee then takes it as leave
//   //   (leaveType "co") on any date. Older requests that also hold "compOffDate" (the day
//   //   off asked for in return) earn and use "days" at once, balance unchanged, and the
//   //   calendar shows "Comp off" on compOffDate.
// }
// Every request also carries "department": the employee's department when they filed it (the
//   rules check it is theirs). The head of that department finds the requests of the department
//   by it, reads them and decides them like an admin (a plain employee's only: never an admin's,
//   a sub admin's or their own). Whoever decides first (admin, sub admin or head) sets the status,
//   so the request is no longer waiting for the others. It follows the person when a waiting
//   request's owner moves department.
// type attendance_correction: "date" is the day to fix, "reason" why it was missed and
//   "additionalData": { "punchIn": "10:05", "punchOut": "19:00" } the real times. Approving it
//   writes attendance/{id} for that day (present, these times, existing breaks and location kept),
//   rebuilds the month summary and tells the employee; rejecting changes nothing else.
// An employee creates it as "pending" and cannot change status; only an admin or a
// sub admin with the leave_requests permission decides it (see firestore.rules).
//
// users/{uid}/leaves/annual_{year}              (OnboardingProvider, RequestProvider)
// {
//   "year": 2026, "joiningMonth": 2,
//   "privilegeLeaves": { "allocated": 12, "carryForward": 0, "used": 0, "balance": 12 },
//   "sickLeaves":      { "allocated": 9,  "used": 0, "balance": 9 },
//   "casualLeaves":    { "allocated": 7,  "used": 0, "balance": 7 },
//   "unpaidLeaves":    { "used": 0 },            // unpaid days taken; no allocation or balance, and
//                                               // not part of the totals below
//   "totalAllocated": 28, "totalUsed": 0, "totalBalance": 28,
//   "createdAt": Timestamp, "updatedAt": Timestamp
// }
//
// users/{uid}/leaves/comp_off                   (RequestProvider; written only on approval)
// { "earned": 3.5, "used": 1, "balance": 2.5, "lastResetYear": 2027, "updatedAt": Timestamp }
//   earned += days when a comp_off request is approved;
//   used += days and balance -= days when a leave with leaveType "co" is approved;
//   balance is set to 0 (lastResetYear) when next year's leave is assigned and
//   carryForwardCompOff is off.
//
// Balance shown to the employee when applying (not stored): the "balance" of the
// leave type minus the days of that type held by the user's pending requests.
// Applying lowers it at once, approval keeps it lowered (the balance is deducted),
// rejecting or withdrawing gives it back (the pending request disappears).
//
// users/{uid}/security/settings                 (AuthSecurityService, AuthProvider)
// {
//   "appUnlockPinHash": "base64 hash", "appUnlockPinSalt": "base64",   // the PIN itself is never stored
//   "hasAppUnlockPin": true,                     // an older "appUnlockPin": "123456" is replaced by the hash
//                                                // the next time the PIN is used
//   "biometricEnabled": false,
//   "deviceInfo": {                              // set on first login
//     "deviceId": "0f17...", "platform": "android",
//     "manufacturer": "samsung", "model": "SM-A546E", "osVersion": "14",
//     "registeredAt": Timestamp
//   },
//   "updatedAt": Timestamp
// }
//
// users/{uid}/attendance_summary/{yyyy-MM}      (MonthlyAttendanceSummary)
// {
//   "year": 2026, "month": 10,
//   "presentDays": [1, 2, 5], "absentDays": [6], "leaveDays": [], "compOffDays": [],
//   "halfDays": [], "lateDays": [3], "wfhDays": [], "holidayDays": [2], "weekendDays": [4, 5],
//   "counts": { "present": 3, "absent": 1, "leave": 0, "compOff": 0, "halfDay": 0, "late": 1, "wfh": 0, "holiday": 1, "weekend": 2 },
//   "days": {
//     "3": { "status": "late", "label": "Late", "punchIn": Timestamp, "punchOut": Timestamp, "punchStatus": "late",
//            "breakMinutes": 25,                // total break time of the day, taken off the hours worked
//            "extraMinutes": 60,                // worked past the office end time (punch out - end time)
//            "leaveType": "pl" | "sl" | "cl" | "ul" | "co" | null }   // which leave a leave / comp off / half day is
//   "version": 2,                              // layout of "days"; a summary with another version is rebuilt
//   },
//   "builtOn": "2026-10-16",                     // day it was last rebuilt, used to know if it is stale
//   "updatedAt": Timestamp
// }
//
// attendance/{attendanceId}                     (AttendanceModel)
// {
//   "id": "uuid", "userId": "uid", "userName": "Rugved",
//   "date": Timestamp (midnight),
//   "punchInTime": Timestamp | null, "punchOutTime": Timestamp | null,
//   "status": "pending" | "present" | "absent" | "half-day" | "on-leave",
//   // an employee can only write "pending" (punch in) or "present" (punch out);
//   // "absent" is written by an admin
//   "leaveId": null,
//   "location": { "lat": 18.56, "lng": 73.76 },
//   "halfDayLeave": "First Half" | "Second Half" | null,   // set at punch in when the day is a half day leave
//   "breaks": [                                // tea / lunch breaks of the day, in order
//     { "start": Timestamp, "end": Timestamp | null }   // end is null while the break is on
//   ]
// }
//
// departments/{departmentId}                    (DepartmentModel)
// { "id": "...", "name": "HR", "roles": ["Manager", "Recruiter"], "createdAt": Timestamp,
//   "headId": "uid", "headName": "B", "headEmployeeId": "012" }   // the head, once an admin chose one
//   Making someone head (Employee Details > Work Information) writes these and copies the head's
//   name and id onto every user of the department (see users/{uid} above).
//
// organization_details/office_location          (OfficeLocationModel, OrganizationProvider)
// {
//   "name": "Head Office", "address": "optional text",
//   "latitude": 12.9715987, "longitude": 77.5945627,
//   "radiusMeters": 20,               // punch in / out and breaks must be within this distance
//   "updatedAt": Timestamp
// }
//
// organization_details/leave_config             (OrganizationProvider)
// {
//   "privilegeLeaves": 12, "sickLeaves": 10, "casualLeaves": 8,
//   "carryForwardPL": false,          // true: unused PL moves to next year; false: resets to 0
//   "carryForwardCompOff": false,     // true: comp off credit is kept; false: reset to 0
//   "updatedAt": Timestamp            // SL and CL always reset when next year's leave is assigned
// }
//
// organization_details/office_hours             (OfficeHoursModel, OrganizationProvider)
// {
//   "startTime": "10:00", "endTime": "19:00",
//   "lateAfterMinutes": 25 | null,               // punch in later than this is "late"
//   "halfDayAfterMinutes": 40 | null,            // later than this is a half day
//   "updatedAt": Timestamp
// }
//
// organization_details/holidays/items/{holidayId}   (HolidayModel)
// { "id": "uuid", "name": "Independence Day", "date": Timestamp (midnight),
//   "description": "optional", "createdAt": Timestamp }
//
// organization_details/announcements/items/{id}     (AnnouncementModel, CompanyInfoProvider)
// { "id": "uuid", "title": "Office closed on Friday", "message": "text",
//   "imageUrl": "https://... (Supabase announcements bucket)" | null,
//   "postedBy": "Admin name", "createdAt": Timestamp,
//   "endsAt": Timestamp | null,                // after this it is expired (shown as inactive)
//   "isActive": true,                           // the admin can switch it off by hand; nothing is
//                                               // deleted. Employees see it only while isActive
//                                               // and now < endsAt. Newest 20 are read.
//   "createdById": "uid" }                      // who posted it: their own post is not news to them
//
// users/{uid}/achievements/{id}                     (AchievementModel)
// { "id": "employee_of_month_2026-10", "type": "employee_of_month",
//   "month": "2026-10", "title": "Employee of the Month", "note": "why" | null,
//   "awardedAt": Timestamp }                    // written with organization_details/employee_of_month,
//                                               // so the employee's own screens can show it
//
// organization_details/employee_of_month/items/{yyyy-MM}   (EmployeeOfMonthModel)
// { "month": "2026-10",                        // also the document id: one employee per month
//   "userId": "uid", "name": "Rugved", "department": "Engineering" | null,
//   "jobRole": "Mobile Dev" | null, "profileImageUrl": "https://..." | null,
//   "note": "Why they were chosen" | null, "updatedAt": Timestamp,
//   "isActive": true,                           // the admin can switch it off by hand; nothing is
//                                               // deleted. Shown to everyone only while isActive and
//                                               // it is that month; afterwards it is history.
//                                               // Newest 12 months are read.
//   "createdById": "uid" }                      // who chose them: not news to that person
//
// organization_details/newsletter/items/{id}        (NewsletterModel, CompanyInfoProvider)
// { "id": "uuid", "title": "Client visit from Acme",
//   "body": "[{\"insert\":\"...\"}]",           // the formatted text (Quill Delta) as a JSON string
//   "imageUrl": "https://... (Supabase announcements bucket)" | null,
//   "eventDate": Timestamp | null,              // when the visit / milestone happened
//   "postedBy": "Admin name", "createdById": "uid", "createdAt": Timestamp,
//   "isActive": true }                          // the admin can hide it by hand; nothing is deleted.
//                                               // Newest 30 are read.
//
// organization_details/company_rules                (CompanyRulesModel, CompanyInfoProvider)
// { "content": "[{\"insert\":\"Working hours\",\"attributes\":{\"bold\":true}},{\"insert\":\"\\n\"}]",
//                                              // the formatted text (Quill Delta) as a JSON string,
//                                              // pasted from ChatGPT or typed; '' when cleared
//   "updatedAt": Timestamp }                   // an older version saved "rules": [{title, description}];
//                                              // it is still read, no longer written
//
// organization_details/birthdays/items/{uid}        (BirthdayModel)
// { "userId": "uid", "name": "Rugved", "gender": "Male" | "Female" | "Other" | null,
//   "month": 10, "day": 30,
//   "monthDay": "10-30",                       // queried with == to find today's birthdays
//   "updatedAt": Timestamp }
//
// organization_details/info_sections/items/{sectionId}   (InfoSectionModel, InfoSectionsProvider)
// { "id": "uuid", "title": "Office policies", "description": "optional one line or null",
//   "isActive": true,                          // false hides the card from employees (nothing is deleted)
//   "createdById": "adminUid", "createdAt": Timestamp }
//   A card an admin (or a sub admin with company_info) adds to the Info tab of everyone.
// organization_details/info_sections/items/{sectionId}/entries/{entryId}   (InfoEntryModel)
// { "id": "uuid", "title": "Fire drill", "body": "Quill Delta JSON string",
//   "date": Timestamp or null,                 // the date the entry is about
//   "postedBy": "Rugved", "createdById": "adminUid", "isActive": true,
//   "createdAt": Timestamp, "updatedAt": Timestamp }
//   What the card holds: tapping the card shows these, newest date first.
//
// organization_details/leave_calendar/items/{requestId}   (LeaveTodayModel, LeaveCalendarService)
// { "requestId": "id", "userId": "uid", "userName": "Rugved",
//   "fromDate": Timestamp, "toDate": Timestamp,    // first and last day, date only
//   "shift": "Full Day" | "First Half" | "Second Half" }
//   A copy of each APPROVED leave request that has not ended yet, with only what the
//   "on leave today" card shows (no reason, no leave type). It exists because employees can
//   not read each other's requests. Written when leave is approved or added by HR and
//   deleted when the record is deleted or the employee's leave is reset; an admin's
//   dashboard fills in older approved leave once per session.
//
// organization_details/admin_access                 (AdminCodeService; admin only)
// { "codeHash": "base64 PBKDF2-SHA256 hash",   // of the admin signup code; the code itself is never stored
//   "updatedAt": Timestamp, "updatedBy": "adminUid" }
// organization_details/admin_code_salt              (AdminCodeService; any signed-in user reads)
// { "salt": "base64" }                         // the salt the code is hashed with, needed to claim the role
//
// admin_claims/{uid}                                (AdminCodeService; read by that user and admins)
// { "codeHash": "hash of the code typed at signup", "createdAt": Timestamp }
//   Created at signup when an admin code was typed. The rules accept it only when codeHash
//   equals admin_access.codeHash, and a user document with isAdmin true can only be created
//   by its owner when this document exists.
// =============================================================================

/// Top-level collections.
class FirestoreCollections {
  FirestoreCollections._();

  static const String users = 'users';
  static const String attendance = 'attendance';
  static const String departments = 'departments';
  static const String organizationDetails = 'organization_details';
  static const String notifications = 'notifications';
  static const String adminClaims = 'admin_claims';
}

/// Subcollection names (nested under a document of a parent collection).
class FirestoreSubCollections {
  FirestoreSubCollections._();

  // users/{uid}/...
  static const String requests = 'requests';
  static const String leaves = 'leaves';
  static const String security = 'security';
  static const String attendanceSummary = 'attendance_summary';
  static const String achievements = 'achievements';

  // organization_details/info_sections/items/{sectionId}/...
  static const String infoSectionItems = 'items';
  static const String infoEntries = 'entries';

  // organization_details/leave_calendar/...
  static const String leaveCalendarItems = 'items';

  // organization_details/holidays/...
  static const String holidayItems = 'items';

  // organization_details/birthdays/...
  static const String birthdayItems = 'items';

  // organization_details/anniversaries/...
  static const String anniversaryDays = 'days';

  // organization_details/announcements/...
  static const String announcementItems = 'items';

  // organization_details/employee_of_month/...
  static const String employeeOfMonthItems = 'items';

  // organization_details/newsletter/...
  static const String newsletterItems = 'items';
}

/// Field names used in code on users/{uid}, users/{uid}/security/settings and
/// attendance/{id}.
class FirestoreFields {
  FirestoreFields._();

  /// attendance/{id}: the employee the record belongs to.
  static const String userId = 'userId';

  /// users/{uid}: the department the person is in (the department's name).
  static const String department = 'department';

  /// users/{uid}: true for the person made head of their department.
  static const String isDepartmentHead = 'isDepartmentHead';

  /// users/{uid}: name, employee id and user id of the head of the person's
  /// department, copied onto everyone in it (the head included).
  static const String departmentHeadName = 'departmentHeadName';
  static const String departmentHeadEmployeeId = 'departmentHeadEmployeeId';
  static const String departmentHeadId = 'departmentHeadId';

  /// departments/{id}: the head of that department (user id, name, employee id).
  static const String headId = 'headId';
  static const String headName = 'headName';
  static const String headEmployeeId = 'headEmployeeId';

  /// users/{uid}: push token of the user's phone.
  static const String fcmToken = 'fcmToken';

  /// users/{uid}: how many notifications arrived since the user last opened the
  /// app. It is the number on the app icon. Whoever sends a notification adds 1;
  /// the user's own phone sets it back to 0 when the app is opened.
  static const String unreadNotifications = 'unreadNotifications';

  /// false until the user's first login registers their device, then true.
  static const String isFirstLogin = 'isFirstLogin';

  /// Lives in users/{uid}/security/settings next to the PIN and biometric flag.
  /// Map: deviceId, platform, manufacturer, model, osVersion, registeredAt.
  static const String deviceInfo = 'deviceInfo';
  static const String deviceId = 'deviceId';
}

/// Fixed document ids.
class FirestoreDocs {
  FirestoreDocs._();

  // users/{uid}/security/...
  static const String securitySettings = 'settings';

  // organization_details/...
  static const String leaveConfig = 'leave_config';
  static const String officeHours = 'office_hours';
  static const String officeLocation = 'office_location';
  static const String holidays = 'holidays';
  static const String birthdays = 'birthdays';
  static const String anniversaries = 'anniversaries';
  static const String announcements = 'announcements';
  static const String employeeOfMonth = 'employee_of_month';
  static const String companyRules = 'company_rules';
  static const String newsletter = 'newsletter';
  static const String leaveCalendar = 'leave_calendar';
  static const String infoSections = 'info_sections';
  static const String adminAccess = 'admin_access';
  static const String adminCodeSalt = 'admin_code_salt';

  /// users/{uid}/leaves/annual_{year}
  static String annualLeave(int year) => 'annual_$year';

  /// users/{uid}/leaves/comp_off : comp off credit, not reset each year
  static const String compOffBalance = 'comp_off';

  /// users/{uid}/attendance_summary/{yyyy-MM}
  static String monthKey(DateTime month) =>
      '${month.year}-${month.month.toString().padLeft(2, '0')}';
}
