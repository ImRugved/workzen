import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../models/attendance_pay_summary.dart';

// Colours of the summary block
const PdfColor _blue = PdfColors.blue700;
const PdfColor _lightBlue = PdfColors.blue50;
const PdfColor _border = PdfColors.grey400;

String _days(num value) =>
    value % 1 == 0 ? value.toInt().toString() : value.toStringAsFixed(1);

String _hours(Duration d) => '${d.inHours}h ${d.inMinutes.remainder(60)}m';

/// The summary at the top of the attendance PDF: three headline boxes (paid
/// days, unpaid days, total days) and two tables side by side, what makes the
/// paid days and what is not paid or only informative.
pw.Widget buildAttendancePdfSummary(AttendancePaySummary s) {
  final unpaidTotal = s.unpaidLeave + s.absent;

  pw.Widget headline(String label, String value, PdfColor color) => pw.Expanded(
    child: pw.Container(
      padding: const pw.EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      decoration: pw.BoxDecoration(
        color: PdfColors.white,
        border: pw.Border.all(color: color, width: 1.2),
        borderRadius: pw.BorderRadius.circular(6),
      ),
      child: pw.Column(
        children: [
          pw.Text(
            value,
            style: pw.TextStyle(
              fontSize: 22,
              fontWeight: pw.FontWeight.bold,
              color: color,
            ),
          ),
          pw.SizedBox(height: 2),
          pw.Text(
            label,
            style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
          ),
        ],
      ),
    ),
  );

  // One bordered table: a coloured title row, the lines, and an optional bold
  // total line at the bottom
  pw.Widget table(
    String title,
    List<(String, String)> lines, {
    (String, String)? total,
  }) {
    pw.TableRow row((String, String) line, {bool bold = false}) => pw.TableRow(
      decoration: bold ? const pw.BoxDecoration(color: _lightBlue) : null,
      children: [
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 4, horizontal: 6),
          child: pw.Text(
            line.$1,
            style: pw.TextStyle(
              fontSize: 9.5,
              fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
            ),
          ),
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 4, horizontal: 6),
          child: pw.Text(
            line.$2,
            textAlign: pw.TextAlign.right,
            style: pw.TextStyle(
              fontSize: 9.5,
              fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
            ),
          ),
        ),
      ],
    );

    return pw.Expanded(
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 6),
            decoration: const pw.BoxDecoration(color: _blue),
            child: pw.Text(
              title,
              style: pw.TextStyle(
                fontSize: 10,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
              ),
            ),
          ),
          pw.Table(
            border: const pw.TableBorder(
              left: pw.BorderSide(color: _border),
              right: pw.BorderSide(color: _border),
              bottom: pw.BorderSide(color: _border),
              horizontalInside: pw.BorderSide(color: PdfColors.grey300),
            ),
            columnWidths: {
              0: const pw.FlexColumnWidth(3),
              1: const pw.FlexColumnWidth(1),
            },
            children: [
              for (final line in lines) row(line),
              if (total != null) row(total, bold: true),
            ],
          ),
        ],
      ),
    );
  }

  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Row(
        children: [
          headline('PAID DAYS', _days(s.paidDays), _blue),
          pw.SizedBox(width: 8),
          headline('UNPAID DAYS', _days(unpaidTotal), PdfColors.red700),
          pw.SizedBox(width: 8),
          headline('TOTAL DAYS', '${s.totalDays}', PdfColors.grey800),
        ],
      ),
      pw.SizedBox(height: 10),
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          table(
            'Paid days',
            [
              ('Present', '${s.present}'),
              ('Late', '${s.late}'),
              ('Work from home', '${s.wfh}'),
              ('Half days (0.5 each)', _days(s.halfDays * 0.5)),
              ('Privilege leave (PL)', _days(s.paidLeave['pl'] ?? 0)),
              ('Sick leave (SL)', _days(s.paidLeave['sl'] ?? 0)),
              ('Casual leave (CL)', _days(s.paidLeave['cl'] ?? 0)),
              ('Comp off (CO)', _days(s.paidLeave['co'] ?? 0)),
              ('Holidays', '${s.holidays}'),
              ('Weekly offs', '${s.weeklyOffs}'),
            ],
            total: ('Total paid days', _days(s.paidDays)),
          ),
          pw.SizedBox(width: 10),
          table(
            'Not paid / other',
            [
              ('Unpaid leave (UL)', _days(s.unpaidLeave)),
              ('Absent', '${s.absent}'),
              ('Hours worked (present days)', _hours(s.worked)),
              (
                s.weeklyLimit == null
                    ? 'Extra hours'
                    : 'Extra hours (over ${_hours(s.weeklyLimit!)} a week)',
                _hours(s.extra),
              ),
            ],
            total: ('Total unpaid days', _days(unpaidTotal)),
          ),
        ],
      ),
      pw.SizedBox(height: 4),
      pw.Text(
        'Paid days = present + late + work from home + half days at 0.5 + paid '
        'leave (PL, SL, CL, comp off) + holidays + weekly offs. Only unpaid '
        'leave and absent days are not paid. Extra hours = hours worked above '
        '${s.weeklyLimit == null ? 'the weekly limit' : _hours(s.weeklyLimit!)} '
        'in a week.',
        style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
      ),
    ],
  );
}
