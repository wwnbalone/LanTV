import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Memory-capped channel logo (`cacheWidth: 96, cacheHeight: 64`) with clean
/// borderless Material 3 tonal monogram fallback.
class ChannelLogo extends StatelessWidget {
  const ChannelLogo({
    super.key,
    required this.name,
    this.logoUrl = '',
    this.width = 40,
    this.height = 30,
    this.borderRadius = 8,
  });

  final String name;
  final String logoUrl;
  final double width;
  final double height;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final fallback = _Monogram(
      name: name,
      width: width,
      height: height,
      borderRadius: borderRadius,
    );
    if (logoUrl.trim().isEmpty) return fallback;

    final c = AppTheme.colorsOf(context);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: c.isDark ? Colors.white.withValues(alpha: 0.92) : Colors.white,
        borderRadius: BorderRadius.circular(borderRadius),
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
    required this.borderRadius,
  });

  final String name;
  final double width;
  final double height;
  final double borderRadius;

  static const _darkPalette = <Color>[
    Color(0xFF9EC0E6),
    Color(0xFF75B8DE),
    Color(0xFF6BC9A3),
    Color(0xFFDEB54E),
    Color(0xFFD69A8A),
    Color(0xFFBFA8E6),
  ];

  static const _lightPalette = <Color>[
    Color(0xFF355A82),
    Color(0xFF286C8C),
    Color(0xFF1F7A59),
    Color(0xFF9B6D16),
    Color(0xFFA0483B),
    Color(0xFF5D4B8C),
  ];

  String _shortLabel(String raw) {
    final clean = raw.trim().toUpperCase();
    if (clean.isEmpty) return 'TV';
    final cctv = RegExp(r'^CCTV[- ]?(\d+K?|\d+)').firstMatch(clean);
    if (cctv != null) return 'C${cctv.group(1)}';
    if (clean.contains('BRTV') || clean.contains('北京')) return 'BJ';
    if (clean.length <= 2) return clean;
    return clean.substring(0, 2);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.colorsOf(context);
    final palette = c.isDark ? _darkPalette : _lightPalette;
    final hash = name.codeUnits.fold<int>(0, (acc, e) => acc + e);
    final fg = palette[hash % palette.length];
    final label = _shortLabel(name);

    return Container(
      width: width,
      height: height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.surfaceHigh,
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: fg,
          fontSize: width <= 34 ? 10.5 : 11.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.2,
          height: 1.0,
        ),
        maxLines: 1,
        overflow: TextOverflow.clip,
      ),
    );
  }
}
