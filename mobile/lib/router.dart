import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'auth/auth_controller.dart';
import 'auth/login_screen.dart';
import 'auth/register_screen.dart';
import 'cart/cart_screen.dart';
import 'checkout/checkout_screen.dart';
import 'home/home_screen.dart';
import 'orders/order_detail_screen.dart';
import 'orders/order_list_screen.dart';
import 'products/product_detail_screen.dart';
import 'products/product_list_screen.dart';
import 'splash_screen.dart';

abstract final class Routes {
  static const splash = '/splash';
  static const login = '/login';
  static const register = '/register';
  static const home = '/';
  static const cart = '/cart';
  static const checkout = '/checkout';
  static const orders = '/orders';
}

const _publicRoutes = {Routes.login, Routes.register};

final routerProvider = Provider<GoRouter>((ref) {
  // Re-evaluates the redirect whenever the auth state changes, so signing in,
  // signing out and a 401 from any request all navigate by themselves.
  final refresh = ValueNotifier<AsyncValue<Object?>>(const AsyncLoading());
  ref
    ..listen(
      authControllerProvider,
      (_, next) => refresh.value = next,
      fireImmediately: true,
    )
    ..onDispose(refresh.dispose);

  final router = GoRouter(
    initialLocation: Routes.splash,
    refreshListenable: refresh,
    redirect: (context, state) {
      final auth = ref.read(authControllerProvider);
      final location = state.matchedLocation;

      // Still checking the stored token, or the check failed (offline):
      // the splash screen shows a spinner or a retry button.
      if (auth.isLoading || auth.hasError) {
        return location == Routes.splash ? null : Routes.splash;
      }

      final signedIn = auth.value != null;
      if (!signedIn) {
        return _publicRoutes.contains(location) ? null : Routes.login;
      }
      if (location == Routes.splash || _publicRoutes.contains(location)) {
        return Routes.home;
      }
      return null;
    },
    routes: [
      GoRoute(path: Routes.splash, builder: (_, _) => const SplashScreen()),
      GoRoute(path: Routes.login, builder: (_, _) => const LoginScreen()),
      GoRoute(path: Routes.register, builder: (_, _) => const RegisterScreen()),
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => HomeShell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.home,
                builder: (_, _) => const ProductListScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(path: Routes.cart, builder: (_, _) => const CartScreen()),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.orders,
                builder: (_, _) => const OrderListScreen(),
                routes: [
                  // /orders/:id — also the target of push notifications.
                  GoRoute(
                    path: ':id',
                    builder: (_, state) =>
                        OrderDetailScreen(orderId: state.pathParameters['id']!),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
      GoRoute(path: Routes.checkout, builder: (_, _) => const CheckoutScreen()),
      // Outside the shell, so the detail page covers the bottom bar.
      GoRoute(
        path: '/products/:id',
        builder: (_, state) => ProductDetailScreen(
          productId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0,
        ),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
