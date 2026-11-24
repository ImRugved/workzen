import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../constants/app_theme.dart';
import '../constants/const_textstyle.dart';
import '../constants/constant_colors.dart';
import '../constants/constant_snackbar.dart';
import '../constants/constant_textfield.dart';
import '../models/info_section_model.dart';
import '../providers/auth_provider.dart';
import '../providers/info_sections_provider.dart';
import '../utils/validators.dart';
import 'app_dialog_card.dart';
import 'rich_text_view.dart';

/// The cards an admin added to the Info tab, one under another. Employees see
/// the ones that are not hidden; an editor also sees hidden ones, dimmed.
/// Tapping a card opens its entries.
class InfoSectionsList extends StatelessWidget {
  final bool canEdit;

  const InfoSectionsList({super.key, required this.canEdit});

  @override
  Widget build(BuildContext context) {
    final sections = context.select<InfoSectionsProvider, List<InfoSectionModel>>(
      (p) => p.sections,
    );
    final shown = canEdit ? sections : sections.where((s) => s.isActive);

    return Column(
      children: [
        for (final section in shown) ...[
          _InfoSectionCard(section: section, canEdit: canEdit),
          SizedBox(height: 16.h),
        ],
      ],
    );
  }
}

/// Asks before deleting an Info card with everything inside it, then deletes
/// it. [closeScreen] also leaves the card's own screen afterwards. Shared by
/// the Info list and the card's screen.
Future<void> confirmDeleteInfoSection(
  BuildContext context,
  InfoSectionModel section, {
  bool closeScreen = false,
}) async {
  final sections = context.read<InfoSectionsProvider>();
  final confirm = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AppDialogCard(
      icon: Icons.delete_outline,
      iconColor: ConstColors.errorRed,
      title: 'Delete this card?',
      message:
          '"${section.title}" and everything inside it is removed for '
          'everyone. This cannot be undone. To keep it, hide it instead.',
      confirmLabel: 'Delete',
      confirmColor: ConstColors.errorRed,
      onCancel: () => Navigator.of(dialogContext).pop(false),
      onConfirm: () => Navigator.of(dialogContext).pop(true),
    ),
  );
  if (confirm != true) return;

  final deleted = await sections.deleteSection(section.id);
  if (deleted) {
    if (closeScreen) Get.back<void>();
    ConstantSnackbar.showSuccess(title: 'Info card deleted');
  } else {
    ConstantSnackbar.showError(title: 'Could not delete the card');
  }
}

class _InfoSectionCard extends StatelessWidget {
  final InfoSectionModel section;
  final bool canEdit;

  const _InfoSectionCard({required this.section, this.canEdit = false});

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: section.isActive ? 1 : 0.6,
      child: NeuCard(
        onTap: () => Get.toNamed('/info_section_screen', arguments: section.id),
        padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 14.h),
        child: Row(
          children: [
            Icon(Icons.article_outlined, color: ConstColors.primary, size: 26.r),
            SizedBox(width: 12.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    section.title,
                    style: getTextTheme().titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: ConstColors.textColor,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (section.description != null) ...[
                    SizedBox(height: 2.h),
                    Text(
                      section.description!,
                      style: getTextTheme().bodySmall?.copyWith(
                        color: ConstColors.textColorLight,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  if (!section.isActive) ...[
                    SizedBox(height: 2.h),
                    Text(
                      'Hidden from employees',
                      style: getTextTheme().labelSmall?.copyWith(
                        color: ConstColors.inProgressOrange,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            // An editor can delete the card from here
            if (canEdit)
              IconButton(
                tooltip: 'Delete card',
                icon: Icon(
                  Icons.delete_outline,
                  size: 22.r,
                  color: ConstColors.errorRed,
                ),
                onPressed: () => confirmDeleteInfoSection(context, section),
              ),
            Icon(
              Icons.arrow_forward_ios,
              size: 16.r,
              color: ConstColors.textColorLight,
            ),
          ],
        ),
      ),
    );
  }
}

/// Dialog to add an Info card (a title and an optional line), or to rename
/// [existing]. Owns only its text controllers and form key.
class InfoSectionDialog extends StatefulWidget {
  final InfoSectionModel? existing;

  const InfoSectionDialog({super.key, this.existing});

  static Future<void> show(BuildContext context, {InfoSectionModel? existing}) =>
      showDialog(
        context: context,
        builder: (_) => InfoSectionDialog(existing: existing),
      );

  @override
  State<InfoSectionDialog> createState() => _InfoSectionDialogState();
}

class _InfoSectionDialogState extends State<InfoSectionDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _title = TextEditingController(
    text: widget.existing?.title ?? '',
  );
  late final TextEditingController _description = TextEditingController(
    text: widget.existing?.description ?? '',
  );

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final sections = context.read<InfoSectionsProvider>();
    final adminId = context.read<AuthProvider>().userModel?.id ?? '';
    final description = _description.text.trim();

    final saved = widget.existing == null
        ? await sections.addSection(
            title: _title.text.trim(),
            description: description.isEmpty ? null : description,
            adminId: adminId,
          )
        : await sections.updateSection(
            widget.existing!.id,
            title: _title.text.trim(),
            description: description.isEmpty ? null : description,
          );
    if (!mounted) return;

    if (saved) {
      Navigator.of(context).pop();
      ConstantSnackbar.showSuccess(
        title: widget.existing == null ? 'Info card added' : 'Info card saved',
      );
    } else {
      ConstantSnackbar.showError(title: 'Could not save the info card');
    }
  }

  @override
  Widget build(BuildContext context) {
    final saving = context.select<InfoSectionsProvider, bool>((p) => p.isSaving);

    return AppDialogCard(
      icon: Icons.post_add_outlined,
      title: widget.existing == null ? 'New info card' : 'Edit info card',
      message:
          'The card shows on everyone\'s Info tab. Tap it afterwards to add '
          'the information inside.',
      confirmLabel: 'Save',
      isBusy: saving,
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
                controller: _title,
                customText: 'Title (for example Office policies)',
                validator: Validators.required('a title'),
              ),
              SizedBox(height: 12.h),
              ConstTextField(
                controller: _description,
                customText: 'One line about it (optional)',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One entry of a card: title, date and the formatted text. An editor gets a
/// menu to edit, hide or delete it.
class InfoEntryCard extends StatelessWidget {
  final String sectionId;
  final InfoEntryModel entry;
  final bool canEdit;

  const InfoEntryCard({
    super.key,
    required this.sectionId,
    required this.entry,
    required this.canEdit,
  });

  Future<void> _delete(BuildContext context) async {
    final sections = context.read<InfoSectionsProvider>();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AppDialogCard(
        icon: Icons.delete_outline,
        iconColor: ConstColors.errorRed,
        title: 'Delete this entry?',
        message: '"${entry.title}" is removed for everyone.',
        confirmLabel: 'Delete',
        confirmColor: ConstColors.errorRed,
        onCancel: () => Navigator.of(dialogContext).pop(false),
        onConfirm: () => Navigator.of(dialogContext).pop(true),
      ),
    );
    if (confirm != true) return;
    final deleted = await sections.deleteEntry(sectionId, entry.id);
    if (!deleted) ConstantSnackbar.showError(title: 'Could not delete');
  }

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: entry.isActive ? 1 : 0.6,
      child: NeuCard(
        padding: EdgeInsets.all(14.r),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    entry.title,
                    style: getTextTheme().titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: ConstColors.textColor,
                    ),
                  ),
                ),
                if (canEdit)
                  PopupMenuButton<String>(
                    onSelected: (value) async {
                      final sections = context.read<InfoSectionsProvider>();
                      if (value == 'edit') {
                        Get.toNamed(
                          '/info_entry_editor_screen',
                          arguments: {'sectionId': sectionId, 'entry': entry},
                        );
                      } else if (value == 'toggle') {
                        final saved = await sections.setEntryActive(
                          sectionId,
                          entry.id,
                          !entry.isActive,
                        );
                        if (!saved) {
                          ConstantSnackbar.showError(title: 'Could not change');
                        }
                      } else if (value == 'delete') {
                        if (context.mounted) await _delete(context);
                      }
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'edit', child: Text('Edit')),
                      PopupMenuItem(
                        value: 'toggle',
                        child: Text(entry.isActive ? 'Hide' : 'Show'),
                      ),
                      const PopupMenuItem(
                        value: 'delete',
                        child: Text('Delete'),
                      ),
                    ],
                  ),
              ],
            ),
            SizedBox(height: 2.h),
            Row(
              children: [
                Icon(
                  Icons.event_outlined,
                  size: 14.r,
                  color: ConstColors.textColorLight,
                ),
                SizedBox(width: 4.w),
                Text(
                  DateFormat('dd MMM yyyy').format(entry.shownDate),
                  style: getTextTheme().labelSmall?.copyWith(
                    color: ConstColors.textColorLight,
                  ),
                ),
                if (!entry.isActive) ...[
                  SizedBox(width: 8.w),
                  Text(
                    'Hidden',
                    style: getTextTheme().labelSmall?.copyWith(
                      color: ConstColors.inProgressOrange,
                    ),
                  ),
                ],
              ],
            ),
            SizedBox(height: 10.h),
            RichTextView(contentJson: entry.bodyJson),
          ],
        ),
      ),
    );
  }
}
