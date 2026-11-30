import 'package:flutter/material.dart';
import 'package:alumni_system/shared/widgets/admin/admin_confirm_dialog.dart';

/// Asks the admin to confirm before downloading a file that lists
/// graduates by name or contact details. [what] names the file, e.g.
/// "The roster extract".
Future<bool> confirmPersonalDataExport(
  BuildContext context, {
  required String what,
}) {
  return showAdminConfirmDialog(
    context,
    title: 'This file contains personal data',
    message:
        '$what lists graduates by name and contact details. Download it '
        'only for official alumni office work, keep it in a secure place, '
        'and do not share it outside authorized staff. Personal data is '
        'protected by the Data Privacy Act of 2012 (RA 10173).',
    confirmLabel: 'Download',
    cancelLabel: 'Cancel',
    icon: Icons.privacy_tip_outlined,
  );
}
