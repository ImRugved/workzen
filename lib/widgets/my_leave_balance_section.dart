import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:provider/provider.dart';
import '../constants/const_textstyle.dart';
import '../constants/constant_colors.dart';
import '../providers/request_provider.dart';
import 'leave_balance_card.dart';

/// The signed-in person's own leave balance, with its heading, for an admin or
/// a sub admin who was onboarded and so has leave. Shows nothing for someone
/// with no leave allocation yet, so the page is not taken up by an empty card.
/// Owns only the animation of the donut ring (a lifecycle object).
class MyLeaveBalanceSection extends StatefulWidget {
  const MyLeaveBalanceSection({super.key});

  @override
  State<MyLeaveBalanceSection> createState() => _MyLeaveBalanceSectionState();
}

class _MyLeaveBalanceSectionState extends State<MyLeaveBalanceSection>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final requests = context.watch<RequestProvider>();
    final balances = requests.leaveBalances;

    if (requests.isLoadingBalances ||
        balances == null ||
        !balances.hasAnyLeaves) {
      return const SizedBox.shrink();
    }

    // The ring grows once, when the card first appears
    if (_animation.status == AnimationStatus.dismissed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _animation.forward();
      });
    }

    return Padding(
      padding: EdgeInsets.only(bottom: 24.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'My Leave Balance',
            style: getTextTheme().titleLarge?.copyWith(
              fontWeight: FontWeight.bold,
              color: ConstColors.textColor,
            ),
          ),
          SizedBox(height: 12.h),
          LeaveBalanceCard(
            model: balances,
            animation: _animation,
            requests: requests,
          ),
        ],
      ),
    );
  }
}
