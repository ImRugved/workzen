import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:provider/provider.dart';
import '../constants/apploading_indicator.dart';
import '../constants/const_textstyle.dart';
import '../constants/constant_colors.dart';
import '../constants/constant_snackbar.dart';
import '../models/reporting_manager_model.dart';
import '../providers/reporting_manager_provider.dart';

// The admins and sub admins in the dialog, who is the manager now and which
// choice is being saved. Scoped to the dialog.
class _PickerState with ChangeNotifier {
  List<({ReportingManagerModel person, bool isManager})> people = [];
  bool isLoading = true;
  bool isSaving = false;

  /// The id of the current reporting manager, or null.
  String? get currentId {
    for (final p in people) {
      if (p.isManager) return p.person.id;
    }
    return null;
  }

  Future<void> load(ReportingManagerProvider managers) async {
    people = await managers.loadCandidates();
    isLoading = false;
    notifyListeners();
  }

  // Makes [id] the only manager (or nobody when null)
  Future<bool> choose(ReportingManagerProvider managers, String? id) async {
    isSaving = true;
    notifyListeners();
    final saved = await managers.changeManager(id);
    if (saved) {
      people = [
        for (final p in people) (person: p.person, isManager: p.person.id == id),
      ];
    }
    isSaving = false;
    notifyListeners();
    return saved;
  }
}

/// Dialog of the admin profile to choose, or change, the reporting manager:
/// every admin and sub admin, one of them selected. Choosing another person
/// replaces the manager: the new name shows on every dashboard and the old one
/// stops showing. Only an admin can change it.
class ReportingManagerDialog extends StatelessWidget {
  const ReportingManagerDialog({super.key});

  static Future<void> show(BuildContext context) => showDialog(
    context: context,
    builder: (_) => const ReportingManagerDialog(),
  );

  @override
  Widget build(BuildContext context) {
    final managers = context.read<ReportingManagerProvider>();

    return ChangeNotifierProvider(
      create: (_) => _PickerState()..load(managers),
      child: Dialog(
        child: Padding(
          padding: EdgeInsets.fromLTRB(16.w, 20.h, 16.w, 8.h),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Reporting manager',
                style: getTextTheme().titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              SizedBox(height: 4.h),
              Text(
                'Choose one admin or sub admin. Their name shows on everyone\'s '
                'dashboard. Choosing someone else replaces the current one.',
                style: getTextTheme().bodySmall?.copyWith(
                  color: ConstColors.textColorLight,
                ),
              ),
              SizedBox(height: 8.h),
              Flexible(
                child: Consumer<_PickerState>(
                  builder: (context, state, _) {
                    if (state.isLoading) {
                      return Padding(
                        padding: EdgeInsets.symmetric(vertical: 24.h),
                        child: const Center(child: AppLoadingIndicator()),
                      );
                    }
                    if (state.people.isEmpty) {
                      return Padding(
                        padding: EdgeInsets.symmetric(vertical: 16.h),
                        child: Text(
                          'No admins or sub admins found',
                          style: getTextTheme().bodyMedium,
                        ),
                      );
                    }

                    Future<void> choose(String? id) async {
                      final saved = await state.choose(managers, id);
                      if (!context.mounted) return;
                      if (saved) {
                        ConstantSnackbar.showSuccess(
                          title: id == null
                              ? 'Reporting manager removed'
                              : 'Reporting manager changed',
                        );
                      } else {
                        ConstantSnackbar.showError(
                          title: 'Could not change the reporting manager',
                        );
                      }
                    }

                    return ListView(
                      shrinkWrap: true,
                      children: [
                        for (final entry in state.people)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              entry.person.name,
                              style: getTextTheme().bodyMedium,
                            ),
                            subtitle: Text(
                              '${entry.person.isAdmin ? 'Admin' : 'Sub admin'} • '
                              '${entry.person.email}',
                              style: getTextTheme().labelSmall?.copyWith(
                                color: ConstColors.textColorLight,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: Icon(
                              entry.isManager
                                  ? Icons.check_circle
                                  : Icons.radio_button_unchecked,
                              color: entry.isManager
                                  ? ConstColors.primaryDeep
                                  : ConstColors.textColorLight,
                            ),
                            onTap: state.isSaving || entry.isManager
                                ? null
                                : () => choose(entry.person.id),
                          ),
                        // Leaves nobody as the reporting manager
                        if (state.currentId != null)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              Icons.person_off_outlined,
                              size: 22.r,
                              color: ConstColors.errorRed,
                            ),
                            title: Text(
                              'No reporting manager',
                              style: getTextTheme().bodyMedium?.copyWith(
                                color: ConstColors.errorRed,
                              ),
                            ),
                            onTap: state.isSaving ? null : () => choose(null),
                          ),
                      ],
                    );
                  },
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Done'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
