import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/catalog_models.dart';
import '../api/providers.dart';
import '../auth/auth_controller.dart';

/// The signed-in user's cart, mirrored from the server.
///
/// Every mutation returns the whole cart from the server, which replaces the
/// local state, so the app never has to reconcile its own guesses. Mutation
/// errors are rethrown (for a snack bar) and leave the last good cart in place.
class CartController extends AsyncNotifier<Cart> {
  @override
  Future<Cart> build() async {
    // A different (or no) user means a different cart.
    final user = await ref.watch(
      authControllerProvider.selectAsync((u) => u?.id),
    );
    if (user == null) return Cart.empty;
    return ref.read(apiClientProvider).cart();
  }

  Future<void> add(int productId, {int quantity = 1}) => _apply(
    () => ref.read(apiClientProvider).addToCart(productId, quantity: quantity),
  );

  Future<void> setQuantity(int productId, int quantity) => _apply(
    () => ref.read(apiClientProvider).setCartQuantity(productId, quantity),
  );

  Future<void> remove(int productId) =>
      _apply(() => ref.read(apiClientProvider).removeFromCart(productId));

  Future<void> clear() => _apply(() async {
    await ref.read(apiClientProvider).clearCart();
    return Cart.empty;
  });

  Future<void> _apply(Future<Cart> Function() call) async {
    // Let the initial load finish first: otherwise its (older) answer could
    // arrive after this change and overwrite it.
    try {
      await future;
    } catch (_) {
      // A failed load doesn't block changes; the change's answer replaces it.
    }
    state = AsyncData(await call());
  }
}

final cartProvider = AsyncNotifierProvider<CartController, Cart>(
  CartController.new,
);

/// Largest quantity the backend accepts per line (MAX_CART_QUANTITY).
const maxCartQuantity = 99;
