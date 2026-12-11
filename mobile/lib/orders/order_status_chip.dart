import 'package:material_ui/material_ui.dart';

import '../api/order_models.dart';

class OrderStatusChip extends StatelessWidget {
  const OrderStatusChip(this.status, {super.key});

  final OrderStatus status;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (bg, fg) = switch (status) {
      OrderStatus.pendingPayment => (
        colors.tertiaryContainer,
        colors.onTertiaryContainer,
      ),
      OrderStatus.paid || OrderStatus.shipped => (
        colors.primaryContainer,
        colors.onPrimaryContainer,
      ),
      OrderStatus.completed => (
        colors.secondaryContainer,
        colors.onSecondaryContainer,
      ),
      OrderStatus.cancelled => (
        colors.surfaceContainerHighest,
        colors.onSurfaceVariant,
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        status.label,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(color: fg),
      ),
    );
  }
}
