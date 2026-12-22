import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One full set of colours. The app has a light one (white background) and a
/// dark one (black background).
class AppPalette {
  const AppPalette({
    required this.brightness,
    required this.background,
    required this.surface,
    required this.border,
    required this.primary,
    required this.sentBubble,
    required this.accent,
    required this.textPrimary,
    required this.textSecondary,
    required this.error,
    required this.danger,
  });

  final Brightness brightness;
  final Color background;
  final Color surface;
  final Color border;
  final Color primary;
  final Color sentBubble;
  final Color accent;
  final Color textPrimary;
  final Color textSecondary;
  final Color error;
  final Color danger;

  static const dark = AppPalette(
    brightness: Brightness.dark,
    background: Color(0xFF000000),
    surface: Color(0xFF111B1E),
    border: Color(0xFF283A40),
    primary: Color(0xFF277A70),
    sentBubble: Color(0xFF1F5C55),
    accent: Color(0xFFD9B382),
    textPrimary: Color(0xFFF2F4F3),
    textSecondary: Color(0xFFA7B8B9),
    error: Color(0xFFE39A8F),
    danger: Color(0xFF9E4238),
  );

  /// Text colours keep at least 4.5:1 against white.
  static const light = AppPalette(
    brightness: Brightness.light,
    background: Color(0xFFFFFFFF),
    surface: Color(0xFFF2F6F6),
    border: Color(0xFFD3DDDE),
    primary: Color(0xFF237066),
    sentBubble: Color(0xFFD4EEE9),
    accent: Color(0xFF8A5A14),
    textPrimary: Color(0xFF0F1E21),
    textSecondary: Color(0xFF4D6164),
    error: Color(0xFFB3261E),
    danger: Color(0xFFA63A30),
  );
}

/// Light, dark, or whatever the phone uses. Saved on this device.
class ThemeController extends ValueNotifier<ThemeMode> {
  ThemeController._() : super(ThemeMode.system);

  static final ThemeController instance = ThemeController._();
  static const _key = 'skillswap.themeMode';

  bool get isDark => switch (value) {
    ThemeMode.dark => true,
    ThemeMode.light => false,
    ThemeMode.system =>
      PlatformDispatcher.instance.platformBrightness == Brightness.dark,
  };

  /// The phone switched between light and dark.
  void platformBrightnessChanged() {
    if (value == ThemeMode.system) notifyListeners();
  }

  AppPalette get palette => isDark ? AppPalette.dark : AppPalette.light;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_key);
      value = ThemeMode.values.firstWhere(
        (mode) => mode.name == saved,
        orElse: () => ThemeMode.system,
      );
    } catch (error) {
      debugPrint('Theme choice unavailable: $error');
    }
  }

  Future<void> choose(ThemeMode mode) async {
    value = mode;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, mode.name);
    } catch (error) {
      debugPrint('Theme choice not saved: $error');
    }
  }
}

/// The current palette. [buildAppTheme] turns it into the app's ThemeData;
/// screens use these names only where a widget needs a colour of its own.
class AppColors {
  static AppPalette get _p => ThemeController.instance.palette;

  static bool get isDark => _p.brightness == Brightness.dark;

  static Color get background => _p.background;
  static Color get surface => _p.surface;
  static Color get border => _p.border;

  /// Buttons and icons. Links and selected labels use [accent].
  static Color get primary => _p.primary;
  static Color get sentBubble => _p.sentBubble;

  /// Text and icons on [primary] or [danger].
  static const Color onPrimary = Color(0xFFFFFFFF);

  /// Links, the active tab and anything pending.
  static Color get accent => _p.accent;

  static Color get textPrimary => _p.textPrimary;
  static Color get textSecondary => _p.textSecondary;

  /// Error text and icons.
  static Color get error => _p.error;

  /// Filled buttons that remove something, such as Block or Log out.
  static Color get danger => _p.danger;

  static const double cardRadius = 16;

  static BoxDecoration card({double radius = cardRadius, Color? borderColor}) =>
      BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor ?? border),
      );
}
