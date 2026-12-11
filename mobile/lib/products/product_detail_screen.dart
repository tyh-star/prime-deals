import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../api/catalog_models.dart';
import '../cart/cart_controller.dart';
import '../money.dart';
import '../widgets/product_image.dart';
import '../widgets/states.dart';
import 'products_controller.dart';

class ProductDetailScreen extends ConsumerWidget {
  const ProductDetailScreen({super.key, required this.productId});

  final int productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final product = ref.watch(productProvider(productId));
    return Scaffold(
      appBar: AppBar(title: Text(product.value?.name ?? 'Product')),
      body: switch (product) {
        AsyncData(:final value) => _Details(value),
        AsyncError(:final error) => ErrorView(
          error: error,
          onRetry: () => ref.invalidate(productProvider(productId)),
        ),
        _ => const LoadingView(),
      },
      bottomNavigationBar: product.value == null
          ? null
          : _AddToCartBar(product.value!),
    );
  }
}

class _Details extends StatelessWidget {
  const _Details(this.product);

  final Product product;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      children: [
        AspectRatio(
          aspectRatio: 1,
          child: ImageCarousel(images: product.images, name: product.name),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(product.name, style: theme.textTheme.headlineSmall),
              const SizedBox(height: 8),
              Text(
                formatCents(product.priceCents),
                style: theme.textTheme.headlineMedium?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  if (product.category.isNotEmpty)
                    Chip(label: Text(product.category)),
                  Chip(
                    label: Text(
                      product.inStock
                          ? '${product.stock} in stock'
                          : 'Out of stock',
                    ),
                  ),
                ],
              ),
              if (product.sellerName != null) ...[
                const SizedBox(height: 8),
                Text(
                  'Sold by ${product.sellerName}',
                  style: theme.textTheme.bodyMedium,
                ),
              ],
              if (product.description.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(product.description, style: theme.textTheme.bodyLarge),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Swipeable images from the product's `images` array, with page dots.
class ImageCarousel extends StatefulWidget {
  const ImageCarousel({super.key, required this.images, required this.name});

  final List<String> images;
  final String name;

  @override
  State<ImageCarousel> createState() => _ImageCarouselState();
}

class _ImageCarouselState extends State<ImageCarousel> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    if (widget.images.isEmpty) {
      return ProductImage(path: null, name: widget.name);
    }
    final colors = Theme.of(context).colorScheme;
    return Stack(
      children: [
        PageView.builder(
          itemCount: widget.images.length,
          onPageChanged: (i) => setState(() => _index = i),
          itemBuilder: (_, i) => ProductImage(
            path: widget.images[i],
            name: widget.name,
            fit: BoxFit.contain,
          ),
        ),
        if (widget.images.length > 1)
          Positioned(
            left: 0,
            right: 0,
            bottom: 12,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < widget.images.length; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: i == _index ? 18 : 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: i == _index
                          ? colors.primary
                          : colors.outlineVariant,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _AddToCartBar extends ConsumerStatefulWidget {
  const _AddToCartBar(this.product);

  final Product product;

  @override
  ConsumerState<_AddToCartBar> createState() => _AddToCartBarState();
}

class _AddToCartBarState extends ConsumerState<_AddToCartBar> {
  bool _adding = false;

  Future<void> _add() async {
    setState(() => _adding = true);
    try {
      await ref.read(cartProvider.notifier).add(widget.product.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: const Text('Added to cart'),
            action: SnackBarAction(
              label: 'View cart',
              onPressed: () => context.go('/cart'),
            ),
          ),
        );
    } catch (e) {
      if (mounted) showErrorSnackBar(context, e);
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final inStock = widget.product.inStock;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: FilledButton.icon(
          onPressed: inStock && !_adding ? _add : null,
          icon: _adding
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.add_shopping_cart),
          label: Text(inStock ? 'Add to cart' : 'Out of stock'),
        ),
      ),
    );
  }
}
