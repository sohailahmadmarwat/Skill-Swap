import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'colors.dart';

TextStyle get _bodyText => TextStyle(
  fontFamily: 'Poppins',
  color: AppColors.textSecondary,
  fontSize: 14,
  height: 1.45,
);

/// The only place the app's look is defined.
ThemeData buildAppTheme() {
  const buttonText = TextStyle(
    fontFamily: 'Poppins',
    fontSize: 14,
    fontWeight: FontWeight.w600,
  );
  const buttonPadding = EdgeInsets.symmetric(horizontal: 18, vertical: 12);
  // Every tappable control gets at least a 48x48 dp target.
  const buttonSize = Size(48, 48);
  final buttonShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(14),
  );
  OutlineInputBorder inputBorder(Color color, [double width = 1.2]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: color, width: width),
      );

  return ThemeData(
    brightness: AppColors.isDark ? Brightness.dark : Brightness.light,
    fontFamily: 'Poppins',
    scaffoldBackgroundColor: AppColors.background,
    canvasColor: AppColors.surface,
    primaryColor: AppColors.primary,
    dividerColor: AppColors.border,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    // The same quiet change on every platform, so moving between screens
    // feels like one app instead of a new page opening.
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        for (final platform in TargetPlatform.values)
          platform: SmoothPageTransitionsBuilder(),
      },
    ),
    visualDensity: VisualDensity.standard,
    colorScheme: ColorScheme(
      brightness: AppColors.isDark ? Brightness.dark : Brightness.light,
      primary: AppColors.primary,
      onPrimary: AppColors.onPrimary,
      secondary: AppColors.accent,
      onSecondary: AppColors.background,
      surface: AppColors.surface,
      onSurface: AppColors.textPrimary,
      onSurfaceVariant: AppColors.textSecondary,
      outline: AppColors.border,
      error: AppColors.error,
      onError: AppColors.background,
    ),
    // Material would otherwise tint raised surfaces with the primary colour.
    applyElevationOverlayColor: false,
    appBarTheme: AppBarTheme(
      backgroundColor: AppColors.background,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      systemOverlayStyle: AppColors.isDark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      foregroundColor: AppColors.textPrimary,
      titleTextStyle: TextStyle(
        fontFamily: 'Poppins',
        color: AppColors.textPrimary,
        fontSize: 19,
        fontWeight: FontWeight.w600,
      ),
    ),
    bottomNavigationBarTheme: BottomNavigationBarThemeData(
      backgroundColor: AppColors.surface,
      selectedItemColor: AppColors.accent,
      unselectedItemColor: AppColors.textSecondary,
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: AppColors.accent,
      indicatorColor: AppColors.accent,
      unselectedLabelColor: AppColors.textSecondary,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: AppColors.accent),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: AppColors.accent,
      selectionHandleColor: AppColors.accent,
      selectionColor: AppColors.primary.withValues(alpha: 0.4),
    ),
    cardTheme: CardThemeData(
      color: AppColors.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppColors.cardRadius),
        side: BorderSide(color: AppColors.border),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.primary,
        foregroundColor: AppColors.onPrimary,
        disabledBackgroundColor: AppColors.border,
        disabledForegroundColor: AppColors.textSecondary,
        elevation: 0,
        minimumSize: buttonSize,
        padding: buttonPadding,
        shape: buttonShape,
        textStyle: buttonText,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.textPrimary,
        backgroundColor: AppColors.surface,
        disabledForegroundColor: AppColors.textSecondary,
        minimumSize: buttonSize,
        padding: buttonPadding,
        side: BorderSide(color: AppColors.primary, width: 1.4),
        shape: buttonShape,
        textStyle: buttonText,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.accent,
        disabledForegroundColor: AppColors.textSecondary,
        minimumSize: buttonSize,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        textStyle: buttonText,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.surface,
      labelStyle: TextStyle(color: AppColors.textSecondary, fontSize: 14),
      hintStyle: TextStyle(color: AppColors.textSecondary, fontSize: 14),
      errorStyle: TextStyle(
        color: AppColors.error,
        fontSize: 12.5,
        fontWeight: FontWeight.w500,
      ),
      border: inputBorder(AppColors.border),
      enabledBorder: inputBorder(AppColors.border),
      focusedBorder: inputBorder(AppColors.accent, 1.8),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: AppColors.surface,
      actionTextColor: AppColors.accent,
      contentTextStyle: _bodyText.copyWith(color: AppColors.textPrimary),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: AppColors.border),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: AppColors.border),
      ),
      titleTextStyle: _bodyText.copyWith(
        color: AppColors.textPrimary,
        fontSize: 19,
        fontWeight: FontWeight.bold,
      ),
      contentTextStyle: _bodyText,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
    ),
    chipTheme: ChipThemeData(
      backgroundColor: AppColors.surface,
      side: BorderSide(color: AppColors.border),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: AppColors.surface,
      surfaceTintColor: Colors.transparent,
    ),
    datePickerTheme: DatePickerThemeData(
      todayForegroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? AppColors.textPrimary
            : AppColors.accent,
      ),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      textStyle: _bodyText.copyWith(
        color: AppColors.textPrimary,
        fontSize: 12.5,
      ),
    ),
  );
}

/// A short fade of the new screen over the old one. Nothing slides or zooms,
/// so the header, background and width stay where they were.
class SmoothPageTransitionsBuilder extends PageTransitionsBuilder {
  const SmoothPageTransitionsBuilder();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 180);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 140);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => FadeTransition(
    opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
    child: child,
  );
}
