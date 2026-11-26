import 'dart:io';

import 'package:excel/excel.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../models/attendance_pay_summary.dart';
import '../models/monthly_attendance_summary.dart';
import '../utils/attendance_pdf_summary.dart';
import '../utils/leave_month_utils.dart';
import 'attendance_report_service.dart';

/// Writes an [AttendanceReport] to a PDF or an Excel file in the temporary
/// folder and returns the file. Both hold the same two parts: a summary (the
/// days of each status, hours and extra hours per employee, and the total) and
/// the day by day table.
class AttendanceExportService {
  static final DateFormat _date = DateFormat('dd MMM yyyy');
  static final DateFormat _time = DateFormat('hh:mm a');

  static String _duration(Duration? d) =>
      (d == null || d == Duration.zero)
      ? '-'
      : '${d.inHours}h ${d.inMinutes.remainder(60)}m';

  // Days as a number: "27", or "27.5" when a half day is in it
  static String _days(double value) =>
      value % 1 == 0 ? value.toInt().toString() : value.toStringAsFixed(1);

  static String _period(AttendanceReport r) =>
      '${_date.format(r.from)} - ${_date.format(r.to)}';

  // "attendance_all_01Oct2026_30Oct2026"
  static String _baseName(AttendanceReport r, String suffix) {
    final who = r.isSingleEmployee
        ? r.totals.first.employee.name.replaceAll(RegExp(r'\s+'), '_')
        : 'all';
    final short = DateFormat('ddMMMyyyy');
    return 'attendance_${who}_${short.format(r.from)}_${short.format(r.to)}$suffix';
  }

  // Header of the per employee summary, shared by the PDF and the Excel file.
  // Working Days leaves out holidays and the weekly off (Saturday, Sunday);
  // Leave is the total of PL, SL, CL and UL (unpaid), which follow it; Comp Off is leave
  // taken from earned comp off.
  static List<String> _summaryHeaders() => [
    'Employee',
    'Emp ID',
    'Paid Days',
    'Unpaid Days',
    'Working Days',
    'Present',
    'Late',
    'Half Day',
    'Leave',
    'PL',
    'SL',
    'CL',
    'UL',
    'Comp Off',
    'Absent',
    'WFH',
    'Holiday',
    'Weekly Off',
    'Break',
    'Hours',
    'Extra Hrs',
  ];

  static List<String> _summaryRow(EmployeeAttendanceTotals t) => [
    t.employee.name,
    t.employee.employeeId ?? '-',
    _days(t.pay.paidDays),
    _days(t.pay.unpaidDays),
    '${t.workingDays}',
    '${t.count('present')}',
    '${t.count('late')}',
    '${t.count('halfDay')}',
    '${t.count('leave')}',
    '${t.leaveOf('pl')}',
    '${t.leaveOf('sl')}',
    '${t.leaveOf('cl')}',
    '${t.leaveOf('ul')}',
    '${t.count('compOff')}',
    '${t.count('absent')}',
    '${t.count('wfh')}',
    '${t.count('holiday')}',
    '${t.count('weekend')}',
    _duration(t.breaks),
    _duration(t.worked),
    _duration(t.extra),
  ];

  static List<String> _totalRow(AttendanceReport r) => [
    'Total',
    '',
    _days(r.overallPaidDays),
    _days(r.overallUnpaidDays),
    '${r.overallWorkingDays}',
    '${r.overallCount('present')}',
    '${r.overallCount('late')}',
    '${r.overallCount('halfDay')}',
    '${r.overallCount('leave')}',
    '${r.overallLeaveOf('pl')}',
    '${r.overallLeaveOf('sl')}',
    '${r.overallLeaveOf('cl')}',
    '${r.overallLeaveOf('ul')}',
    '${r.overallCount('compOff')}',
    '${r.overallCount('absent')}',
    '${r.overallCount('wfh')}',
    '${r.overallCount('holiday')}',
    '${r.overallCount('weekend')}',
    _duration(r.overallBreaks),
    _duration(r.overallWorked),
    _duration(r.overallExtra),
  ];

  // The status as shown in the table: a leave says which leave it is, "Leave
  // (PL)", and so does a half day taken as leave, "Half Day (SL)"
  static String _statusText(DaySummary day) {
    final base = attendanceStatusLabels[day.status] ?? day.status;
    final code = day.leaveType;
    if (code == null) return base;
    if (day.status == 'leave' || day.status == 'halfDay') {
      return '$base (${code.toUpperCase()})';
    }
    return base;
  }

  static List<String> _detailHeaders(bool withEmployee) => [
    if (withEmployee) 'Employee',
    'Date',
    'Day',
    'Status',
    'In',
    'Out',
    'Break',
    'Hours',
    'Extra Hrs',
    'Remarks',
  ];

  static List<String> _detailRow(AttendanceReportRow row, bool withEmployee) {
    final day = row.day;
    return [
      if (withEmployee) row.employee.name,
      _date.format(row.date),
      DateFormat('EEE').format(row.date),
      _statusText(day),
      day.shownPunchIn == null ? '-' : _time.format(day.shownPunchIn!),
      day.shownPunchOut == null ? '-' : _time.format(day.shownPunchOut!),
      _duration(day.shownBreak),
      _duration(day.worked),
      _duration(day.shownExtra),
      day.label.isEmpty ? '-' : day.label,
    ];
  }

  // Leave of each month: one row per employee and month that has leave, with
  // the days of PL, SL, CL, UL and Comp Off. A half day counts 0.5.
  static List<MonthLeaveTotals> _monthLeave(AttendanceReport r) =>
      monthlyLeaveTotals(
        r.rows.map((row) => (row.employee.name, row.date, row.day)),
      );

  static List<String> _monthLeaveHeaders(bool withEmployee) => [
    'Month',
    if (withEmployee) 'Employee',
    'PL',
    'SL',
    'CL',
    'UL',
    'Comp Off',
    'Total',
  ];

  static List<String> _monthLeaveRow(MonthLeaveTotals t, bool withEmployee) => [
    t.monthTitle,
    if (withEmployee) t.employee,
    for (final code in monthLeaveCodes) MonthLeaveTotals.cell(t.of(code)),
    MonthLeaveTotals.cell(t.total),
  ];

  // --- PDF ---

  Future<File> toPdf(AttendanceReport report) async {
    final withEmployee = !report.isSingleEmployee;
    final monthLeave = _monthLeave(report);
    final pdf = pw.Document();

    pw.Widget table({
      required List<String> headers,
      required List<List<String>> data,
      double fontSize = 8,
      List<int> leftAligned = const [0],
    }) {
      return pw.TableHelper.fromTextArray(
        headers: headers,
        data: data,
        headerDecoration: const pw.BoxDecoration(color: PdfColors.blue300),
        headerStyle: pw.TextStyle(
          color: PdfColors.white,
          fontSize: fontSize,
          fontWeight: pw.FontWeight.bold,
        ),
        cellStyle: pw.TextStyle(fontSize: fontSize),
        cellAlignment: pw.Alignment.center,
        cellAlignments: {
          for (final i in leftAligned) i: pw.Alignment.centerLeft,
        },
        cellPadding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 3),
      );
    }

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.symmetric(horizontal: 28, vertical: 28),
        build: (_) => [
          pw.Header(
            level: 0,
            child: pw.Text(
              'Attendance Report',
              style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
            ),
          ),
          pw.Text(
            'Period: ${_period(report)}',
            style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
          ),
          pw.Text('Employees: ${report.employeeLabel}'),
          pw.SizedBox(height: 14),

          // One employee: the same paid / unpaid summary as the employee's own
          // PDF
          if (report.isSingleEmployee) ...[
            pw.Text(
              'Paid and unpaid days',
              style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 6),
            buildAttendancePdfSummary(report.totals.first.pay),
            pw.SizedBox(height: 16),
          ],

          pw.Text(
            'Summary',
            style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          table(
            headers: _summaryHeaders(),
            data: [
              for (final t in report.totals) _summaryRow(t),
              if (report.totals.length > 1) _totalRow(report),
            ],
            // 21 columns: a smaller font keeps them on one page width
            fontSize: 7,
            leftAligned: const [0],
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            'Paid Days = present + late + WFH + half days at 0.5 + paid leave '
            '(PL, SL, CL, comp off) + holidays + weekly offs; Unpaid Days = UL '
            '+ absent. Days counted: ${report.totalDays}. Working Days leave out '
            'holidays and the weekly off (Saturday, Sunday). Leave is the '
            'total of PL, SL, CL and UL (unpaid); Comp Off is leave taken from earned comp '
            'off. Hours are worked time after breaks; Extra Hrs is the time '
            'worked above the weekly limit (working days a week × hours of an '
            'office day, 45h for 5 × 9h).',
            style: const pw.TextStyle(fontSize: 8),
          ),
          pw.SizedBox(height: 18),

          // Leave month by month, when there is any in the period
          if (monthLeave.isNotEmpty) ...[
            pw.Text(
              'Leave month wise',
              style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 6),
            table(
              headers: _monthLeaveHeaders(withEmployee),
              data: [
                for (final t in monthLeave) _monthLeaveRow(t, withEmployee),
              ],
              fontSize: 8,
              leftAligned: withEmployee ? const [0, 1] : const [0],
            ),
            pw.SizedBox(height: 18),
          ],

          pw.Text(
            'Attendance',
            style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          table(
            headers: _detailHeaders(withEmployee),
            data: [for (final row in report.rows) _detailRow(row, withEmployee)],
            fontSize: 8,
            leftAligned: withEmployee ? const [0, 9] : const [8],
          ),
        ],
      ),
    );

    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/${_baseName(report, '.pdf')}');
    await file.writeAsBytes(await pdf.save());
    return file;
  }

  // --- Excel ---

  Future<File> toExcel(AttendanceReport report) async {
    final withEmployee = !report.isSingleEmployee;
    final excel = Excel.createExcel();

    // --- Look of the sheets ---
    final line = Border(
      borderStyle: BorderStyle.Thin,
      borderColorHex: ExcelColor.fromHexString('#B8C2D0'),
    );
    CellStyle style({
      bool bold = false,
      String? background,
      HorizontalAlign align = HorizontalAlign.Left,
      int? size,
      String? color,
      bool italic = false,
      bool bordered = true,
    }) => CellStyle(
      bold: bold,
      italic: italic,
      fontSize: size,
      fontColorHex: ExcelColor.fromHexString(color ?? '#000000'),
      backgroundColorHex: background == null
          ? ExcelColor.none
          : ExcelColor.fromHexString(background),
      horizontalAlign: align,
      verticalAlign: VerticalAlign.Center,
      leftBorder: bordered ? line : null,
      rightBorder: bordered ? line : null,
      topBorder: bordered ? line : null,
      bottomBorder: bordered ? line : null,
    );

    const headerBlue = '#8DBFF5';
    const totalBlue = '#E3EFFC';

    // Writes one cell. A number is written as a number so it can be summed in
    // the sheet, unless [asText] (an employee id like 023 must stay as typed).
    void put(
      Sheet sheet,
      int col,
      int row,
      String value, {
      CellStyle? cellStyle,
      bool asText = false,
    }) {
      final cell = sheet.cell(
        CellIndex.indexByColumnRow(columnIndex: col, rowIndex: row),
      );
      final number = asText ? null : int.tryParse(value);
      final decimal = asText ? null : double.tryParse(value);
      cell.value = value.isEmpty
          ? TextCellValue('')
          : number != null
          ? IntCellValue(number)
          : decimal != null
          ? DoubleCellValue(decimal)
          : TextCellValue(value);
      if (cellStyle != null) cell.cellStyle = cellStyle;
    }

    // A table: blue header row, bordered cells (numbers centred, [leftCols]
    // left aligned), the last row bold on light blue when [boldLast]. Returns
    // the row below the table.
    int table(
      Sheet sheet,
      int startRow,
      List<String> headers,
      List<List<String>> data, {
      Set<int> leftCols = const {0},
      Set<int> textCols = const {},
      bool boldLast = false,
    }) {
      for (var c = 0; c < headers.length; c++) {
        put(
          sheet,
          c,
          startRow,
          headers[c],
          asText: true,
          cellStyle: style(
            bold: true,
            background: headerBlue,
            align: leftCols.contains(c)
                ? HorizontalAlign.Left
                : HorizontalAlign.Center,
          ),
        );
      }
      for (var r = 0; r < data.length; r++) {
        final isTotal = boldLast && r == data.length - 1;
        for (var c = 0; c < data[r].length; c++) {
          put(
            sheet,
            c,
            startRow + 1 + r,
            data[r][c],
            asText: textCols.contains(c),
            cellStyle: style(
              bold: isTotal,
              background: isTotal ? totalBlue : null,
              align: leftCols.contains(c)
                  ? HorizontalAlign.Left
                  : HorizontalAlign.Center,
            ),
          );
        }
      }
      return startRow + 1 + data.length;
    }

    // A bold section title above a table
    void title(Sheet sheet, int row, String text) => put(
      sheet,
      0,
      row,
      text,
      asText: true,
      cellStyle: style(bold: true, size: 13, bordered: false),
    );

    // --- Sheet 1: summary ---
    excel.rename('Sheet1', 'Summary');
    final summary = excel['Summary'];
    put(
      summary,
      0,
      0,
      'Attendance Report',
      asText: true,
      cellStyle: style(bold: true, size: 16, bordered: false),
    );
    final labelStyle = style(bold: true, bordered: false);
    final plainStyle = style(bordered: false);
    for (final (i, pair) in [
      ('Period', _period(report)),
      ('Employees', report.employeeLabel),
      ('Days counted', '${report.totalDays}'),
    ].indexed) {
      put(summary, 0, 1 + i, pair.$1, asText: true, cellStyle: labelStyle);
      put(summary, 1, 1 + i, pair.$2, asText: true, cellStyle: plainStyle);
    }
    var row = 5;

    // One employee: the same paid / unpaid summary as the PDF
    if (report.isSingleEmployee) {
      final pay = report.totals.first.pay;
      title(summary, row++, 'Paid and unpaid days');
      row = table(
        summary,
        row,
        ['Paid days', 'Unpaid days', 'Total days'],
        [
          [
            AttendancePaySummary.daysText(pay.paidDays),
            AttendancePaySummary.daysText(pay.unpaidDays),
            '${pay.totalDays}',
          ],
        ],
        leftCols: const {},
      );
      row++;
      row = table(
        summary,
        row,
        ['Paid days', 'Days'],
        [
          ...pay.paidBreakdown.map((l) => [l.$1, l.$2]),
          ['Total paid days', AttendancePaySummary.daysText(pay.paidDays)],
        ],
        boldLast: true,
      );
      row++;
      row = table(
        summary,
        row,
        ['Not paid / other', 'Days / hours'],
        [
          ...pay.notPaidBreakdown.map((l) => [l.$1, l.$2]),
          [
            'Total unpaid days',
            AttendancePaySummary.daysText(pay.unpaidDays),
          ],
        ],
        boldLast: true,
      );
      row += 2;
    }

    title(summary, row++, 'Summary per employee');
    row = table(
      summary,
      row,
      _summaryHeaders(),
      [
        for (final t in report.totals) _summaryRow(t),
        if (report.totals.length > 1) _totalRow(report),
      ],
      leftCols: const {0},
      // The employee id keeps its zeros (023, not 23)
      textCols: const {1},
      boldLast: report.totals.length > 1,
    );
    row++;
    put(
      summary,
      0,
      row,
      'Paid Days = present + late + WFH + half days at 0.5 + paid leave (PL, '
      'SL, CL, comp off) + holidays + weekly offs. Unpaid Days = UL + absent. '
      'Extra Hrs = hours worked above the weekly limit (working days a week × '
      'hours of an office day, 45h for 5 × 9h).',
      asText: true,
      cellStyle: style(italic: true, bordered: false, color: '#555555'),
    );
    summary.setColumnWidth(0, 34);
    summary.setColumnWidth(1, 16);
    for (var c = 2; c < _summaryHeaders().length; c++) {
      summary.setColumnWidth(c, 13);
    }

    // --- Sheet 2: leave month by month, when there is any in the period ---
    final monthLeave = _monthLeave(report);
    if (monthLeave.isNotEmpty) {
      final leaveSheet = excel['Leave Month Wise'];
      table(
        leaveSheet,
        0,
        _monthLeaveHeaders(withEmployee),
        [for (final t in monthLeave) _monthLeaveRow(t, withEmployee)],
        leftCols: withEmployee ? const {0, 1} : const {0},
      );
      leaveSheet.setColumnWidth(0, 20);
      if (withEmployee) leaveSheet.setColumnWidth(1, 26);
      for (var c = withEmployee ? 2 : 1; c < 8; c++) {
        leaveSheet.setColumnWidth(c, 11);
      }
    }

    // --- Sheet 3: day by day ---
    final detail = excel['Attendance'];
    final detailHeaders = _detailHeaders(withEmployee);
    table(
      detail,
      0,
      detailHeaders,
      [for (final r in report.rows) _detailRow(r, withEmployee)],
      // Everything here is text as shown (dates, times, remarks)
      leftCols: {if (withEmployee) 0, detailHeaders.length - 1},
      textCols: {for (var c = 0; c < detailHeaders.length; c++) c},
    );
    for (var c = 0; c < detailHeaders.length; c++) {
      detail.setColumnWidth(
        c,
        c == 0 && withEmployee
            ? 26
            : c == detailHeaders.length - 1
            ? 34
            : 14,
      );
    }

    final bytes = excel.save();
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/${_baseName(report, '.xlsx')}');
    await file.writeAsBytes(bytes ?? const []);
    return file;
  }
}
