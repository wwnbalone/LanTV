import 'package:material_ui/material_ui.dart';

import '../../core/models/playback_state.dart';
import '../theme/app_motion.dart';
import '../theme/app_theme.dart';
import 'frosted_surface.dart';

/// Restrained tonal broadcast quality pill (`4K HDR`, `4K SDR`, `1080P`, `1080i`).
class QualityBadge extends StatelessWidget {
  const QualityBadge({
    super.key,
    required this.label,
    this.compact = false,
    this.onDarkVideo = false,
  });

  final String label;
  final bool compact;
  final bool onDarkVideo;

  @override
  Widget build(BuildContext context) {
    final clean = label.trim();
    if (clean.isEmpty) return const SizedBox.shrink();
    final c = AppTheme.colorsOf(context);
    final upper = clean.toUpperCase();
    final isUhd = upper.contains('8K') || upper.contains('4K') || upper.contains('UHD');

    final Color bg;
    final Color fg;
    if (onDarkVideo) {
      bg = Colors.white.withValues(alpha: 0.16);
      fg = isUhd ? const Color(0xFFFFD8E4) : Colors.white;
    } else if (isUhd) {
      bg = c.tertiaryContainer;
      fg = c.onTertiaryContainer;
    } else if (upper.contains('1080P')) {
      bg = c.secondaryContainer;
      fg = c.onSecondaryContainer;
    } else {
      bg = c.surfaceHigh;
      fg = c.onSurfaceVar;
    }

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 6 : 8,
        vertical: compact ? 2 : 3,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: onDarkVideo
            ? Border.all(color: Colors.white.withValues(alpha: 0.14), width: 0.8)
            : null,
      ),
      child: Text(
        clean,
        style: TextStyle(
          fontSize: compact ? 10 : 11,
          fontWeight: FontWeight.w600,
          color: fg,
          height: 1.1,
        ),
        maxLines: 1,
        overflow: TextOverflow.clip,
      ),
    );
  }
}

/// Minimal live indicator pill (`LIVE` / `回看`).
class LiveStatusPill extends StatelessWidget {
  const LiveStatusPill({
    super.key,
    required this.isCatchup,
    this.compact = false,
  });

  final bool isCatchup;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.colorsOf(context);
    final dotColor = isCatchup ? c.online : c.live;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 6 : 8,
        vertical: compact ? 2 : 3.5,
      ),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.56),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.14),
          width: 0.8,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: compact ? 5 : 6,
            height: compact ? 5 : 6,
            decoration: BoxDecoration(
              color: dotColor,
              shape: BoxShape.circle,
            ),
          ),
          SizedBox(width: compact ? 4 : 5),
          Text(
            isCatchup ? '回看' : 'LIVE',
            style: TextStyle(
              fontSize: compact ? 10 : 11,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.4,
              color: Colors.white,
              height: 1.05,
            ),
          ),
        ],
      ),
    );
  }
}

/// Subtle tonal count badge for channels with multiple quality options.
class MultiQualityPill extends StatelessWidget {
  const MultiQualityPill({
    super.key,
    required this.count,
    this.compact = false,
  });

  final int count;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (count <= 1) return const SizedBox.shrink();
    final c = AppTheme.colorsOf(context);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 5 : 7,
        vertical: compact ? 1.5 : 2.5,
      ),
      decoration: BoxDecoration(
        color: c.primaryContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '$count 档',
        style: TextStyle(
          fontSize: compact ? 9.5 : 10.5,
          fontWeight: FontWeight.w600,
          color: c.onPrimaryContainer,
          height: 1.1,
        ),
      ),
    );
  }
}

/// Subtle catchup pill preserved for legacy compatibility.
class CatchupBadge extends StatelessWidget {
  const CatchupBadge({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.colorsOf(context);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 5 : 7,
        vertical: compact ? 1.5 : 2,
      ),
      decoration: BoxDecoration(
        color: c.online.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '回看',
        style: TextStyle(
          fontSize: compact ? 9.5 : 10.5,
          fontWeight: FontWeight.w600,
          color: c.online,
          height: 1.1,
        ),
      ),
    );
  }
}

/// Compact server connectivity dot + label pill.
class ServerStatusPill extends StatelessWidget {
  const ServerStatusPill({
    super.key,
    required this.label,
    required this.isOnline,
    this.isWarning = false,
    this.onTap,
  });

  final String label;
  final bool isOnline;
  final bool isWarning;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.colorsOf(context);
    final glass = AppTheme.glassOf(context);
    final dotColor = !isOnline
        ? c.live
        : isWarning
            ? c.uhdGold
            : c.online;

    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: c.surfaceContainer,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: glass.hairline, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: c.onSurfaceVar,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );

    if (onTap == null) return pill;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: pill,
    );
  }
}

/// Clean single-line decoded stream telemetry (`2160p · 50fps · HEVC · 18.4M`).
class StreamTelemetryPill extends StatelessWidget {
  const StreamTelemetryPill({
    super.key,
    required this.diagnostics,
    this.onDarkVideo = false,
  });

  final PlaybackDiagnostics diagnostics;
  final bool onDarkVideo;

  @override
  Widget build(BuildContext context) {
    final parts = <String>[];
    if (diagnostics.height > 0) parts.add('${diagnostics.height}p');
    if (diagnostics.fps > 0) {
      final rounded = diagnostics.fps.round();
      parts.add(
        (diagnostics.fps - rounded).abs() < 0.1
            ? '${rounded}fps'
            : '${diagnostics.fps.toStringAsFixed(1)}fps',
      );
    }
    if (diagnostics.videoCodec.trim().isNotEmpty) {
      parts.add(diagnostics.videoCodec.trim().toUpperCase());
    }
    if (diagnostics.bitrateKbps >= 100) {
      final mbps = diagnostics.bitrateKbps / 1000.0;
      parts.add('${mbps.toStringAsFixed(mbps >= 10 ? 1 : 2)}M');
    }
    if (parts.isEmpty) return const SizedBox.shrink();

    final c = AppTheme.colorsOf(context);
    return Text(
      parts.join(' · '),
      style: TextStyle(
        fontFamily: 'monospace',
        fontSize: 11.5,
        fontWeight: FontWeight.w500,
        color: onDarkVideo ? Colors.white.withValues(alpha: 0.78) : c.onSurfaceVar,
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// Minimal translucent volume bar shown briefly on wheel / `+/-` / mute.
class VolumeHudOverlay extends StatelessWidget {
  const VolumeHudOverlay({
    super.key,
    required this.volume,
    required this.visible,
  });

  final double volume;
  final bool visible;

  @override
  Widget build(BuildContext context) {
    final clamped = volume.clamp(0.0, 100.0);
    final isMuted = clamped <= 0.01;
    final duration = AppMotion.resolve(context, AppMotion.fast);

    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: visible ? 1.0 : 0.0,
        duration: duration,
        curve: AppMotion.standardCurve,
        child: AnimatedScale(
          scale: visible ? 1.0 : 0.94,
          duration: duration,
          curve: AppMotion.emphasizedCurve,
          child: FrostedSurface(
            darkVideo: true,
            blurSigma: 16,
            borderRadius: BorderRadius.circular(16),
            width: 180,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            shadows: const [
              BoxShadow(
                color: Colors.black38,
                blurRadius: 18,
                offset: Offset(0, 6),
              ),
            ],
            child: Row(
              children: [
                Icon(
                  isMuted
                      ? Icons.volume_off_rounded
                      : clamped < 50
                          ? Icons.volume_down_rounded
                          : Icons.volume_up_rounded,
                  size: 18,
                  color: isMuted ? AppTheme.darkColors.live : Colors.white,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween<double>(end: clamped / 100.0),
                      duration: AppMotion.resolve(
                        context,
                        const Duration(milliseconds: 100),
                      ),
                      curve: Curves.easeOutCubic,
                      builder: (_, value, _) => LinearProgressIndicator(
                        value: value,
                        minHeight: 4.5,
                        backgroundColor: Colors.white.withValues(alpha: 0.22),
                        valueColor: AlwaysStoppedAnimation<Color>(
                          isMuted
                              ? AppTheme.darkColors.live
                              : AppTheme.darkColors.primary,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 34,
                  child: Text(
                    '${clamped.round()}%',
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      fontFeatures: [FontFeature.tabularFigures()],
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Minimal translucent toast pill for channel zap, quality switch, or failover.
class LiveToastBanner extends StatelessWidget {
  const LiveToastBanner({
    super.key,
    required this.message,
    this.icon = Icons.info_outline_rounded,
  });

  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    if (message.trim().isEmpty) return const SizedBox.shrink();
    return IgnorePointer(
      child: FrostedSurface(
        darkVideo: true,
        blurSigma: 16,
        borderRadius: BorderRadius.circular(999),
        constraints: const BoxConstraints(maxWidth: 460),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        shadows: const [
          BoxShadow(
            color: Colors.black38,
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: AppTheme.darkColors.primary.withValues(alpha: 0.18),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 14, color: AppTheme.darkColors.primary),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                message,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: Colors.white,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
