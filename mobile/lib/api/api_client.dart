import 'package:dio/dio.dart';

import 'api_exception.dart';
import 'catalog_models.dart';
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

  // ------------------------------------------------------------- products

  Future<Paged<Product>> listProducts({
    int page = 1,
    int pageSize = 20,
    String? query,
    String? category,
  }) async {
    final data = await _send(
      () => _dio.get<Map<String, dynamic>>(
        '/products',
        queryParameters: {
          'page': page,
          'pageSize': pageSize,
          if (query != null && query.trim().isNotEmpty) 'q': query.trim(),
          if (category != null && category.isNotEmpty) 'category': category,
        },
      ),
    );
    return Paged.fromJson(data!, Product.fromJson);
  }

  Future<List<String>> categories() async {
    final data = await _send(
      () => _dio.get<List<dynamic>>('/products/categories'),
    );
    return data!.cast<String>();
  }

  Future<Product> product(int id) async {
    final data = await _send(
      () => _dio.get<Map<String, dynamic>>('/products/$id'),
    );
    return Product.fromJson(data!);
  }

  // ----------------------------------------------------------------- cart

  Future<Cart> cart() => _cart(() => _dio.get('/cart'));

  /// Adds [quantity] to the line, creating it if needed.
  Future<Cart> addToCart(int productId, {int quantity = 1}) => _cart(
    () => _dio.post(
      '/cart/items',
      data: {'productId': productId, 'quantity': quantity},
    ),
  );

  Future<Cart> setCartQuantity(int productId, int quantity) => _cart(
    () => _dio.patch('/cart/items/$productId', data: {'quantity': quantity}),
  );

  Future<Cart> removeFromCart(int productId) =>
      _cart(() => _dio.delete('/cart/items/$productId'));

  Future<void> clearCart() => _send(() => _dio.delete<void>('/cart'));

  Future<Cart> _cart(
    Future<Response<Map<String, dynamic>>> Function() call,
  ) async => Cart.fromJson((await _send(call))!);

  Future<T?> _send<T>(Future<Response<T>> Function() call) async {
    try {
      final response = await call();
      return response.data;
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }
}
