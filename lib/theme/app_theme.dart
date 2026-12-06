import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Pure black/white monochrome palette paired with default iOS system neutral & destructive colors.
class AppColors {
  // Primary monochrome ink
  static const Color primary = Color(0xFF000000);
  static const Color primaryLight = Color(0x14767680); // iOS tertiarySystemFill
  static const Color primaryBorder = Color(0xFFD1D1D6); // iOS systemGray4
  static const Color primaryDark = Color(0xFF000000);

  // Unified monochrome accent (no custom chromatic brand color)
  static const Color accent = Color(0xFF000000);
  static const Color accentSoft = Color(0x14767680);
  static const Color accentBorder = Color(0xFFD1D1D6);

  // Default iOS system light surfaces
  static const Color background = Color(0xFFF2F2F7); // iOS systemGroupedBackground
  static const Color surface = Color(0xFFFFFFFF); // iOS systemBackground
  static const Color surfaceSoft = Color(0x14767680); // iOS tertiarySystemFill
  static const Color border = Color(0xFFE5E5EA); // iOS systemGray5

  // Default iOS label hierarchy
  static const Color textPrimary = Color(0xFF000000); // iOS label
  static const Color textSecondary = Color(0xFF636366); // iOS secondaryLabel / systemGray2
  static const Color textMuted = Color(0xFF8E8E93); // iOS systemGray

  // Monochrome status tokens
  static const Color waitBg = Color(0x14767680);
  static const Color waitText = Color(0xFF000000);

  static const Color ackBg = Color(0x14767680);
  static const Color ackText = Color(0xFF000000);

  static const Color doingBg = Color(0x14767680);
  static const Color doingText = Color(0xFF000000);

  static const Color doneBg = Color(0x14767680);
  static const Color doneText = Color(0xFF636366);

  // Default iOS system destructive red
  static const Color danger = Color(0xFFFF3B30); // iOS systemRed
  static const Color dangerBg = Color(0x14FF3B30);
  static const Color dangerBorder = Color(0x38FF3B30);

  static const Color mutedBg = Color(0x14767680);
}

class AppTheme {
  static ThemeData get light {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: AppColors.background,
      primaryColor: AppColors.primary,
      colorScheme: const ColorScheme.light(
        primary: AppColors.primary,
        onPrimary: Colors.white,
        secondary: AppColors.primary,
        onSecondary: Colors.white,
        surface: AppColors.surface,
        onSurface: AppColors.textPrimary,
        error: AppColors.danger,
      ),
      fontFamily: '.SF Pro Text',
      cupertinoOverrideTheme: const CupertinoThemeData(
        primaryColor: AppColors.primary,
        scaffoldBackgroundColor: AppColors.background,
        barBackgroundColor: Color(0xECF2F2F7),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.background,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        titleTextStyle: TextStyle(
          color: AppColors.textPrimary,
          fontSize: 16.5,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
        ),
      ),
      cardTheme: CardThemeData(
        color: AppColors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.border, width: 0.6),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surfaceSoft,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.primary, width: 1.2),
        ),
        labelStyle: const TextStyle(color: AppColors.textSecondary, fontSize: 14),
        hintStyle: const TextStyle(color: AppColors.textMuted, fontSize: 14.5),
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.border,
        thickness: 0.6,
        space: 0.6,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.primary,
        contentTextStyle: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w500),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}
