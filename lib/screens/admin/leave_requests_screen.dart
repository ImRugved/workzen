import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:workzen/app_constants.dart';
import 'package:provider/provider.dart';
import '../../models/request_model.dart';
import '../../providers/request_filter_provider.dart';
import '../../providers/employee_management_provider.dart';
import '../../providers/request_provider.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/month_grouped_requests.dart';
import '../../widgets/request_extra_filters.dart';
import '../../constants/const_textstyle.dart';
import '../../constants/permissions.dart';
import '../../constants/constant_dropdown.dart';
import '../../constants/apploading_indicator.dart';
import '../../constants/constant_colors.dart';

class LeaveRequestsScreen extends StatefulWidget {
  const LeaveRequestsScreen({Key? key}) : super(key: key);

  @override
  State<LeaveRequestsScreen> createState() => _LeaveRequestsScreenState();
}

class _LeaveRequestsScreenState extends State<LeaveRequestsScreen> {
  bool _isInitialized = false;

  // Stream, search and status filter live in this scoped provider; the State
  // only owns it and the search text controller.
  final RequestFilterProvider _filter = RequestFilterProvider();
  final TextEditingController _searchController = TextEditingController();
  // CO covers leave taken from comp off and requests to earn it
  final List<String> _leaveTypeFilters = AppConstants.leaveFilterLabels.keys
      .toList();
  final List<String> _statusFilters = [
    'All',
    'Pending',
    'Approved',
    'Rejected',
  ];

  @override
  void initState() {
    super.initState();
    _searchController.addListener(
      () => _filter.setSearch(_searchController.text),
    );
    // The employee list tells a sub admin which requests they can decide
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final employees = context.read<EmployeeManagementProvider>();
      if (employees.allEmployees.isEmpty) employees.fetchAllEmployees();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    // Initialize the stream if not already initialized
    if (!_isInitialized) {
      _initializeStream();
      _isInitialized = true;
    }
  }

  void _initializeStream() {
    if (mounted) {
      final requestProvider = Provider.of<RequestProvider>(
        context,
        listen: false,
      );
      // Leave and comp off requests, newest first
      _filter.setStream(
        requestProvider.getAllRequestsStream().map(
          (requests) => requests
              .where(
                (r) =>
                    r.isLeaveRequest ||
                    r.isCompOffRequest ||
                    r.isAttendanceCorrection,
              )
              .toList(),
        ),
      );
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _filter.dispose();
    super.dispose();
  }

  // Filter requests based on search query and status
  List<RequestModel> _filterRequests(
    RequestFilterProvider filter,
    List<RequestModel> requests,
  ) {
    var filteredRequests = requests;

    // Filter by leave type
    filteredRequests = filteredRequests
        .where(
          (request) => request.matchesLeaveTypeFilter(filter.selectedLeaveType),
        )
        .toList();

    // Filter by status
    if (filter.selectedStatus != 'All') {
      String statusConstant;
      if (filter.selectedStatus == 'Pending') {
        statusConstant = AppConstants.statusPending;
      } else if (filter.selectedStatus == 'Approved') {
        statusConstant = AppConstants.statusApproved;
      } else {
        statusConstant = AppConstants.statusRejected;
      }

      filteredRequests = filteredRequests
          .where((request) => request.status == statusConstant)
          .toList();
    }

    // Filter by month and employee
    filteredRequests = filteredRequests
        .where(filter.matchesMonthAndEmployee)
        .toList();

    // Filter by search query (employee name)
    if (filter.searchQuery.isNotEmpty) {
      filteredRequests = filteredRequests
          .where(
            (request) =>
                request.userName.toLowerCase().contains(filter.searchQuery),
          )
          .toList();
    }

    return filteredRequests;
  }

  Widget _filterDropdown({
    required String label,
    required String value,
    required List<String> options,
    required ValueChanged<String> onChanged,
    Map<String, String> labels = const {},
  }) {
    return ConstantDropdown<String>(
      value: value,
      label: label,
      isDense: true,
      items: options,
      itemLabel: (o) => labels[o] ?? o,
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: _filter,
      child: Consumer<RequestFilterProvider>(
        builder: (context, filter, _) => _buildScreen(context, filter),
      ),
    );
  }

  Widget _buildScreen(BuildContext context, RequestFilterProvider filter) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Leave Requests',
          style: getTextTheme().titleLarge?.copyWith(
            color: ConstColors.textColor,
          ),
        ),
        actions: [
          // Add refresh button
          IconButton(
            icon: Icon(Icons.refresh, size: 24.r),
            onPressed: _initializeStream,
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: filter.stream == null
          ? const Center(child: AppLoadingIndicator(size: 40))
          : Column(
              children: [
                // Search bar
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: 16.w,
                    vertical: 16.h,
                  ),
                  child: TextField(
                    controller: _searchController,
                    decoration: InputDecoration(
                      hintText: 'Search by employee name...',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: filter.searchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear),
                              onPressed: () {
                                _searchController.clear();
                              },
                            )
                          : null,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12.r),
                      ),
                      filled: true,
                      fillColor: ConstColors.lightShade,
                    ),
                  ),
                ),

                // Status and leave type filters
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16.w),
                  child: Row(
                    children: [
                      Expanded(
                        child: _filterDropdown(
                          label: 'Status',
                          value: filter.selectedStatus,
                          options: _statusFilters,
                          onChanged: filter.setStatus,
                        ),
                      ),
                      SizedBox(width: 12.w),
                      Expanded(
                        child: _filterDropdown(
                          label: 'Type',
                          value: filter.selectedLeaveType,
                          options: _leaveTypeFilters,
                          labels: AppConstants.leaveFilterLabels,
                          onChanged: filter.setLeaveType,
                        ),
                      ),
                    ],
                  ),
                ),

                SizedBox(height: 8.h),

                // Requests list
                Expanded(
                  child: StreamBuilder<List<RequestModel>>(
                    stream: filter.stream,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Center(
                          child: AppLoadingIndicator(size: 40),
                        );
                      }

                      if (snapshot.hasError) {
                        return Center(
                          child: Text(
                            'Error loading leave requests: ${snapshot.error}',
                            style: getTextTheme().bodyMedium?.copyWith(
                              color: ConstColors.errorRed,
                            ),
                          ),
                        );
                      }

                      if (!snapshot.hasData || snapshot.data!.isEmpty) {
                        return Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.event_busy,
                                size: 80.r,
                                color: ConstColors.borderColor,
                              ),
                              SizedBox(height: 16.h),
                              Text(
                                'No leave requests found',
                                style: getTextTheme().titleMedium?.copyWith(
                                  color: ConstColors.textColorLight,
                                ),
                              ),
                            ],
                          ),
                        );
                      }

                      final allRequests = snapshot.data!;
                      final filteredRequests = _filterRequests(
                        filter,
                        allRequests,
                      );

                      // Admins and sub admins with the "approve leave
                      // requests" permission can approve or reject
                      // Each pending card is swiped: right approves, left
                      // rejects
                      final auth = context.read<AuthProvider>();
                      // A department head also decides the requests of the
                      // people in their department
                      final canApproveReject =
                          auth.can(Permissions.leaveRequests) ||
                          auth.isDepartmentHead;
                      final employees = context
                          .read<EmployeeManagementProvider>()
                          .allEmployees;
                      final subAdminIds = {
                        for (final e in employees)
                          if (e.isSubAdmin) e.id,
                      };

                      // Nobody decides their own request. An admin decides
                      // everything else; a sub admin does not decide an
                      // admin's or another sub admin's request. (The employee
                      // list holds employees and sub admins, so a requester
                      // who is not in it is an admin.)
                      bool canDecide(RequestModel request) {
                        if (!canApproveReject) return false;
                        if (request.userId == auth.userModel?.id) return false;
                        if (auth.isAdmin) return true;

                        final requester = employees
                            .where((e) => e.id == request.userId)
                            .firstOrNull;
                        final isPlainEmployee =
                            requester != null &&
                            !subAdminIds.contains(request.userId);

                        // A sub admin with the permission decides plain
                        // employees
                        if (auth.can(Permissions.leaveRequests)) {
                          return employees.isEmpty || isPlainEmployee;
                        }

                        // A department head decides plain employees of their
                        // own department
                        final myDepartment = auth.userModel?.department;
                        return auth.isDepartmentHead &&
                            isPlainEmployee &&
                            myDepartment != null &&
                            myDepartment.isNotEmpty &&
                            requester.department == myDepartment;
                      }

                      // The month and employee filters stay on screen even
                      // when nothing matches, so they can be changed back
                      return Column(
                        children: [
                          RequestExtraFilters(
                            requests: allRequests,
                            filter: filter,
                            showEmployee: true,
                          ),
                          Expanded(
                            child: filteredRequests.isEmpty
                                ? Center(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.search_off,
                                          size: 80.r,
                                          color: ConstColors.borderColor,
                                        ),
                                        SizedBox(height: 16.h),
                                        Text(
                                          'No requests match your filters',
                                          style: getTextTheme().titleMedium
                                              ?.copyWith(
                                                color:
                                                    ConstColors.textColorLight,
                                              ),
                                        ),
                                      ],
                                    ),
                                  )
                                // Under a header for each month
                                : MonthGroupedRequestList(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 10.w,
                                      vertical: 8.h,
                                    ),
                                    requests: filteredRequests,
                                    isAdmin: true,
                                    canApproveReject: canApproveReject,
                                    canDecide: canDecide,
                                  ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }
}
