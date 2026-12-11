import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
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

/// Answers by `'METHOD /path'` (path relative to `/api`, no query string).
/// Unknown routes get a 404, like the real server.
Handler routes(Map<String, Handler> table) => (o) {
  final key = '${o.method} ${o.uri.path.replaceFirst('/api', '')}';
  final handler = table[key];
  return handler == null ? FakeAdapter._notFound(o) : handler(o);
};

Map<String, dynamic> productJson(
  int id, {
  String? name,
  int priceCents = 1000,
  int stock = 10,
  String category = 'Home',
  List<String> images = const [],
}) => {
  'id': id,
  'sellerId': 2,
  'seller': {'id': 2, 'username': 'bob'},
  'name': name ?? 'Product $id',
  'description': 'Description of product $id',
  'priceCents': priceCents,
  'stock': stock,
  'category': category,
  'images': images,
  'status': 'APPROVED',
};

Map<String, dynamic> pageJson(
  List<Map<String, dynamic>> items, {
  int? total,
  int page = 1,
  int pageSize = 20,
}) => {
  'items': items,
  'total': total ?? items.length,
  'page': page,
  'pageSize': pageSize,
};

Map<String, dynamic> cartLineJson(
  int productId, {
  required int quantity,
  required int priceCents,
  bool available = true,
  int stock = 10,
  String? name,
}) => {
  'productId': productId,
  'quantity': quantity,
  'product': {
    'id': productId,
    'name': name ?? 'Product $productId',
    'priceCents': priceCents,
    'stock': stock,
    'images': <String>[],
    'status': 'APPROVED',
    'sellerId': 2,
  },
  'available': available,
  'subtotalCents': priceCents * quantity,
};

Map<String, dynamic> cartJson(List<Map<String, dynamic>> lines) => {
  'items': lines,
  'totalCents': lines
      .where((l) => l['available'] as bool)
      .fold<int>(0, (s, l) => s + (l['subtotalCents'] as int)),
};

/// A signed-in buyer with an empty catalogue and cart; override entries to
/// shape a test.
Map<String, Handler> signedInBackend([Map<String, Handler> extra = const {}]) =>
    {
      'GET /auth/me': (_) => json(aliceJson, 200),
      'POST /auth/logout': (_) => empty(204),
      'GET /products': (_) => json(pageJson([]), 200),
      'GET /products/categories': (_) => json(<String>[], 200),
      'GET /cart': (_) => json(cartJson([]), 200),
      'GET /orders': (_) => json(pageJson([]), 200),
      ...extra,
    };

/// Like `pumpAndSettle`, but finishes even while a spinner keeps animating
/// (e.g. the infinite-scroll footer). The fake backend answers immediately,
/// so a few frames are enough for every request to complete.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

final orderCreatedAt = DateTime.utc(2026, 12, 11, 10);

Map<String, dynamic> orderJson(
  String id, {
  String status = 'PENDING_PAYMENT',
  int totalCents = 3998,
  List<String> actions = const ['PAY', 'CANCEL'],
  List<Map<String, dynamic>>? items,
  DateTime? createdAt,
  DateTime? paidAt,
  DateTime? shippedAt,
  DateTime? cancelledAt,
  String? cancelReason,
}) {
  final created = createdAt ?? orderCreatedAt;
  return {
    'id': id,
    'userId': 1,
    'status': status,
    'totalCents': totalCents,
    'expiresAt': created.add(const Duration(minutes: 15)).toIso8601String(),
    'createdAt': created.toIso8601String(),
    'paidAt': paidAt?.toIso8601String(),
    'shippedAt': shippedAt?.toIso8601String(),
    'completedAt': null,
    'cancelledAt': cancelledAt?.toIso8601String(),
    'cancelReason': cancelReason,
    'items':
        items ??
        [
          {
            'productId': 1,
            'productName': 'Mug',
            'productImage': null,
            'unitPriceCents': 1999,
            'quantity': 2,
          },
        ],
    'actions': actions,
  };
}

/// Case-insensitive header lookup on a recorded request.
String? header(RequestOptions o, String name) {
  for (final e in o.headers.entries) {
    if (e.key.toLowerCase() == name.toLowerCase()) return e.value?.toString();
  }
  return null;
}
