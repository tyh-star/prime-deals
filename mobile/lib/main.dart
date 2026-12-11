import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'router.dart';

void main() {
  runApp(const ProviderScope(retry: noRetry, child: PrimeDealsApp()));
}

/// Riverpod 3 retries failing providers automatically. Network failures here
/// are surfaced to the user with an explicit "Retry" button instead, so the
/// silent background retries are turned off.
Duration? noRetry(int retryCount, Object error) => null;

class PrimeDealsApp extends ConsumerWidget {
  const PrimeDealsApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: 'Prime Deals',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFE4572E)),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
        ),
      ),
      routerConfig: ref.watch(routerProvider),
    );
  }
}
