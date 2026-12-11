import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../api/order_models.dart';
import '../money.dart';
import '../time.dart';
import '../widgets/states.dart';
import 'order_status_chip.dart';
import 'orders_controller.dart';

class OrderListScreen extends ConsumerStatefulWidget {
  const OrderListScreen({super.key});

  @override
  ConsumerState<OrderListScreen> createState() => _OrderListScreenState();
}

class _OrderListScreenState extends ConsumerState<OrderListScreen> {
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_maybeLoadMore);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _maybeLoadMore() {
    final current = ref.read(orderListProvider).value;
    // After a failure only the Retry row loads more, never a loop.
    if (current == null || current.loadMoreError != null) return;
    if (_scroll.hasClients && _scroll.position.extentAfter < 400) {
      ref.read(orderListProvider.notifier).loadMore();
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(orderListProvider);
    final status = ref.watch(orderStatusFilterProvider);
    ref.listen(orderListProvider, (_, _) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _maybeLoadMore();
      });
    });

    return Scaffold(
      appBar: AppBar(
        title: const Text('My orders'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: _StatusChips(selected: status),
        ),
      ),
      body: switch (list) {
        AsyncData(:final value) => RefreshIndicator(
          onRefresh: () => ref.refresh(orderListProvider.future),
          child: value.items.isEmpty
              ? LayoutBuilder(
                  builder: (context, c) => SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    child: SizedBox(
                      height: c.maxHeight,
                      child: EmptyView(
                        icon: Icons.receipt_long_outlined,
                        message: status == null
                            ? 'No orders yet'
                            : 'No orders that are "${status.label.toLowerCase()}"',
                      ),
                    ),
                  ),
                )
              : ListView.separated(
                  controller: _scroll,
                  physics: const AlwaysScrollableScrollPhysics(),
                  itemCount: value.items.length + 1,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, i) => i < value.items.length
                      ? _OrderTile(value.items[i])
                      : _Footer(value),
                ),
        ),
        AsyncError(:final error) => ErrorView(
          error: error,
          onRetry: () => ref.invalidate(orderListProvider),
        ),
        _ => const LoadingView(),
      },
    );
  }
}

class _StatusChips extends ConsumerWidget {
  const _StatusChips({required this.selected});

  final OrderStatus? selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.read(orderStatusFilterProvider.notifier);
    Widget chip(String label, OrderStatus? value) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected == value,
        onSelected: (_) => filter.set(value),
      ),
    );
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          chip('All', null),
          for (final s in OrderStatus.values) chip(s.label, s),
        ],
      ),
    );
  }
}

class _OrderTile extends StatelessWidget {
  const _OrderTile(this.order);

  final Order order;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final first = order.items.firstOrNull?.productName ?? '';
    final more = order.items.length - 1;
    return ListTile(
      onTap: () => context.go('/orders/${order.id}'),
      title: Text('#${order.shortId}', style: theme.textTheme.titleSmall),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            OrderStatusChip(order.status),
            const SizedBox(height: 4),
            Text(
              more > 0 ? '$first and $more more' : first,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(formatDateTime(order.createdAt)),
          ],
        ),
      ),
      trailing: Text(
        formatCents(order.totalCents),
        style: theme.textTheme.titleMedium,
      ),
    );
  }
}

class _Footer extends ConsumerWidget {
  const _Footer(this.state);

  final OrderListState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Widget child;
    if (state.loadMoreError != null) {
      child = TextButton(
        onPressed: () => ref.read(orderListProvider.notifier).loadMore(),
        child: Text('${state.loadMoreError!.message} Retry'),
      );
    } else if (state.hasMore) {
      child = const CircularProgressIndicator();
    } else {
      child = const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Center(child: child),
    );
  }
}
