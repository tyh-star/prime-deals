import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../api/order_models.dart';
import '../money.dart';
import '../time.dart';
import '../widgets/product_image.dart';
import '../widgets/states.dart';
import 'order_status_chip.dart';
import 'orders_controller.dart';

class OrderDetailScreen extends ConsumerWidget {
  const OrderDetailScreen({super.key, required this.orderId});

  final String orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final order = ref.watch(orderDetailProvider(orderId));
    return Scaffold(
      appBar: AppBar(
        title: Text(
          order.value == null ? 'Order' : 'Order #${order.value!.shortId}',
        ),
      ),
      body: switch (order) {
        AsyncData(:final value) => RefreshIndicator(
          onRefresh: () => ref.refresh(orderDetailProvider(orderId).future),
          child: _OrderBody(value),
        ),
        AsyncError(:final error) => ErrorView(
          error: error,
          onRetry: () => ref.invalidate(orderDetailProvider(orderId)),
        ),
        _ => const LoadingView(),
      },
      // Buyer actions only; SHIP belongs to the seller's tools.
      bottomNavigationBar:
          order.value != null &&
              order.value!.actions.any((a) => a != OrderAction.ship)
          ? _ActionBar(order.value!)
          : null,
    );
  }
}

class _OrderBody extends ConsumerWidget {
  const _OrderBody(this.order);

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            OrderStatusChip(order.status),
            const SizedBox(width: 12),
            // Large totals shrink instead of overflowing on narrow phones.
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    formatCents(order.totalCents),
                    key: const Key('order.total'),
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        if (order.status == OrderStatus.pendingPayment) ...[
          const SizedBox(height: 16),
          PaymentCountdown(
            expiresAt: order.expiresAt,
            onExpired: () => ref
                .read(orderDetailProvider(order.id).notifier)
                .reload()
                .catchError((_) {}),
          ),
        ],
        const SizedBox(height: 24),
        Text('Status', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        OrderTimeline(order),
        const SizedBox(height: 24),
        Text('Items', style: theme.textTheme.titleMedium),
        for (final item in order.items)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox.square(
                dimension: 48,
                child: ProductImage(
                  path: item.productImage,
                  name: item.productName,
                ),
              ),
            ),
            title: Text(item.productName),
            subtitle: Text(
              '${item.quantity} × ${formatCents(item.unitPriceCents)}',
            ),
            trailing: Text(formatCents(item.subtotalCents)),
          ),
        const SizedBox(height: 8),
        Text(
          'Placed ${formatDateTime(order.createdAt)}',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

/// Time left to pay, ticking every second. Calls [onExpired] once when it
/// reaches zero so the screen can fetch the order again (the server cancels
/// unpaid orders on its own timer).
class PaymentCountdown extends ConsumerStatefulWidget {
  const PaymentCountdown({
    super.key,
    required this.expiresAt,
    required this.onExpired,
  });

  final DateTime expiresAt;
  final VoidCallback onExpired;

  @override
  ConsumerState<PaymentCountdown> createState() => _PaymentCountdownState();
}

class _PaymentCountdownState extends ConsumerState<PaymentCountdown> {
  Timer? _timer;
  bool _notified = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(clockProvider)();
    final remaining = widget.expiresAt.difference(now);
    final expired = remaining <= Duration.zero;
    if (expired && !_notified) {
      _notified = true;
      _timer?.cancel();
      WidgetsBinding.instance.addPostFrameCallback((_) => widget.onExpired());
    }
    final colors = Theme.of(context).colorScheme;
    return Card(
      color: expired ? colors.errorContainer : colors.tertiaryContainer,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(expired ? Icons.timer_off_outlined : Icons.timer_outlined),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                expired
                    ? 'The payment window has closed.'
                    : 'Pay within ${formatRemaining(remaining)} '
                          'or the order is cancelled.',
                key: const Key('order.countdown'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Placed → Paid → Shipped → Completed, or Placed → (Paid) → Cancelled.
/// Built from the order's timestamps.
class OrderTimeline extends StatelessWidget {
  const OrderTimeline(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context) {
    final steps = <({String label, DateTime? at, String? note})>[
      (label: 'Placed', at: order.createdAt, note: null),
      if (order.status != OrderStatus.cancelled || order.paidAt != null)
        (label: 'Paid', at: order.paidAt, note: null),
      if (order.status == OrderStatus.cancelled)
        (label: 'Cancelled', at: order.cancelledAt, note: order.cancelReason)
      else ...[
        (label: 'Shipped', at: order.shippedAt, note: null),
        (label: 'Completed', at: order.completedAt, note: null),
      ],
    ];
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Column(
      children: [
        for (var i = 0; i < steps.length; i++)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 24,
                  child: Column(
                    children: [
                      Icon(
                        steps[i].at != null
                            ? Icons.check_circle
                            : Icons.radio_button_unchecked,
                        size: 20,
                        color: steps[i].at != null
                            ? (steps[i].label == 'Cancelled'
                                  ? colors.error
                                  : colors.primary)
                            : colors.outline,
                      ),
                      if (i < steps.length - 1)
                        Expanded(
                          child: VerticalDivider(
                            width: 2,
                            thickness: 2,
                            color: steps[i + 1].at != null
                                ? colors.primary
                                : colors.outlineVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          steps[i].label,
                          style: text.titleSmall?.copyWith(
                            color: steps[i].at != null ? null : colors.outline,
                          ),
                        ),
                        if (steps[i].at != null)
                          Text(
                            formatDateTime(steps[i].at!),
                            style: text.bodySmall,
                          ),
                        if (steps[i].note != null)
                          Text(steps[i].note!, style: text.bodySmall),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _ActionBar extends ConsumerStatefulWidget {
  const _ActionBar(this.order);

  final Order order;

  @override
  ConsumerState<_ActionBar> createState() => _ActionBarState();
}

class _ActionBarState extends ConsumerState<_ActionBar> {
  bool _busy = false;

  OrderDetailController get _controller =>
      ref.read(orderDetailProvider(widget.order.id).notifier);

  Future<void> _run(Future<void> Function() action, String done) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(done)));
      }
    } catch (e) {
      if (mounted) showErrorSnackBar(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancel this order?'),
        content: const Text('The items go back on sale.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep order'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Cancel order'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await _run(
        () => _controller.cancel(reason: 'Cancelled by buyer'),
        'Order cancelled',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            if (order.can(OrderAction.cancel))
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy ? null : _cancel,
                  child: const Text('Cancel order'),
                ),
              ),
            if (order.can(OrderAction.cancel) &&
                (order.can(OrderAction.pay) || order.can(OrderAction.confirm)))
              const SizedBox(width: 12),
            if (order.can(OrderAction.pay))
              Expanded(
                child: FilledButton(
                  onPressed: _busy
                      ? null
                      : () => _run(_controller.pay, 'Payment received'),
                  child: Text('Pay ${formatCents(order.totalCents)}'),
                ),
              ),
            if (order.can(OrderAction.confirm))
              Expanded(
                child: FilledButton(
                  onPressed: _busy
                      ? null
                      : () =>
                            _run(_controller.confirm, 'Thanks for confirming'),
                  child: const Text('Confirm receipt'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
