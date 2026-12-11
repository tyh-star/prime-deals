import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../api/catalog_models.dart';
import '../api/order_models.dart';
import '../api/providers.dart';
import '../auth/auth_controller.dart';

const orderPageSize = 20;

/// `null` = all statuses.
class OrderStatusFilter extends Notifier<OrderStatus?> {
  @override
  OrderStatus? build() => null;

  void set(OrderStatus? status) => state = status;
}

final orderStatusFilterProvider =
    NotifierProvider<OrderStatusFilter, OrderStatus?>(OrderStatusFilter.new);

class OrderListState {
  const OrderListState({
    required this.items,
    required this.total,
    required this.page,
    this.loadingMore = false,
    this.loadMoreError,
  });

  final List<Order> items;
  final int total;
  final int page;
  final bool loadingMore;
  final ApiException? loadMoreError;

  bool get hasMore => items.length < total;
}

/// "My orders", newest first, filtered by [orderStatusFilterProvider].
class OrderListController extends AsyncNotifier<OrderListState> {
  @override
  Future<OrderListState> build() async {
    final userId = await ref.watch(
      authControllerProvider.selectAsync((u) => u?.id),
    );
    // Changing the status chip reloads from page 1.
    ref.watch(orderStatusFilterProvider);
    if (userId == null) {
      return const OrderListState(items: [], total: 0, page: 0);
    }
    final first = await _fetch(1);
    return OrderListState(items: first.items, total: first.total, page: 1);
  }

  Future<Paged<Order>> _fetch(int page) => ref
      .read(apiClientProvider)
      .listOrders(
        status: ref.read(orderStatusFilterProvider),
        page: page,
        pageSize: orderPageSize,
      );

  Future<void> loadMore() async {
    final current = state.value;
    if (current == null || current.loadingMore || !current.hasMore) return;
    final status = ref.read(orderStatusFilterProvider);
    state = AsyncData(
      OrderListState(
        items: current.items,
        total: current.total,
        page: current.page,
        loadingMore: true,
      ),
    );
    try {
      final next = await _fetch(current.page + 1);
      if (ref.read(orderStatusFilterProvider) != status) return;
      final seen = current.items.map((o) => o.id).toSet();
      state = AsyncData(
        OrderListState(
          items: [
            ...current.items,
            ...next.items.where((o) => !seen.contains(o.id)),
          ],
          total: next.total,
          page: next.page,
        ),
      );
    } on ApiException catch (e) {
      if (ref.read(orderStatusFilterProvider) != status) return;
      state = AsyncData(
        OrderListState(
          items: current.items,
          total: current.total,
          page: current.page,
          loadMoreError: e,
        ),
      );
    }
  }

  /// Replaces one order in the loaded pages after a pay/cancel/confirm, so
  /// the list is right without a reload. An order that no longer matches the
  /// status filter is dropped.
  void replace(Order order) {
    final current = state.value;
    if (current == null) return;
    final filter = ref.read(orderStatusFilterProvider);
    final matches = filter == null || filter == order.status;
    final items = [
      for (final o in current.items)
        if (o.id != order.id) o else if (matches) order,
    ];
    state = AsyncData(
      OrderListState(
        items: items,
        total: current.total - (current.items.length - items.length),
        page: current.page,
      ),
    );
  }
}

final orderListProvider =
    AsyncNotifierProvider<OrderListController, OrderListState>(
      OrderListController.new,
    );

/// One order, with the actions pay / cancel / confirm.
class OrderDetailController extends AsyncNotifier<Order> {
  OrderDetailController(this.id);

  final String id;

  @override
  Future<Order> build() => ref.read(apiClientProvider).order(id);

  Future<void> pay() => _act((api) => api.payOrder(id));

  Future<void> cancel({String? reason}) =>
      _act((api) => api.cancelOrder(id, reason: reason));

  Future<void> confirm() => _act((api) => api.confirmOrder(id));

  /// Re-reads the order, e.g. when the payment countdown reaches zero and the
  /// server may have cancelled it.
  Future<void> reload() async {
    final order = await ref.read(apiClientProvider).order(id);
    _publish(order);
  }

  Future<void> _act(Future<Order> Function(ApiClient api) call) async {
    try {
      _publish(await call(ref.read(apiClientProvider)));
    } on ApiException catch (e) {
      // 409: the order changed under us (expired, cancelled elsewhere).
      // Show the real state, then let the screen show why.
      if (e.statusCode == 409) {
        try {
          await reload();
        } on ApiException {
          // Keep the old state; the original error is more useful.
        }
      }
      rethrow;
    }
  }

  void _publish(Order order) {
    state = AsyncData(order);
    ref.read(orderListProvider.notifier).replace(order);
  }
}

final orderDetailProvider = AsyncNotifierProvider.autoDispose
    .family<OrderDetailController, Order, String>(OrderDetailController.new);
