import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:provider/provider.dart';
import '../constants/app_theme.dart';
import '../constants/const_textstyle.dart';
import '../constants/constant_button.dart';
import '../constants/constant_colors.dart';
import '../constants/constant_date_time_picker.dart';
import '../constants/constant_snackbar.dart';
import '../constants/constant_textfield.dart';
import '../providers/auth_provider.dart';
import '../providers/request_provider.dart';
import '../utils/validators.dart';

/// Card on the attendance screen for someone who forgot to punch (or punched
/// late): opens the form to ask an admin to correct the day.
class AttendanceCorrectionCard extends StatelessWidget {
  const AttendanceCorrectionCard({super.key});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: NeuCard(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 14.h),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.edit_calendar_outlined,
                    size: 20.r,
                    color: ConstColors.primaryDeep,
                  ),
                  SizedBox(width: 8.w),
                  Text(
                    'Forgot to punch?',
                    style: getTextTheme().titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              SizedBox(height: 6.h),
              Text(
                'Send the correct times with a reason. Your admin approves it and '
                'your attendance is updated.',
                style: getTextTheme().bodySmall?.copyWith(
                  color: ConstColors.textColorLight,
                ),
              ),
              SizedBox(height: 12.h),
              SizedBox(
                width: double.infinity,
                child: ConstantButton(
                  text: 'Request Attendance Correction',
                  isOutlined: true,
                  icon: Icon(
                    Icons.send_outlined,
                    size: 20.r,
                    color: ConstColors.textColor,
                  ),
                  onPressed: () => showModalBottomSheet(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: ConstColors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(16.r),
                      ),
                    ),
                    builder: (_) => const AttendanceCorrectionSheet(),
                  ),
                  backgroundColor: ConstColors.primary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// The day, the two times and whether the request is being sent. Scoped to the
// sheet.
class _CorrectionForm with ChangeNotifier {
  DateTime date = DateTime.now();
  TimeOfDay? punchIn;
  TimeOfDay? punchOut;
  bool isSending = false;
  // Shown under the times when they are missing or wrong
  String? timeError;

  void setDate(DateTime value) {
    date = value;
    notifyListeners();
  }

  void setPunchIn(TimeOfDay value) {
    punchIn = value;
    timeError = null;
    notifyListeners();
  }

  void setPunchOut(TimeOfDay value) {
    punchOut = value;
    timeError = null;
    notifyListeners();
  }

  void setSending(bool value) {
    isSending = value;
    notifyListeners();
  }

  void setTimeError(String? value) {
    timeError = value;
    notifyListeners();
  }
}

/// Bottom sheet to ask for an attendance correction: the day, the punch in and
/// out times and the reason. Sent to the admins in their requests.
class AttendanceCorrectionSheet extends StatefulWidget {
  const AttendanceCorrectionSheet({super.key});

  @override
  State<AttendanceCorrectionSheet> createState() =>
      _AttendanceCorrectionSheetState();
}

// Owns only the controller and form key (no setState)
class _AttendanceCorrectionSheetState extends State<AttendanceCorrectionSheet> {
  final _formKey = GlobalKey<FormState>();
  final _reason = TextEditingController();
  final _form = _CorrectionForm();

  @override
  void dispose() {
    _reason.dispose();
    _form.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final user = context.read<AuthProvider>().userModel;
    if (user == null) return;
    final valid = _formKey.currentState!.validate();
    if (_form.punchIn == null && _form.punchOut == null) {
      _form.setTimeError('Choose the punch in time, the punch out time, or both');
      return;
    }
    if (!valid) return;

    _form.setSending(true);
    final error = await context
        .read<RequestProvider>()
        .applyAttendanceCorrection(
          user,
          _form.date,
          _form.punchIn,
          _form.punchOut,
          _reason.text.trim(),
        );
    if (!mounted) return;
    _form.setSending(false);

    if (error == null) {
      Navigator.of(context).pop();
      ConstantSnackbar.showSuccess(
        title: 'Request sent. Your admin will review it.',
      );
    } else {
      ConstantSnackbar.showError(title: error);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: _form,
      child: SafeArea(
        child: Padding(
          // Lifts the sheet above the keyboard
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom,
          ),
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(16.w, 16.h, 16.w, 20.h),
            child: Consumer<_CorrectionForm>(
              builder: (context, form, _) => Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Attendance Correction',
                      style: getTextTheme().titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(height: 4.h),
                    Text(
                      'Give only the time you missed (punch in or punch out), or '
                    'both. The other one stays as it is.',
                      style: getTextTheme().bodySmall?.copyWith(
                        color: ConstColors.textColorLight,
                      ),
                    ),
                    SizedBox(height: 16.h),
                    ConstantDatePicker(
                      label: 'Date',
                      value: form.date,
                      // Today or an earlier day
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
                    if (form.timeError != null) ...[
                      SizedBox(height: 4.h),
                      Text(
                        form.timeError!,
                        style: getTextTheme().labelSmall?.copyWith(
                          color: ConstColors.errorRed,
                        ),
                      ),
                    ],
                    SizedBox(height: 12.h),
                    ConstTextField(
                      controller: _reason,
                      customText: 'Reason',
                      maxline: 3,
                      validator: Validators.required('the reason'),
                    ),
                    SizedBox(height: 16.h),
                    SizedBox(
                      width: double.infinity,
                      child: ConstantButton(
                        text: 'Submit request',
                        isLoading: form.isSending,
                        onPressed: form.isSending ? null : _send,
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
