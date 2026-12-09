import 'package:billmate_pos/core/utils/indian_retail_helpers.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('IndianRetailHelpers', () {
    test('formatInr formats Indian numbering with rupee symbol', () {
      expect(formatInr(124500), '₹1,24,500.00');
      expect(formatInr(420.5), '₹420.50');
    });

    test('UpiPaymentHelper generates valid NPCI URI', () {
      final uri = UpiPaymentHelper.generateUpiUri(
        upiVpa: 'shop@okaxis',
        businessName: 'Sharma Kirana',
        amount: 250.5,
        transactionRef: 'INV-101',
      );
      expect(uri, contains('upi://pay?pa=shop%40okaxis'));
      expect(uri, contains('am=250.50'));
      expect(uri, contains('cu=INR'));
      expect(uri, contains('tr=INV-101'));
    });

    test('WhatsAppShareHelper sanitizes 10-digit Indian phone numbers', () {
      expect(WhatsAppShareHelper.sanitizePhoneNumber('9876543210'), '919876543210');
      expect(WhatsAppShareHelper.sanitizePhoneNumber('09876543210'), '919876543210');
      expect(WhatsAppShareHelper.sanitizePhoneNumber('+91 98765-43210'), '919876543210');
    });
  });
}
