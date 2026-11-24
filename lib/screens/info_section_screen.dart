import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';
import '../constants/app_theme.dart';
import '../constants/apploading_indicator.dart';
import '../constants/const_textstyle.dart';
import '../constants/constant_colors.dart';
import '../constants/constant_snackbar.dart';
import '../constants/permissions.dart';
import '../models/info_section_model.dart';
import '../providers/auth_provider.dart';
import '../providers/info_sections_provider.dart';
import '../widgets/info_sections_widgets.dart';

/// One Info card opened: its entries, newest date first. Everyone reads it. An
/// admin, or a sub admin with the company info permission, also gets the Add
/// button, sees hidden entries, and a menu to rename, hide or delete the card.
/// The card id comes in as the route argument.
class InfoSectionScreen extends StatelessWidget {
  const InfoSectionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final sectionId = Get.arguments as String;
    final canEdit = context.select<AuthProvider, bool>(
      (auth) => auth.can(Permissions.companyInfo),
    );
    final section = context.select<InfoSectionsProvider, InfoSectionModel?>(
      (p) => p.sectionById(sectionId),
    );
    final provider = context.read<InfoSectionsProvider>();

    // The card was deleted (maybe by another admin) while this page was open
    if (section == null && context.read<InfoSectionsProvider>().isLoaded) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('This card is no longer available')),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          section?.title ?? '',
          style: getTextTheme().titleLarge?.copyWith(
            color: ConstColors.textColor,
          ),
        ),
        actions: [
          if (canEdit && section != null)
            PopupMenuButton<String>(
              onSelected: (value) async {
                if (value == 'rename') {
                  await InfoSectionDialog.show(context, existing: section);
                } else if (value == 'toggle') {
                  final saved = await provider.setSectionActive(
                    section.id,
                    !section.isActive,
                  );
                  if (!saved) {
                    ConstantSnackbar.showError(title: 'Could not change');
                  }
                } else if (value == 'delete') {
                  if (context.mounted) {
                    await confirmDeleteInfoSection(
                      context,
                      section,
                      closeScreen: true,
                    );
                  }
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'rename',
                  child: Text('Edit title'),
                ),
                PopupMenuItem(
                  value: 'toggle',
                  child: Text(
                    section.isActive ? 'Hide from employees' : 'Show to employees',
                  ),
                ),
                const PopupMenuItem(value: 'delete', child: Text('Delete card')),
              ],
            ),
        ],
      ),
      backgroundColor: ConstColors.backgroundColor,
      floatingActionButton: canEdit
          ? FloatingActionButton.extended(
              onPressed: () => Get.toNamed(
                '/info_entry_editor_screen',
                arguments: {'sectionId': sectionId},
              ),
              icon: Icon(Icons.add, size: 20.r, color: ConstColors.textColor),
              label: Text(
                'Add',
                style: getTextTheme().labelLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: ConstColors.textColor,
                ),
              ),
              backgroundColor: ConstColors.primary,
              foregroundColor: ConstColors.textColor,
            )
          : null,
      body: StreamBuilder<List<InfoEntryModel>>(
        stream: provider.entries(sectionId, includeHidden: canEdit),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const Center(child: AppLoadingIndicator(size: 40));
          }
          final entries = snapshot.data ?? const <InfoEntryModel>[];
          if (entries.isEmpty) {
            return Center(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 24.w),
                child: Text(
                  canEdit
                      ? 'Nothing here yet. Tap Add to put the first information in this card.'
                      : 'Nothing has been added yet',
                  textAlign: TextAlign.center,
                  style: getTextTheme().bodyMedium?.copyWith(
                    color: ConstColors.textColorLight,
                  ),
                ),
              ),
            );
          }
          return ListView(
            padding: AppSpacing.screen,
            children: [
              for (final entry in entries) ...[
                InfoEntryCard(
                  sectionId: sectionId,
                  entry: entry,
                  canEdit: canEdit,
                ),
                SizedBox(height: 14.h),
              ],
              // Room so the Add button never covers the last card
              SizedBox(height: 70.h),
            ],
          );
        },
      ),
    );
  }
}
