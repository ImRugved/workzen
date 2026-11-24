import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';
import '../../constants/app_theme.dart';
import '../../constants/const_textstyle.dart';
import '../../constants/constant_button.dart';
import '../../constants/constant_colors.dart';
import '../../constants/constant_date_time_picker.dart';
import '../../constants/constant_snackbar.dart';
import '../../models/company_rules_model.dart';
import '../../models/info_section_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/info_sections_provider.dart';
import '../../providers/value_provider.dart';
import '../../utils/logger.dart';
import '../../utils/validators.dart';

/// Where an admin (or a sub admin with the company info permission) writes an
/// entry of an Info card: a title, an optional date and the text, in the same
/// rich text editor as the company rules (paste from ChatGPT keeps the
/// formatting). Opened with {sectionId} to add, plus {entry} to edit.
class InfoEntryEditorScreen extends StatefulWidget {
  const InfoEntryEditorScreen({super.key});

  @override
  State<InfoEntryEditorScreen> createState() => _InfoEntryEditorScreenState();
}

class _InfoEntryEditorScreenState extends State<InfoEntryEditorScreen> {
  final _formKey = GlobalKey<FormState>();

  late final String _sectionId;
  late final InfoEntryModel? _existing;

  late final TextEditingController _title;

  // The editor's objects (lifecycle objects, no setState)
  late final QuillController _body;
  final FocusNode _bodyFocus = FocusNode();
  final ScrollController _bodyScroll = ScrollController();

  // The date chosen (scoped state, no setState)
  late final ValueProvider<DateTime?> _date;

  @override
  void initState() {
    super.initState();
    final args = Get.arguments as Map<String, dynamic>;
    _sectionId = args['sectionId'] as String;
    _existing = args['entry'] as InfoEntryModel?;

    _title = TextEditingController(text: _existing?.title ?? '');
    _date = ValueProvider<DateTime?>(_existing?.date);
    _body = _controllerFor(_existing?.bodyJson);
  }

  // The editor, with the saved text when editing
  QuillController _controllerFor(String? bodyJson) {
    if (bodyJson == null || bodyJson.isEmpty) return QuillController.basic();
    try {
      return QuillController(
        document: Document.fromJson(jsonDecode(bodyJson) as List),
        selection: const TextSelection.collapsed(offset: 0),
      );
    } catch (e) {
      logDebug('Could not open the saved text: $e');
      return QuillController.basic();
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    _bodyFocus.dispose();
    _bodyScroll.dispose();
    _date.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    final bodyJson = jsonEncode(_body.document.toDelta().toJson());
    if (!CompanyRulesModel.hasContent(bodyJson)) {
      ConstantSnackbar.showError(title: 'Write the information');
      return;
    }

    final admin = context.read<AuthProvider>().userModel;
    final saved = await context.read<InfoSectionsProvider>().saveEntry(
      sectionId: _sectionId,
      existing: _existing,
      title: _title.text.trim(),
      bodyJson: bodyJson,
      date: _date.value,
      postedBy: admin?.name ?? 'Admin',
      adminId: admin?.id ?? '',
    );
    if (!mounted) return;
    if (saved) {
      Get.back<void>();
      ConstantSnackbar.showSuccess(
        title: _existing == null ? 'Information added' : 'Information saved',
      );
    } else {
      ConstantSnackbar.showError(title: 'Could not save. Check the internet.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _existing == null ? 'Add Information' : 'Edit Information',
          style: getTextTheme().titleLarge?.copyWith(
            color: ConstColors.textColor,
          ),
        ),
      ),
      backgroundColor: ConstColors.backgroundColor,
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: AppSpacing.screen,
            children: [
              TextFormField(
                controller: _title,
                textCapitalization: TextCapitalization.sentences,
                validator: Validators.required('a title'),
                decoration: const InputDecoration(labelText: 'Title'),
              ),
              SizedBox(height: 12.h),
              ChangeNotifierProvider.value(
                value: _date,
                child: Consumer<ValueProvider<DateTime?>>(
                  builder: (context, date, _) => ConstantDatePicker(
                    label: 'Date (optional)',
                    value: date.value,
                    format: 'dd MMM yyyy',
                    firstDate: DateTime(2000),
                    lastDate: DateTime.now().add(const Duration(days: 365 * 5)),
                    onChanged: (picked) => date.value = picked,
                  ),
                ),
              ),
              SizedBox(height: 16.h),
              Text(
                'Details',
                style: getTextTheme().titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              SizedBox(height: 6.h),
              // Formatting buttons, then the text; pasting keeps the formatting
              Container(
                color: ConstColors.white,
                child: QuillSimpleToolbar(
                  controller: _body,
                  config: const QuillSimpleToolbarConfig(
                    showFontFamily: false,
                    showSmallButton: false,
                    showInlineCode: false,
                    showCodeBlock: false,
                    showSubscript: false,
                    showSuperscript: false,
                    showSearchButton: false,
                    showListCheck: false,
                    showDirection: false,
                    multiRowsDisplay: false,
                  ),
                ),
              ),
              SizedBox(
                height: 300.h,
                child: NeuCard(
                  child: Padding(
                    padding: EdgeInsets.all(12.r),
                    child: QuillEditor(
                      controller: _body,
                      focusNode: _bodyFocus,
                      scrollController: _bodyScroll,
                      config: const QuillEditorConfig(
                        placeholder:
                            'Write or paste the information here. Anything you '
                            'want people to read.',
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(height: 16.h),
              Consumer<InfoSectionsProvider>(
                builder: (context, sections, _) => ConstantButton(
                  text: _existing == null ? 'Add' : 'Save changes',
                  isLoading: sections.isSaving,
                  onPressed: sections.isSaving ? null : _save,
                  backgroundColor: ConstColors.primary,
                  textColor: ConstColors.textColor,
                ),
              ),
              SizedBox(height: 16.h),
            ],
          ),
        ),
      ),
    );
  }
}
