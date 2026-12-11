import 'package:flutter_test/flutter_test.dart';
import 'package:prime_deals/api/api_client.dart';
import 'package:prime_deals/api/api_exception.dart';
import 'package:prime_deals/api/models.dart';
import 'package:prime_deals/api/token_storage.dart';

import '../helpers/fake_adapter.dart';

void main() {
  late FakeAdapter adapter;
  late InMemoryTokenStorage storage;
  late int unauthorizedCalls;
  late ApiClient api;

  setUp(() {
    adapter = FakeAdapter();
    storage = InMemoryTokenStorage();
    unauthorizedCalls = 0;
    api = ApiClient(
      createDio(
        baseUrl: 'http://test/api',
        storage: storage,
        onUnauthorized: () => unauthorizedCalls++,
        adapter: adapter,
      ),
    );
  });

  group('login', () {
    test('posts credentials and parses the token and user', () async {
      adapter.handler = (_) => json(authJson('jwt-abc'), 200);

      final result = await api.login(username: 'alice', password: 'secret123');

      final req = adapter.requests.single;
      expect(req.method, 'POST');
      expect(req.uri.toString(), 'http://test/api/auth/login');
      expect(req.data, {'username': 'alice', 'password': 'secret123'});
      expect(req.headers.containsKey('Authorization'), isFalse);
      expect(result.accessToken, 'jwt-abc');
      expect(result.expiresIn, 7200);
      expect(result.user.username, 'alice');
      expect(result.user.role, Role.buyer);
    });

    test('a wrong password is an error, not a session expiry', () async {
      adapter.handler = (_) => json({
        'statusCode': 401,
        'message': 'Invalid username or password',
      }, 401);

      await expectLater(
        api.login(username: 'alice', password: 'nope'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 401)
              .having(
                (e) => e.message,
                'message',
                'Invalid username or password',
              ),
        ),
      );
      expect(unauthorizedCalls, 0);
    });
  });

  group('register', () {
    test('omits an empty phone number', () async {
      adapter.handler = (_) => json(authJson(), 201);

      await api.register(username: 'alice', password: 'secret123', phone: '');

      expect(adapter.requests.single.uri.path, '/api/auth/register');
      expect(adapter.requests.single.data, {
        'username': 'alice',
        'password': 'secret123',
      });
    });

    test('joins validation messages and keeps the error code', () async {
      adapter.handler = (_) => json({
        'statusCode': 400,
        'code': 'VALIDATION_FAILED',
        'message': ['username too short', 'password too short'],
      }, 400);

      await expectLater(
        api.register(username: 'a', password: 'b'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.code, 'code', 'VALIDATION_FAILED')
              .having(
                (e) => e.message,
                'message',
                'username too short. password too short',
              ),
        ),
      );
    });
  });

  group('bearer token', () {
    test('is attached when a token is stored', () async {
      storage.token = 'stored-token';
      adapter.handler = (_) => json(aliceJson, 200);

      final user = await api.me();

      expect(
        adapter.requests.single.headers['Authorization'],
        'Bearer stored-token',
      );
      expect(user.id, 1);
    });

    test(
      'a 401 on an authenticated request clears it and reports it',
      () async {
        storage.token = 'expired-token';
        adapter.handler = (_) =>
            json({'statusCode': 401, 'message': 'Unauthorized'}, 401);

        await expectLater(api.me(), throwsA(isA<ApiException>()));

        expect(storage.token, isNull);
        expect(unauthorizedCalls, 1);
      },
    );

    test('other errors keep the token', () async {
      storage.token = 'good-token';
      adapter.handler = (_) =>
          json({'statusCode': 500, 'message': 'Internal server error'}, 500);

      await expectLater(api.me(), throwsA(isA<ApiException>()));

      expect(storage.token, 'good-token');
      expect(unauthorizedCalls, 0);
    });
  });

  test('logout posts to /auth/logout with the token', () async {
    storage.token = 't';
    adapter.handler = (_) => empty(204);

    await api.logout();

    final req = adapter.requests.single;
    expect(req.method, 'POST');
    expect(req.uri.path, '/api/auth/logout');
    expect(req.headers['Authorization'], 'Bearer t');
  });

  test('no response becomes a network ApiException', () async {
    adapter.handler = offline;

    await expectLater(
      api.me(),
      throwsA(
        isA<ApiException>()
            .having((e) => e.isNetworkError, 'isNetworkError', isTrue)
            .having((e) => e.message, 'message', contains('Cannot reach')),
      ),
    );
  });
}
