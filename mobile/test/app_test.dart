import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:prime_deals/api/api_exception.dart';
import 'package:prime_deals/api/providers.dart';
import 'package:prime_deals/api/token_storage.dart';
import 'package:prime_deals/cart/cart_screen.dart';
import 'package:prime_deals/main.dart';
import 'package:prime_deals/products/product_list_screen.dart';

import 'helpers/fake_adapter.dart';

/// End-to-end navigation: startup check, sign out, and a 401 mid-session.
void main() {
  Future<ProviderContainer> pumpApp(
    WidgetTester tester,
    FakeAdapter adapter,
    InMemoryTokenStorage storage,
  ) async {
    final container = makeContainer(adapter, storage);
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const PrimeDealsApp(),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('no token: lands on the sign-in screen', (tester) async {
    await pumpApp(tester, FakeAdapter(), InMemoryTokenStorage());

    expect(find.text('Sign in'), findsWidgets);
    expect(find.text('Prime Deals'), findsOneWidget);
  });

  testWidgets('saved token: stays signed in across restarts', (tester) async {
    final adapter = FakeAdapter(routes(signedInBackend()));
    await pumpApp(tester, adapter, InMemoryTokenStorage('saved'));

    expect(find.byType(ProductListScreen), findsOneWidget);
    expect(find.text('Shop'), findsOneWidget);
    expect(adapter.requests.first.uri.path, '/api/auth/me');
  });

  testWidgets('bottom bar switches to the cart with a badge', (tester) async {
    await pumpApp(
      tester,
      FakeAdapter(
        routes(
          signedInBackend({
            'GET /cart': (_) => json(
              cartJson([cartLineJson(1, quantity: 3, priceCents: 100)]),
              200,
            ),
          }),
        ),
      ),
      InMemoryTokenStorage('saved'),
    );

    expect(find.text('3'), findsOneWidget); // badge
    await tester.tap(find.text('Cart'));
    await tester.pumpAndSettle();

    expect(find.byType(CartScreen), findsOneWidget);
    expect(find.text(r'$3.00'), findsWidgets);
  });

  testWidgets('sign out returns to the sign-in screen', (tester) async {
    final storage = InMemoryTokenStorage('saved');
    final adapter = FakeAdapter(routes(signedInBackend()));
    await pumpApp(tester, adapter, storage);

    await tester.tap(find.byTooltip('Sign out'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('login.submit')), findsOneWidget);
    expect(storage.token, isNull);
  });

  testWidgets('a 401 mid-session sends the user to sign in', (tester) async {
    final storage = InMemoryTokenStorage('saved');
    final adapter = FakeAdapter(routes(signedInBackend()));
    final container = await pumpApp(tester, adapter, storage);
    expect(find.byType(ProductListScreen), findsOneWidget);

    adapter.handler = (_) => json({'statusCode': 401}, 401);
    await tester.runAsync(() async {
      await expectLater(
        container.read(apiClientProvider).me(),
        throwsA(isA<ApiException>()),
      );
    });
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('login.submit')), findsOneWidget);
    expect(storage.token, isNull);
  });

  testWidgets('offline at startup: retry button, then signed in', (
    tester,
  ) async {
    final adapter = FakeAdapter(offline);
    await pumpApp(tester, adapter, InMemoryTokenStorage('saved'));

    expect(find.textContaining('Cannot reach the server'), findsOneWidget);

    adapter.handler = routes(signedInBackend());
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.byType(ProductListScreen), findsOneWidget);
  });
}
