import 'package:material_ui/material_ui.dart';

import '../../core/player/iptv_playback_controller.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';
import 'channel_logo.dart';
import 'quality_badge.dart';

/// Translates raw libmpv / HTTP errors into concise Chinese troubleshooting hints.
String friendlyPlaybackError(String raw) {
  final lower = raw.toLowerCase();
  if (lower.contains('503') ||
      lower.contains('busy') ||
      lower.contains('service unavailable')) {
    return '转发服务并发已达上限或暂未就绪，请稍后重试或关闭其他播放端';
  }
  if (lower.contains('404') || lower.contains('not found')) {
    return '该频道线路已失效或清单已更新，请尝试重新同步订阅';
  }
  if (lower.contains('403') || lower.contains('forbidden')) {
    return '服务端拒绝访问，请确认当前设备处于路由器局域网同一网段';
  }
  if (lower.contains('502') || lower.contains('bad gateway')) {
    return '转发上游组播暂不可用，请尝试切换其他画质/线路或检查 udpxy 状态';
  }
  if (lower.contains('504') ||
      lower.contains('timeout') ||
      lower.contains('timed out')) {
    return '网络连接超时，请检查路由器转发服务与网络状态';
  }
  if (lower.contains('refused')) {
    return '连接被拒绝，请确认 IPTV Manager / rtp2httpd 服务正在运行';
  }
  if (lower.contains('unreachable') ||
      lower.contains('no route') ||
      lower.contains('could not resolve') ||
      lower.contains('name or service not known')) {
    return '无法连接到播放服务器，请检查局域网连接与网关地址';
  }
  if (lower.contains('failed to open') || lower.contains('unable to open')) {
    return '无法打开直播流，请检查转发服务端口或尝试切换线路';
  }
  return raw;
}

/// Pure-live two-level broadcast cinema OSD:
/// 1. Full OSD (`visible == true`): top & bottom translucent gradient bars with
///    hub return (`H`), live telemetry pill, clickable quality badge (`Q`),
///    favorite toggle (`F`), and responsive action row.
/// 2. Compact Zap Banner (`zapBannerVisible && !visible`): minimal bottom-left
///    channel info strip triggered by `↑/↓`, `P`/`Backspace`, or digit zapping.
class PlayerOsdOverlay extends StatelessWidget {
  const PlayerOsdOverlay({
    super.key,
    required this.appController,
    required this.playback,
    required this.visible,
    this.zapBannerVisible = false,
    required this.isFullscreen,
    this.isCompact = false,
    required this.onToggleChannels,
    required this.onOpenQualitySwitcher,
    this.onToggleFavorite,
    this.onOpenHub,
    required this.onOpenSubscriptions,
    required this.onOpenSettings,
    required this.onToggleFullscreen,
  });

  final AppController appController;
  final IptvPlaybackController playback;
  final bool visible;
  final bool zapBannerVisible;
  final bool isFullscreen;
  final bool isCompact;
  final VoidCallback onToggleChannels;
  final VoidCallback onOpenQualitySwitcher;
  final VoidCallback? onToggleFavorite;
  final VoidCallback? onOpenHub;
  final VoidCallback onOpenSubscriptions;
  final VoidCallback onOpenSettings;
  final VoidCallback onToggleFullscreen;

  @override
  Widget build(BuildContext context) {
    final ch = playback.currentChannel;
    final liveProg = ch != null ? appController.currentProgramFor(ch) : null;
    final activeTitle = liveProg?.title ?? '';
    final activeSource = playback.activeSource;
    final activeQualityLabel =
        activeSource?.displayTag ?? ch?.bestQualityBadge ?? '';
    final diag = playback.engineState.diagnostics;
    final hasPrev = appController.previousChannel != null;
    final nowUtc = DateTime.now().toUtc();

    return Stack(
      children: [
        // Persistent diagnostics HUD when toggled on (`I`)
        if (playback.showDiagnostics)
          Positioned(
            top: isCompact ? 46 : 72,
            right: 16,
            child: IgnorePointer(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 430),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.overlayBackdrop,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.borderStrong),
                ),
                child: DefaultTextStyle(
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11,
                    height: 1.48,
                    color: AppTheme.textPrimary,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '分辨率: ${diag.resolutionLabel}  FPS: ${diag.fps > 0 ? diag.fps.toStringAsFixed(1) : "--"}',
                      ),
                      Text(
                        '视频: ${diag.videoCodec.isEmpty ? "--" : diag.videoCodec} (${diag.hwdecCurrent.isEmpty ? "auto" : diag.hwdecCurrent})',
                      ),
                      Text(
                        '音频: ${diag.audioCodec.isEmpty ? "--" : diag.audioCodec}  码率: ${diag.bitrateKbps > 0 ? "${diag.bitrateKbps.toStringAsFixed(0)} kbps" : "--"}',
                      ),
                      Text(
                        '缓冲: ${playback.settings.cacheProfile.displayName}  反交错: ${playback.settings.deinterlaceMode.name}',
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '流地址: ${playback.activeResolvedUrl}',
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppTheme.accent,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

        // Compact Zap Banner (shown briefly on ↑/↓, Backspace/P, or digit zap)
        if (!visible && zapBannerVisible && ch != null && !isCompact)
          Positioned(
            left: 24,
            bottom: 28,
            child: IgnorePointer(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 480),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: AppTheme.overlayBackdrop,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppTheme.borderStrong),
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black54,
                      blurRadius: 22,
                      offset: Offset(0, 8),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ChannelLogo(
                      name: ch.name,
                      logoUrl: ch.logoUrl,
                      epgIconUrl: appController.epgIconFor(ch),
                      width: 54,
                      height: 38,
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '${ch.channelNumber}',
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.accent,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  ch.name,
                                  style: const TextStyle(
                                    fontSize: 16.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.textPrimary,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (activeQualityLabel.isNotEmpty) ...[
                                const SizedBox(width: 8),
                                QualityBadge(
                                  label: activeQualityLabel,
                                  compact: true,
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 5),
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                activeTitle.isNotEmpty
                                    ? activeTitle
                                    : ch.groupTitle,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                              StreamTelemetryPill(diagnostics: diag),
                            ],
                          ),
                          if (liveProg != null) ...[
                            const SizedBox(height: 6),
                            SizedBox(
                              width: 260,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(2),
                                child: LinearProgressIndicator(
                                  value: liveProg.progressAt(nowUtc),
                                  minHeight: 3,
                                  backgroundColor: AppTheme.border,
                                  valueColor:
                                      const AlwaysStoppedAnimation<Color>(
                                    AppTheme.accent,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

        // Full OSD Top & Bottom Gradient Bars
        IgnorePointer(
          ignoring: !visible,
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 180),
            opacity: visible ? 1.0 : 0.0,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Top bar
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: isCompact ? 8 : 14,
                    vertical: isCompact ? 6 : 10,
                  ),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xDC05080D), Colors.transparent],
                    ),
                  ),
                  child: SafeArea(
                    bottom: false,
                    child: Row(
                      children: [
                        if (!isCompact && onOpenHub != null)
                          IconButton(
                            icon: const Icon(Icons.grid_view_rounded, size: 20),
                            color: Colors.white,
                            tooltip: '返回大厅 (H)',
                            onPressed: onOpenHub,
                          ),
                        LiveStatusPill(isCatchup: false, compact: isCompact),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      ch != null
                                          ? '${ch.channelNumber}. ${ch.name}'
                                          : 'LanTV',
                                      style: TextStyle(
                                        fontSize: isCompact ? 13 : 16,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (activeQualityLabel.isNotEmpty &&
                                      ch != null) ...[
                                    const SizedBox(width: 8),
                                    InkWell(
                                      onTap: ch.sources.length > 1
                                          ? onOpenQualitySwitcher
                                          : null,
                                      borderRadius: BorderRadius.circular(6),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          QualityBadge(
                                            label: activeQualityLabel,
                                            compact: isCompact,
                                          ),
                                          if (ch.sources.length > 1)
                                            const Icon(
                                              Icons.arrow_drop_down_rounded,
                                              size: 16,
                                              color: AppTheme.textSecondary,
                                            ),
                                        ],
                                      ),
                                    ),
                                  ],
                                  if (!isCompact) ...[
                                    const SizedBox(width: 8),
                                    StreamTelemetryPill(diagnostics: diag),
                                  ],
                                ],
                              ),
                              if (ch != null &&
                                  activeTitle.isNotEmpty &&
                                  !isCompact)
                                Text(
                                  activeTitle,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Colors.white70,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                            ],
                          ),
                        ),
                        if (!isCompact && ch != null && onToggleFavorite != null)
                          IconButton(
                            icon: Icon(
                              ch.isFavorite
                                  ? Icons.star_rounded
                                  : Icons.star_outline_rounded,
                              size: 21,
                            ),
                            color: ch.isFavorite ? Colors.amber : Colors.white,
                            tooltip: ch.isFavorite ? '取消收藏 (F)' : '收藏频道 (F)',
                            onPressed: onToggleFavorite,
                          ),
                        if (!isCompact) ...[
                          IconButton(
                            icon: const Icon(
                              Icons.analytics_outlined,
                              size: 20,
                            ),
                            color: playback.showDiagnostics
                                ? AppTheme.accent
                                : Colors.white,
                            tooltip: '诊断信息 (I)',
                            onPressed: playback.toggleDiagnostics,
                          ),
                          IconButton(
                            icon: const Icon(Icons.router_outlined, size: 20),
                            color: Colors.white,
                            tooltip: '订阅与网关',
                            onPressed: onOpenSubscriptions,
                          ),
                          IconButton(
                            icon: const Icon(Icons.settings_outlined, size: 20),
                            color: Colors.white,
                            tooltip: '设置',
                            onPressed: onOpenSettings,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),

                // Bottom bar (pure live controls — zero overflow on phone widths!)
                Container(
                  padding: EdgeInsets.fromLTRB(
                    isCompact ? 6 : 14,
                    isCompact ? 16 : 24,
                    isCompact ? 6 : 14,
                    isCompact ? 6 : 12,
                  ),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [Color(0xE005080D), Colors.transparent],
                    ),
                  ),
                  child: SafeArea(
                    top: false,
                    child: Row(
                      children: [
                        if (!isCompact)
                          IconButton(
                            icon: const Icon(Icons.skip_previous_rounded),
                            color: Colors.white,
                            tooltip: '上一台 (↑)',
                            onPressed: () =>
                                appController.playRelativeChannel(-1),
                          ),
                        IconButton(
                          icon: Icon(
                            playback.engineState.isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                          ),
                          color: Colors.white,
                          tooltip: '播放/暂停 (Space)',
                          onPressed: playback.togglePlayPause,
                        ),
                        if (!isCompact) ...[
                          IconButton(
                            icon: const Icon(Icons.skip_next_rounded),
                            color: Colors.white,
                            tooltip: '下一台 (↓)',
                            onPressed: () =>
                                appController.playRelativeChannel(1),
                          ),
                          if (hasPrev)
                            IconButton(
                              icon: const Icon(Icons.swap_horiz_rounded),
                              color: AppTheme.textSecondary,
                              tooltip:
                                  '返回 ${appController.previousChannel!.name} (P / Backspace)',
                              onPressed: appController.switchToPreviousChannel,
                            ),
                        ],
                        const Spacer(),
                        IconButton(
                          icon: Icon(
                            playback.engineState.volume <= 0.01
                                ? Icons.volume_off_rounded
                                : Icons.volume_up_rounded,
                            size: isCompact ? 20 : 22,
                          ),
                          color: Colors.white,
                          tooltip: playback.engineState.volume <= 0.01
                              ? '取消静音 (M)'
                              : '静音 (M)',
                          onPressed: () {
                            final isMuted = playback.engineState.volume <= 0.01;
                            final target = isMuted
                                ? (playback.settings.defaultVolume > 0
                                    ? playback.settings.defaultVolume
                                    : 100.0)
                                : 0.0;
                            playback.setVolume(target);
                          },
                        ),
                        if (ch != null && ch.sources.length > 1)
                          isCompact
                              ? IconButton(
                                  icon: const Icon(
                                    Icons.high_quality_rounded,
                                    size: 20,
                                  ),
                                  color: AppTheme.accent,
                                  tooltip: '切换画质/线路',
                                  onPressed: onOpenQualitySwitcher,
                                )
                              : TextButton.icon(
                                  style: TextButton.styleFrom(
                                    foregroundColor: AppTheme.accent,
                                  ),
                                  icon: const Icon(
                                    Icons.high_quality_rounded,
                                    size: 18,
                                  ),
                                  label: Text(
                                    activeQualityLabel.isNotEmpty
                                        ? '$activeQualityLabel (Q)'
                                        : '画质 (Q)',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  onPressed: onOpenQualitySwitcher,
                                ),
                        if (!isCompact) ...[
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(Icons.list_rounded, size: 18),
                            label: const Text('频道 (L)'),
                            onPressed: onToggleChannels,
                          ),
                          if (playback.engineState.audioTracks.length > 1)
                            PopupMenuButton<String>(
                              tooltip: '切换音轨',
                              icon: const Icon(
                                Icons.audiotrack_rounded,
                                color: Colors.white,
                              ),
                              onSelected: playback.setAudioTrack,
                              itemBuilder: (_) => [
                                for (final t
                                    in playback.engineState.audioTracks)
                                  PopupMenuItem(
                                    value: t.id,
                                    child: Text(
                                      '${t.id == playback.engineState.selectedAudioTrackId ? "✓ " : ""}${t.label}',
                                    ),
                                  ),
                              ],
                            ),
                          IconButton(
                            icon: const Icon(Icons.aspect_ratio_rounded),
                            color: Colors.white,
                            tooltip:
                                '画面比例: ${playback.aspectRatioMode.displayName}',
                            onPressed: playback.cycleAspectRatio,
                          ),
                          IconButton(
                            icon: const Icon(Icons.deblur_rounded),
                            color: Colors.white,
                            tooltip:
                                '反交错: ${playback.settings.deinterlaceMode.name}',
                            onPressed: playback.cycleDeinterlace,
                          ),
                        ] else
                          PopupMenuButton<String>(
                            icon: const Icon(
                              Icons.more_vert_rounded,
                              color: Colors.white,
                              size: 20,
                            ),
                            onSelected: (action) {
                              if (action == 'diag') {
                                playback.toggleDiagnostics();
                              } else if (action == 'aspect') {
                                playback.cycleAspectRatio();
                              } else if (action == 'deint') {
                                playback.cycleDeinterlace();
                              }
                            },
                            itemBuilder: (_) => [
                              PopupMenuItem(
                                value: 'diag',
                                child: Text(
                                  playback.showDiagnostics
                                      ? '隐藏诊断信息'
                                      : '显示诊断信息',
                                ),
                              ),
                              PopupMenuItem(
                                value: 'aspect',
                                child: Text(
                                  '画面比例：${playback.aspectRatioMode.displayName}',
                                ),
                              ),
                              PopupMenuItem(
                                value: 'deint',
                                child: Text(
                                  '反交错：${playback.settings.deinterlaceMode.name}',
                                ),
                              ),
                            ],
                          ),
                        IconButton(
                          icon: Icon(
                            isFullscreen
                                ? Icons.fullscreen_exit_rounded
                                : Icons.fullscreen_rounded,
                            size: isCompact ? 20 : 22,
                          ),
                          color: Colors.white,
                          tooltip: '全屏 (F11)',
                          onPressed: onToggleFullscreen,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
