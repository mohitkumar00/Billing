import 'package:dio/dio.dart';

/// Typed application error with a user-friendly message and optional domain code.
class AppException implements Exception {
  final String message;
  final String? code;
  final bool isNetworkError;

  const AppException(
    this.message, {
    this.code,
    this.isNetworkError = false,
  });

  @override
  String toString() => message;
}

/// Maps raw Dio/platform exceptions into plain-language messages for Tier 2/3 users.
abstract final class ApiErrorMapper {
  static AppException map(Object error, {bool isHindi = false}) {
    if (error is AppException) return error;

    if (error is DioException) {
      switch (error.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
        case DioExceptionType.receiveTimeout:
        case DioExceptionType.connectionError:
          return AppException(
            isHindi
                ? 'सर्वर से संपर्क नहीं हो पा रहा है। कृपया Wi-Fi या सर्वर जांचें।'
                : 'Cannot reach the shop server. Check Wi-Fi or make sure the server is running.',
            code: 'NET_OFFLINE',
            isNetworkError: true,
          );
        case DioExceptionType.cancel:
          return AppException(
            isHindi ? 'अनुरोध रद्द कर दिया गया।' : 'Request was cancelled.',
            code: 'CANCELLED',
          );
        case DioExceptionType.badCertificate:
          return AppException(
            isHindi ? 'सर्वर सुरक्षा प्रमाणपत्र अमान्य है।' : 'Invalid server security certificate.',
            code: 'SSL_ERROR',
          );
        case DioExceptionType.badResponse:
        case DioExceptionType.unknown:
        default:
          return _fromResponse(error.response, isHindi: isHindi);
      }
    }

    return AppException(
      isHindi
          ? 'कुछ गलत हो गया। कृपया पुनः प्रयास करें।'
          : 'Something went wrong. Please try again.',
    );
  }

  static String message(Object error, {bool isHindi = false}) =>
      map(error, isHindi: isHindi).message;

  static AppException _fromResponse(Response<dynamic>? res, {required bool isHindi}) {
    final status = res?.statusCode ?? 0;
    final data = res?.data;

    String? serverCode;
    String? serverMsg;
    if (data is Map<String, dynamic>) {
      serverCode = data['code']?.toString();
      serverMsg = (data['message'] ?? data['detail'] ?? data['title'])?.toString();
      if ((serverMsg == null || serverMsg.isEmpty) && data['errors'] is Map) {
        final errs = data['errors'] as Map;
        final first = errs.values.firstOrNull;
        if (first is List && first.isNotEmpty) {
          serverMsg = first.first.toString();
        }
      }
    }

    if (status == 401) {
      return AppException(
        isHindi
            ? 'सत्र समाप्त हो गया है। कृपया फिर से लॉगिन करें।'
            : 'Session expired or invalid credentials. Please sign in again.',
        code: serverCode ?? 'AUTH_401',
      );
    }
    if (status == 403) {
      if (serverCode == 'AUTH_004') {
        return AppException(
          isHindi
              ? 'दुकान का सब्सक्रिप्शन समाप्त या निलंबित है।'
              : 'Shop subscription is suspended or expired.',
          code: 'AUTH_004',
        );
      }
      return AppException(
        isHindi ? 'आपको इस कार्य की अनुमति नहीं है।' : 'You do not have permission for this action.',
        code: serverCode ?? 'FORBIDDEN',
      );
    }
    if (status == 404) {
      return AppException(
        isHindi ? 'अनुरोधित जानकारी नहीं मिली।' : 'Requested item or bill was not found.',
        code: serverCode ?? 'NOT_FOUND',
      );
    }
    if (status >= 400 && status < 500 && serverMsg != null && serverMsg.isNotEmpty) {
      return AppException(serverMsg, code: serverCode);
    }
    if (status >= 500) {
      return AppException(
        isHindi
            ? 'सर्वर में समस्या है। कृपया कुछ देर बाद प्रयास करें।'
            : 'Server error. Please try again in a moment.',
        code: serverCode ?? 'SERVER_$status',
      );
    }

    return AppException(
      isHindi
          ? 'सर्वर से जुड़ने में समस्या हुई।'
          : 'Could not complete the request. Please check your connection.',
      code: serverCode,
      isNetworkError: status == 0,
    );
  }
}
