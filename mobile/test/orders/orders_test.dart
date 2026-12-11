import 'package:dio/dio.dart' show RequestOptions;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:prime_deals/api/token_storage.dart';
import 'package:prime_deals/main.dart';
import 'package:prime_deals/orders/order_detail_screen.dart';
import 'package:prime_deals/orders/order_list_screen.dart';
import 'package:prime_deals/time.dart';

import '../helpers/fake_adapter.dart';

void main() {
  late FakeAdapter adapter;
  late DateTime now;

  Future<void> pump(
    WidgetTester tester,
    Widget screen,
    Map<String, Handler> api,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    adapter = FakeAdapter(routes(signedInBackend(api)));
    final container = ProviderContainer(
      overrides: [
        ...testOverrides(adapter, InMemoryTokenStorage('t')),
        clockProvider.overrideWithValue(() => now),
      ],
      retry: noRetry,
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: screen),
      ),
    );
    await settle(tester);
  }

  setUp(() => now = orderCreatedAt.add(const Duration(seconds: 30)));

  List<RequestOptions> requestsTo(String path) => [
    for (final r in adapter.requests)
      if (r.uri.path == '/api$path') r,
  ];

  group('My orders', () {
    testWidgets('lists orders with status and total', (tester) async {
      await pump(tester, const OrderListScreen(), {
        'GET /orders': (_) => json(
          pageJson([
            orderJson('aaaaaaaa-1', totalCents: 3998),
            orderJson(
              'bbbbbbbb-2',
              status: 'SHIPPED',
              totalCents: 12999,
              actions: ['CONFIRM'],
            ),
          ]),
          200,
        ),
      });

      expect(find.text('#AAAAAAAA'), findsOneWidget);
      expect(find.text(r'$39.98'), findsOneWidget);
      expect(find.text(r'$129.99'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(ListTile),
          matching: find.text('Awaiting payment'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(ListTile),
          matching: find.text('Shipped'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('status chips filter the list', (tester) async {
      await pump(tester, const OrderListScreen(), {});
      expect(find.text('No orders yet'), findsOneWidget);
      expect(
        requestsTo('/orders').last.uri.queryParameters.containsKey('status'),
        isFalse,
      );

      // The chip row scrolls sideways on a phone.
      final chipRow = find
          .ancestor(
            of: find.widgetWithText(ChoiceChip, 'All'),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.drag(chipRow, const Offset(-300, 0));
      await settle(tester);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Shipped'));
      await settle(tester);

      expect(
        requestsTo('/orders').last.uri.queryParameters['status'],
        'SHIPPED',
      );
      expect(find.text('No orders that are "shipped"'), findsOneWidget);
    });

    testWidgets('error state, then retry', (tester) async {
      var fail = true;
      await pump(tester, const OrderListScreen(), {
        'GET /orders': (o) =>
            fail ? offline(o) : json(pageJson([orderJson('cccccccc-3')]), 200),
      });
      expect(find.textContaining('Cannot reach the server'), findsOneWidget);

      fail = false;
      await tester.tap(find.text('Retry'));
      await settle(tester);
      expect(find.text('#CCCCCCCC'), findsOneWidget);
    });
  });

  group('Order detail', () {
    const id = 'dddddddd-0000-0000-0000-000000000000';

    testWidgets('pending order: countdown ticks down', (tester) async {
      await pump(tester, const OrderDetailScreen(orderId: id), {
        'GET /orders/$id': (_) => json(orderJson(id), 200),
      });

      String countdown() =>
          tester.widget<Text>(find.byKey(const Key('order.countdown'))).data!;
      expect(countdown(), contains('14:30')); // 15 min − 30 s

      now = now.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(countdown(), contains('14:29'));

      expect(find.text('Pay \$39.98'), findsOneWidget);
      expect(find.text('Cancel order'), findsOneWidget);
      expect(find.text('Confirm receipt'), findsNothing);
    });

    testWidgets('countdown reaching zero reloads the order', (tester) async {
      var cancelled = false;
      await pump(tester, const OrderDetailScreen(orderId: id), {
        'GET /orders/$id': (_) => json(
          cancelled
              ? orderJson(
                  id,
                  status: 'CANCELLED',
                  actions: [],
                  cancelledAt: orderCreatedAt.add(const Duration(minutes: 15)),
                  cancelReason: 'Payment window expired',
                )
              : orderJson(id),
          200,
        ),
      });
      expect(requestsTo('/orders/$id'), hasLength(1));

      // The server's timeout worker cancels the order...
      cancelled = true;
      now = orderCreatedAt.add(const Duration(minutes: 15, seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);

      // ...and the app notices when the countdown ends.
      expect(requestsTo('/orders/$id'), hasLength(2));
      expect(find.text('Payment window expired'), findsOneWidget);
      expect(find.byKey(const Key('order.countdown')), findsNothing);
      expect(find.text('Pay \$39.98'), findsNothing);
    });

    testWidgets('pay moves the order to Paid', (tester) async {
      await pump(tester, const OrderDetailScreen(orderId: id), {
        'GET /orders/$id': (_) => json(orderJson(id), 200),
        'POST /orders/$id/pay': (_) => json(
          orderJson(
            id,
            status: 'PAID',
            actions: [],
            paidAt: orderCreatedAt.add(const Duration(minutes: 1)),
          ),
          200,
        ),
      });

      await tester.tap(find.text('Pay \$39.98'));
      await settle(tester);

      expect(requestsTo('/orders/$id/pay'), hasLength(1));
      expect(find.text('Payment received'), findsOneWidget);
      expect(find.text('Paid'), findsWidgets);
      expect(find.byKey(const Key('order.countdown')), findsNothing);
      expect(find.text('Cancel order'), findsNothing);
    });

    testWidgets('cancel asks first, then sends a reason', (tester) async {
      await pump(tester, const OrderDetailScreen(orderId: id), {
        'GET /orders/$id': (_) => json(orderJson(id), 200),
        'POST /orders/$id/cancel': (_) => json(
          orderJson(
            id,
            status: 'CANCELLED',
            actions: [],
            cancelledAt: orderCreatedAt.add(const Duration(minutes: 2)),
            cancelReason: 'Cancelled by buyer',
          ),
          200,
        ),
      });

      await tester.tap(find.text('Cancel order'));
      await settle(tester);
      expect(find.text('Cancel this order?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Cancel order'));
      await settle(tester);

      expect(requestsTo('/orders/$id/cancel').single.data, {
        'reason': 'Cancelled by buyer',
      });
      expect(find.text('Cancelled'), findsWidgets);
      expect(find.text('Cancelled by buyer'), findsOneWidget);
    });

    testWidgets('shipped order: confirm receipt', (tester) async {
      final paid = orderCreatedAt.add(const Duration(minutes: 1));
      final shipped = orderCreatedAt.add(const Duration(days: 1));
      await pump(tester, const OrderDetailScreen(orderId: id), {
        'GET /orders/$id': (_) => json(
          orderJson(
            id,
            status: 'SHIPPED',
            actions: ['CONFIRM'],
            paidAt: paid,
            shippedAt: shipped,
          ),
          200,
        ),
        'POST /orders/$id/confirm': (_) => json(
          orderJson(
              id,
              status: 'COMPLETED',
              actions: [],
              paidAt: paid,
              shippedAt: shipped,
            )
            ..['completedAt'] = shipped
                .add(const Duration(days: 2))
                .toIso8601String(),
          200,
        ),
      });

      // Timeline: Placed, Paid, Shipped done; Completed pending.
      expect(find.text(formatDateTime(shipped)), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsNWidgets(3));
      expect(find.byIcon(Icons.radio_button_unchecked), findsOneWidget);

      await tester.tap(find.text('Confirm receipt'));
      await settle(tester);

      expect(find.byIcon(Icons.check_circle), findsNWidgets(4));
      expect(find.text('Confirm receipt'), findsNothing);
    });

    testWidgets('pay after expiry: shows why and reloads', (tester) async {
      var calls = 0;
      await pump(tester, const OrderDetailScreen(orderId: id), {
        'GET /orders/$id': (_) => json(
          calls++ == 0
              ? orderJson(id)
              : orderJson(
                  id,
                  status: 'CANCELLED',
                  actions: [],
                  cancelledAt: orderCreatedAt.add(const Duration(minutes: 15)),
                  cancelReason: 'Payment window expired',
                ),
          200,
        ),
        'POST /orders/$id/pay': (_) => json({
          'statusCode': 409,
          'code': 'ORDER_EXPIRED',
          'message': 'The payment window for this order has closed',
        }, 409),
      });

      await tester.tap(find.text('Pay \$39.98'));
      await settle(tester);

      expect(
        find.text('The payment window for this order has closed'),
        findsOneWidget,
      );
      expect(find.text('Payment window expired'), findsOneWidget);
    });

    testWidgets('not found shows the error state', (tester) async {
      await pump(tester, const OrderDetailScreen(orderId: 'missing'), {});
      expect(find.text('Retry'), findsOneWidget);
    });
  });

  group('time helpers', () {
    test('formatRemaining', () {
      expect(formatRemaining(const Duration(minutes: 15)), '15:00');
      expect(formatRemaining(const Duration(seconds: 59)), '00:59');
      expect(
        formatRemaining(const Duration(hours: 1, minutes: 2, seconds: 3)),
        '1:02:03',
      );
      expect(formatRemaining(const Duration(seconds: -5)), '00:00');
    });
  });
}
