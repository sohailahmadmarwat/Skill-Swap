import 'package:flutter/material.dart';

import '../theme/colors.dart';

/// One consistent confirmation dialog for destructive or irreversible actions.
/// Returns true only when the user explicitly confirms.
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = 'Keep it',
  bool destructive = true,
  IconData icon = Icons.warning_amber_rounded,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    // The pop-up
    builder: (dialogContext) => AlertDialog(
      icon: Icon(
        icon,
        color: destructive ? AppColors.error : AppColors.primary,
        semanticLabel: destructive ? 'Warning' : null,
      ),
      title: Text(title),
      content: Text(message),
      actions: [
        // "Cancel" button
        TextButton(
          key: const ValueKey('confirmDialogCancel'),
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text(cancelLabel),
        ),
        // Confirm button; red when something is deleted
        ElevatedButton(
          key: const ValueKey('confirmDialogConfirm'),
          style: destructive
              ? ElevatedButton.styleFrom(
                  backgroundColor: AppColors.danger,
                  foregroundColor: AppColors.onPrimary,
                )
              : null,
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return confirmed == true;
}
