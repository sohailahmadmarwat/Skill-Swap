import 'package:flutter/material.dart';

import '../theme/colors.dart';

/// The sun or moon button in the Home header. It opens a small menu with
/// Light, Dark and Same as phone; the choice is saved on this device.
class ThemeMenuButton extends StatelessWidget {
  const ThemeMenuButton({super.key});

  // To add or rename a choice, change this list.
  static const _choices = [
    (ThemeMode.light, Icons.light_mode_outlined, 'Light'),
    (ThemeMode.dark, Icons.dark_mode_outlined, 'Dark'),
    (ThemeMode.system, Icons.brightness_auto_outlined, 'Same as phone'),
  ];

  /// Draws the button and its menu.
  @override
  Widget build(BuildContext context) => PopupMenuButton<ThemeMode>(
    key: const ValueKey('homeThemeButton'),
    tooltip: 'Light or dark theme',
    initialValue: ThemeController.instance.value,
    onSelected: ThemeController.instance.choose,
    // The icon shows the theme in use now.
    icon: Icon(
      AppColors.isDark ? Icons.dark_mode_outlined : Icons.light_mode_outlined,
      color: AppColors.textPrimary,
    ),
    itemBuilder: (context) => [
      for (final (mode, icon, label) in _choices)
        // One row of the menu: icon, name, and a tick on the chosen one.
        PopupMenuItem(
          key: ValueKey('themeOption-${mode.name}'),
          value: mode,
          child: Row(
            children: [
              Icon(icon, color: AppColors.accent, size: 22),
              const SizedBox(width: 12),
              // Name of the choice
              Expanded(child: Text(label)),
              if (ThemeController.instance.value == mode)
                // Tick on the current choice
                Icon(
                  Icons.check_rounded,
                  color: AppColors.accent,
                  semanticLabel: 'Selected',
                ),
            ],
          ),
        ),
    ],
  );
}
