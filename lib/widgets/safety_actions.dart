import 'package:flutter/material.dart';

import '../models/security_report.dart';
import '../models/student.dart';
import '../services/cloud_firestore_services.dart';
import '../services/user_preferences.dart';
import '../theme/colors.dart';
import '../utils/friendly_errors.dart';
import 'confirm_dialog.dart';

/// Shared Report / Block actions so they look and behave the same on the
/// profile screen and inside a chat.
class SafetyActions {
  const SafetyActions._();

  static void _snack(
    BuildContext context,
    String message, {
    SnackBarAction? action,
  }) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), action: action));
  }

  static Future<void> report(
    BuildContext context,
    Student target, {
    CloudFirestoreService? service,
  }) async {
    final targetUid = target.id;
    if (targetUid == null || targetUid.isEmpty) return;

    var selectedCategory = SecurityReportCategory.spam;
    String? reasonError;
    final reasonController = TextEditingController();
    final submitted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          icon: const Icon(
            Icons.flag_outlined,
            color: AppColors.error,
            semanticLabel: 'Report',
          ),
          title: Text('Report ${target.name}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Reports are private. A SkillSwap admin will review it — '
                  'the student is not told who reported them.',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'What happened?',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: SecurityReportCategory.values
                      .map(
                        (cat) => ChoiceChip(
                          label: Text(cat.label),
                          selected: selectedCategory == cat,
                          onSelected: (_) =>
                              setDialogState(() => selectedCategory = cat),
                        ),
                      )
                      .toList(growable: false),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('reportReasonInput'),
                  controller: reasonController,
                  maxLines: 3,
                  maxLength: SecurityReport.maxReasonLength,
                  onChanged: (_) {
                    if (reasonError != null) {
                      setDialogState(() => reasonError = null);
                    }
                  },
                  decoration: InputDecoration(
                    labelText: 'Details (required)',
                    hintText: 'Describe what happened...',
                    errorText: reasonError,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              key: const ValueKey('submitReportButton'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.danger,
                foregroundColor: AppColors.textPrimary,
              ),
              onPressed: () {
                if (reasonController.text.trim().length < 5) {
                  setDialogState(
                    () => reasonError =
                        'Add a few words (at least 5 characters) so an admin '
                        'can understand the problem.',
                  );
                  return;
                }
                Navigator.pop(dialogContext, true);
              },
              child: const Text('Submit Report'),
            ),
          ],
        ),
      ),
    );
    final reason = reasonController.text.trim();
    reasonController.dispose();
    if (submitted != true || reason.isEmpty || !context.mounted) return;

    try {
      await (service ?? CloudFirestoreService()).submitSecurityReport(
        targetUid: targetUid,
        category: selectedCategory,
        reason: reason,
      );
      if (!context.mounted) return;
      _snack(
        context,
        'Report sent. Thank you — an admin will review it. You can also block '
        '${target.name} from the same menu.',
      );
    } catch (error) {
      if (!context.mounted) return;
      _snack(context, friendlyError(error, action: 'send the report'));
    }
  }

  /// Blocks after confirmation; offers Undo. Returns true if now blocked.
  static Future<bool> block(BuildContext context, Student target) async {
    final uid = target.id;
    if (uid == null || uid.isEmpty) return false;
    final confirmed = await showConfirmDialog(
      context,
      title: 'Block ${target.name}?',
      message:
          'They will be hidden from your Home, Search and Matches. Neither of '
          'you can send requests, messages or session proposals to the other. '
          'They are not told. You can unblock them any time in Account & '
          'Privacy.',
      confirmLabel: 'Block',
      cancelLabel: 'Cancel',
      icon: Icons.block_rounded,
    );
    if (!confirmed || !context.mounted) return false;
    try {
      await UserPreferences.instance.block(uid);
    } catch (error) {
      if (context.mounted) {
        _snack(context, friendlyError(error, action: 'block ${target.name}'));
      }
      return false;
    }
    if (!context.mounted) return true;
    _snack(
      context,
      '${target.name} is blocked.',
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () => UserPreferences.instance
            .unblock(uid)
            .catchError((Object error) => debugPrint('Undo failed: $error')),
      ),
    );
    return true;
  }

  static Future<void> unblock(BuildContext context, Student target) async {
    final uid = target.id;
    if (uid == null) return;
    try {
      await UserPreferences.instance.unblock(uid);
    } catch (error) {
      if (context.mounted) {
        _snack(context, friendlyError(error, action: 'unblock ${target.name}'));
      }
      return;
    }
    if (!context.mounted) return;
    _snack(context, '${target.name} is unblocked.');
  }
}
