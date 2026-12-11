import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_exception.dart';
import '../api/models.dart';
import '../api/providers.dart';

/// The signed-in user, or `null` when signed out.
///
/// While loading (app start) the state is `AsyncLoading`. If the startup
/// `/auth/me` check cannot reach the server the state is `AsyncError` and the
/// token is kept, so the user is not logged out just for being offline.
class AuthController extends AsyncNotifier<User?> {
  @override
  Future<User?> build() async {
    final sub = ref
        .watch(sessionEventsProvider)
        .expired
        .listen((_) => state = const AsyncData(null));
    ref.onDispose(sub.cancel);

    final token = await ref.read(tokenStorageProvider).read();
    if (token == null || token.isEmpty) return null;

    try {
      return await ref.read(apiClientProvider).me();
    } on ApiException catch (e) {
      // 401: the interceptor already cleared the token.
      // 404: the account was deleted.
      if (e.isUnauthorized || e.statusCode == 404) {
        await ref.read(tokenStorageProvider).clear();
        return null;
      }
      rethrow;
    }
  }

  /// Re-runs the startup check, e.g. from a "Retry" button after a network
  /// error.
  Future<void> retry() async {
    state = const AsyncLoading();
    ref.invalidateSelf();
    await future;
  }

  /// Throws [ApiException] on failure; the state is left untouched so the
  /// form can show the error.
  Future<void> login(String username, String password) async {
    final result = await ref
        .read(apiClientProvider)
        .login(username: username, password: password);
    await ref.read(tokenStorageProvider).write(result.accessToken);
    state = AsyncData(result.user);
  }

  Future<void> register(
    String username,
    String password, {
    String? phone,
  }) async {
    final result = await ref
        .read(apiClientProvider)
        .register(username: username, password: password, phone: phone);
    await ref.read(tokenStorageProvider).write(result.accessToken);
    state = AsyncData(result.user);
  }

  /// Signs out locally even if the server call fails (offline, token already
  /// expired): the local token is what keeps the user signed in.
  Future<void> logout() async {
    try {
      await ref.read(apiClientProvider).logout();
    } on ApiException {
      // Ignore: the token expires on its own within its TTL.
    }
    await ref.read(tokenStorageProvider).clear();
    state = const AsyncData(null);
  }
}

final authControllerProvider = AsyncNotifierProvider<AuthController, User?>(
  AuthController.new,
);
