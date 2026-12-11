import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';

/// A product photo, or a coloured letter tile when there is none or it fails
/// to load. SVGs (the demo catalogue's illustrations) use flutter_svg.
class ProductImage extends StatelessWidget {
  const ProductImage({
    super.key,
    required this.path,
    required this.name,
    this.fit = BoxFit.cover,
  });

  final String? path;
  final String name;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final p = path;
    if (p == null || p.isEmpty) return _Placeholder(name);
    final url = mediaUrl(p);
    if (Uri.parse(url).path.toLowerCase().endsWith('.svg')) {
      return SvgPicture.network(
        url,
        fit: fit,
        placeholderBuilder: (_) => _Placeholder(name),
        errorBuilder: (_, _, _) => _Placeholder(name),
      );
    }
    return Image.network(
      url,
      fit: fit,
      errorBuilder: (_, _, _) => _Placeholder(name),
    );
  }
}

const _tones = [
  Color(0xFFDCE6F5),
  Color(0xFFE4EEDC),
  Color(0xFFF3E3DA),
  Color(0xFFE8E1F2),
  Color(0xFFDDEDEC),
  Color(0xFFF2EBD3),
];

class _Placeholder extends StatelessWidget {
  const _Placeholder(this.name);

  final String name;

  @override
  Widget build(BuildContext context) {
    final trimmed = name.trim();
    final tone = _tones[trimmed.hashCode.abs() % _tones.length];
    return ColoredBox(
      color: tone,
      child: Center(
        child: Text(
          trimmed.isEmpty ? '?' : trimmed[0].toUpperCase(),
          style: Theme.of(context).textTheme.headlineMedium,
        ),
      ),
    );
  }
}
