import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:prime_deals/api/token_storage.dart';
import 'package:prime_deals/products/product_detail_screen.dart';
import 'package:prime_deals/products/product_list_screen.dart';

import '../helpers/fake_adapter.dart';

void main() {
  late FakeAdapter adapter;

  Future<void> pump(
    WidgetTester tester,
    Widget screen,
    Map<String, Handler> api,
  ) async {
    // A phone-sized screen (360 × 800 logical pixels).
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    adapter = FakeAdapter(routes(signedInBackend(api)));
    final container = makeContainer(adapter, InMemoryTokenStorage('t'));
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: screen),
      ),
    );
    await settle(tester);
  }

  List<Uri> productRequests() => [
    for (final r in adapter.requests)
      if (r.uri.path == '/api/products') r.uri,
  ];

  group('ProductListScreen', () {
    testWidgets('shows products with prices formatted from cents', (
      tester,
    ) async {
      await pump(tester, const ProductListScreen(), {
        'GET /products': (_) => json(
          pageJson([
            productJson(1, name: 'Keyboard', priceCents: 8950),
            productJson(2, name: 'Skillet', priceCents: 3499, stock: 0),
          ]),
          200,
        ),
      });

      expect(find.text('Keyboard'), findsOneWidget);
      expect(find.text(r'$89.50'), findsOneWidget);
      expect(find.text(r'$34.99'), findsOneWidget);
      expect(find.text('Out of stock'), findsOneWidget);
    });

    testWidgets('empty state', (tester) async {
      await pump(tester, const ProductListScreen(), {});

      expect(find.text('No products yet'), findsOneWidget);
    });

    testWidgets('error state, then retry', (tester) async {
      var fail = true;
      await pump(tester, const ProductListScreen(), {
        'GET /products': (o) => fail
            ? json({'statusCode': 500, 'message': 'Internal server error'}, 500)
            : json(pageJson([productJson(1, name: 'Keyboard')]), 200),
      });

      expect(find.text('Internal server error'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      fail = false;
      await tester.tap(find.text('Retry'));
      await settle(tester);

      expect(find.text('Keyboard'), findsOneWidget);
    });

    testWidgets('offline shows a connection error, not a crash', (
      tester,
    ) async {
      await pump(tester, const ProductListScreen(), {'GET /products': offline});

      expect(find.textContaining('Cannot reach the server'), findsOneWidget);
    });

    testWidgets('scrolling to the end loads the next page', (tester) async {
      await pump(tester, const ProductListScreen(), {
        'GET /products': (o) {
          final page = int.parse(o.queryParameters['page'].toString());
          final ids = page == 1
              ? List.generate(20, (i) => i + 1)
              : List.generate(5, (i) => i + 21);
          return json(
            pageJson(
              [for (final id in ids) productJson(id)],
              total: 25,
              page: page,
            ),
            200,
          );
        },
      });
      expect(productRequests().length, 1);

      await tester.dragUntilVisible(
        find.text('25 products'),
        find.byType(CustomScrollView),
        const Offset(0, -400),
      );
      await settle(tester);

      expect(productRequests().map((u) => u.queryParameters['page']), [
        '1',
        '2',
      ]);
      expect(find.text('25 products'), findsOneWidget);
    });

    testWidgets('a failed next page keeps the list and offers retry', (
      tester,
    ) async {
      var failPage2 = true;
      await pump(tester, const ProductListScreen(), {
        'GET /products': (o) {
          final page = int.parse(o.queryParameters['page'].toString());
          if (page == 2 && failPage2) return offline(o);
          final ids = page == 1 ? [1, 2] : [3];
          return json(
            pageJson(
              [for (final id in ids) productJson(id)],
              total: 3,
              pageSize: 2,
              page: page,
            ),
            200,
          );
        },
      });

      // Two products don't fill the screen, so page 2 is requested at once.
      expect(find.text('Product 1'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      failPage2 = false;
      await tester.tap(find.text('Retry'));
      await settle(tester);
      expect(find.text('Product 3'), findsOneWidget);
      expect(find.text('3 products'), findsOneWidget);
    });

    testWidgets('category chip and search filter the list', (tester) async {
      await pump(tester, const ProductListScreen(), {
        'GET /products/categories': (_) => json(['Apparel', 'Home'], 200),
        'GET /products': (o) =>
            json(pageJson([productJson(1, name: 'Item')]), 200),
      });

      await tester.tap(find.text('Apparel'));
      await settle(tester);
      expect(productRequests().last.queryParameters['category'], 'Apparel');

      await tester.enterText(
        find.byKey(const Key('products.search')),
        'hoodie',
      );
      await tester.pump(const Duration(milliseconds: 500));
      await settle(tester);
      expect(productRequests().last.queryParameters, {
        'page': '1',
        'pageSize': '20',
        'q': 'hoodie',
        'category': 'Apparel',
      });

      await tester.tap(find.text('All'));
      await settle(tester);
      expect(
        productRequests().last.queryParameters.containsKey('category'),
        isFalse,
      );
    });

    testWidgets('search with no results shows its own empty state', (
      tester,
    ) async {
      await pump(tester, const ProductListScreen(), {
        'GET /products': (o) => json(
          pageJson(o.queryParameters['q'] == null ? [productJson(1)] : []),
          200,
        ),
      });

      await tester.enterText(find.byKey(const Key('products.search')), 'zzz');
      await tester.pump(const Duration(milliseconds: 500));
      await settle(tester);

      expect(find.text('No products match your search'), findsOneWidget);
    });
  });

  group('ProductDetailScreen', () {
    testWidgets('shows details, one page per image, and adds to cart', (
      tester,
    ) async {
      await pump(tester, const ProductDetailScreen(productId: 7), {
        'GET /products/7': (_) => json(
          productJson(
            7,
            name: 'Hoodie',
            priceCents: 7900,
            stock: 3,
            // Unresolvable in tests: each falls back to the letter tile.
            images: ['/uploads/a.webp', '/uploads/b.webp', '/demo/c.svg'],
          ),
          200,
        ),
        'POST /cart/items': (_) => json(
          cartJson([cartLineJson(7, quantity: 1, priceCents: 7900)]),
          200,
        ),
      });

      expect(find.text(r'$79.00'), findsOneWidget);
      expect(find.text('3 in stock'), findsOneWidget);
      expect(find.text('Sold by bob'), findsOneWidget);
      expect(find.byType(PageView), findsOneWidget);
      expect(find.byType(AnimatedContainer), findsNWidgets(3)); // page dots

      await tester.tap(find.text('Add to cart'));
      await settle(tester);

      final post = adapter.requests.singleWhere((r) => r.method == 'POST');
      expect(post.uri.path, '/api/cart/items');
      expect(post.data, {'productId': 7, 'quantity': 1});
      // The cart's first load finished before the add, never after it.
      expect(adapter.requests.last, same(post));
      expect(find.text('Added to cart'), findsOneWidget);
    });

    testWidgets('out of stock disables the button', (tester) async {
      await pump(tester, const ProductDetailScreen(productId: 7), {
        'GET /products/7': (_) => json(productJson(7, stock: 0), 200),
      });

      final button = find.ancestor(
        of: find.text('Out of stock').last,
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      );
      expect(tester.widget<ButtonStyleButton>(button).onPressed, isNull);
    });

    testWidgets('not found shows the error state', (tester) async {
      await pump(tester, const ProductDetailScreen(productId: 404), {});

      expect(find.text('Retry'), findsOneWidget);
    });
  });
}
