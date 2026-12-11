import 'package:dio/dio.dart';

/// Every failure from [ApiClient] is turned into this, so screens only have
/// one error type to handle.
class ApiException implements Exception {
  const ApiException({required this.message, this.statusCode, this.code});

  /// Human-readable message. For server errors this is the backend's
  /// `message` field (validation errors are joined).
  final String message;

  /// HTTP status, or `null` when no response arrived (offline, timeout).
  final int? statusCode;

  /// Machine-readable code from the backend, e.g. `IDEMPOTENCY_KEY_REUSED`.
  final String? code;

  bool get isNetworkError => statusCode == null;
  bool get isUnauthorized => statusCode == 401;

  factory ApiException.fromDio(DioException e) {
    final response = e.response;
    if (response == null) {
      final message = switch (e.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout =>
          'The server took too long to respond. Please try again.',
        DioExceptionType.cancel => 'The request was cancelled.',
        _ => 'Cannot reach the server. Check your connection and try again.',
      };
      return ApiException(message: message);
    }

    final data = response.data;
    String? code;
    String? message;
    if (data is Map) {
      final rawCode = data['code'];
      if (rawCode != null) code = rawCode.toString();
      final rawMessage = data['message'];
      if (rawMessage is List) {
        message = rawMessage.join('. ');
      } else if (rawMessage is String) {
        message = rawMessage;
      }
    }
    return ApiException(
      statusCode: response.statusCode,
      code: code,
      message: message ?? response.statusMessage ?? 'Request failed',
    );
  }

  @override
  String toString() => 'ApiException($statusCode, $code): $message';
}
