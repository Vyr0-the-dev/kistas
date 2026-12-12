import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'app_colors.dart';

class AppTypography {
  AppTypography._();

  static const String editorialFamily = 'Newsreader';
  static const String monoFamily = 'JetBrainsMono';
  static const List<String> uiFallback = ['Segoe UI', 'Roboto'];
  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];

  static TextStyle editorial({
    required Color color,
    double fontSize = 26,
    FontWeight fontWeight = FontWeight.w500,
    double letterSpacing = -0.4,
    double height = 1.15,
  }) {
    return TextStyle(
      fontFamily: editorialFamily,
      fontFamilyFallback: uiFallback,
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: letterSpacing,
      height: height,
    );
  }

  static TextStyle mono({
    required Color color,
    double fontSize = 14,
    FontWeight fontWeight = FontWeight.w600,
    double letterSpacing = 0,
    double? height,
  }) {
    return TextStyle(
      fontFamily: monoFamily,
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: letterSpacing,
      height: height,
      fontFeatures: tabular,
    );
  }

  static TextStyle ui({
    required Color color,
    double fontSize = 14,
    FontWeight fontWeight = FontWeight.w500,
    double? letterSpacing,
    double? height,
    List<FontFeature>? fontFeatures,
  }) {
    final useSystemDesktop = !kIsWeb && Platform.isWindows;
    if (useSystemDesktop) {
      return TextStyle(
        fontFamily: 'Segoe UI',
        fontFamilyFallback: const ['Roboto'],
        fontSize: fontSize,
        fontWeight: fontWeight,
        color: color,
        letterSpacing: letterSpacing,
        height: height,
        fontFeatures: fontFeatures,
      );
    }
    return GoogleFonts.plusJakartaSans(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: letterSpacing,
      height: height,
      fontFeatures: fontFeatures,
    ).copyWith(fontFamilyFallback: uiFallback);
  }
}

ThemeData buildAppTheme(String themeKey) {
  final palette = AppColors.resolvePalette(themeKey);
  final isDark = palette.isDark;
  final base = isDark
      ? ThemeData.dark(useMaterial3: true)
      : ThemeData.light(useMaterial3: true);

  final colorScheme = (isDark
          ? const ColorScheme.dark()
          : const ColorScheme.light())
      .copyWith(
    primary: palette.primary,
    secondary: palette.primaryDark,
    surface: palette.surface,
    onPrimary: palette.onPrimary,
    onSecondary: palette.onPrimary,
    onSurface: palette.textPrimary,
    error: palette.danger,
    onError: Colors.white,
    outline: palette.border,
  );

  final useSystemDesktop = !kIsWeb && Platform.isWindows;
  final baseText = (useSystemDesktop
          ? base.textTheme.apply(
              fontFamily: 'Segoe UI',
              fontFamilyFallback: const ['Roboto'],
            )
          : GoogleFonts.plusJakartaSansTextTheme(base.textTheme))
      .apply(
    bodyColor: palette.textPrimary,
    displayColor: palette.textPrimary,
  );

  return base.copyWith(
    brightness: palette.brightness,
    extensions: [
      AppColorsExtension.fromPalette(palette),
    ],
    scaffoldBackgroundColor: palette.background,
    colorScheme: colorScheme,
    textTheme: baseText.copyWith(
      displayLarge: AppTypography.editorial(
        fontSize: 30,
        fontWeight: FontWeight.w500,
        color: palette.textPrimary,
        letterSpacing: -0.6,
      ),
      headlineSmall: AppTypography.editorial(
        fontSize: 22,
        fontWeight: FontWeight.w500,
        color: palette.textPrimary,
        letterSpacing: -0.3,
      ),
      titleLarge: AppTypography.editorial(
        fontSize: 20,
        fontWeight: FontWeight.w500,
        color: palette.textPrimary,
        letterSpacing: -0.25,
      ),
      titleMedium: AppTypography.ui(
        fontSize: 16,
        fontWeight: FontWeight.w700,
        color: palette.textPrimary,
      ),
      titleSmall: AppTypography.ui(
        fontSize: 14,
        fontWeight: FontWeight.w700,
        color: palette.textPrimary,
      ),
      bodyLarge: AppTypography.ui(
        fontSize: 15,
        fontWeight: FontWeight.w500,
        color: palette.textPrimary,
        height: 1.45,
      ),
      bodyMedium: AppTypography.ui(
        fontSize: 14,
        fontWeight: FontWeight.w500,
        color: palette.textPrimary,
        height: 1.45,
      ),
      bodySmall: AppTypography.ui(
        fontSize: 12.5,
        fontWeight: FontWeight.w500,
        color: palette.textSecondary,
        height: 1.4,
      ),
      labelLarge: AppTypography.ui(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: palette.textPrimary,
        fontFeatures: AppTypography.tabular,
      ),
      labelMedium: AppTypography.ui(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: palette.textSecondary,
        fontFeatures: AppTypography.tabular,
      ),
      labelSmall: AppTypography.ui(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        color: palette.textSecondary,
        fontFeatures: AppTypography.tabular,
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: palette.background,
      foregroundColor: palette.textPrimary,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: AppTypography.editorial(
        fontSize: 20,
        fontWeight: FontWeight.w500,
        color: palette.textPrimary,
      ),
      iconTheme: IconThemeData(color: palette.textPrimary),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: palette.subtleFill,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: palette.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: palette.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: palette.primary, width: 1.5),
      ),
      labelStyle: AppTypography.ui(
        fontSize: 13.5,
        fontWeight: FontWeight.w500,
        color: palette.textSecondary,
      ),
      hintStyle: AppTypography.ui(
        fontSize: 13.5,
        fontWeight: FontWeight.w400,
        color: palette.textMuted,
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: palette.subtleFill,
      selectedColor: palette.primarySoft,
      side: BorderSide(color: palette.border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      labelStyle: AppTypography.ui(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: palette.textPrimary,
      ),
      secondaryLabelStyle: AppTypography.ui(
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        color: palette.primary,
      ),
      checkmarkColor: palette.primary,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: palette.border),
      ),
      titleTextStyle: AppTypography.editorial(
        fontSize: 20,
        fontWeight: FontWeight.w500,
        color: palette.textPrimary,
      ),
      contentTextStyle: AppTypography.ui(
        fontSize: 14,
        color: palette.textSecondary,
        height: 1.45,
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        side: BorderSide(color: palette.border),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: isDark ? palette.surfaceLight : palette.textPrimary,
      contentTextStyle: AppTypography.ui(
        color: isDark ? palette.textPrimary : palette.background,
        fontWeight: FontWeight.w500,
        fontSize: 13.5,
      ),
      actionTextColor: palette.primaryLight,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      behavior: SnackBarBehavior.floating,
    ),
    cardTheme: CardThemeData(
      color: palette.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: palette.border),
      ),
    ),
    dividerTheme: DividerThemeData(
      color: palette.divider,
      thickness: 1,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return palette.onPrimary;
        return palette.textMuted;
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return palette.primary;
        return palette.subtleFill;
      }),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: FadeUpwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.windows: FadeUpwardsPageTransitionsBuilder(),
      },
    ),
    iconTheme: IconThemeData(
      color: palette.textSecondary,
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: palette.primary,
        foregroundColor: palette.onPrimary,
        elevation: 0,
        shadowColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 18),
        textStyle: AppTypography.ui(
          color: palette.onPrimary,
          fontWeight: FontWeight.w700,
          fontSize: 14,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: palette.textPrimary,
        side: BorderSide(color: palette.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
        textStyle: AppTypography.ui(
          color: palette.textPrimary,
          fontWeight: FontWeight.w600,
          fontSize: 13.5,
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: palette.primary,
        textStyle: AppTypography.ui(
          color: palette.primary,
          fontWeight: FontWeight.w700,
          fontSize: 13.5,
        ),
      ),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: palette.textSecondary,
      textColor: palette.textPrimary,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: palette.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: palette.border),
      ),
      textStyle: AppTypography.ui(
        color: palette.textPrimary,
        fontSize: 14,
        fontWeight: FontWeight.w500,
      ),
    ),
  );
}
