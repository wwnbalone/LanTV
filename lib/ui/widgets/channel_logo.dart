import 'dart:collection';

import 'package:material_ui/material_ui.dart';

import '../../core/logos/channel_logo_resolver.dart';
import '../theme/app_theme.dart';

/// Memory-capped channel logo (`cacheWidth: 128`) that resolves candidate URLs
/// across playlist `tvg-logo`, XMLTV `<icon src>`, and built-in mirrors, with
/// a clean borderless Material 3 tonal monogram fallback.
class ChannelLogo extends StatefulWidget {
  const ChannelLogo({
    super.key,
    required this.name,
    this.logoUrl = '',
    this.epgIconUrl = '',
    this.enableBuiltinFallback = true,
    this.width = 40,
    this.height = 30,
    this.borderRadius = 8,
  });

  final String name;
  final String logoUrl;
  final String epgIconUrl;
  final bool enableBuiltinFallback;
  final double width;
  final double height;
  final double borderRadius;

  static const int _maxFailedCacheSize = 600;
  static final LinkedHashSet<String> _failedUrls = LinkedHashSet<String>();

  @visibleForTesting
  static void clearFailedCache() => _failedUrls.clear();

  static void _markFailed(String url) {
    if (_failedUrls.contains(url)) return;
    if (_failedUrls.length >= _maxFailedCacheSize) {
      _failedUrls.remove(_failedUrls.first);
    }
    _failedUrls.add(url);
  }

  @override
  State<ChannelLogo> createState() => _ChannelLogoState();
}

class _ChannelLogoState extends State<ChannelLogo> {
  late List<String> _candidates;
  String? _scheduledFailureUrl;

  @override
  void initState() {
    super.initState();
    _rebuildCandidates();
  }

  @override
  void didUpdateWidget(covariant ChannelLogo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.name != widget.name ||
        oldWidget.logoUrl != widget.logoUrl ||
        oldWidget.epgIconUrl != widget.epgIconUrl ||
        oldWidget.enableBuiltinFallback != widget.enableBuiltinFallback) {
      _rebuildCandidates();
    }
  }

  void _rebuildCandidates() {
    _candidates = ChannelLogoResolver.resolveCandidates(
      name: widget.name,
      primaryLogoUrl: widget.logoUrl,
      epgIconUrl: widget.epgIconUrl,
      enableBuiltinFallback: widget.enableBuiltinFallback,
    );
    _scheduledFailureUrl = null;
  }

  String? _nextAvailableUrl() {
    for (final url in _candidates) {
      if (!ChannelLogo._failedUrls.contains(url)) {
        return url;
      }
    }
    return null;
  }

  void _handleLoadError(String url) {
    ChannelLogo._markFailed(url);
    if (_scheduledFailureUrl == url) return;
    _scheduledFailureUrl = url;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _scheduledFailureUrl = null;
        setState(() {});
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final fallback = _Monogram(
      name: widget.name,
      width: widget.width,
      height: widget.height,
      borderRadius: widget.borderRadius,
    );
    final url = _nextAvailableUrl();
    if (url == null) return fallback;

    final c = AppTheme.colorsOf(context);
    return Image.network(
      url,
      key: ValueKey(url),
      width: widget.width,
      height: widget.height,
      fit: BoxFit.contain,
      cacheWidth: 128,
      gaplessPlayback: true,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (frame != null || wasSynchronouslyLoaded) {
            return Container(
              width: widget.width,
              height: widget.height,
            decoration: BoxDecoration(
              color: const Color(0xFF1F222A),
              borderRadius: BorderRadius.circular(widget.borderRadius),
              border: Border.all(
                color: c.isDark
                    ? Colors.white.withValues(alpha: 0.14)
                    : Colors.black.withValues(alpha: 0.08),
                width: 0.8,
              ),
            ),
              clipBehavior: Clip.antiAlias,
              padding: const EdgeInsets.all(2),
              child: child,
            );
          }
        return fallback;
      },
      errorBuilder: (_, _, _) {
        _handleLoadError(url);
        return fallback;
      },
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
    final hash = name.codeUnits.fold<int>(0, (acc, e) => acc + e);
    final (bg, fg) = switch (hash % 3) {
      0 => (c.primaryContainer, c.onPrimaryContainer),
      1 => (c.secondaryContainer, c.onSecondaryContainer),
      _ => (c.tertiaryContainer, c.onTertiaryContainer),
    };
    final label = _shortLabel(name);

    return Container(
      width: width,
      height: height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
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
