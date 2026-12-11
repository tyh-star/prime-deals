import 'package:dio/dio.dart';

import 'api_exception.dart';
import 'auth_interceptor.dart';
import 'models.dart';
import 'token_storage.dart';

/// Builds the app's [Dio] instance. Tests pass their own [adapter] to fake
/// the network.
Dio createDio({
  required String baseUrl,
  required TokenStorage storage,
  required void Function() onUnauthorized,
  HttpClientAdapter? adapter,
}) {
  final dio = Dio(
    BaseOptions(
      baseUrl: baseUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
      sendTimeout: const Duration(seconds: 15),
      contentType: Headers.jsonContentType,
      responseType: ResponseType.json,
    ),
  );
  if (adapter != null) dio.httpClientAdapter = adapter;
  dio.interceptors.add(
    AuthInterceptor(storage: storage, onUnauthorized: onUnauthorized),
  );
  return dio;
}

/// Typed wrapper around the Prime Deals REST API. Paths are relative to the
/// base URL, which already ends in `/api`.
class ApiClient {
  ApiClient(this._dio);

  final Dio _dio;

  Future<AuthResult> register({
    required String username,
    required String password,
    String? phone,
  }) async {
    final data = await _send(
      () => _dio.post<Map<String, dynamic>>(
        '/auth/register',
        data: {
          'username': username,
          'password': password,
          if (phone != null && phone.isNotEmpty) 'phone': phone,
        },
      ),
    );
    return AuthResult.fromJson(data!);
  }

  Future<AuthResult> login({
    required String username,
    required String password,
  }) async {
    final data = await _send(
      () => _dio.post<Map<String, dynamic>>(
        '/auth/login',
        data: {'username': username, 'password': password},
      ),
    );
    return AuthResult.fromJson(data!);
  }

  /// Revokes the current token on the server.
  Future<void> logout() => _send(() => _dio.post<void>('/auth/logout'));

  Future<User> me() async {
    final data = await _send(() => _dio.get<Map<String, dynamic>>('/auth/me'));
    return User.fromJson(data!);
  }

  Future<T?> _send<T>(Future<Response<T>> Function() call) async {
    try {
      final response = await call();
      return response.data;
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }
}
