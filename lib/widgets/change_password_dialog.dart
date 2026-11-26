import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';
import '../constants/const_textstyle.dart';
import '../constants/constant_colors.dart';
import '../constants/constant_snackbar.dart';
import '../constants/constant_textfield.dart';
import '../providers/auth_provider.dart';
import '../providers/value_provider.dart';
import '../utils/validators.dart';
import 'app_dialog_card.dart';

/// Dialog of the profile screen to change the password while signed in: the
/// current password (to prove it is the owner), the new one and its
/// confirmation. Owns only its text controllers and form key.
class ChangePasswordDialog extends StatefulWidget {
  const ChangePasswordDialog({super.key});

  static Future<void> show(BuildContext context) => showDialog(
    context: context,
    builder: (_) => const ChangePasswordDialog(),
  );

  @override
  State<ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<ChangePasswordDialog> {
  final _formKey = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _new = TextEditingController();
  final _confirm = TextEditingController();
  // Whether the dialog is saving, kept in a small notifier (no setState)
  final ValueProvider<bool> _saving = ValueProvider<bool>(false);

  @override
  void dispose() {
    _current.dispose();
    _new.dispose();
    _confirm.dispose();
    _saving.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final auth = context.read<AuthProvider>();

    _saving.value = true;
    final result = await auth.changePassword(
      currentPassword: _current.text,
      newPassword: _new.text,
    );
    _saving.value = false;
    if (!mounted) return;

    if (result['success'] == true) {
      Navigator.of(context).pop();
      // Signed out so the person signs in again with the new password
      try {
        await auth.logout();
      } catch (_) {}
      Get.offAllNamed('/login_screen');
      ConstantSnackbar.showSuccess(
        title: 'Password changed. Sign in with your new password.',
      );
    } else {
      ConstantSnackbar.showError(title: '${result['error']}');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: _saving,
      child: Consumer<ValueProvider<bool>>(
        builder: (context, saving, _) => AppDialogCard(
          icon: Icons.lock_reset,
          title: 'Change password',
          message:
              'Enter your current password, then the new one. You will be '
              'signed out and sign in again with the new password.',
          confirmLabel: 'Change',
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
                    controller: _current,
                    customText: 'Current password',
                    obsercureText: true,
                    prefixIcon: Icon(Icons.lock_outline, size: 20.r),
                    validator: Validators.password,
                  ),
                  SizedBox(height: 12.h),
                  ConstTextField(
                    controller: _new,
                    customText: 'New password',
                    obsercureText: true,
                    prefixIcon: Icon(Icons.lock_outline, size: 20.r),
                    validator: Validators.password,
                  ),
                  SizedBox(height: 12.h),
                  ConstTextField(
                    controller: _confirm,
                    customText: 'Confirm new password',
                    obsercureText: true,
                    prefixIcon: Icon(Icons.lock_outline, size: 20.r),
                    validator: Validators.confirmPassword(() => _new.text),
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
