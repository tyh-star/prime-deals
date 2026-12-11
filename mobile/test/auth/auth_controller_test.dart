import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prime_deals/api/api_exception.dart';
import 'package:prime_deals/api/providers.dart';
import 'package:prime_deals/api/token_storage.dart';
import 'package:prime_deals/auth/auth_controller.dart';

import '../helpers/fake_adapter.dart';

void main() {
  group('startup check', () {
    test('no stored token: signed out, no request', () async {
      final adapter = FakeAdapter();
      final container = makeContainer(adapter, InMemoryTokenStorage());
      addTearDown(container.dispose);

      expect(await container.read(authControllerProvider.future), isNull);
      expect(adapter.requests, isEmpty);
    });

    test('stored token: GET /auth/me restores the session', () async {
      final adapter = FakeAdapter((_) => json(aliceJson, 200));
      final container = makeContainer(
        adapter,
        InMemoryTokenStorage('saved-token'),
      );
      addTearDown(container.dispose);

      final user = await container.read(authControllerProvider.future);

      expect(user?.username, 'alice');
      expect(adapter.requests.single.uri.path, '/api/auth/me');
      expect(
        adapter.requests.single.headers['Authorization'],
        'Bearer saved-token',
      );
    });

    test('rejected token: signed out and token cleared', () async {
      final storage = InMemoryTokenStorage('revoked');
      final container = makeContainer(
        FakeAdapter((_) => json({'statusCode': 401}, 401)),
        storage,
      );
      addTearDown(container.dispose);

      expect(await container.read(authControllerProvider.future), isNull);
      expect(storage.token, isNull);
    });

    test('offline: error state, token kept for the retry', () async {
      final storage = InMemoryTokenStorage('saved-token');
      final adapter = FakeAdapter(offline);
      final container = makeContainer(adapter, storage);
      addTearDown(container.dispose);

      await expectLater(
        container.read(authControllerProvider.future),
        throwsA(isA<ApiException>()),
      );
      expect(container.read(authControllerProvider).hasError, isTrue);
      expect(storage.token, 'saved-token');

      adapter.handler = (_) => json(aliceJson, 200);
      await container.read(authControllerProvider.notifier).retry();
      expect(container.read(authControllerProvider).value?.username, 'alice');
    });
  });

  test('login stores the token and signs in', () async {
    final storage = InMemoryTokenStorage();
    final container = makeContainer(
      FakeAdapter((_) => json(authJson('new'), 200)),
      storage,
    );
    addTearDown(container.dispose);
    await container.read(authControllerProvider.future);

    await container
        .read(authControllerProvider.notifier)
        .login('alice', 'secret123');

    expect(storage.token, 'new');
    expect(container.read(authControllerProvider).value?.username, 'alice');
  });

  test('logout clears the token even if the server call fails', () async {
    final storage = InMemoryTokenStorage('t');
    final adapter = FakeAdapter((_) => json(aliceJson, 200));
    final container = makeContainer(adapter, storage);
    addTearDown(container.dispose);
    await container.read(authControllerProvider.future);

    adapter.handler = offline;
    await container.read(authControllerProvider.notifier).logout();

    expect(adapter.requests.last.uri.path, '/api/auth/logout');
    expect(storage.token, isNull);
    expect(container.read(authControllerProvider).value, isNull);
  });

  test('a 401 from any later request signs the user out', () async {
    final storage = InMemoryTokenStorage('t');
    final adapter = FakeAdapter((_) => json(aliceJson, 200));
    final container = makeContainer(adapter, storage);
    addTearDown(container.dispose);
    await container.read(authControllerProvider.future);
    expect(container.read(authControllerProvider).value, isNotNull);

    // Any authenticated request that comes back 401, e.g. the token expired.
    adapter.handler = (_) => json({'statusCode': 401}, 401);
    await expectLater(
      container.read(apiClientProvider).me(),
      throwsA(isA<ApiException>()),
    );
    await Future<void>.delayed(Duration.zero);

    expect(storage.token, isNull);
    expect(container.read(authControllerProvider).value, isNull);
  });
}
