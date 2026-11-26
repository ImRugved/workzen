import '../services/attendance_day_calculator.dart';
import '../utils/leave_month_utils.dart';
import 'monthly_attendance_summary.dart';

/// The totals of a period for the PDF summary: what counts as a paid day and
/// what does not. All counts are in days (a half day is 0.5). Built from the
/// days of one person, so the history PDF and the admin report agree.
class AttendancePaySummary {
  final int present;
  final int late;
  final int wfh;
  final int halfDays;

  /// Paid leave days per type: pl, sl, cl, co (anything but unpaid).
  final Map<String, double> paidLeave;
  final double unpaidLeave;
  final int absent;
  final int holidays;
  final int weeklyOffs;
  final int totalDays;

  /// Days that are neither a holiday nor a weekly off: the days the person is
  /// expected to work (leave and absent days included).
  final int workingDays;
  final Duration worked;

  /// Hours worked above the weekly limit, summed over the weeks of the period.
  /// Without office hours (no weekly limit) it is the time after the office end
  /// time instead.
  final Duration extra;

  /// Hours of a full week (working days × hours of one office day, 5 × 9h =
  /// 45h), or null while no office hours are set.
  final Duration? weeklyLimit;

  const AttendancePaySummary({
    required this.present,
    required this.late,
    required this.wfh,
    required this.halfDays,
    required this.paidLeave,
    required this.unpaidLeave,
    required this.absent,
    required this.holidays,
    required this.weeklyOffs,
    required this.totalDays,
    required this.workingDays,
    required this.worked,
    required this.extra,
    required this.weeklyLimit,
  });

  double get paidLeaveDays => paidLeave.values.fold(0, (sum, d) => sum + d);

  /// Present (on time and late) + work from home + half days at 0.5 + paid
  /// leave (PL, SL, CL, comp off) + holidays + weekly offs. Only unpaid leave
  /// and absent days are not paid.
  double get paidDays =>
      present +
      late +
      wfh +
      halfDays * 0.5 +
      paidLeaveDays +
      holidays +
      weeklyOffs;

  /// Unpaid leave and absent days.
  double get unpaidDays => unpaidLeave + absent;

  /// "27" or "27.5".
  static String daysText(num value) =>
      value % 1 == 0 ? value.toInt().toString() : value.toStringAsFixed(1);

  /// "8h 20m".
  static String hoursText(Duration d) =>
      '${d.inHours}h ${d.inMinutes.remainder(60)}m';

  /// The lines that make up the paid days: label and days. Shared by the PDF
  /// and the Excel summary.
  List<(String, String)> get paidBreakdown => [
    ('Present', '$present'),
    ('Late', '$late'),
    ('Work from home', '$wfh'),
    ('Half days (0.5 each)', daysText(halfDays * 0.5)),
    ('Privilege leave (PL)', daysText(paidLeave['pl'] ?? 0)),
    ('Sick leave (SL)', daysText(paidLeave['sl'] ?? 0)),
    ('Casual leave (CL)', daysText(paidLeave['cl'] ?? 0)),
    ('Comp off (CO)', daysText(paidLeave['co'] ?? 0)),
    ('Holidays', '$holidays'),
    ('Weekly offs', '$weeklyOffs'),
  ];

  /// The unpaid days and the hours.
  List<(String, String)> get notPaidBreakdown => [
    ('Unpaid leave (UL)', daysText(unpaidLeave)),
    ('Absent', '$absent'),
    ('Hours worked (present days)', hoursText(worked)),
    (
      weeklyLimit == null
          ? 'Extra hours'
          : 'Extra hours (over ${hoursText(weeklyLimit!)} a week)',
      hoursText(extra),
    ),
  ];

  /// The summary of the given days of one person. [dailyHours] is the length of
  /// one office day (end time minus start time, 9h for 10:00 to 19:00): with it
  /// the extra hours are those worked above a week's limit (working days a week
  /// × [dailyHours], 45h for 5 days); without it, the time after the office end
  /// time.
  factory AttendancePaySummary.fromDays(
    Iterable<(DateTime, DaySummary)> days, {
    Duration? dailyHours,
  }) {
    final list = days.toList();
    int count(String status) => list.where((d) => d.$2.status == status).length;

    final paid = <String, double>{};
    var unpaid = 0.0;
    for (final month in monthlyLeaveTotals(
      list.map((d) => ('', d.$1, d.$2)),
    )) {
      month.days.forEach((code, value) {
        if (code == 'ul') {
          unpaid += value;
        } else {
          paid[code] = (paid[code] ?? 0) + value;
        }
      });
    }

    return AttendancePaySummary(
      present: count('present'),
      late: count('late'),
      wfh: count('wfh'),
      halfDays: count('halfDay'),
      paidLeave: paid,
      unpaidLeave: unpaid,
      absent: count('absent'),
      holidays: count('holiday'),
      weeklyOffs: count('weekend'),
      totalDays: list.length,
      workingDays: list
          .where((d) => d.$2.status != 'holiday' && d.$2.status != 'weekend')
          .length,
      worked: list.fold(
        Duration.zero,
        (sum, d) => sum + (d.$2.worked ?? Duration.zero),
      ),
      extra: dailyHours == null
          ? list.fold(
              Duration.zero,
              (sum, d) => sum + (d.$2.shownExtra ?? Duration.zero),
            )
          : _weeklyExtra(list, dailyHours),
      weeklyLimit: dailyHours == null
          ? null
          : dailyHours * (7 - AttendanceDayCalculator.weekendDays.length),
    );
  }

  // Hours above the limit of each week (Monday to Sunday). A week cut by the
  // start or end of the period has the limit of the working days inside it.
  static Duration _weeklyExtra(
    List<(DateTime, DaySummary)> days,
    Duration dailyHours,
  ) {
    final worked = <DateTime, Duration>{};
    final workdays = <DateTime, int>{};
    for (final (date, day) in days) {
      final monday = DateTime(date.year, date.month, date.day - (date.weekday - 1));
      worked[monday] =
          (worked[monday] ?? Duration.zero) + (day.worked ?? Duration.zero);
      if (!AttendanceDayCalculator.weekendDays.contains(date.weekday)) {
        workdays[monday] = (workdays[monday] ?? 0) + 1;
      }
    }
    var extra = Duration.zero;
    worked.forEach((monday, total) {
      final limit = dailyHours * (workdays[monday] ?? 0);
      if (total > limit) extra += total - limit;
    });
    return extra;
  }
}
