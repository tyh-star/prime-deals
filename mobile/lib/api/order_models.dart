/// Order shapes returned by `/orders`. Amounts are integer cents.
library;

enum OrderStatus {
  pendingPayment('PENDING_PAYMENT', 'Awaiting payment'),
  paid('PAID', 'Paid'),
  shipped('SHIPPED', 'Shipped'),
  completed('COMPLETED', 'Completed'),
  cancelled('CANCELLED', 'Cancelled');

  const OrderStatus(this.wire, this.label);
  final String wire;
  final String label;

  static OrderStatus fromWire(String value) =>
      OrderStatus.values.firstWhere((s) => s.wire == value);
}

/// What the current user may do next. The server computes this per viewer,
/// so the app shows exactly these buttons and never re-implements the rules.
enum OrderAction {
  pay('PAY'),
  cancel('CANCEL'),
  ship('SHIP'),
  confirm('CONFIRM');

  const OrderAction(this.wire);
  final String wire;

  static OrderAction? fromWire(String value) {
    for (final a in OrderAction.values) {
      if (a.wire == value) return a;
    }
    return null;
  }
}

class OrderItem {
  const OrderItem({
    required this.productId,
    required this.productName,
    required this.unitPriceCents,
    required this.quantity,
    this.productImage,
  });

  final int productId;

  /// Name, image and price as they were when the order was placed.
  final String productName;
  final String? productImage;
  final int unitPriceCents;
  final int quantity;

  int get subtotalCents => unitPriceCents * quantity;

  factory OrderItem.fromJson(Map<String, dynamic> json) => OrderItem(
    productId: json['productId'] as int,
    productName: json['productName'] as String,
    productImage: json['productImage'] as String?,
    unitPriceCents: json['unitPriceCents'] as int,
    quantity: json['quantity'] as int,
  );
}

class Order {
  const Order({
    required this.id,
    required this.status,
    required this.totalCents,
    required this.createdAt,
    required this.expiresAt,
    this.items = const [],
    this.actions = const {},
    this.paidAt,
    this.shippedAt,
    this.completedAt,
    this.cancelledAt,
    this.cancelReason,
  });

  final String id;
  final OrderStatus status;
  final int totalCents;
  final DateTime createdAt;

  /// End of the payment window. Only meaningful while awaiting payment.
  final DateTime expiresAt;
  final DateTime? paidAt;
  final DateTime? shippedAt;
  final DateTime? completedAt;
  final DateTime? cancelledAt;
  final String? cancelReason;
  final List<OrderItem> items;
  final Set<OrderAction> actions;

  /// `A1B2C3D4`, as on the web.
  String get shortId => id.substring(0, 8).toUpperCase();

  int get itemCount => items.fold(0, (sum, i) => sum + i.quantity);

  bool can(OrderAction action) => actions.contains(action);

  factory Order.fromJson(Map<String, dynamic> json) => Order(
    id: json['id'] as String,
    status: OrderStatus.fromWire(json['status'] as String),
    totalCents: json['totalCents'] as int,
    createdAt: _date(json['createdAt'])!,
    expiresAt: _date(json['expiresAt'])!,
    paidAt: _date(json['paidAt']),
    shippedAt: _date(json['shippedAt']),
    completedAt: _date(json['completedAt']),
    cancelledAt: _date(json['cancelledAt']),
    cancelReason: json['cancelReason'] as String?,
    items: ((json['items'] as List?) ?? const [])
        .map((e) => OrderItem.fromJson(e as Map<String, dynamic>))
        .toList(),
    actions: ((json['actions'] as List?) ?? const [])
        .map((e) => OrderAction.fromWire(e as String))
        .whereType<OrderAction>()
        .toSet(),
  );
}

DateTime? _date(Object? value) =>
    value == null ? null : DateTime.parse(value as String);

/// Result of `POST /orders`.
class PlacedOrder {
  const PlacedOrder(this.order, {required this.replayed});

  final Order order;

  /// True when the server recognised the Idempotency-Key and returned the
  /// order it had already created (HTTP 200 + `Idempotent-Replayed: true`)
  /// instead of creating a new one (HTTP 201).
  final bool replayed;
}

class OrderLineRequest {
  const OrderLineRequest(this.productId, this.quantity);

  final int productId;
  final int quantity;

  Map<String, dynamic> toJson() => {
    'productId': productId,
    'quantity': quantity,
  };
}
