import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'models.dart';
import 'session_state.dart';

class AuthInterceptor extends QueuedInterceptor {
  final Ref _ref;
  final Dio _refreshDio;

  AuthInterceptor(this._ref, this._refreshDio);

  bool _isPublicAuthPath(String path) {
    return path.contains('/api/v1/auth/') && !path.endsWith('/api/v1/auth/users');
  }

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final session = _ref.read(sessionProvider);
    options.baseUrl = session.serverBaseUrl;
    if (!_isPublicAuthPath(options.path) &&
        session.accessToken != null &&
        session.accessToken!.isNotEmpty) {
      options.headers['Authorization'] = 'Bearer ${session.accessToken}';
    }
    handler.next(options);
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final status = err.response?.statusCode;
    final data = err.response?.data;

    // Handle shop subscription suspended/expired (AUTH_004)
    if (status == 403 &&
        data is Map<String, dynamic> &&
        data['code'] == 'AUTH_004') {
      _ref.read(sessionProvider.notifier).markSubscriptionLocked();
      return handler.next(err);
    }

    if (status == 401 &&
        !_isPublicAuthPath(err.requestOptions.path) &&
        err.requestOptions.extra['_retried'] != true) {
      final session = _ref.read(sessionProvider);
      final refreshToken = session.refreshToken;
      if (refreshToken != null && refreshToken.isNotEmpty) {
        try {
          final res = await _refreshDio.post<Map<String, dynamic>>(
            '${session.serverBaseUrl}/api/v1/auth/refresh',
            data: {'refreshToken': refreshToken},
          );
          if (res.data != null) {
            final auth = AuthResponseDto.fromJson(res.data!);
            await _ref.read(sessionProvider.notifier).applyAuth(auth);

            final retryOpts = err.requestOptions;
            retryOpts.extra['_retried'] = true;
            retryOpts.headers['Authorization'] = 'Bearer ${auth.accessToken}';
            final retried = await _refreshDio.fetch<dynamic>(retryOpts);
            return handler.resolve(retried);
          }
        } catch (_) {
          await _ref.read(sessionProvider.notifier).signOut();
        }
      }
    }
    handler.next(err);
  }
}

final dioProvider = Provider<Dio>((ref) {
  final session = ref.watch(sessionProvider);
  final baseOptions = BaseOptions(
    baseUrl: session.serverBaseUrl,
    connectTimeout: const Duration(seconds: 8),
    receiveTimeout: const Duration(seconds: 20),
    headers: {'Accept': 'application/json'},
  );
  final dio = Dio(baseOptions);
  final refreshDio = Dio(baseOptions);
  dio.interceptors.add(AuthInterceptor(ref, refreshDio));
  return dio;
});
