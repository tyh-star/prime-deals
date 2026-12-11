import 'package:dio/dio.dart';

import 'token_storage.dart';

/// Attaches `Authorization: Bearer <token>` to every request and handles an
/// expired or revoked session.
///
/// A 401 only counts as "session ended" when the request actually carried a
/// token: a wrong password on `/auth/login` is also a 401, and must not wipe
/// anything or navigate away.
class AuthInterceptor extends Interceptor {
  AuthInterceptor({required this.storage, required this.onUnauthorized});

  final TokenStorage storage;

  /// Called after the token has been cleared, e.g. to send the user to the
  /// login screen.
  final void Function() onUnauthorized;

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    final token = await storage.read();
    if (token != null && token.isNotEmpty) {
      options.headers['Authorization'] = 'Bearer $token';
    }
    handler.next(options);
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final hadToken = err.requestOptions.headers.containsKey('Authorization');
    if (err.response?.statusCode == 401 && hadToken) {
      await storage.clear();
      onUnauthorized();
    }
    handler.next(err);
  }
}
