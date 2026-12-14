import 'package:flutter/material.dart';

import '../theme/colors.dart';

/// The single status vocabulary used for swap requests and sessions.
/// Every status pairs a colour with an icon AND a word, so meaning never
/// depends on colour alone.
enum AppStatus {
  sending('Sending', Icons.schedule_send_outlined, AppColors.textSecondary),
  pending('Pending', Icons.hourglass_top_rounded, AppColors.accentGold),
  accepted('Accepted', Icons.check_circle_outline, AppColors.accentCyan),
  declined('Declined', Icons.cancel_outlined, AppColors.accentPink),
  cancelled('Cancelled', Icons.block_outlined, AppColors.textMuted),
  completed('Completed', Icons.task_alt_rounded, AppColors.accentGold);

  const AppStatus(this.label, this.icon, this.color);

  final String label;
  final IconData icon;
  final Color color;
}

class StatusBadge extends StatelessWidget {
  const StatusBadge(this.status, {super.key, this.labelOverride});

  final AppStatus status;
  final String? labelOverride;

  @override
  Widget build(BuildContext context) {
    final label = labelOverride ?? status.label;
    return Semantics(
      label: 'Status: $label',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: status.color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: status.color.withValues(alpha: 0.5)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(status.icon, size: 13, color: status.color),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: status.color,
                fontSize: 11.5,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
