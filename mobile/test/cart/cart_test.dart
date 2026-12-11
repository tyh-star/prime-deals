import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:prime_deals/api/catalog_models.dart';
import 'package:prime_deals/api/token_storage.dart';
import 'package:prime_deals/cart/cart_screen.dart';

import '../helpers/fake_adapter.dart';

void main() {
  group('cart total', () {
    CartLine line(int qty, int price, {bool available = true}) => CartLine(
      productId: price,
      quantity: qty,
      name: 'p',
      priceCents: price,
      stock: 10,
      available: available,
    );

    test('sums quantity × unit price in cents', () {
      expect(cartTotalCents([line(2, 1999), line(1, 4599)]), 8597);
      expect(Cart([line(3, 1)]).totalCents, 3);
    });

    test('skips unavailable lines, like the server', () {
      final cart = Cart([line(1, 1000), line(5, 2500, available: false)]);
      expect(cart.totalCents, 1000);
      expect(cart.hasUnavailable, isTrue);
      expect(cart.itemCount, 6);
    });

    test('empty cart is zero', () {
      expect(Cart.empty.totalCents, 0);
    });

    test('stays exact where doubles would not', () {
      // 3 × $0.10 as doubles is 0.30000000000000004.
      expect(cartTotalCents([line(3, 10)]), 30);
      // 99 × $21,474.83 — well beyond what float cents would round cleanly.
      expect(cartTotalCents([line(99, 2147483)]), 212600817);
    });

    test('parses the server cart', () {
      final cart = Cart.fromJson(
        cartJson([
          cartLineJson(1, quantity: 2, priceCents: 1999),
          cartLineJson(2, quantity: 1, priceCents: 500, available: false),
        ]),
      );
      expect(cart.lines.map((l) => l.productId), [1, 2]);
      expect(cart.lines.first.subtotalCents, 3998);
      expect(cart.totalCents, 3998);
    });
  });

  group('CartScreen', () {
    late FakeAdapter adapter;

    Future<void> pumpCart(WidgetTester tester, Map<String, Handler> api) async {
      adapter = FakeAdapter(routes(signedInBackend(api)));
      final container = makeContainer(adapter, InMemoryTokenStorage('t'));
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: CartScreen()),
        ),
      );
      await tester.pumpAndSettle();
    }

    String total(WidgetTester tester) =>
        tester.widget<Text>(find.byKey(const Key('cart.total'))).data!;

    testWidgets('empty state', (tester) async {
      await pumpCart(tester, {});

      expect(find.text('Your cart is empty'), findsOneWidget);
      expect(find.text('Browse products'), findsOneWidget);
      expect(find.byKey(const Key('cart.total')), findsNothing);
    });

    testWidgets('error state, then retry', (tester) async {
      var fail = true;
      await pumpCart(tester, {
        'GET /cart': (o) => fail
            ? offline(o)
            : json(
                cartJson([cartLineJson(1, quantity: 1, priceCents: 250)]),
                200,
              ),
      });

      expect(find.textContaining('Cannot reach the server'), findsOneWidget);

      fail = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(total(tester), r'$2.50');
    });

    testWidgets('shows the total from cents and updates it', (tester) async {
      await pumpCart(tester, {
        'GET /cart': (_) => json(
          cartJson([
            cartLineJson(1, quantity: 2, priceCents: 1999, name: 'Mug'),
            cartLineJson(2, quantity: 1, priceCents: 4599, name: 'Kettle'),
          ]),
          200,
        ),
        'PATCH /cart/items/1': (o) {
          final q = (o.data as Map)['quantity'] as int;
          return json(
            cartJson([
              cartLineJson(1, quantity: q, priceCents: 1999, name: 'Mug'),
              cartLineJson(2, quantity: 1, priceCents: 4599, name: 'Kettle'),
            ]),
            200,
          );
        },
        'DELETE /cart/items/2': (_) => json(
          cartJson([cartLineJson(1, quantity: 3, priceCents: 1999)]),
          200,
        ),
      });

      expect(total(tester), r'$85.97'); // 2 × 19.99 + 45.99

      await tester.tap(find.byTooltip('Increase').first);
      await tester.pumpAndSettle();
      expect(adapter.requests.last.data, {'quantity': 3});
      expect(total(tester), r'$105.96');

      await tester.tap(find.byTooltip('Remove').last);
      await tester.pumpAndSettle();
      expect(find.text('Kettle'), findsNothing);
      expect(total(tester), r'$59.97');
    });

    testWidgets('unavailable lines are flagged and excluded', (tester) async {
      await pumpCart(tester, {
        'GET /cart': (_) => json(
          cartJson([
            cartLineJson(1, quantity: 1, priceCents: 1000),
            cartLineJson(
              2,
              quantity: 5,
              priceCents: 2000,
              stock: 2,
              available: false,
            ),
          ]),
          200,
        ),
      });

      expect(find.text('Only 2 left'), findsOneWidget);
      expect(find.text('Unavailable items are not included'), findsOneWidget);
      expect(total(tester), r'$10.00');
    });

    testWidgets('a failed change keeps the cart and shows why', (tester) async {
      await pumpCart(tester, {
        'GET /cart': (_) => json(
          cartJson([cartLineJson(1, quantity: 1, priceCents: 1000)]),
          200,
        ),
        'PATCH /cart/items/1': offline,
      });

      await tester.tap(find.byTooltip('Increase'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Cannot reach the server'), findsOneWidget);
      expect(total(tester), r'$10.00');
    });

    testWidgets('clear asks first, then empties the cart', (tester) async {
      await pumpCart(tester, {
        'GET /cart': (_) => json(
          cartJson([cartLineJson(1, quantity: 1, priceCents: 1000)]),
          200,
        ),
        'DELETE /cart': (_) => empty(204),
      });

      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(find.text('Clear cart?'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Clear'));
      await tester.pumpAndSettle();

      expect(adapter.requests.last.method, 'DELETE');
      expect(find.text('Your cart is empty'), findsOneWidget);
    });
  });
}
