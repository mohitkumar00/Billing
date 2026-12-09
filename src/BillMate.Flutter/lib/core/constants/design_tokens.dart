import 'package:flutter/material.dart';

/// Warm, light-first design tokens tailored for Tier 2 & Tier 3 Indian retail shops.
abstract final class DesignTokens {
  // Surfaces
  static const Color surfaceBase = Color(0xFFF5F7FA);
  static const Color surfaceCard = Color(0xFFFFFFFF);
  static const Color surfaceElevated = Color(0xFFFFFFFF);
  static const Color surfaceMuted = Color(0xFFEEF2F6);
  static const Color borderSubtle = Color(0xFFDCE3EC);

  // Brand defaults (overridden at runtime via WhiteLabelConfig)
  static const Color brandPrimaryDefault = Color(0xFF1D4ED8);
  static const Color brandPrimarySoft = Color(0xFFEFF6FF);
  static const Color brandAccentDefault = Color(0xFFEA580C);

  // Text (AAA high contrast on light backgrounds)
  static const Color textPrimary = Color(0xFF0F172A);
  static const Color textSecondary = Color(0xFF475569);
  static const Color textMuted = Color(0xFF64748B);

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
