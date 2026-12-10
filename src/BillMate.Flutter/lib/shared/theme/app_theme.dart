import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/config/white_label_config.dart';
import '../../core/constants/design_tokens.dart';

/// Global theme mode provider (Minimal SaaS Light default, toggleable to Dark).
final themeModeProvider = StateProvider<ThemeMode>((ref) => ThemeMode.light);

@immutable
class BillMatePalette extends ThemeExtension<BillMatePalette> {
  final Color surfaceBase;
  final Color surfaceCard;
  final Color surfaceElevated;
  final Color surfaceMuted;
  final Color surfaceSidebar;
  final Color borderSubtle;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color primarySoft;
  final List<BoxShadow> cardShadow;
  final bool isDark;

  const BillMatePalette({
    required this.surfaceBase,
    required this.surfaceCard,
    required this.surfaceElevated,
    required this.surfaceMuted,
    required this.surfaceSidebar,
    required this.borderSubtle,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.primarySoft,
    required this.cardShadow,
    required this.isDark,
  });

  static const light = BillMatePalette(
    surfaceBase: DesignTokens.surfaceBase,
    surfaceCard: DesignTokens.surfaceCard,
    surfaceElevated: DesignTokens.surfaceElevated,
    surfaceMuted: DesignTokens.surfaceMuted,
    surfaceSidebar: DesignTokens.surfaceSidebar,
    borderSubtle: DesignTokens.borderSubtle,
    textPrimary: DesignTokens.textPrimary,
    textSecondary: DesignTokens.textSecondary,
    textMuted: DesignTokens.textMuted,
    primarySoft: DesignTokens.brandPrimarySoft,
    cardShadow: DesignTokens.cardShadow,
    isDark: false,
  );

  static const dark = BillMatePalette(
    surfaceBase: DesignTokens.darkSurfaceBase,
    surfaceCard: DesignTokens.darkSurfaceCard,
    surfaceElevated: DesignTokens.darkSurfaceElevated,
    surfaceMuted: DesignTokens.darkSurfaceMuted,
    surfaceSidebar: DesignTokens.darkSurfaceSidebar,
    borderSubtle: DesignTokens.darkBorderSubtle,
    textPrimary: DesignTokens.darkTextPrimary,
    textSecondary: DesignTokens.darkTextSecondary,
    textMuted: DesignTokens.darkTextMuted,
    primarySoft: DesignTokens.brandPrimaryDarkSoft,
    cardShadow: DesignTokens.darkCardShadow,
    isDark: true,
  );

  @override
  BillMatePalette copyWith({
    Color? surfaceBase,
    Color? surfaceCard,
    Color? surfaceElevated,
    Color? surfaceMuted,
    Color? surfaceSidebar,
    Color? borderSubtle,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? primarySoft,
    List<BoxShadow>? cardShadow,
    bool? isDark,
  }) {
    return BillMatePalette(
      surfaceBase: surfaceBase ?? this.surfaceBase,
      surfaceCard: surfaceCard ?? this.surfaceCard,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      surfaceMuted: surfaceMuted ?? this.surfaceMuted,
      surfaceSidebar: surfaceSidebar ?? this.surfaceSidebar,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      primarySoft: primarySoft ?? this.primarySoft,
      cardShadow: cardShadow ?? this.cardShadow,
      isDark: isDark ?? this.isDark,
    );
  }

  @override
  BillMatePalette lerp(ThemeExtension<BillMatePalette>? other, double t) {
    if (other is! BillMatePalette) return this;
    return BillMatePalette(
      surfaceBase: Color.lerp(surfaceBase, other.surfaceBase, t)!,
      surfaceCard: Color.lerp(surfaceCard, other.surfaceCard, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      surfaceMuted: Color.lerp(surfaceMuted, other.surfaceMuted, t)!,
      surfaceSidebar: Color.lerp(surfaceSidebar, other.surfaceSidebar, t)!,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      primarySoft: Color.lerp(primarySoft, other.primarySoft, t)!,
      cardShadow: t < 0.5 ? cardShadow : other.cardShadow,
      isDark: t < 0.5 ? isDark : other.isDark,
    );
  }
}

extension BillMateThemeContext on BuildContext {
  BillMatePalette get bm =>
      Theme.of(this).extension<BillMatePalette>() ?? BillMatePalette.light;
}

ThemeData buildBillMateTheme(WhiteLabelConfig config) =>
    _buildTheme(config, Brightness.light);

ThemeData buildBillMateDarkTheme(WhiteLabelConfig config) =>
    _buildTheme(config, Brightness.dark);

ThemeData _buildTheme(WhiteLabelConfig config, Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  final palette = isDark ? BillMatePalette.dark : BillMatePalette.light;
  final primary = isDark ? const Color(0xFF3B82F6) : config.primaryColor;
  final accent = config.accentColor;

  final colorScheme = ColorScheme.fromSeed(
    seedColor: primary,
    brightness: brightness,
    primary: primary,
    secondary: accent,
    surface: palette.surfaceCard,
    error: DesignTokens.danger,
  );

  final interFontFamily = GoogleFonts.inter().fontFamily;

  final baseTextTheme = TextTheme(
    headlineMedium: TextStyle(
      fontFamily: interFontFamily,
      fontSize: 28,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.6,
      color: palette.textPrimary,
    ),
    headlineSmall: TextStyle(
      fontFamily: interFontFamily,
      fontSize: 22,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.4,
      color: palette.textPrimary,
    ),
    titleLarge: TextStyle(
      fontFamily: interFontFamily,
      fontSize: 18,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.3,
      color: palette.textPrimary,
    ),
    titleMedium: TextStyle(
      fontFamily: interFontFamily,
      fontSize: 15,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.2,
      color: palette.textPrimary,
    ),
    bodyMedium: TextStyle(
      fontFamily: interFontFamily,
      fontSize: 14,
      fontWeight: FontWeight.w400,
      color: palette.textPrimary,
    ),
    bodySmall: TextStyle(
      fontFamily: interFontFamily,
      fontSize: 12.5,
      fontWeight: FontWeight.w400,
      color: palette.textSecondary,
    ),
    labelSmall: TextStyle(
      fontFamily: interFontFamily,
      fontSize: 11,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.4,
      color: palette.textMuted,
    ),
  );

  return ThemeData(
    useMaterial3: true,
    fontFamily: interFontFamily,
    brightness: brightness,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: palette.surfaceBase,
    extensions: [palette],
    cardTheme: CardThemeData(
      color: palette.surfaceCard,
      elevation: 0,
      shadowColor: Colors.transparent,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: palette.borderSubtle, width: 1),
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: palette.surfaceCard,
      foregroundColor: palette.textPrimary,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: palette.surfaceCard,
      surfaceTintColor: Colors.transparent,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: palette.surfaceCard,
      surfaceTintColor: Colors.transparent,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: palette.surfaceCard,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      constraints: const BoxConstraints(minHeight: 44),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: palette.borderSubtle),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: palette.borderSubtle),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: primary, width: 1.5),
      ),
      hintStyle: TextStyle(color: palette.textMuted, fontSize: 13.5),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: primary,
        foregroundColor: Colors.white,
        elevation: 0,
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: const TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: palette.textPrimary,
        backgroundColor: palette.surfaceCard,
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        side: BorderSide(color: palette.borderSubtle),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: palette.surfaceMuted,
      selectedColor: palette.primarySoft,
      side: BorderSide(color: palette.borderSubtle),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DesignTokens.radiusPill),
      ),
      labelStyle: TextStyle(
        color: palette.textPrimary,
        fontSize: 12.5,
        fontWeight: FontWeight.w500,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    ),
    dividerTheme: DividerThemeData(
      color: palette.borderSubtle,
      thickness: 1,
      space: 1,
    ),
    textTheme: baseTextTheme,
  );
}
