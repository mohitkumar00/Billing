import 'package:billmate_pos/core/network/api_error.dart';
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
  });
}
