import 'package:material_ui/material_ui.dart';

import '../../core/models/playback_state.dart';
import '../theme/app_theme.dart';

/// Semantic broadcast quality badge (`8K HDR`, `4K HDR`, `4K SDR`, `1080P`, `1080i`).
class QualityBadge extends StatelessWidget {
  const QualityBadge({
    super.key,
    required this.label,
    this.compact = false,
  });

  final String label;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final clean = label.trim();
    if (clean.isEmpty) return const SizedBox.shrink();
    final upper = clean.toUpperCase();

    Color fg;
    Color bg;
    if (upper.contains('8K') || (upper.contains('4K') && upper.contains('HDR'))) {
      fg = AppTheme.uhdGold;
      bg = AppTheme.uhdGoldSoft;
    } else if (upper.contains('4K') || upper.contains('UHD') || upper.contains('1440')) {
      fg = const Color(0xFFFBBF24);
      bg = const Color(0x1FFBBF24);
    } else if (upper.contains('1080P')) {
      fg = AppTheme.hdCyan;
      bg = AppTheme.hdCyanSoft;
    } else if (upper.contains('1080I')) {
      fg = AppTheme.textSecondary;
      bg = const Color(0x1A94A3B8);
    } else {
      fg = AppTheme.sdSlate;
      bg = const Color(0x1494A3B8);
    }

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 5 : 7,
        vertical: compact ? 1.5 : 2.5,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: fg.withValues(alpha: 0.45), width: 0.8),
      ),
      child: Text(
        clean,
        style: TextStyle(
          fontSize: compact ? 9.5 : 10.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.2,
          color: fg,
          height: 1.1,
        ),
        maxLines: 1,
        overflow: TextOverflow.clip,
      ),
    );
  }
}

/// Live / Catchup broadcast status pill with subtle glowing dot.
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
    final color = isCatchup ? AppTheme.catchupGreen : AppTheme.liveRed;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 6 : 8,
        vertical: compact ? 2 : 3.5,
      ),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: compact ? 5 : 6,
            height: compact ? 5 : 6,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
          ),
          SizedBox(width: compact ? 4 : 5),
          Text(
            isCatchup ? '回看' : '直播',
            style: TextStyle(
              fontSize: compact ? 10 : 11,
              fontWeight: FontWeight.w700,
              color: Colors.white,
              height: 1.05,
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact badge showing how many quality/route options a channel has.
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
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 4.5 : 6,
        vertical: compact ? 1.5 : 2,
      ),
      decoration: BoxDecoration(
        color: AppTheme.accentSoft,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(
          color: AppTheme.accent.withValues(alpha: 0.35),
          width: 0.8,
        ),
      ),
      child: Text(
        '$count 档',
        style: TextStyle(
          fontSize: compact ? 9 : 10,
          fontWeight: FontWeight.w600,
          color: AppTheme.accent,
          height: 1.1,
        ),
      ),
    );
  }
}

/// Compact catchup availability pill.
class CatchupBadge extends StatelessWidget {
  const CatchupBadge({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 4.5 : 6,
        vertical: compact ? 1.5 : 2,
      ),
      decoration: BoxDecoration(
        color: AppTheme.catchupGreenSoft,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(
          color: AppTheme.catchupGreen.withValues(alpha: 0.4),
          width: 0.8,
        ),
      ),
      child: Text(
        '回看',
        style: TextStyle(
          fontSize: compact ? 9 : 10,
          fontWeight: FontWeight.w600,
          color: AppTheme.catchupGreen,
          height: 1.1,
        ),
      ),
    );
  }
}

/// Compact server connectivity dot + text pill.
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
    final color = !isOnline
        ? AppTheme.liveRed
        : isWarning
            ? AppTheme.warnAmber
            : AppTheme.onlineGreen;
    final bg = !isOnline
        ? AppTheme.liveRedSoft
        : isWarning
            ? const Color(0x22FBBF24)
            : AppTheme.onlineGreenSoft;

    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: color,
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

/// Real-time decoded stream telemetry pill (`2160p · 50fps · HEVC · 18.4M`).
/// Renders nothing until libmpv reports at least one real stream metric.
class StreamTelemetryPill extends StatelessWidget {
  const StreamTelemetryPill({super.key, required this.diagnostics});

  final PlaybackDiagnostics diagnostics;

  @override
  Widget build(BuildContext context) {
    final parts = <String>[];
    if (diagnostics.height > 0) {
      parts.add('${diagnostics.height}p');
    }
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

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: AppTheme.borderStrong, width: 0.7),
      ),
      child: Text(
        parts.join(' · '),
        style: const TextStyle(
          fontFamily: 'monospace',
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: AppTheme.textSecondary,
          height: 1.1,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

/// Compact frosted volume bar shown briefly on wheel / `+/-` / mute adjustments.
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

    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: visible ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 160),
        child: Container(
          width: 170,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: AppTheme.overlayBackdrop,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppTheme.borderStrong),
            boxShadow: const [
              BoxShadow(
                color: Colors.black54,
                blurRadius: 18,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            children: [
              Icon(
                isMuted
                    ? Icons.volume_off_rounded
                    : clamped < 50
                        ? Icons.volume_down_rounded
                        : Icons.volume_up_rounded,
                size: 18,
                color: isMuted ? AppTheme.liveRed : AppTheme.accent,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: clamped / 100.0,
                    minHeight: 4,
                    backgroundColor: AppTheme.borderStrong,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      isMuted ? AppTheme.liveRed : AppTheme.accent,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 32,
                child: Text(
                  '${clamped.round()}%',
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Top-center floating toast pill for auto-failover, favorite, or quick setting feedback.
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
      child: Container(
        constraints: const BoxConstraints(maxWidth: 460),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: AppTheme.overlayBackdrop,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: AppTheme.accent.withValues(alpha: 0.45)),
          boxShadow: const [
            BoxShadow(
              color: Colors.black54,
              blurRadius: 18,
              offset: Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: AppTheme.accent),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                message,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textPrimary,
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
