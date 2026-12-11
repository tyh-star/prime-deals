import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_exception.dart';
import '../api/catalog_models.dart';
import '../api/order_models.dart';
import '../api/providers.dart';
import '../auth/auth_controller.dart';
import '../cart/cart_controller.dart';
import '../orders/orders_controller.dart';
import 'idempotency_key.dart';

/// Waits before the automatic retries of `POST /orders`. Overridden with
/// zero delays in tests.
final checkoutRetryDelaysProvider = Provider<List<Duration>>(
  (ref) => const [Duration(seconds: 1), Duration(seconds: 3)],
);

/// Identifies "the same checkout": the available lines of the cart, sorted.
/// The same cart contents always map to the same string.
String cartFingerprint(Iterable<CartLine> lines) {
  final parts = [
    for (final l in lines)
      if (l.available) '${l.productId}x${l.quantity}',
  ]..sort();
  return parts.join(',');
}

/// Retrying is safe for these because the request carries the same
/// Idempotency-Key: if the first attempt did create the order, the server
/// replays it instead of creating another.
bool isRetryable(ApiException e) =>
    e.isNetworkError || // timeout, offline, connection reset
    e.code == 'IDEMPOTENCY_IN_PROGRESS' || // first attempt still running
    (e.statusCode != null && e.statusCode! >= 500); // gateway / server error

class CheckoutState {
  const CheckoutState({this.placing = false, this.retry = 0, this.error});

  final bool placing;

  /// Which automatic retry is running (0 = first attempt).
  final int retry;
  final ApiException? error;
}

/// One checkout attempt = one Idempotency-Key.
///
/// The key is created when the user first taps "Place order" and is kept
///  * across the automatic retries below,
///  * across manual retries ("Try again") after those give up,
/// until the order succeeds (the next checkout gets a fresh key) or the cart
/// contents change (a different request needs a different key, otherwise the
/// server rejects it with IDEMPOTENCY_KEY_REUSED).
///
/// So however flaky the connection, one checkout can create at most one
/// order.
class CheckoutController extends Notifier<CheckoutState> {
  ({String fingerprint, String key})? _attempt;

  @override
  CheckoutState build() {
    // A different user must never reuse the previous user's key.
    ref.watch(authControllerProvider.select((a) => a.value?.id));
    _attempt = null;
    return const CheckoutState();
  }

  /// The key for this cart, created on first use. Exposed for tests.
  String keyFor(String fingerprint) {
    final current = _attempt;
    if (current != null && current.fingerprint == fingerprint) {
      return current.key;
    }
    final key = newIdempotencyKey();
    _attempt = (fingerprint: fingerprint, key: key);
    return key;
  }

  String? get currentKey => _attempt?.key;

  /// Hides a previous error when the checkout screen is opened again. The key
  /// is kept: it still belongs to this cart.
  void clearError() {
    if (!state.placing && state.error != null) state = const CheckoutState();
  }

  /// Places an order for the available lines of [cart]. Throws
  /// [ApiException] when it gives up; calling again with the same cart
  /// reuses the same key.
  Future<PlacedOrder> placeOrder(Cart cart) async {
    if (state.placing) {
      throw StateError('A checkout attempt is already running');
    }
    final lines = [
      for (final l in cart.lines)
        if (l.available) OrderLineRequest(l.productId, l.quantity),
    ];
    if (lines.isEmpty) {
      throw const ApiException(message: 'Nothing in your cart can be ordered.');
    }

    final key = keyFor(cartFingerprint(cart.lines));
    final delays = ref.read(checkoutRetryDelaysProvider);
    final api = ref.read(apiClientProvider);
    state = const CheckoutState(placing: true);

    for (var attempt = 0; ; attempt++) {
      try {
        final placed = await api.placeOrder(idempotencyKey: key, items: lines);
        // Done: a new checkout must get a new key.
        _attempt = null;
        state = const CheckoutState();
        ref
          ..invalidate(cartProvider) // the server removed the ordered lines
          ..invalidate(orderListProvider);
        return placed;
      } on ApiException catch (e) {
        if (isRetryable(e) && attempt < delays.length) {
          state = CheckoutState(placing: true, retry: attempt + 1);
          await Future<void>.delayed(delays[attempt]);
          continue;
        }
        if (e.code == 'IDEMPOTENCY_KEY_REUSED') {
          // Should not happen (the key follows the cart), but if it does,
          // the next attempt must not send this key again.
          _attempt = null;
        }
        if (e.code == 'INSUFFICIENT_STOCK' || e.code == 'PRODUCT_UNAVAILABLE') {
          // Show the user which lines are no longer available.
          ref.invalidate(cartProvider);
        }
        state = CheckoutState(error: e);
        rethrow;
      }
    }
  }
}

final checkoutProvider = NotifierProvider<CheckoutController, CheckoutState>(
  CheckoutController.new,
);
