import 'package:flutter/material.dart';

import '../theme/colors.dart';

/// The single status vocabulary used for swap requests and sessions.
/// Every status pairs a colour with an icon AND a word, so meaning never
/// depends on colour alone.
enum AppStatus {
  sending('Sending', Icons.schedule_send_outlined, _secondary),
  pending('Pending', Icons.hourglass_top_rounded, _accent),
  expired('Expired', Icons.timer_off_outlined, _secondary),
  accepted('Accepted', Icons.check_circle_outline, _primary),
  declined('Declined', Icons.cancel_outlined, _error),
  cancelled('Cancelled', Icons.block_outlined, _secondary),
  completed('Completed', Icons.task_alt_rounded, _secondary);

  const AppStatus(this.label, this.icon, this._color);

  final String label;
  final IconData icon;
  final Color Function() _color;

  Color get color => _color();
}

Color _secondary() => AppColors.textSecondary;
Color _accent() => AppColors.accent;
Color _primary() => AppColors.textPrimary;
Color _error() => AppColors.error;

/// A small rounded label with the icon and word of a status.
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
      // Rounded background in a light tint of the status colour
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: status.color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: status.color.withValues(alpha: 0.5)),
        ),
        // Icon and word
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
