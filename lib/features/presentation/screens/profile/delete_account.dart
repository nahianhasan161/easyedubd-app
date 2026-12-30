import 'package:easyedubd_app/core/config/app_config.dart';
import 'package:easyedubd_app/core/services/support_contact.dart';
import 'package:easyedubd_app/shared/widgets/confirm_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Asks support to delete the account. Nothing is deleted from the app:
/// paid enrollments hang on the account, so an admin confirms first.
Future<void> requestAccountDeletion(
  BuildContext context,
  WidgetRef ref, {
  required String email,
}) async {
  final confirmed = await showConfirmDialog(
    context,
    title: 'Delete account?',
    content:
        'This opens WhatsApp with a deletion request to our team. After we '
        'confirm it with you, your profile, progress and access to all paid '
        'courses are removed for good.',
    confirmLabel: 'Request deletion',
    isDestructive: true,
  );
  if (!confirmed || !context.mounted) return;

  final config = await ref.read(appConfigProvider.future);
  final opened = await openWhatsApp(
    config.supportWhatsapp,
    'Hello, please delete my Easy Education account. Account email: $email',
  );
  if (!opened && context.mounted) context.push('/contact');
}
