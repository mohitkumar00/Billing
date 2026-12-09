import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../constants/design_tokens.dart';

class WhiteLabelConfig {
  final String businessName;
  final String appTitle;
  final String logoPath;
  final Color primaryColor;
  final Color accentColor;
  final String invoicePrefix;
  final String gstinDefault;
  final String state;
  final String stateCode;
  final String supportPhone;
  final String serverBaseUrl;

  const WhiteLabelConfig({
    this.businessName = 'Demo Retail Store',
    this.appTitle = 'BillMate Billing',
    this.logoPath = '',
    this.primaryColor = DesignTokens.brandPrimaryDefault,
    this.accentColor = DesignTokens.brandAccentDefault,
    this.invoicePrefix = 'INV',
    this.gstinDefault = '',
    this.state = 'Maharashtra',
    this.stateCode = '27',
    this.supportPhone = '',
    this.serverBaseUrl = 'http://localhost:5051',
  });

  factory WhiteLabelConfig.fromJson(Map<String, dynamic> json) {
    return WhiteLabelConfig(
      businessName: json['BusinessName'] as String? ?? 'Demo Retail Store',
      appTitle: json['AppTitle'] as String? ?? 'BillMate Billing',
      logoPath: json['LogoPath'] as String? ?? '',
      primaryColor: _parseHex(
        json['PrimaryColor'] as String?,
        DesignTokens.brandPrimaryDefault,
      ),
      accentColor: _parseHex(
        json['AccentColor'] as String?,
        DesignTokens.brandAccentDefault,
      ),
      invoicePrefix: json['InvoicePrefix'] as String? ?? 'INV',
      gstinDefault: json['GSTINDefault'] as String? ?? '',
      state: json['State'] as String? ?? 'Maharashtra',
      stateCode: json['StateCode'] as String? ?? '27',
      supportPhone: json['SupportPhone'] as String? ?? '',
      serverBaseUrl: json['ServerBaseUrl'] as String? ?? 'http://localhost:5051',
    );
  }

  static Future<WhiteLabelConfig> loadFromAsset([
    String path = 'assets/config/whitelabel.json',
  ]) async {
    try {
      final raw = await rootBundle.loadString(path);
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return WhiteLabelConfig.fromJson(map);
    } catch (_) {
      return const WhiteLabelConfig();
    }
  }

  static Color _parseHex(String? hex, Color fallback) {
    if (hex == null || hex.isEmpty) return fallback;
    final clean = hex.replaceFirst('#', '');
    if (clean.length == 6) {
      final value = int.tryParse('FF$clean', radix: 16);
      if (value != null) return Color(value);
    } else if (clean.length == 8) {
      final value = int.tryParse(clean, radix: 16);
      if (value != null) return Color(value);
    }
    return fallback;
  }
}
