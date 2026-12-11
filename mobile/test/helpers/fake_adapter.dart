import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:prime_deals/api/api_client.dart';
import 'package:prime_deals/api/providers.dart';
import 'package:prime_deals/api/token_storage.dart';
import 'package:prime_deals/main.dart';

typedef Handler = FutureOr<ResponseBody> Function(RequestOptions options);

/// A dio [HttpClientAdapter] that never touches the network: each request is
/// recorded and answered by [handler].
class FakeAdapter implements HttpClientAdapter {
  FakeAdapter([Handler? handler]) : handler = handler ?? _notFound;

  Handler handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}

  static ResponseBody _notFound(RequestOptions o) =>
      json({'statusCode': 404, 'message': 'Cannot ${o.method} ${o.path}'}, 404);
}

ResponseBody json(Object? body, int status, {Map<String, String>? headers}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
      for (final e in (headers ?? {}).entries) e.key: [e.value],
    },
  );
}

ResponseBody empty(int status) => ResponseBody.fromString('', status);

/// Simulates "no response at all" (offline, DNS failure, connection reset).
Never offline(RequestOptions options) => throw DioException(
  requestOptions: options,
  type: DioExceptionType.connectionError,
  message: 'Connection refused',
);

const aliceJson = {
  'id': 1,
  'username': 'alice',
  'phone': null,
  'role': 'BUYER',
  'createdAt': '2026-12-01T00:00:00.000Z',
};

Map<String, dynamic> authJson([String token = 'token-1']) => {
  'accessToken': token,
  'expiresIn': 7200,
  'user': aliceJson,
};

/// Overrides that route the whole app's HTTP through [adapter] and keep the
/// token in memory.
List<Override> testOverrides(
  FakeAdapter adapter,
  InMemoryTokenStorage storage,
) => [
  tokenStorageProvider.overrideWithValue(storage),
  dioProvider.overrideWith(
    (ref) => createDio(
      baseUrl: 'http://test/api',
      storage: storage,
      onUnauthorized: ref.watch(sessionEventsProvider).notifyExpired,
      adapter: adapter,
    ),
  ),
];

ProviderContainer makeContainer(
  FakeAdapter adapter,
  InMemoryTokenStorage storage,
) {
  return ProviderContainer(
    overrides: testOverrides(adapter, storage),
    retry: noRetry,
  );
}
