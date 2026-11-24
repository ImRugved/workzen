import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:provider/provider.dart';
import '../../constants/app_theme.dart';
import '../../constants/const_textstyle.dart';
import '../../constants/constant_button.dart';
import '../../constants/constant_colors.dart';
import '../../models/department_model.dart';
import '../../providers/employee_management_provider.dart';
import '../../widgets/department_role_manager.dart';

/// Every department with its roles, one card each; tapping a card opens its
/// manage sheet (rename, add and edit roles, delete). The admin settings tab
/// only shows the counts and opens this page.
class DepartmentsRolesScreen extends StatefulWidget {
  const DepartmentsRolesScreen({super.key});

  @override
  State<DepartmentsRolesScreen> createState() => _DepartmentsRolesScreenState();
}

class _DepartmentsRolesScreenState extends State<DepartmentsRolesScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final provider = context.read<EmployeeManagementProvider>();
      // The settings tab loads them; load here only when opened some other way
      if (provider.departments.isEmpty) provider.fetchDepartments();
      if (provider.allEmployees.isEmpty) provider.fetchAllEmployees();
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<EmployeeManagementProvider>();

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Departments & Roles',
          style: getTextTheme().titleLarge?.copyWith(
            color: ConstColors.textColor,
          ),
        ),
      ),
      backgroundColor: ConstColors.backgroundColor,
      floatingActionButton: provider.departments.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: () =>
                  DepartmentRoleManager.showAddDepartmentDialog(context, provider),
              icon: Icon(Icons.add, size: 20.r, color: ConstColors.textColor),
              label: Text(
                'Department',
                style: getTextTheme().labelLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: ConstColors.textColor,
                ),
              ),
              backgroundColor: ConstColors.primary,
              foregroundColor: ConstColors.textColor,
            ),
      body: provider.departments.isEmpty
          ? _emptyState(context, provider)
          : ListView(
              padding: AppSpacing.screen,
              children: [
                for (final dept in provider.departments)
                  _departmentCard(context, provider, dept),
                // Room so the Add button never covers the last card
                SizedBox(height: 70.h),
              ],
            ),
    );
  }

  Widget _emptyState(
    BuildContext context,
    EmployeeManagementProvider provider,
  ) {
    return ListView(
      padding: AppSpacing.screen,
      children: [
        NeuCard(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 16.h),
            child: Column(
              children: [
                Container(
                  padding: EdgeInsets.all(12.r),
                  decoration: BoxDecoration(
                    color: ConstColors.primary.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.business,
                    size: 28.r,
                    color: ConstColors.primaryDeep,
                  ),
                ),
                SizedBox(height: 10.h),
                Text(
                  'No departments yet',
                  style: getTextTheme().titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: ConstColors.textColor,
                  ),
                ),
                SizedBox(height: 4.h),
                Text(
                  'Add your first department. You can add roles to it afterwards.',
                  textAlign: TextAlign.center,
                  style: getTextTheme().bodySmall?.copyWith(
                    color: ConstColors.textColorLight,
                  ),
                ),
                SizedBox(height: 14.h),
                SizedBox(
                  width: double.infinity,
                  child: ConstantButton(
                    text: 'Add Department',
                    onPressed: () => DepartmentRoleManager.showAddDepartmentDialog(
                      context,
                      provider,
                    ),
                    icon: Icon(
                      Icons.add,
                      size: 20.r,
                      color: ConstColors.textColor,
                    ),
                    backgroundColor: ConstColors.primary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // One tappable card per department; tapping opens its manage sheet
  Widget _departmentCard(
    BuildContext context,
    EmployeeManagementProvider provider,
    DepartmentModel dept,
  ) {
    final empCount = provider.employees
        .where((e) => e.department == dept.name)
        .length;
    final roles = dept.roles;

    return Padding(
      padding: EdgeInsets.symmetric(vertical: 5.h),
      child: NeuCard(
        onTap: () => DepartmentRoleManager.showManageSheet(context, provider, dept),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 36.r,
                    height: 36.r,
                    decoration: BoxDecoration(
                      color: ConstColors.lightShade,
                      borderRadius: BorderRadius.circular(10.r),
                    ),
                    child: Icon(
                      Icons.business,
                      size: 20.r,
                      color: ConstColors.primaryDeep,
                    ),
                  ),
                  SizedBox(width: 10.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          dept.name,
                          overflow: TextOverflow.ellipsis,
                          style: getTextTheme().bodyMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: ConstColors.textColor,
                          ),
                        ),
                        Text(
                          '$empCount ${empCount == 1 ? 'employee' : 'employees'}'
                          '  •  ${roles.length} ${roles.length == 1 ? 'role' : 'roles'}',
                          style: getTextTheme().bodySmall?.copyWith(
                            color: ConstColors.textColorLight,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right,
                    size: 22.r,
                    color: ConstColors.textColorLight,
                  ),
                ],
              ),
              if (roles.isNotEmpty) ...[
                SizedBox(height: 8.h),
                Wrap(
                  spacing: 6.w,
                  runSpacing: 4.h,
                  children: [
                    for (final role in roles)
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 8.w,
                          vertical: 3.h,
                        ),
                        decoration: BoxDecoration(
                          color: ConstColors.lightShade,
                          borderRadius: BorderRadius.circular(10.r),
                        ),
                        child: Text(
                          role,
                          style: getTextTheme().labelSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: ConstColors.textColor,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
