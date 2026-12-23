import 'package:material_ui/material_ui.dart';

import '../../core/models/playback_state.dart';
import '../../core/player/iptv_playback_controller.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';

/// Auto-hiding player OSD banner with live/catchup indicator, source selector,
/// catchup timeline slider, return-to-live button, diagnostics HUD, and fullscreen.
class PlayerOsdOverlay extends StatelessWidget {
  const PlayerOsdOverlay({
    super.key,
    required this.appController,
    required this.playback,
    required this.visible,
    required this.isFullscreen,
    required this.onToggleChannels,
    required this.onToggleEpg,
    required this.onOpenSubscriptions,
    required this.onOpenSettings,
    required this.onToggleFullscreen,
  });

  final AppController appController;
  final IptvPlaybackController playback;
  final bool visible;
  final bool isFullscreen;
  final VoidCallback onToggleChannels;
  final VoidCallback onToggleEpg;
  final VoidCallback onOpenSubscriptions;
  final VoidCallback onOpenSettings;
  final VoidCallback onToggleFullscreen;

  String _fmtDuration(Duration d) {
    final totalSecs = d.inSeconds.clamp(0, 86400 * 7);
    final h = totalSecs ~/ 3600;
    final m = (totalSecs % 3600) ~/ 60;
    final s = totalSecs % 60;
    String p2(int v) => v.toString().padLeft(2, '0');
    return h > 0 ? '${p2(h)}:${p2(m)}:${p2(s)}' : '${p2(m)}:${p2(s)}';
  }

  @override
  Widget build(BuildContext context) {
    final ch = playback.currentChannel;
    final isCatchup = playback.mode == PlaybackMode.catchup;
    final liveProg = ch != null ? appController.currentProgramFor(ch) : null;
    final catchupProg = playback.catchupProgram;
    final activeTitle = isCatchup ? (catchupProg?.title ?? '回看节目') : (liveProg?.title ?? '实时直播');
    final diag = playback.engineState.diagnostics;

    return Stack(
      children: [
        // Persistent diagnostics HUD when toggled on
        if (playback.showDiagnostics)
          Positioned(
            top: 64,
            right: 16,
            child: IgnorePointer(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 420),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.78),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppTheme.border),
                ),
                child: DefaultTextStyle(
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11,
                    color: AppTheme.textPrimary,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('模式: ${isCatchup ? "回看 (CATCHUP)" : "直播 (LIVE)"}'),
                      Text('分辨率: ${diag.resolutionLabel}  FPS: ${diag.fps > 0 ? diag.fps.toStringAsFixed(1) : "--"}'),
                      Text('解码: ${diag.videoCodec.isEmpty ? "--" : diag.videoCodec} / ${diag.hwdecCurrent.isEmpty ? "auto" : diag.hwdecCurrent}  音频: ${diag.audioCodec.isEmpty ? "--" : diag.audioCodec}'),
                      Text('码率: ${diag.bitrateKbps > 0 ? "${diag.bitrateKbps.toStringAsFixed(0)} kbps" : "--"}  反交错: ${playback.settings.deinterlaceMode.name}'),
                      const SizedBox(height: 4),
                      Text(
                        '请求URL: ${playback.activeResolvedUrl}',
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: AppTheme.accent, fontSize: 10),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

        // Top & Bottom animated bars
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
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xCC000000), Colors.transparent],
                    ),
                  ),
                  child: SafeArea(
                    bottom: false,
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: isCatchup ? AppTheme.catchupGreen : AppTheme.liveRed,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            isCatchup ? '回看' : '直播',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                ch != null ? '${ch.channelNumber}. ${ch.name}' : 'LanTV 局域网 IPTV',
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (ch != null)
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
                        IconButton(
                          icon: const Icon(Icons.playlist_play_rounded),
                          color: Colors.white,
                          tooltip: '订阅源与北京联通配置',
                          onPressed: onOpenSubscriptions,
                        ),
                        IconButton(
                          icon: const Icon(Icons.analytics_outlined),
                          color: playback.showDiagnostics ? AppTheme.accent : Colors.white,
                          tooltip: '诊断信息 (I)',
                          onPressed: playback.toggleDiagnostics,
                        ),
                        IconButton(
                          icon: const Icon(Icons.settings_outlined),
                          color: Colors.white,
                          tooltip: '设置',
                          onPressed: onOpenSettings,
                        ),
                      ],
                    ),
                  ),
                ),

                // Bottom bar
                Container(
                  padding: const EdgeInsets.fromLTRB(12, 24, 12, 10),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [Color(0xD8000000), Colors.transparent],
                    ),
                  ),
                  child: SafeArea(
                    top: false,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (isCatchup) _CatchupSeekBar(playback: playback, fmt: _fmtDuration),
                        Row(
                          children: [
                            IconButton(
                              icon: const Icon(Icons.skip_previous_rounded),
                              color: Colors.white,
                              tooltip: '上一台',
                              onPressed: () => appController.playRelativeChannel(-1),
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
                            IconButton(
                              icon: const Icon(Icons.skip_next_rounded),
                              color: Colors.white,
                              tooltip: '下一台',
                              onPressed: () => appController.playRelativeChannel(1),
                            ),
                            if (isCatchup)
                              Padding(
                                padding: const EdgeInsets.only(left: 4),
                                child: FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: AppTheme.liveRed,
                                    foregroundColor: Colors.white,
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  icon: const Icon(Icons.sensors, size: 16),
                                  label: const Text('返回直播'),
                                  onPressed: playback.returnToLive,
                                ),
                              ),
                            const Spacer(),
                            IconButton(
                              icon: Icon(
                                playback.engineState.volume <= 0.01
                                    ? Icons.volume_off_rounded
                                    : Icons.volume_up_rounded,
                              ),
                              color: Colors.white,
                              tooltip: playback.engineState.volume <= 0.01
                                  ? '取消静音 (M)'
                                  : '静音 (M)',
                              onPressed: () {
                                final isMuted =
                                    playback.engineState.volume <= 0.01;
                                final target = isMuted
                                    ? (playback.settings.defaultVolume > 0
                                        ? playback.settings.defaultVolume
                                        : 100.0)
                                    : 0.0;
                                playback.setVolume(target);
                              },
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
                            if (ch != null && ch.sources.length > 1)
                              PopupMenuButton<int>(
                                tooltip: '切换线路',
                                icon: const Icon(Icons.alt_route_rounded, color: Colors.white),
                                onSelected: appController.switchSourceLine,
                                itemBuilder: (_) => [
                                  for (var i = 0; i < ch.sources.length; i++)
                                    PopupMenuItem(
                                      value: i,
                                      child: Text(
                                        '${i == playback.activeSourceIndex ? "✓ " : ""}${ch.sources[i].label}',
                                      ),
                                    ),
                                ],
                              ),
                            TextButton.icon(
                              style: TextButton.styleFrom(foregroundColor: Colors.white),
                              icon: const Icon(Icons.list_rounded, size: 18),
                              label: const Text('频道'),
                              onPressed: onToggleChannels,
                            ),
                            TextButton.icon(
                              style: TextButton.styleFrom(foregroundColor: Colors.white),
                              icon: const Icon(Icons.history_rounded, size: 18),
                              label: const Text('节目单'),
                              onPressed: onToggleEpg,
                            ),
                            IconButton(
                              icon: const Icon(Icons.aspect_ratio_rounded),
                              color: Colors.white,
                              tooltip: '画面比例: ${playback.aspectRatioMode.displayName}',
                              onPressed: playback.cycleAspectRatio,
                            ),
                            IconButton(
                              icon: const Icon(Icons.deblur_rounded),
                              color: Colors.white,
                              tooltip: '反交错: ${playback.settings.deinterlaceMode.name}',
                              onPressed: playback.cycleDeinterlace,
                            ),
                            IconButton(
                              icon: Icon(
                                isFullscreen
                                    ? Icons.fullscreen_exit_rounded
                                    : Icons.fullscreen_rounded,
                              ),
                              color: Colors.white,
                              tooltip: '全屏 (Enter / F11)',
                              onPressed: onToggleFullscreen,
                            ),
                          ],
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

class _CatchupSeekBar extends StatefulWidget {
  const _CatchupSeekBar({required this.playback, required this.fmt});

  final IptvPlaybackController playback;
  final String Function(Duration) fmt;

  @override
  State<_CatchupSeekBar> createState() => _CatchupSeekBarState();
}

class _CatchupSeekBarState extends State<_CatchupSeekBar> {
  double? _dragValue;

  @override
  Widget build(BuildContext context) {
    final totalMs = widget.playback.catchupTotalDuration.inMilliseconds.toDouble();
    final posMs = widget.playback.catchupTimelinePosition.inMilliseconds
        .toDouble()
        .clamp(0.0, totalMs > 0 ? totalMs : 1.0);
    final current = _dragValue ?? posMs;

    return Row(
      children: [
        Text(
          widget.fmt(Duration(milliseconds: current.round())),
          style: const TextStyle(fontSize: 11, color: Colors.white70),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: AppTheme.catchupGreen,
              thumbColor: AppTheme.catchupGreen,
              inactiveTrackColor: Colors.white24,
              trackHeight: 3,
            ),
            child: Slider(
              min: 0,
              max: totalMs > 0 ? totalMs : 1,
              value: current.clamp(0.0, totalMs > 0 ? totalMs : 1.0),
              onChanged: totalMs > 0
                  ? (v) => setState(() => _dragValue = v)
                  : null,
              onChangeEnd: totalMs > 0
                  ? (v) {
                      setState(() => _dragValue = null);
                      widget.playback.seekCatchup(Duration(milliseconds: v.round()));
                    }
                  : null,
            ),
          ),
        ),
        Text(
          widget.fmt(Duration(milliseconds: totalMs.round())),
          style: const TextStyle(fontSize: 11, color: Colors.white70),
        ),
      ],
    );
  }
}
