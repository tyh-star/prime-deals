import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_exception.dart';
import '../api/catalog_models.dart';
import '../api/providers.dart';

const productPageSize = 20;

/// Search text and category chip. Changing either reloads the list from
/// page 1.
class ProductFilter {
  const ProductFilter({this.query = '', this.category});

  final String query;
  final String? category;

  @override
  bool operator ==(Object other) =>
      other is ProductFilter &&
      other.query == query &&
      other.category == category;

  @override
  int get hashCode => Object.hash(query, category);
}

class ProductFilterController extends Notifier<ProductFilter> {
  @override
  ProductFilter build() => const ProductFilter();

  void setQuery(String query) {
    final q = query.trim();
    if (q != state.query) {
      state = ProductFilter(query: q, category: state.category);
    }
  }

  void setCategory(String? category) {
    if (category != state.category) {
      state = ProductFilter(query: state.query, category: category);
    }
  }
}

final productFilterProvider =
    NotifierProvider<ProductFilterController, ProductFilter>(
      ProductFilterController.new,
    );

/// The pages loaded so far, plus the state of the next-page request.
class ProductListState {
  const ProductListState({
    required this.items,
    required this.total,
    required this.page,
    this.loadingMore = false,
    this.loadMoreError,
  });

  final List<Product> items;
  final int total;

  /// Last page loaded.
  final int page;
  final bool loadingMore;

  /// Set when loading the next page failed; the list keeps what it has and
  /// shows a retry row at the bottom.
  final ApiException? loadMoreError;

  bool get hasMore => items.length < total;

  ProductListState copyWith({
    List<Product>? items,
    int? total,
    int? page,
    bool? loadingMore,
    ApiException? loadMoreError,
  }) => ProductListState(
    items: items ?? this.items,
    total: total ?? this.total,
    page: page ?? this.page,
    loadingMore: loadingMore ?? this.loadingMore,
    loadMoreError: loadMoreError,
  );
}

class ProductListController extends AsyncNotifier<ProductListState> {
  @override
  Future<ProductListState> build() async {
    final filter = ref.watch(productFilterProvider);
    final first = await ref
        .read(apiClientProvider)
        .listProducts(
          page: 1,
          pageSize: productPageSize,
          query: filter.query,
          category: filter.category,
        );
    return ProductListState(items: first.items, total: first.total, page: 1);
  }

  /// Pull-to-refresh: reloads page 1. On failure the old list stays visible
  /// and the error is rethrown for a snack bar.
  Future<void> refresh() async {
    final filter = ref.read(productFilterProvider);
    final first = await ref
        .read(apiClientProvider)
        .listProducts(
          page: 1,
          pageSize: productPageSize,
          query: filter.query,
          category: filter.category,
        );
    state = AsyncData(
      ProductListState(items: first.items, total: first.total, page: 1),
    );
  }

  /// Infinite scroll. Safe to call repeatedly: ignored while a page is in
  /// flight or when everything is loaded.
  Future<void> loadMore() async {
    final current = state.value;
    if (current == null || current.loadingMore || !current.hasMore) return;
    final filter = ref.read(productFilterProvider);

    state = AsyncData(current.copyWith(loadingMore: true));
    try {
      final next = await ref
          .read(apiClientProvider)
          .listProducts(
            page: current.page + 1,
            pageSize: productPageSize,
            query: filter.query,
            category: filter.category,
          );
      // The filter changed while this page was loading: drop it.
      if (ref.read(productFilterProvider) != filter) return;
      final seen = current.items.map((p) => p.id).toSet();
      state = AsyncData(
        current.copyWith(
          // A product created meanwhile shifts the pages; skip duplicates.
          items: [
            ...current.items,
            ...next.items.where((p) => !seen.contains(p.id)),
          ],
          total: next.total,
          page: next.page,
        ),
      );
    } on ApiException catch (e) {
      if (ref.read(productFilterProvider) != filter) return;
      state = AsyncData(current.copyWith(loadMoreError: e));
    }
  }
}

final productListProvider =
    AsyncNotifierProvider<ProductListController, ProductListState>(
      ProductListController.new,
    );

final categoriesProvider = FutureProvider<List<String>>(
  (ref) => ref.watch(apiClientProvider).categories(),
);

final productProvider = FutureProvider.autoDispose.family<Product, int>(
  (ref, id) => ref.watch(apiClientProvider).product(id),
);
