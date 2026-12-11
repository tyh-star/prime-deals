import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:prime_deals/api/api_exception.dart';
import 'package:prime_deals/api/catalog_models.dart';
import 'package:prime_deals/api/providers.dart';
import 'package:prime_deals/api/token_storage.dart';
import 'package:prime_deals/auth/auth_controller.dart';
import 'package:prime_deals/cart/cart_controller.dart';
import 'package:prime_deals/checkout/checkout_controller.dart';
import 'package:prime_deals/main.dart';
import 'package:prime_deals/orders/order_detail_screen.dart';
import 'package:prime_deals/orders/order_list_screen.dart';
import 'package:prime_deals/time.dart';

import '../helpers/fake_adapter.dart';

/// A fake backend that implements the server's idempotency rule: one order
/// per Idempotency-Key, and a repeated key gets that order back with
/// `200 + Idempotent-Replayed: true`.
class FakeShop {
  FakeShop({this.failFirst});

  /// Makes the first POST /orders fail *after* the order was created, the
  /// way a timeout or dropped connection loses the response.
  final DioExceptionType? failFirst;

  final List<String?> keysSent = [];
  final Map<String, Map<String, dynamic>> ordersByKey = {};
  List<Map<String, dynamic>> cartLines = [
    cartLineJson(1, quantity: 2, priceCents: 1999, name: 'Mug'),
  ];

  List<Map<String, dynamic>> get orders => ordersByKey.values.toList();

  ResponseBody placeOrder(RequestOptions o) {
    final key = header(o, 'Idempotency-Key');
    keysSent.add(key);
    final existing = ordersByKey[key];
    if (existing != null) {
      return json(existing, 200, headers: {'Idempotent-Replayed': 'true'});
    }
    final order = orderJson('order-${ordersByKey.length + 1}-0000-uuid');
    ordersByKey[key!] = order;
    cartLines = [];
    if (failFirst != null && keysSent.length == 1) {
      throw DioException(requestOptions: o, type: failFirst!);
    }
    return json(order, 201);
  }

  Handler get handler => (o) {
    final path = o.uri.path.replaceFirst('/api', '');
    if (o.method == 'GET' && path.startsWith('/orders/')) {
      final id = path.substring('/orders/'.length);
      final order = orders.where((x) => x['id'] == id).firstOrNull;
      return order == null
          ? json({'statusCode': 404, 'message': 'Order not found'}, 404)
          : json(order, 200);
    }
    return routes(
      signedInBackend({
        'GET /cart': (_) => json(cartJson(cartLines), 200),
        'POST /orders': placeOrder,
        'GET /orders': (_) => json(pageJson(orders), 200),
      }),
    )(o);
  };
}

void main() {
  final uuidV4 = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );

  ProviderContainer containerFor(FakeAdapter adapter) {
    final container = ProviderContainer(
      overrides: [
        ...testOverrides(adapter, InMemoryTokenStorage('t')),
        checkoutRetryDelaysProvider.overrideWithValue(const [
          Duration.zero,
          Duration.zero,
        ]),
        clockProvider.overrideWithValue(
          () => orderCreatedAt.add(const Duration(seconds: 30)),
        ),
      ],
      retry: noRetry,
    );
    addTearDown(container.dispose);
    return container;
  }

  /// Signed in, so the checkout controller (which resets when the user
  /// changes) is not reset in the middle of a test.
  Future<ProviderContainer> signedIn(FakeAdapter adapter) async {
    final container = containerFor(adapter);
    await container.read(authControllerProvider.future);
    return container;
  }

  testWidgets(
    'timeout on the first request: the retry sends the same key and the app '
    'shows exactly one order',
    (tester) async {
      final shop = FakeShop(failFirst: DioExceptionType.receiveTimeout);
      final container = containerFor(FakeAdapter(shop.handler));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const PrimeDealsApp(),
        ),
      );
      await settle(tester);

      await tester.tap(find.text('Cart'));
      await settle(tester);
      await tester.tap(find.byKey(const Key('cart.checkout')));
      await settle(tester);
      expect(
        tester.widget<Text>(find.byKey(const Key('checkout.total'))).data,
        r'$39.98',
      );

      await tester.tap(find.byKey(const Key('checkout.place')));
      await settle(tester);

      // Two requests, one key, one order.
      expect(shop.keysSent, hasLength(2));
      expect(shop.keysSent[0], matches(uuidV4));
      expect(shop.keysSent[1], shop.keysSent[0]);
      expect(shop.orders, hasLength(1));

      // The replayed order is shown as a success.
      expect(find.byType(OrderDetailScreen), findsOneWidget);
      expect(find.text('Order #ORDER-1-'), findsOneWidget);

      // And "My orders" lists exactly one order.
      await tester.tap(find.text('Orders'));
      await settle(tester);
      await tester.pump(const Duration(seconds: 1)); // page transition
      expect(find.byType(OrderListScreen), findsOneWidget);
      expect(find.byType(OrderDetailScreen), findsNothing);
      expect(find.textContaining('#ORDER-1-'), findsOneWidget);
      expect(find.byType(ListTile), findsOneWidget);
    },
  );

  group('CheckoutController', () {
    final cart = Cart.fromJson(
      cartJson([cartLineJson(1, quantity: 2, priceCents: 1999)]),
    );

    test(
      'offline beyond the automatic retries: "Try again" reuses the key',
      () async {
        var online = false;
        final shop = FakeShop();
        final adapter = FakeAdapter(
          (o) => online || o.method != 'POST' ? shop.handler(o) : offline(o),
        );
        final container = await signedIn(adapter);
        final checkout = container.read(checkoutProvider.notifier);

        await expectLater(
          checkout.placeOrder(cart),
          throwsA(isA<ApiException>()),
        );
        final posts = adapter.requests.where((r) => r.method == 'POST');
        expect(posts, hasLength(3)); // first attempt + 2 automatic retries
        final key = header(posts.first, 'Idempotency-Key');
        expect(posts.map((r) => header(r, 'Idempotency-Key')).toSet(), {key});
        expect(container.read(checkoutProvider).error?.isNetworkError, isTrue);
        expect(checkout.currentKey, key);

        online = true;
        final placed = await checkout.placeOrder(cart);

        expect(shop.keysSent, [key]);
        expect(placed.replayed, isFalse);
        expect(shop.orders, hasLength(1));
        // Success: the next checkout starts a new attempt.
        expect(checkout.currentKey, isNull);
      },
    );

    test('a 200 with Idempotent-Replayed: true is a success', () async {
      final shop = FakeShop();
      final container = await signedIn(FakeAdapter(shop.handler));
      final checkout = container.read(checkoutProvider.notifier);
      final key = checkout.keyFor(cartFingerprint(cart.lines));
      // The server already has an order for this key (e.g. from a request
      // whose response never arrived).
      shop.ordersByKey[key] = orderJson('existing-order-id');

      final placed = await checkout.placeOrder(cart);

      expect(placed.replayed, isTrue);
      expect(placed.order.id, 'existing-order-id');
      expect(shop.orders, hasLength(1));
      expect(container.read(checkoutProvider).error, isNull);
    });

    test('IDEMPOTENCY_IN_PROGRESS is retried with the same key', () async {
      var calls = 0;
      final shop = FakeShop();
      final adapter = FakeAdapter((o) {
        if (o.method == 'POST' && calls++ == 0) {
          return json({
            'statusCode': 409,
            'code': 'IDEMPOTENCY_IN_PROGRESS',
            'message': 'An identical request is still being processed',
          }, 409);
        }
        return shop.handler(o);
      });
      final container = await signedIn(adapter);

      final placed = await container
          .read(checkoutProvider.notifier)
          .placeOrder(cart);

      final posts = adapter.requests.where((r) => r.method == 'POST').toList();
      expect(posts, hasLength(2));
      expect(
        header(posts[1], 'Idempotency-Key'),
        header(posts[0], 'Idempotency-Key'),
      );
      expect(placed.order.id, startsWith('order-1'));
    });

    test('out of stock is not retried and reloads the cart', () async {
      final adapter = FakeAdapter(
        routes(
          signedInBackend({
            'POST /orders': (_) => json({
              'statusCode': 409,
              'code': 'INSUFFICIENT_STOCK',
              'message': 'Not enough stock for Mug',
            }, 409),
          }),
        ),
      );
      final container = await signedIn(adapter);
      await container.read(cartProvider.future);
      final cartLoads = adapter.requests
          .where((r) => r.uri.path == '/api/cart')
          .length;

      await expectLater(
        container.read(checkoutProvider.notifier).placeOrder(cart),
        throwsA(
          isA<ApiException>().having(
            (e) => e.code,
            'code',
            'INSUFFICIENT_STOCK',
          ),
        ),
      );
      await container.read(cartProvider.future);

      expect(adapter.requests.where((r) => r.method == 'POST'), hasLength(1));
      expect(
        adapter.requests.where((r) => r.uri.path == '/api/cart').length,
        cartLoads + 1,
      );
    });

    test('same cart → same key; changed cart → new key', () async {
      final container = await signedIn(FakeAdapter());
      final checkout = container.read(checkoutProvider.notifier);
      CartLine line(int id, int qty, {bool available = true}) => CartLine(
        productId: id,
        quantity: qty,
        name: 'p',
        priceCents: 100,
        stock: 10,
        available: available,
      );

      final a = checkout.keyFor(cartFingerprint([line(1, 2), line(2, 1)]));
      expect(a, matches(uuidV4));
      // Order of lines doesn't matter.
      expect(checkout.keyFor(cartFingerprint([line(2, 1), line(1, 2)])), a);
      // Unavailable lines are not ordered, so they don't change the request.
      expect(
        checkout.keyFor(
          cartFingerprint([
            line(1, 2),
            line(2, 1),
            line(3, 1, available: false),
          ]),
        ),
        a,
      );
      // A different quantity is a different request.
      final b = checkout.keyFor(cartFingerprint([line(1, 3), line(2, 1)]));
      expect(b, isNot(a));
    });

    test('keys are random UUID v4s', () async {
      final container = await signedIn(FakeAdapter());
      final checkout = container.read(checkoutProvider.notifier);
      final keys = {for (var i = 0; i < 50; i++) checkout.keyFor('cart-$i')};
      expect(keys, hasLength(50));
      expect(keys.every(uuidV4.hasMatch), isTrue);
    });
  });

  test('api client reads the replay header', () async {
    final adapter = FakeAdapter(
      (_) =>
          json(orderJson('x'), 200, headers: {'Idempotent-Replayed': 'true'}),
    );
    final container = containerFor(adapter);
    final placed = await container
        .read(apiClientProvider)
        .placeOrder(idempotencyKey: 'abcdefgh', items: const []);
    expect(placed.replayed, isTrue);
    expect(header(adapter.requests.single, 'Idempotency-Key'), 'abcdefgh');
  });
}
