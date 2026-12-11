import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../api/catalog_models.dart';
import '../auth/auth_controller.dart';
import '../money.dart';
import '../widgets/product_image.dart';
import '../widgets/states.dart';
import 'products_controller.dart';

class ProductListScreen extends ConsumerStatefulWidget {
  const ProductListScreen({super.key});

  @override
  ConsumerState<ProductListScreen> createState() => _ProductListScreenState();
}

class _ProductListScreenState extends ConsumerState<ProductListScreen> {
  final _scroll = ScrollController();
  final _search = TextEditingController();
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_maybeLoadMore);
    _search.text = ref.read(productFilterProvider).query;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  /// Automatic loading (scrolling near the end, or a page too short to
  /// scroll). Stops after a failure so an offline device does not retry in a
  /// loop; the Retry row calls `loadMore` directly.
  void _maybeLoadMore() {
    final current = ref.read(productListProvider).value;
    if (current == null || current.loadMoreError != null) return;
    if (_scroll.position.extentAfter < 600) {
      ref.read(productListProvider.notifier).loadMore();
    }
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      ref.read(productFilterProvider.notifier).setQuery(value);
    });
  }

  Future<void> _refresh() async {
    ref.invalidate(categoriesProvider);
    try {
      await ref.read(productListProvider.notifier).refresh();
    } catch (e) {
      if (mounted) showErrorSnackBar(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(productListProvider);
    final filter = ref.watch(productFilterProvider);

    // A short first page may not fill the screen, so no scroll event would
    // ever ask for page 2. Check again after each frame that changes the list.
    ref.listen(productListProvider, (_, _) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) _maybeLoadMore();
      });
    });

    return Scaffold(
      appBar: AppBar(
        title: const Text('Prime Deals'),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: () => ref.read(authControllerProvider.notifier).logout(),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(112),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TextField(
                  key: const Key('products.search'),
                  controller: _search,
                  onChanged: _onSearchChanged,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (v) {
                    _debounce?.cancel();
                    ref.read(productFilterProvider.notifier).setQuery(v);
                  },
                  decoration: InputDecoration(
                    hintText: 'Search products',
                    prefixIcon: const Icon(Icons.search),
                    isDense: true,
                    suffixIcon: filter.query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              _search.clear();
                              _debounce?.cancel();
                              ref
                                  .read(productFilterProvider.notifier)
                                  .setQuery('');
                            },
                          ),
                  ),
                ),
              ),
              _CategoryChips(selected: filter.category),
            ],
          ),
        ),
      ),
      body: switch (list) {
        AsyncData(:final value) => RefreshIndicator(
          onRefresh: _refresh,
          child: value.items.isEmpty
              ? LayoutBuilder(
                  // Scrollable so pull-to-refresh still works when empty.
                  builder: (context, constraints) => SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    child: SizedBox(
                      height: constraints.maxHeight,
                      child: EmptyView(
                        icon: Icons.search_off,
                        message: filter.query.isEmpty && filter.category == null
                            ? 'No products yet'
                            : 'No products match your search',
                      ),
                    ),
                  ),
                )
              : _ProductGrid(state: value, controller: _scroll),
        ),
        AsyncError(:final error) => ErrorView(
          error: error,
          onRetry: () => ref.invalidate(productListProvider),
        ),
        _ => const LoadingView(),
      },
    );
  }
}

class _CategoryChips extends ConsumerWidget {
  const _CategoryChips({required this.selected});

  final String? selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Categories are a nice-to-have: while loading or on error the row is
    // just "All", and the product list still works.
    final categories = ref.watch(categoriesProvider).value ?? const [];
    final filter = ref.read(productFilterProvider.notifier);
    Widget chip(String label, String? value) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected == value,
        onSelected: (_) => filter.setCategory(value),
      ),
    );
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [chip('All', null), for (final c in categories) chip(c, c)],
      ),
    );
  }
}

class _ProductGrid extends ConsumerWidget {
  const _ProductGrid({required this.state, required this.controller});

  final ProductListState state;
  final ScrollController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return CustomScrollView(
      controller: controller,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.all(12),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 240,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 0.72,
            ),
            itemCount: state.items.length,
            itemBuilder: (context, i) => _ProductCard(state.items[i]),
          ),
        ),
        SliverToBoxAdapter(child: _Footer(state)),
      ],
    );
  }
}

class _Footer extends ConsumerWidget {
  const _Footer(this.state);

  final ProductListState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Widget child;
    if (state.loadMoreError != null) {
      child = Column(
        children: [
          Text(state.loadMoreError!.message, textAlign: TextAlign.center),
          TextButton(
            onPressed: () => ref.read(productListProvider.notifier).loadMore(),
            child: const Text('Retry'),
          ),
        ],
      );
    } else if (state.hasMore) {
      child = const CircularProgressIndicator();
    } else {
      child = Text(
        '${state.total} ${state.total == 1 ? 'product' : 'products'}',
        style: Theme.of(context).textTheme.bodySmall,
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      child: Center(child: child),
    );
  }
}

class _ProductCard extends StatelessWidget {
  const _ProductCard(this.product);

  final Product product;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: () => context.push('/products/${product.id}'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ProductImage(
                path: product.images.firstOrNull,
                name: product.name,
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    formatCents(product.priceCents),
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (!product.inStock)
                    Text(
                      'Out of stock',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
