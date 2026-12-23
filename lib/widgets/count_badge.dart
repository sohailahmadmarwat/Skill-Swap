import 'package:flutter/material.dart';

import '../theme/colors.dart';

/// A number on top of an icon. Nothing is drawn at zero, and large numbers
/// stop at "99+".
class CountBadge extends StatelessWidget {
  const CountBadge(this.count, {super.key, required this.child});

  final int count;
  final Widget child;

  static String label(int count) => count > 99 ? '99+' : '$count';

  @override
  // The number in a small circle on the icon
  Widget build(BuildContext context) => Badge(
    isLabelVisible: count > 0,
    backgroundColor: AppColors.accent,
    textColor: AppColors.background,
    textStyle: const TextStyle(
      fontFamily: 'Poppins',
      fontSize: 11,
      fontWeight: FontWeight.bold,
    ),
    label: Text(label(count), semanticsLabel: '${label(count)} new'),
    child: child,
  );
}

/// The same number on its own, for the end of a list row.
class CountPill extends StatelessWidget {
  const CountPill(this.count, {super.key});

  final int count;

  @override
  // Rounded background of the number
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 22),
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: AppColors.accent,
      borderRadius: BorderRadius.circular(12),
    ),
    // The number
    child: Text(
      CountBadge.label(count),
      semanticsLabel: '${CountBadge.label(count)} unread',
      textAlign: TextAlign.center,
      style: TextStyle(
        color: AppColors.background,
        fontSize: 11.5,
        fontWeight: FontWeight.bold,
      ),
    ),
  );
}
