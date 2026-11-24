import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:provider/provider.dart';
import '../constants/app_theme.dart';
import '../constants/const_textstyle.dart';
import '../constants/constant_colors.dart';
import '../providers/auth_provider.dart';
import '../providers/reporting_manager_provider.dart';

/// "Your reporting manager is Manoj Karde", under the welcome card of every
/// dashboard. Shows nothing until an admin has chosen a manager, and nothing to
/// the manager themselves (it would name them to themselves).
class ReportingManagerBanner extends StatelessWidget {
  const ReportingManagerBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final myId = context.select<AuthProvider, String?>((a) => a.userModel?.id);
    // The names as one text, so the card rebuilds only when a name changes
    final joined = context.select<ReportingManagerProvider, String>(
      (p) => [
        for (final m in p.managers)
          if (m.id != myId && m.name.isNotEmpty) m.name,
      ].join('\n'),
    );
    if (joined.isEmpty) return const SizedBox.shrink();
    final names = joined.split('\n');

    final plural = names.length > 1;
    return Padding(
      padding: EdgeInsets.only(top: 12.h),
      child: NeuCard(
        padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 10.h),
        child: Row(
          children: [
            Icon(
              Icons.supervisor_account_outlined,
              size: 22.r,
              color: ConstColors.primaryDeep,
            ),
            SizedBox(width: 12.w),
            Expanded(
              child: Text.rich(
                TextSpan(
                  style: getTextTheme().bodyMedium?.copyWith(
                    color: ConstColors.textColorLight,
                  ),
                  children: [
                    TextSpan(
                      text: plural
                          ? 'Your reporting managers are '
                          : 'Your reporting manager is ',
                    ),
                    TextSpan(
                      text: names.join(', '),
                      style: getTextTheme().bodyMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: ConstColors.textColor,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
