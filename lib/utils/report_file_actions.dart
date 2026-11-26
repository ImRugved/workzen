import 'dart:io';

import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:open_file/open_file.dart';
import 'package:share_plus/share_plus.dart';
import '../constants/const_textstyle.dart';
import '../constants/constant_colors.dart';
import '../constants/constant_snackbar.dart';
import 'logger.dart';

/// What to do with an exported report file.
enum _ReportAction { download, open, share }

/// After a PDF or Excel report is made, asks what to do with it: download it to
/// the phone (a "save as" dialog, so the person picks Downloads or any folder),
/// open it, or share it (mail, Drive, WhatsApp ...). Used by every export.
Future<void> showReportFileOptions(
  BuildContext context,
  File file, {
  required bool isPdf,
}) async {
  // iPad shows the share sheet as a popover and needs the spot it comes from
  final box = context.findRenderObject() as RenderBox?;
  final shareOrigin = box == null || !box.hasSize
      ? null
      : box.localToGlobal(Offset.zero) & box.size;

  final action = await showModalBottomSheet<_ReportAction>(
    context: context,
    backgroundColor: ConstColors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16.r)),
    ),
    builder: (sheet) => SafeArea(
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 12.h),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(16.w, 4.h, 16.w, 8.h),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  isPdf ? 'PDF is ready' : 'Excel sheet is ready',
                  style: getTextTheme().titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
            ListTile(
              leading: const Icon(
                Icons.download_outlined,
                color: ConstColors.primaryDeep,
              ),
              title: const Text('Download to phone'),
              subtitle: const Text('Choose where to save it, e.g. Downloads'),
              onTap: () => Navigator.pop(sheet, _ReportAction.download),
            ),
            ListTile(
              leading: const Icon(
                Icons.open_in_new,
                color: ConstColors.primaryDeep,
              ),
              title: const Text('Open'),
              onTap: () => Navigator.pop(sheet, _ReportAction.open),
            ),
            ListTile(
              leading: const Icon(
                Icons.share_outlined,
                color: ConstColors.primaryDeep,
              ),
              title: const Text('Share'),
              subtitle: const Text('Mail, Drive, WhatsApp ...'),
              onTap: () => Navigator.pop(sheet, _ReportAction.share),
            ),
          ],
        ),
      ),
    ),
  );
  if (action == null) return;

  final extension = isPdf ? 'pdf' : 'xlsx';
  final mime = isPdf
      ? 'application/pdf'
      : 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

  try {
    switch (action) {
      case _ReportAction.download:
        final name = file.uri.pathSegments.last.replaceAll('.$extension', '');
        final saved = await FileSaver.instance.saveAs(
          name: name,
          filePath: file.path,
          fileExtension: extension,
          mimeType: isPdf ? MimeType.pdf : MimeType.microsoftExcel,
        );
        // null when the person closed the dialog without saving
        if (saved != null) {
          ConstantSnackbar.showSuccess(title: 'Saved to your phone');
        }
      case _ReportAction.open:
        await OpenFile.open(file.path);
      case _ReportAction.share:
        await SharePlus.instance.share(
          ShareParams(
            title: 'Attendance report',
            subject: 'Attendance report',
            files: [XFile(file.path, mimeType: mime)],
            sharePositionOrigin: shareOrigin,
          ),
        );
    }
  } catch (e) {
    logDebug('Could not $action the report: $e');
    ConstantSnackbar.showError(title: 'Could not complete that');
  }
}
