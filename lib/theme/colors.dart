import 'package:flutter/material.dart';

/// The whole palette. [buildAppTheme] turns it into the app's ThemeData; screens
/// use these names only where a widget needs a colour of its own.
class AppColors {
  static const Color background = Color(0xFF0E1A1F);
  static const Color surface = Color(0xFF16262D);
  static const Color border = Color(0xFF2C4049);

  /// Buttons and icons. As text on the dark background it would be only
  /// about 3:1, so links and selected labels use [accent].
  static const Color primary = Color(0xFF277A70);
  static const Color sentBubble = Color(0xFF1F5C55);

  /// Links, the active tab and anything pending.
  static const Color accent = Color(0xFFD9B382);

  static const Color textPrimary = Color(0xFFF2F4F3);
  static const Color textSecondary = Color(0xFFA7B8B9);

  /// Error text and icons.
  static const Color error = Color(0xFFE39A8F);

  /// Filled buttons that remove something, such as Block or Log out.
  static const Color danger = Color(0xFF9E4238);

  static const double cardRadius = 16;

  static BoxDecoration card({
    double radius = cardRadius,
    Color borderColor = border,
  }) => BoxDecoration(
    color: surface,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: borderColor),
  );
}
