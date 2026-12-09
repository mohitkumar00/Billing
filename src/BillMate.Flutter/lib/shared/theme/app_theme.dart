import 'package:flutter/material.dart';
import '../../core/config/white_label_config.dart';
import '../../core/constants/design_tokens.dart';

ThemeData buildBillMateTheme(WhiteLabelConfig config) {
  final primary = config.primaryColor;
  final accent = config.accentColor;

  final colorScheme = ColorScheme.fromSeed(
    seedColor: primary,
    brightness: Brightness.light,
    primary: primary,
    secondary: accent,
    surface: DesignTokens.surfaceCard,
    error: DesignTokens.danger,
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: DesignTokens.surfaceBase,
    cardTheme: CardThemeData(
      color: DesignTokens.surfaceCard,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DesignTokens.radiusCard),
        side: const BorderSide(color: DesignTokens.borderSubtle, width: 1),
      ),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: DesignTokens.surfaceCard,
      foregroundColor: DesignTokens.textPrimary,
      elevation: 0,
      scrolledUnderElevation: 1,
      surfaceTintColor: Colors.transparent,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: DesignTokens.surfaceMuted,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      constraints: const BoxConstraints(minHeight: DesignTokens.minTouchTarget),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(DesignTokens.radiusButton),
        borderSide: const BorderSide(color: DesignTokens.borderSubtle),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(DesignTokens.radiusButton),
        borderSide: const BorderSide(color: DesignTokens.borderSubtle),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(DesignTokens.radiusButton),
        borderSide: BorderSide(color: primary, width: 1.8),
      ),
      hintStyle: const TextStyle(color: DesignTokens.textMuted, fontSize: 14),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: primary,
        foregroundColor: Colors.white,
        minimumSize: const Size(48, DesignTokens.minTouchTarget),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DesignTokens.radiusButton),
        ),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: DesignTokens.textPrimary,
        minimumSize: const Size(48, DesignTokens.minTouchTarget),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        side: const BorderSide(color: DesignTokens.borderSubtle),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DesignTokens.radiusButton),
        ),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: DesignTokens.surfaceMuted,
      selectedColor: DesignTokens.brandPrimarySoft,
      side: const BorderSide(color: DesignTokens.borderSubtle),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DesignTokens.radiusPill),
      ),
      labelStyle: const TextStyle(
        color: DesignTokens.textPrimary,
        fontSize: 13,
        fontWeight: FontWeight.w500,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    ),
    dividerTheme: const DividerThemeData(
      color: DesignTokens.borderSubtle,
      thickness: 1,
      space: 1,
    ),
    textTheme: const TextTheme(
      headlineSmall: TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w700,
        color: DesignTokens.textPrimary,
      ),
      titleMedium: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: DesignTokens.textPrimary,
      ),
      bodyMedium: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w500,
        color: DesignTokens.textPrimary,
      ),
      bodySmall: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w400,
        color: DesignTokens.textSecondary,
      ),
    ),
  );
}
