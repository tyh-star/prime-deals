/// Product and cart shapes returned by the backend. Every amount is integer
/// cents (`priceCents`, `subtotalCents`, `totalCents`).
library;

class Paged<T> {
  const Paged({
    required this.items,
    required this.total,
    required this.page,
    required this.pageSize,
  });

  final List<T> items;

  /// Total number of matching rows across all pages.
  final int total;
  final int page;
  final int pageSize;

  factory Paged.fromJson(
    Map<String, dynamic> json,
    T Function(Map<String, dynamic>) item,
  ) => Paged(
    items: (json['items'] as List)
        .map((e) => item(e as Map<String, dynamic>))
        .toList(),
    total: json['total'] as int,
    page: json['page'] as int,
    pageSize: json['pageSize'] as int,
  );
}

class Product {
  const Product({
    required this.id,
    required this.name,
    required this.priceCents,
    required this.stock,
    required this.category,
    this.description = '',
    this.images = const [],
    this.sellerName,
  });

  final int id;
  final String name;
  final String description;
  final int priceCents;
  final int stock;
  final String category;

  /// Paths such as `/uploads/abc.webp` or `/demo/keyboard.svg`, relative to
  /// the server origin. See `mediaUrl` in config.dart.
  final List<String> images;
  final String? sellerName;

  bool get inStock => stock > 0;

  factory Product.fromJson(Map<String, dynamic> json) => Product(
    id: json['id'] as int,
    name: json['name'] as String,
    description: (json['description'] as String?) ?? '',
    priceCents: json['priceCents'] as int,
    stock: json['stock'] as int,
    category: (json['category'] as String?) ?? '',
    images: ((json['images'] as List?) ?? const []).cast<String>(),
    sellerName:
        (json['seller'] as Map<String, dynamic>?)?['username'] as String?,
  );
}

class CartLine {
  const CartLine({
    required this.productId,
    required this.quantity,
    required this.name,
    required this.priceCents,
    required this.stock,
    required this.available,
    this.images = const [],
  });

  final int productId;
  final int quantity;
  final String name;

  /// Current unit price; the cart does not freeze prices, orders do.
  final int priceCents;
  final int stock;
  final List<String> images;

  /// False when the product is off sale or has less stock than [quantity].
  /// Unavailable lines are shown but not counted in the total.
  final bool available;

  int get subtotalCents => priceCents * quantity;

  factory CartLine.fromJson(Map<String, dynamic> json) {
    final product = json['product'] as Map<String, dynamic>;
    return CartLine(
      productId: json['productId'] as int,
      quantity: json['quantity'] as int,
      name: product['name'] as String,
      priceCents: product['priceCents'] as int,
      stock: product['stock'] as int,
      images: ((product['images'] as List?) ?? const []).cast<String>(),
      available: json['available'] as bool,
    );
  }
}

class Cart {
  const Cart(this.lines);

  static const empty = Cart([]);

  final List<CartLine> lines;

  bool get isEmpty => lines.isEmpty;

  /// Number of items, for the cart badge.
  int get itemCount => lines.fold(0, (sum, l) => sum + l.quantity);

  /// Sum of the available lines, in cents. Same rule as the server's
  /// `totalCents`, computed here so the screen never depends on a value it
  /// cannot check.
  int get totalCents => cartTotalCents(lines);

  bool get hasUnavailable => lines.any((l) => !l.available);

  factory Cart.fromJson(Map<String, dynamic> json) => Cart(
    (json['items'] as List)
        .map((e) => CartLine.fromJson(e as Map<String, dynamic>))
        .toList(),
  );
}

int cartTotalCents(Iterable<CartLine> lines) =>
    lines.where((l) => l.available).fold(0, (sum, l) => sum + l.subtotalCents);
