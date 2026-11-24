import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:provider/provider.dart';
import '../constants/app_theme.dart';
import '../constants/const_textstyle.dart';
import '../constants/constant_colors.dart';
import '../providers/on_leave_today_provider.dart';

/// "2 employees are on leave today", under the welcome card of every dashboard.
/// A tap opens a bottom sheet with their names. Nothing is shown when nobody
/// is on leave.
class OnLeaveTodayBanner extends StatelessWidget {
  const OnLeaveTodayBanner({super.key});

  @override
  Widget build(BuildContext context) {
    // The people as one text, so the card rebuilds only when they change
    final signature = context.select<OnLeaveTodayProvider, String>(
      (p) => p.today.map((e) => '${e.userId}:${e.shift}').join(','),
    );
    if (signature.isEmpty) return const SizedBox.shrink();

    final people = context.read<OnLeaveTodayProvider>().today;
    final count = people.length;

    return Padding(
      padding: EdgeInsets.only(top: 12.h),
      child: NeuCard(
        onTap: () => _showNames(context, people),
        padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 10.h),
        child: Row(
          children: [
            Icon(
              Icons.event_busy_outlined,
              size: 22.r,
              color: ConstColors.calendarLeave,
            ),
            SizedBox(width: 12.w),
            Expanded(
              child: Text(
                count == 1
                    ? '1 employee is on leave today'
                    : '$count employees are on leave today',
                style: getTextTheme().bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: ConstColors.textColor,
                ),
              ),
            ),
            Icon(
              Icons.keyboard_arrow_up,
              size: 22.r,
              color: ConstColors.textColorLight,
            ),
          ],
        ),
      ),
    );
  }

  // The names of the people on leave, in a bottom sheet
  void _showNames(BuildContext context, List<dynamic> people) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.6,
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(16.w, 16.h, 16.w, 12.h),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'On leave today',
                  style: getTextTheme().titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                SizedBox(height: 8.h),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final person in people)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: CircleAvatar(
                            radius: 18.r,
                            backgroundColor: ConstColors.lightShade,
                            child: Text(
                              person.userName.isNotEmpty
                                  ? person.userName[0].toUpperCase()
                                  : '?',
                              style: getTextTheme().titleSmall?.copyWith(
                                color: ConstColors.primaryDeep,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          title: Text(
                            person.userName,
                            style: getTextTheme().bodyMedium,
                          ),
                          subtitle: Text(
                            person.shift == 'First Half'
                                ? 'First half'
                                : person.shift == 'Second Half'
                                ? 'Second half'
                                : 'Full day',
                            style: getTextTheme().labelSmall?.copyWith(
                              color: ConstColors.textColorLight,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
