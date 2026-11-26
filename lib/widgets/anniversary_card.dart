import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../constants/app_theme.dart';
import '../constants/const_textstyle.dart';
import '../constants/constant_colors.dart';
import '../models/anniversary_model.dart';
import '../providers/auth_provider.dart';

/// Everyone who completed a year (or more) with the company earlier, latest
/// first: name, years and the day they completed them.
class PastAnniversariesCard extends StatelessWidget {
  final List<AnniversaryModel> people;

  const PastAnniversariesCard({super.key, required this.people});

  @override
  Widget build(BuildContext context) {
    if (people.isEmpty) return const SizedBox.shrink();

    return NeuCard(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 14.h),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.history,
                  size: 20.r,
                  color: ConstColors.primaryDeep,
                ),
                SizedBox(width: 8.w),
                Text(
                  'Past work anniversaries',
                  style: getTextTheme().titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            SizedBox(height: 8.h),
            for (final p in people)
              Padding(
                padding: EdgeInsets.symmetric(vertical: 5.h),
                child: Row(
                  children: [
                    Icon(
                      Icons.workspace_premium_outlined,
                      size: 18.r,
                      color: ConstColors.primaryDeep,
                    ),
                    SizedBox(width: 8.w),
                    Expanded(
                      child: Text(
                        p.name,
                        overflow: TextOverflow.ellipsis,
                        style: getTextTheme().bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    SizedBox(width: 8.w),
                    Text(
                      '${p.yearsText} • '
                      '${p.date == null ? '' : DateFormat('dd MMM yyyy').format(p.date!)}',
                      style: getTextTheme().bodySmall?.copyWith(
                        color: ConstColors.textColorLight,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The card for today's work anniversaries on the Notifications screen. It
/// congratulates the signed-in user on their own anniversary and otherwise
/// names who completes how many years. It takes no space when [people] is
/// empty.
class AnniversaryCard extends StatelessWidget {
  final List<AnniversaryModel> people;

  const AnniversaryCard({super.key, required this.people});

  @override
  Widget build(BuildContext context) {
    if (people.isEmpty) return const SizedBox.shrink();

    final myId = context.read<AuthProvider>().user?.uid;
    final mine = people.where((p) => p.userId == myId).firstOrNull;
    final others = people.where((p) => p.userId != myId).toList();

    final String title;
    final String subtitle;
    if (mine != null) {
      title = 'Happy Work Anniversary!';
      subtitle = others.isEmpty
          ? 'Thank you for ${mine.yearsText} with us'
          : 'Thank you for ${mine.yearsText} with us. '
                'Also today: ${_list(others)}';
    } else if (others.length == 1) {
      title = '${others.first.name} completes ${others.first.yearsText}';
      subtitle = 'Congratulate them on their work anniversary!';
    } else {
      title = 'Work anniversaries today';
      subtitle = '${_list(others)}. Congratulate them!';
    }

    return Container(
      padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 12.h),
      decoration: BoxDecoration(
        color: ConstColors.primary.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(NeuStyle.radiusMedium.r),
        border: Border.all(color: ConstColors.primary.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Container(
            width: 44.r,
            height: 44.r,
            decoration: const BoxDecoration(
              color: ConstColors.cardBackground,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.workspace_premium_outlined,
              size: 24.r,
              color: ConstColors.primaryDeep,
            ),
          ),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: getTextTheme().titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: ConstColors.textColor,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: getTextTheme().bodySmall?.copyWith(
                    color: ConstColors.textColor,
                  ),
                ),
              ],
            ),
          ),
          Icon(
            Icons.celebration_outlined,
            size: 22.r,
            color: ConstColors.primaryDeep,
          ),
        ],
      ),
    );
  }

  // "A (1 year), B (2 years) and C (3 years)", or "... and 2 more" past three
  String _list(List<AnniversaryModel> list) {
    final names = list.map((p) => '${p.name} (${p.yearsText})').toList();
    if (names.length == 1) return names.first;
    if (names.length <= 3) {
      return '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
    }
    return '${names.take(3).join(', ')} and ${names.length - 3} more';
  }
}
