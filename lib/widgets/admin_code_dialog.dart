import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:provider/provider.dart';
import '../constants/const_textstyle.dart';
import '../constants/constant_colors.dart';
import '../constants/constant_snackbar.dart';
import '../constants/constant_textfield.dart';
import '../providers/auth_provider.dart';
import '../providers/value_provider.dart';
import '../services/admin_code_service.dart';
import '../utils/validators.dart';
import 'app_dialog_card.dart';

/// Dialog of the admin profile to set or change the admin signup code. The code
/// is saved as a salted hash (see AdminCodeService), so it can be set again but
/// never shown. Owns only its text controllers and form key.
class AdminCodeDialog extends StatefulWidget {
  /// True when a code is already set (the dialog then says it is being
  /// replaced).
  final bool isCodeSet;

  const AdminCodeDialog({super.key, required this.isCodeSet});

  static Future<void> show(BuildContext context) async {
    final isSet = await AdminCodeService().isCodeSet();
    if (!context.mounted) return;
    await showDialog(
      context: context,
      builder: (_) => AdminCodeDialog(isCodeSet: isSet),
    );
  }

  @override
  State<AdminCodeDialog> createState() => _AdminCodeDialogState();
}

class _AdminCodeDialogState extends State<AdminCodeDialog> {
  final _formKey = GlobalKey<FormState>();
  final _code = TextEditingController();
  final _confirm = TextEditingController();
  // Whether the dialog is saving, kept in a small notifier (no setState)
  final ValueProvider<bool> _saving = ValueProvider<bool>(false);

  @override
  void dispose() {
    _code.dispose();
    _confirm.dispose();
    _saving.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final adminId = context.read<AuthProvider>().userModel?.id;
    if (adminId == null) return;

    _saving.value = true;
    final saved = await AdminCodeService().setCode(_code.text.trim(), adminId);
    _saving.value = false;
    if (!mounted) return;

    if (saved) {
      Navigator.of(context).pop();
      ConstantSnackbar.showSuccess(title: 'Admin code saved');
    } else {
      ConstantSnackbar.showError(title: 'Could not save the admin code');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: _saving,
      child: Consumer<ValueProvider<bool>>(
        builder: (context, saving, _) => AppDialogCard(
          icon: Icons.key_outlined,
          title: widget.isCodeSet ? 'Change admin code' : 'Set admin code',
          message:
              'People who sign up with this code become admins. It is saved '
              'as a one-way hash, so nobody can read it afterwards, not even '
              'in the database.',
          confirmLabel: 'Save',
          isBusy: saving.value,
          onCancel: () => Navigator.of(context).pop(),
          onConfirm: _save,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 20.w),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ConstTextField(
                    controller: _code,
                    customText: 'New admin code',
                    obsercureText: true,
                    prefixIcon: Icon(Icons.lock_outline, size: 20.r),
                    validator: Validators.adminCode,
                  ),
                  SizedBox(height: 12.h),
                  ConstTextField(
                    controller: _confirm,
                    customText: 'Confirm admin code',
                    obsercureText: true,
                    prefixIcon: Icon(Icons.lock_outline, size: 20.r),
                    validator: Validators.confirmAdminCode(() => _code.text),
                  ),
                  SizedBox(height: 8.h),
                  Text(
                    'At least 6 characters.',
                    style: getTextTheme().labelSmall?.copyWith(
                      color: ConstColors.textColorLight,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
