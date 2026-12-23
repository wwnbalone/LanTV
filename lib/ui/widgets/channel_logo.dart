import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Memory-capped channel logo widget (`cacheWidth: 96, cacheHeight: 64`) with monogram fallback.
class ChannelLogo extends StatelessWidget {
  const ChannelLogo({
    super.key,
    required this.name,
    this.logoUrl = '',
    this.width = 48,
    this.height = 32,
  });

  final String name;
  final String logoUrl;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final fallback = _Monogram(name: name, width: width, height: height);
    if (logoUrl.trim().isEmpty) return fallback;

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(6),
      ),
      clipBehavior: Clip.antiAlias,
      padding: const EdgeInsets.all(2),
      child: Image.network(
        logoUrl.trim(),
        fit: BoxFit.contain,
        cacheWidth: 96,
        cacheHeight: 64,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}

class _Monogram extends StatelessWidget {
  const _Monogram({
    required this.name,
    required this.width,
    required this.height,
  });

  final String name;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final clean = name.trim();
    final label = clean.length >= 2 ? clean.substring(0, 2) : clean;
    return Container(
      width: width,
      height: height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppTheme.surfaceElevated,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppTheme.border),
      ),
      child: Text(
        label.toUpperCase(),
        style: const TextStyle(
          color: AppTheme.accent,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.3,
        ),
        maxLines: 1,
        overflow: TextOverflow.clip,
      ),
    );
  }
}
