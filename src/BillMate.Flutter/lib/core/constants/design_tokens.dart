import 'package:flutter/material.dart';

/// Design tokens for BillMate POS (Light & Slate/Cobalt Dark surfaces).
abstract final class DesignTokens {
  // Light Surfaces (Minimal SaaS: off-white canvas + crisp white cards & sidebar)
  static const Color surfaceBase = Color(0xFFF8FAFC);
  static const Color surfaceCard = Color(0xFFFFFFFF);
  static const Color surfaceElevated = Color(0xFFFFFFFF);
  static const Color surfaceMuted = Color(0xFFF1F5F9);
  static const Color surfaceSidebar = Color(0xFFFFFFFF);
  static const Color borderSubtle = Color(0xFFE2E8F0);

  // Dark Surfaces (optional toggle)
  static const Color darkSurfaceBase = Color(0xFF09090B);
  static const Color darkSurfaceCard = Color(0xFF111115);
  static const Color darkSurfaceElevated = Color(0xFF18181D);
  static const Color darkSurfaceMuted = Color(0xFF1F2028);
  static const Color darkSurfaceSidebar = Color(0xFF0C0C0F);
  static const Color darkBorderSubtle = Color(0xFF27272A);

  // Brand defaults (overridden at runtime via WhiteLabelConfig)
  static const Color brandPrimaryDefault = Color(0xFF4F46E5);
  static const Color brandPrimarySoft = Color(0xFFEEF2FF);
  static const Color brandPrimaryDarkSoft = Color(0xFF1E1B4B);
  static const Color brandAccentDefault = Color(0xFF2563EB);

  // Text (Dark navy/slate typography)
  static const Color textPrimary = Color(0xFF0F172A);
  static const Color textSecondary = Color(0xFF475569);
  static const Color textMuted = Color(0xFF64748B);

  // Text (Dark mode)
  static const Color darkTextPrimary = Color(0xFFF8FAFC);
  static const Color darkTextSecondary = Color(0xFF94A3B8);
  static const Color darkTextMuted = Color(0xFF64748B);

  // Subtle hairline shadow (Minimal SaaS relies on 1px borders, not heavy shadows)
  static const List<BoxShadow> cardShadow = [
    BoxShadow(
      color: Color(0x050F172A),
      blurRadius: 6,
      offset: Offset(0, 1),
    ),
  ];

  static const List<BoxShadow> darkCardShadow = [
    BoxShadow(
      color: Color(0x22000000),
      blurRadius: 8,
      offset: Offset(0, 2),
    ),
  ];

  // Semantic status
  static const Color success = Color(0xFF15803D);
  static const Color successBg = Color(0xFFDCFCE7);
  static const Color whatsApp = Color(0xFF16A34A);

  static const Color danger = Color(0xFFDC2626);
  static const Color dangerBg = Color(0xFFFEE2E2);

  static const Color warning = Color(0xFFB45309);
  static const Color warningBg = Color(0xFFFEF3C7);

  static const Color info = Color(0xFF0369A1);
  static const Color infoBg = Color(0xFFE0F2FE);

  // 8pt Modular Spacing
  static const double spaceXS = 4;
  static const double spaceSM = 8;
  static const double spaceMD = 12;
  static const double spaceLG = 16;
  static const double spaceXL = 24;
  static const double space2XL = 32;

  // Radii & Touch Targets
  static const double radiusCard = 14;
  static const double radiusButton = 10;
  static const double radiusPill = 999;
  static const double minTouchTarget = 48;

  // Responsive Breakpoints
  static const double breakpointMobile = 600;
  static const double breakpointTablet = 1024;
}
