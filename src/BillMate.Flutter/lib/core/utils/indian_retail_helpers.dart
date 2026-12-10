import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

final NumberFormat _inrFormat = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 2,
);

final NumberFormat _inrCompactFormat = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 0,
);

/// Formats amounts using Indian comma grouping (e.g. ₹1,24,500.00).
String formatInr(num amount, {bool decimals = true}) {
  return decimals ? _inrFormat.format(amount) : _inrCompactFormat.format(amount);
}

abstract final class UpiPaymentHelper {
  /// Generates an NPCI-compliant UPI Deep Link URI for QR codes.
  static String generateUpiUri({
    required String upiVpa,
    required String businessName,
    required double amount,
    String? transactionRef,
    String? note,
  }) {
    final pa = Uri.encodeComponent(upiVpa.trim());
    final pn = Uri.encodeComponent(businessName.trim());
    final am = amount.toStringAsFixed(2);
    final tn = Uri.encodeComponent(
      (note?.trim().isNotEmpty ?? false) ? note!.trim() : 'BillMate Payment',
    );
    final buffer = StringBuffer(
      'upi://pay?pa=$pa&pn=$pn&am=$am&cu=INR&tn=$tn',
    );
    if (transactionRef != null && transactionRef.trim().isNotEmpty) {
      buffer.write('&tr=${Uri.encodeComponent(transactionRef.trim())}');
    }
    return buffer.toString();
  }
}

abstract final class WhatsAppShareHelper {
  static String sanitizePhoneNumber(String phone) {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    if (digits.length == 10) return '91$digits';
    if (digits.startsWith('0') && digits.length == 11) {
      return '91${digits.substring(1)}';
    }
    return digits;
  }

  static String buildWhatsAppUrl({
    required String phone,
    required String message,
  }) {
    final cleanPhone = sanitizePhoneNumber(phone);
    final encodedMsg = Uri.encodeComponent(message);
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
      return cleanPhone.isEmpty
          ? 'whatsapp://send?text=$encodedMsg'
          : 'whatsapp://send?phone=$cleanPhone&text=$encodedMsg';
    }
    return cleanPhone.isEmpty
        ? 'https://wa.me/?text=$encodedMsg'
        : 'https://wa.me/$cleanPhone?text=$encodedMsg';
  }

  static String buildInvoiceMessage({
    required String businessName,
    required String invoiceNumber,
    required double grandTotal,
    double balanceDue = 0,
    String? upiVpa,
  }) {
    final sb = StringBuffer()
      ..writeln('Namaste! Thank you for shopping at *$businessName*.')
      ..writeln('Bill No: *$invoiceNumber*')
      ..writeln('Total Amount: *${formatInr(grandTotal)}*');
    if (balanceDue > 0) {
      sb.writeln('Balance Due: *${formatInr(balanceDue)}*');
      if (upiVpa != null && upiVpa.isNotEmpty) {
        final upi = UpiPaymentHelper.generateUpiUri(
          upiVpa: upiVpa,
          businessName: businessName,
          amount: balanceDue,
          transactionRef: invoiceNumber,
        );
        sb.writeln('Pay via UPI: $upi');
      }
    } else {
      sb.writeln('Status: *PAID* ✅');
    }
    return sb.toString().trim();
  }

  static String buildKhataReminderMessage({
    required String businessName,
    required String customerName,
    required double balanceDue,
    String? upiVpa,
  }) {
    final sb = StringBuffer()
      ..writeln('Namaste *$customerName* ji,')
      ..writeln(
        'Gentle reminder from *$businessName* regarding your pending Khata balance of *${formatInr(balanceDue)}*.',
      );
    if (upiVpa != null && upiVpa.isNotEmpty) {
      final upi = UpiPaymentHelper.generateUpiUri(
        upiVpa: upiVpa,
        businessName: businessName,
        amount: balanceDue,
        note: 'Khata Payment',
      );
      sb.writeln('Pay easily via UPI: $upi');
    }
    sb.writeln('Thank you!');
    return sb.toString().trim();
  }

  static Future<bool> launchText({
    required String phone,
    required String message,
  }) async {
    final url = buildWhatsAppUrl(phone: phone, message: message);
    return launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  static Future<bool> launchInvoiceShare({
    required String businessName,
    required String invoiceNumber,
    required double grandTotal,
    double balanceDue = 0,
    String? customerPhone,
    String? upiVpa,
  }) {
    final msg = buildInvoiceMessage(
      businessName: businessName,
      invoiceNumber: invoiceNumber,
      grandTotal: grandTotal,
      balanceDue: balanceDue,
      upiVpa: upiVpa,
    );
    return launchText(phone: customerPhone ?? '', message: msg);
  }

  static Future<bool> launchKhataReminder({
    required String businessName,
    required String customerName,
    required double balanceDue,
    String? customerPhone,
    String? upiVpa,
  }) {
    final msg = buildKhataReminderMessage(
      businessName: businessName,
      customerName: customerName,
      balanceDue: balanceDue,
      upiVpa: upiVpa,
    );
    return launchText(phone: customerPhone ?? '', message: msg);
  }
}
