import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../api/catalog_models.dart';
import '../money.dart';
import '../widgets/product_image.dart';
import '../widgets/states.dart';
import '../checkout/checkout_controller.dart';
import 'cart_controller.dart';

class CartScreen extends ConsumerStatefulWidget {
  const CartScreen({super.key});

  @override
  ConsumerState<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends ConsumerState<CartScreen> {
  /// One change at a time: the server answers each with the whole cart, and
  /// overlapping answers could arrive out of order.
  bool _busy = false;

  Future<void> _run(Future<void> Function(CartController c) change) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await change(ref.read(cartProvider.notifier));
    } catch (e) {
      if (mounted) showErrorSnackBar(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmClear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear cart?'),
        content: const Text('This removes every item from your cart.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (ok == true) await _run((c) => c.clear());
  }

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartProvider);
    final value = cart.value;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Cart'),
        actions: [
          if (value != null && !value.isEmpty)
            TextButton(
              onPressed: _busy ? null : _confirmClear,
              child: const Text('Clear'),
            ),
        ],
        bottom: _busy
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(minHeight: 2),
              )
            : null,
      ),
      body: switch (cart) {
        AsyncData(:final value) when value.isEmpty => EmptyView(
          icon: Icons.shopping_cart_outlined,
          message: 'Your cart is empty',
          action: FilledButton.tonal(
            onPressed: () => context.go('/'),
            child: const Text('Browse products'),
          ),
        ),
        AsyncData(:final value) => RefreshIndicator(
          onRefresh: () => ref.refresh(cartProvider.future),
          child: ListView.separated(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: value.lines.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (_, i) => _CartLineTile(
              line: value.lines[i],
              enabled: !_busy,
              onQuantity: (q) =>
                  _run((c) => c.setQuantity(value.lines[i].productId, q)),
              onRemove: () => _run((c) => c.remove(value.lines[i].productId)),
            ),
          ),
        ),
        AsyncError(:final error) => ErrorView(
          error: error,
          onRetry: () => ref.invalidate(cartProvider),
        ),
        _ => const LoadingView(),
      },
      bottomNavigationBar: value == null || value.isEmpty
          ? null
          : _TotalBar(
              cart: value,
              onCheckout: _busy
                  ? () {}
                  : () {
                      ref.read(checkoutProvider.notifier).clearError();
                      context.push('/checkout');
                    },
            ),
    );
  }
}

class _CartLineTile extends StatelessWidget {
  const _CartLineTile({
    required this.line,
    required this.enabled,
    required this.onQuantity,
    required this.onRemove,
  });

  final CartLine line;
  final bool enabled;
  final ValueChanged<int> onQuantity;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox.square(
              dimension: 72,
              child: ProductImage(
                path: line.images.firstOrNull,
                name: line.name,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InkWell(
                  onTap: () => context.push('/products/${line.productId}'),
                  child: Text(
                    line.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                Text(
                  '${formatCents(line.priceCents)} each',
                  style: theme.textTheme.bodySmall,
                ),
                if (!line.available)
                  Text(
                    line.stock == 0
                        ? 'No longer available'
                        : 'Only ${line.stock} left',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Decrease',
                      icon: const Icon(Icons.remove_circle_outline),
                      onPressed: enabled && line.quantity > 1
                          ? () => onQuantity(line.quantity - 1)
                          : null,
                    ),
                    Text(
                      '${line.quantity}',
                      style: theme.textTheme.titleMedium,
                    ),
                    IconButton(
                      tooltip: 'Increase',
                      icon: const Icon(Icons.add_circle_outline),
                      onPressed: enabled && line.quantity < maxCartQuantity
                          ? () => onQuantity(line.quantity + 1)
                          : null,
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Remove',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: enabled ? onRemove : null,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            formatCents(line.subtotalCents),
            style: theme.textTheme.titleSmall?.copyWith(
              decoration: line.available ? null : TextDecoration.lineThrough,
            ),
          ),
        ],
      ),
    );
  }
}

class _TotalBar extends StatelessWidget {
  const _TotalBar({required this.cart, required this.onCheckout});

  final Cart cart;
  final VoidCallback onCheckout;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      elevation: 4,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Total', style: theme.textTheme.bodySmall),
                    Text(
                      formatCents(cart.totalCents),
                      key: const Key('cart.total'),
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (cart.hasUnavailable)
                      Text(
                        'Unavailable items are not included',
                        style: theme.textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
              FilledButton(
                key: const Key('cart.checkout'),
                onPressed: cart.totalCents > 0 ? onCheckout : null,
                child: const Text('Checkout'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
