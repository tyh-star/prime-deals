import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../api/api_exception.dart';
import '../api/catalog_models.dart';
import '../cart/cart_controller.dart';
import '../money.dart';
import '../widgets/states.dart';
import 'checkout_controller.dart';

class CheckoutScreen extends ConsumerWidget {
  const CheckoutScreen({super.key});

  Future<void> _place(BuildContext context, WidgetRef ref, Cart cart) async {
    try {
      final placed = await ref.read(checkoutProvider.notifier).placeOrder(cart);
      if (context.mounted) context.go('/orders/${placed.order.id}');
    } on ApiException {
      // Shown from the checkout state below.
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(cartProvider);
    final checkout = ref.watch(checkoutProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Checkout')),
      body: switch (cart) {
        AsyncData(:final value) when value.totalCents == 0 => EmptyView(
          icon: Icons.remove_shopping_cart_outlined,
          message: 'Nothing in your cart can be ordered right now.',
          action: FilledButton.tonal(
            onPressed: () => context.go('/cart'),
            child: const Text('Back to cart'),
          ),
        ),
        AsyncData(:final value) => _Summary(cart: value),
        AsyncError(:final error) => ErrorView(
          error: error,
          onRetry: () => ref.invalidate(cartProvider),
        ),
        _ => const LoadingView(),
      },
      bottomNavigationBar: switch (cart) {
        AsyncData(:final value) when value.totalCents > 0 => _PlaceOrderBar(
          cart: value,
          state: checkout,
          onPlace: () => _place(context, ref, value),
        ),
        _ => null,
      },
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.cart});

  final Cart cart;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lines = cart.lines.where((l) => l.available).toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final line in lines)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(line.name),
            subtitle: Text(
              '${line.quantity} × ${formatCents(line.priceCents)}',
            ),
            trailing: Text(
              formatCents(line.subtotalCents),
              style: theme.textTheme.titleSmall,
            ),
          ),
        if (cart.hasUnavailable)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Unavailable items stay in your cart and are not ordered.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        const Divider(height: 32),
        Text(
          'You have 15 minutes to pay after placing the order. '
          'Stock is reserved for you until then.',
          style: theme.textTheme.bodyMedium,
        ),
      ],
    );
  }
}

class _PlaceOrderBar extends StatelessWidget {
  const _PlaceOrderBar({
    required this.cart,
    required this.state,
    required this.onPlace,
  });

  final Cart cart;
  final CheckoutState state;
  final VoidCallback onPlace;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final error = state.error;
    return Material(
      elevation: 4,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (state.placing && state.retry > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Connection problem, retrying (${state.retry})…',
                    key: const Key('checkout.retrying'),
                    textAlign: TextAlign.center,
                  ),
                ),
              if (error != null && !state.placing) ...[
                Text(
                  error.message,
                  key: const Key('checkout.error'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
                if (isRetryable(error))
                  Text(
                    'Trying again is safe: it cannot create a second order.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall,
                  ),
                const SizedBox(height: 8),
              ],
              Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Total', style: theme.textTheme.bodySmall),
                        Text(
                          formatCents(cart.totalCents),
                          key: const Key('checkout.total'),
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  FilledButton(
                    key: const Key('checkout.place'),
                    onPressed: state.placing ? null : onPlace,
                    child: state.placing
                        ? const SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(error == null ? 'Place order' : 'Try again'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
