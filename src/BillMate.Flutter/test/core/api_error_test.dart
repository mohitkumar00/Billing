import 'package:billmate_pos/core/network/api_error.dart';
import 'package:billmate_pos/core/network/models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ApiErrorMapper', () {
    test('maps connection timeout to friendly English and Hindi messages', () {
      final err = DioException(
        requestOptions: RequestOptions(path: '/api/v1/products'),
        type: DioExceptionType.connectionTimeout,
      );

      final en = ApiErrorMapper.map(err, isHindi: false);
      final hi = ApiErrorMapper.map(err, isHindi: true);

      expect(en.isNetworkError, isTrue);
      expect(en.code, 'NET_OFFLINE');
      expect(en.message, contains('Cannot reach the shop server'));
      expect(hi.message, contains('सर्वर से संपर्क'));
    });

    test('maps 403 AUTH_004 to subscription message', () {
      final err = DioException(
        requestOptions: RequestOptions(path: '/api/v1/invoices'),
        type: DioExceptionType.badResponse,
        response: Response(
          requestOptions: RequestOptions(path: '/api/v1/invoices'),
          statusCode: 403,
          data: {'code': 'AUTH_004', 'message': 'Suspended'},
        ),
      );

      final mapped = ApiErrorMapper.map(err);
      expect(mapped.code, 'AUTH_004');
      expect(mapped.message, contains('subscription'));
    });

    test('extracts field validation errors from VAL_000 payload', () {
      final err = DioException(
        requestOptions: RequestOptions(path: '/api/v1/products'),
        type: DioExceptionType.badResponse,
        response: Response(
          requestOptions: RequestOptions(path: '/api/v1/products'),
          statusCode: 400,
          data: {
            'code': 'VAL_000',
            'message': 'One or more validation errors occurred.',
            'errors': {
              'TaxSlabId': ["'Tax Slab Id' must not be empty."]
            }
          },
        ),
      );

      final mapped = ApiErrorMapper.map(err);
      expect(mapped.code, 'VAL_000');
      expect(mapped.isNetworkError, isFalse);
      expect(mapped.message, contains('Tax Slab Id'));
    });

    test('maps 409 and 500 status codes to user-friendly messages', () {
      final conflict = DioException(
        requestOptions: RequestOptions(path: '/api/v1/products'),
        type: DioExceptionType.badResponse,
        response: Response(
          requestOptions: RequestOptions(path: '/api/v1/products'),
          statusCode: 409,
          data: {'message': 'SKU already exists.'},
        ),
      );
      final server = DioException(
        requestOptions: RequestOptions(path: '/api/v1/products'),
        type: DioExceptionType.badResponse,
        response: Response(
          requestOptions: RequestOptions(path: '/api/v1/products'),
          statusCode: 500,
        ),
      );

      expect(ApiErrorMapper.map(conflict).message, 'SKU already exists.');
      expect(ApiErrorMapper.map(server).message, contains('Server error (500)'));
    });
  });

  group('DTO JSON mapping', () {
    test('PurchaseOrderDto reads grandTotal, amountPaid, amountDue', () {
      final po = PurchaseOrderDto.fromJson({
        'id': 'po-1',
        'poNumber': 'PO-2026-0001',
        'supplierId': 'sup-1',
        'supplierName': 'Vendor A',
        'status': 'Received',
        'paymentStatus': 'Partial',
        'grandTotal': 2500.0,
        'amountPaid': 1000.0,
        'amountDue': 1500.0,
        'billDocumentPath': '/uploads/po-1.pdf',
      });

      expect(po.totalAmount, 2500.0);
      expect(po.paidAmount, 1000.0);
      expect(po.balanceDue, 1500.0);
      expect(po.hasBillDocument, isTrue);
    });

    test('InvoiceDto reads amountPaid and amountDue', () {
      final inv = InvoiceDto.fromJson({
        'id': 'inv-1',
        'invoiceNumber': 'INV-001',
        'status': 'Partial',
        'grandTotal': 900.0,
        'amountPaid': 400.0,
        'amountDue': 500.0,
      });

      expect(inv.grandTotal, 900.0);
      expect(inv.paidAmount, 400.0);
      expect(inv.balanceDue, 500.0);
    });
  });
}
