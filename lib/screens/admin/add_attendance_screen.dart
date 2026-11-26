import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:provider/provider.dart';
import '../../constants/app_theme.dart';
import '../../constants/const_textstyle.dart';
import '../../constants/constant_button.dart';
import '../../constants/constant_colors.dart';
import '../../constants/constant_date_time_picker.dart';
import '../../constants/constant_dropdown.dart';
import '../../constants/constant_snackbar.dart';
import '../../providers/add_attendance_provider.dart';
import '../../providers/employee_management_provider.dart';

/// Admin screen to add the attendance of someone who forgot to punch: pick the
/// employee, the day, and the punch in and out times. Late and half day are
/// worked out from the office hours like for a normal punch. No notification
/// is sent.
class AddAttendanceScreen extends StatelessWidget {
  const AddAttendanceScreen({super.key});

  Future<void> _save(BuildContext context, {bool replace = false}) async {
    final form = context.read<AddAttendanceProvider>();
    final (status, message) = await form.save(replace: replace);
    if (!context.mounted) return;

    switch (status) {
      case AddAttendanceStatus.saved:
        ConstantSnackbar.showSuccess(title: message);
      case AddAttendanceStatus.failed:
        ConstantSnackbar.showError(title: message);
      case AddAttendanceStatus.needsConfirm:
        final confirm = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Replace attendance?'),
            content: Text('$message. Replace it with these times?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Cancel'),
              ),
              ConstantButton(
                text: 'Replace',
                onPressed: () => Navigator.pop(c, true),
                isFullWidth: false,
                height: 40.h,
                backgroundColor: ConstColors.errorRed,
              ),
            ],
          ),
        );
        if (confirm == true && context.mounted) {
          await _save(context, replace: true);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final people = context.read<EmployeeManagementProvider>().attendanceEmployees;

    return ChangeNotifierProvider(
      create: (_) => AddAttendanceProvider(),
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            'Add Missed Attendance',
            style: getTextTheme().titleMedium?.copyWith(
              color: ConstColors.textColor,
            ),
          ),
          backgroundColor: ConstColors.primary,
          foregroundColor: ConstColors.textColor,
        ),
        backgroundColor: ConstColors.backgroundColor,
        body: SingleChildScrollView(
          padding: AppSpacing.screen,
          child: Consumer<AddAttendanceProvider>(
            builder: (context, form, _) => NeuCard(
              child: Padding(
                padding: EdgeInsets.all(16.r),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'For someone who forgot to punch in or out. Give only the '
                      'time that was missed, or both; the other one stays as it '
                      'is. The day is saved as present, and late or half day is '
                      'worked out from the punch in time. Nobody is notified.',
                      style: getTextTheme().bodySmall?.copyWith(
                        color: ConstColors.textColorLight,
                      ),
                    ),
                    SizedBox(height: 16.h),
                    ConstantDropdown<String>(
                      label: 'Employee',
                      hint: 'Select employee',
                      value: form.employee?.id,
                      items: [for (final p in people) p.id],
                      itemLabel: (id) {
                        final p = people.firstWhere((e) => e.id == id);
                        return '${p.name}${p.employeeId?.isNotEmpty == true ? ' (${p.employeeId})' : ''}';
                      },
                      onChanged: (id) => form.setEmployee(
                        id == null
                            ? null
                            : people.firstWhere((e) => e.id == id),
                      ),
                    ),
                    SizedBox(height: 12.h),
                    ConstantDatePicker(
                      label: 'Date',
                      value: form.date,
                      // Only a day that has happened
                      lastDate: DateTime.now(),
                      onChanged: form.setDate,
                    ),
                    SizedBox(height: 12.h),
                    Row(
                      children: [
                        Expanded(
                          child: ConstantTimePicker(
                            label: 'Punch in',
                            value: form.punchIn,
                            defaultTime: const TimeOfDay(hour: 10, minute: 0),
                            onChanged: form.setPunchIn,
                          ),
                        ),
                        SizedBox(width: 12.w),
                        Expanded(
                          child: ConstantTimePicker(
                            label: 'Punch out',
                            value: form.punchOut,
                            defaultTime: const TimeOfDay(hour: 19, minute: 0),
                            onChanged: form.setPunchOut,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 20.h),
                    SizedBox(
                      width: double.infinity,
                      child: ConstantButton(
                        text: 'Save attendance',
                        isLoading: form.isSaving,
                        onPressed: form.isSaving ? null : () => _save(context),
                        backgroundColor: ConstColors.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
