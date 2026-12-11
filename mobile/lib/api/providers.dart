import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config.dart';
import 'api_client.dart';
import 'token_storage.dart';

/// Fires when the server rejects our token (401). The auth controller listens
/// to this rather than being called from the interceptor directly, which keeps
/// the provider graph acyclic (auth → api → dio, never dio → auth).
class SessionEvents {
  final _expired = StreamController<void>.broadcast();

  Stream<void> get expired => _expired.stream;

  void notifyExpired() => _expired.add(null);

  Future<void> dispose() => _expired.close();
}

final sessionEventsProvider = Provider<SessionEvents>((ref) {
  final events = SessionEvents();
  ref.onDispose(events.dispose);
  return events;
});

final tokenStorageProvider = Provider<TokenStorage>(
  (ref) => SecureTokenStorage(),
);

final dioProvider = Provider<Dio>((ref) {
  final events = ref.watch(sessionEventsProvider);
  final dio = createDio(
    baseUrl: apiBaseUrl,
    storage: ref.watch(tokenStorageProvider),
    onUnauthorized: events.notifyExpired,
  );
  ref.onDispose(dio.close);
  return dio;
});

final apiClientProvider = Provider<ApiClient>(
  (ref) => ApiClient(ref.watch(dioProvider)),
);
