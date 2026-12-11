import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:prime_deals/api/token_storage.dart';
import 'package:prime_deals/auth/auth_controller.dart';
import 'package:prime_deals/auth/login_screen.dart';

import '../helpers/fake_adapter.dart';

void main() {
  late FakeAdapter adapter;
  late InMemoryTokenStorage storage;
  late ProviderContainer container;

  Future<void> pumpLogin(WidgetTester tester) async {
    adapter = FakeAdapter();
    storage = InMemoryTokenStorage();
    container = makeContainer(adapter, storage);
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: LoginScreen()),
      ),
    );
  }

  final username = find.byKey(const Key('login.username'));
  final password = find.byKey(const Key('login.password'));
  final submit = find.byKey(const Key('login.submit'));

  testWidgets('empty fields show validation errors and send nothing', (
    tester,
  ) async {
    await pumpLogin(tester);

    await tester.tap(submit);
    await tester.pump();

    expect(find.text('Enter your username'), findsOneWidget);
    expect(find.text('Enter your password'), findsOneWidget);
    expect(adapter.requests, isEmpty);
  });

  testWidgets('valid credentials sign in and store the token', (tester) async {
    await pumpLogin(tester);
    adapter.handler = (_) => json(authJson('jwt-from-login'), 200);

    await tester.enterText(username, '  alice  ');
    await tester.enterText(password, 'secret123');
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(adapter.requests.single.data, {
      'username': 'alice', // trimmed
      'password': 'secret123',
    });
    expect(storage.token, 'jwt-from-login');
    expect(container.read(authControllerProvider).value?.username, 'alice');
    expect(find.byKey(const Key('login.error')), findsNothing);
  });

  testWidgets('a rejected login shows the server message', (tester) async {
    await pumpLogin(tester);
    adapter.handler = (_) => json({
      'statusCode': 401,
      'message': 'Invalid username or password',
    }, 401);

    await tester.enterText(username, 'alice');
    await tester.enterText(password, 'wrong-password');
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(find.text('Invalid username or password'), findsOneWidget);
    expect(storage.token, isNull);
    expect(container.read(authControllerProvider).value, isNull);
    // The form is usable again.
    expect(tester.widget<FilledButton>(submit).onPressed, isNotNull);
  });

  testWidgets('offline shows a connection error', (tester) async {
    await pumpLogin(tester);
    adapter.handler = offline;

    await tester.enterText(username, 'alice');
    await tester.enterText(password, 'secret123');
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(find.textContaining('Cannot reach the server'), findsOneWidget);
  });
}
