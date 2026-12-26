import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/platform/platform_bridge.dart';
import '../../core/player/iptv_playback_controller.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/app_brand_logo.dart';
import '../widgets/desktop_workbench_shell.dart';
import '../widgets/phone_live_shell.dart';
import '../widgets/quality_badge.dart';
import '../widgets/tv_leanback_shell.dart';
import '../widgets/update_check_dialog.dart';
import 'settings_screen.dart';
import 'subscriptions_screen.dart';

/// Adaptive root shell that dispatches to three dedicated platform experiences:
/// - Android TV (`app.isTvMode`) -> `TvLeanbackShell` (my-tv-0 / mytv-android)
/// - Windows / wide desktop (`width >= 760px`) or large tablet (`shortestSide >= 700px`) -> `DesktopWorkbenchShell` (IPTVnator / open-tv)
/// - Phone / compact tablet -> `PhoneLiveShell` (unified Live player + 2-tab shell)
class HomePlayerScreen extends StatefulWidget {
  const HomePlayerScreen({super.key});

  @override
  State<HomePlayerScreen> createState() => _HomePlayerScreenState();
}

class _HomePlayerScreenState extends State<HomePlayerScreen> {
  IptvPlaybackController? _attachedPlayback;
  bool _showBufferingPill = false;
  Timer? _bufferDelayTimer;

  @override
  void initState() {
    super.initState();
    PlatformBridge.openPlayerSignal.addListener(_onOpenPlayerRequested);
  }

  void _onOpenPlayerRequested() {
    if (!mounted || !PlatformBridge.hasPendingOpenPlayer) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    final app = context.read<AppController>();
    final size = MediaQuery.sizeOf(context);
    if ((app.initialized && app.allChannels.isEmpty) ||
        app.isTvMode ||
        _useDesktopWorkbench(size)) {
      PlatformBridge.consumeOpenPlayerRequest();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final playback = context.read<IptvPlaybackController>();
    if (_attachedPlayback != playback) {
      _attachedPlayback?.removeListener(_onPlaybackChanged);
      _attachedPlayback = playback;
      _attachedPlayback?.addListener(_onPlaybackChanged);
      _syncBuffering(
        playback.engineState.isBuffering && !playback.isDemoPlayback,
      );
    }
  }

  @override
  void dispose() {
    PlatformBridge.openPlayerSignal.removeListener(_onOpenPlayerRequested);
    _attachedPlayback?.removeListener(_onPlaybackChanged);
    _bufferDelayTimer?.cancel();
    super.dispose();
  }

  void _onPlaybackChanged() {
    final playback = _attachedPlayback;
    if (!mounted || playback == null) return;
    _syncBuffering(
      playback.engineState.isBuffering && !playback.isDemoPlayback,
    );
  }

  void _syncBuffering(bool isBuffering) {
    if (isBuffering) {
      if (!_showBufferingPill &&
          (_bufferDelayTimer == null || !_bufferDelayTimer!.isActive)) {
        _bufferDelayTimer = Timer(const Duration(milliseconds: 350), () {
          if (mounted &&
              (_attachedPlayback?.engineState.isBuffering ?? false) &&
              !(_attachedPlayback?.isDemoPlayback ?? false)) {
            setState(() => _showBufferingPill = true);
          }
        });
      }
    } else {
      _bufferDelayTimer?.cancel();
      if (_showBufferingPill) {
        setState(() => _showBufferingPill = false);
      }
    }
  }

  void _openSubscriptions(BuildContext context, {required bool asDialog}) {
    if (asDialog) {
      showDialog<void>(
        context: context,
        builder: (_) => Dialog(
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: 780,
            height: 560,
            child: Column(
              children: [
                _DialogHeader(
                  title: '订阅与局域网网关',
                  onClose: () => Navigator.of(context).pop(),
                ),
                const Expanded(child: SubscriptionsScreen(embedded: true)),
              ],
            ),
          ),
        ),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const SubscriptionsScreen()),
    );
  }

  void _openSettings(BuildContext context, {required bool asDialog}) {
    if (asDialog) {
      showDialog<void>(
        context: context,
        builder: (_) => Dialog(
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: 760,
            height: 580,
            child: Column(
              children: [
                _DialogHeader(
                  title: '系统设置',
                  onClose: () => Navigator.of(context).pop(),
                ),
                const Expanded(child: SettingsScreen(embedded: true)),
              ],
            ),
          ),
        ),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
    );
  }

  bool _useDesktopWorkbench(Size size) {
    final isMobilePlatform = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    if (isMobilePlatform) {
      // shortestSide is rotation-invariant so phones and compact tablets stay in
      // PhoneLiveShell across portrait and landscape without unmounting state.
      return size.shortestSide >= 700;
    }
    return size.width >= 760;
  }

  Widget _buildVideoContent(AppController app) {
    final playback = app.playback;
    final ch = playback.currentChannel;
    if (playback.isDemoPlayback && ch != null) {
      final src = playback.activeSource;
      return _DemoVideoPlaceholder(
        channelName: ch.name,
        channelNumber: ch.channelNumber,
        resolvedUrl: playback.activeResolvedUrl,
        sourceLabel: src?.displayTag ?? '',
      );
    }
    return playback.buildVideoView();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    context.watch<IptvPlaybackController>();

    if (app.allChannels.isEmpty) {
      return _WelcomeEmptyScreen(
        app: app,
        onConfigure: () => _openSubscriptions(
          context,
          asDialog: _useDesktopWorkbench(MediaQuery.sizeOf(context)),
        ),
      );
    }

    final video = _buildVideoContent(app);

    return ValueListenableBuilder<bool>(
      valueListenable: PlatformBridge.isInPipMode,
      builder: (context, isInPip, _) {
        return LayoutBuilder(
          builder: (context, constraints) {
            if (isInPip && (app.isTvMode || _useDesktopWorkbench(constraints.biggest))) {
              return Scaffold(
                backgroundColor: Colors.black,
                body: Stack(
                  fit: StackFit.expand,
                  children: [
                    video,
                    if (_showBufferingPill)
                      const Center(
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: Colors.white,
                        ),
                      ),
                  ],
                ),
              );
            }

            if (app.isTvMode) {
              return TvLeanbackShell(
                app: app,
                videoView: video,
                showBufferingPill: _showBufferingPill,
                onOpenSubscriptions: () =>
                    _openSubscriptions(context, asDialog: true),
                onOpenSettings: () => _openSettings(context, asDialog: true),
              );
            }

            if (_useDesktopWorkbench(constraints.biggest)) {
              return DesktopWorkbenchShell(
                app: app,
                videoView: video,
                showBufferingPill: _showBufferingPill,
                onOpenSubscriptions: () =>
                    _openSubscriptions(context, asDialog: true),
                onOpenSettings: () => _openSettings(context, asDialog: true),
              );
            }

            return PhoneLiveShell(
              app: app,
              videoView: video,
              showBufferingPill: _showBufferingPill,
              isInPipMode: isInPip,
              onOpenSubscriptions: () =>
                  _openSubscriptions(context, asDialog: false),
              onOpenSettings: () => _openSettings(context, asDialog: false),
            );
          },
        );
      },
    );
  }
}

class _DialogHeader extends StatelessWidget {
  const _DialogHeader({required this.title, required this.onClose});

  final String title;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.colorsOf(context);
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: BoxDecoration(
        color: c.surfaceLow,
        border: Border(bottom: BorderSide(color: c.outlineVariant)),
      ),
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: c.onSurface,
            ),
          ),
          const Spacer(),
          IconButton(
            icon: const Icon(Icons.close_rounded, size: 20),
            color: c.onSurfaceVar,
            onPressed: onClose,
          ),
        ],
      ),
    );
  }
}

class _WelcomeEmptyScreen extends StatelessWidget {
  const _WelcomeEmptyScreen({
    required this.app,
    required this.onConfigure,
  });

  final AppController app;
  final VoidCallback onConfigure;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.colorsOf(context);
    return Scaffold(
      backgroundColor: c.surface,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Container(
                padding: const EdgeInsets.all(28),
                decoration: BoxDecoration(
                  color: c.surfaceLow,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: c.outlineVariant),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const AppBrandLogo(size: 64, borderRadius: 18),
                    const SizedBox(height: 18),
                    Text(
                      'LanTV',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: c.onSurface,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: c.surfaceContainer,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        app.appVersion.displayVersion,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w500,
                          color: c.onSurfaceVar,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '简洁、极速的跨平台局域网直播播放器\n原生支持 IPTV Manager v2 / v1、rtp2httpd 与多画质秒切',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.55,
                        color: c.onSurfaceVar,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    if (app.isSyncing) ...[
                      const SizedBox(height: 18),
                      const LinearProgressIndicator(),
                      if (app.syncStatus.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          app.syncStatus,
                          style: TextStyle(fontSize: 12, color: c.onSurfaceVar),
                        ),
                      ],
                    ],
                    if (app.errorBanner.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Text(
                        app.errorBanner,
                        style: TextStyle(fontSize: 12.5, color: c.live),
                        textAlign: TextAlign.center,
                      ),
                    ],
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        icon: const Icon(Icons.dns_rounded, size: 18),
                        label: const Text('配置局域网 / IPTV Manager 订阅'),
                        onPressed: app.isSyncing ? null : onConfigure,
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.play_circle_outline_rounded, size: 18),
                        label: const Text('载入北京联通演示源'),
                        onPressed: app.isSyncing
                            ? null
                            : () => unawaited(app.loadDemoBeijingUnicom()),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      icon: app.isCheckingUpdate
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.system_update_outlined, size: 16),
                      label: Text(
                        app.isCheckingUpdate ? '正在检查更新…' : '检查版本更新',
                      ),
                      onPressed: app.isCheckingUpdate
                          ? null
                          : () => unawaited(runManualUpdateCheck(context, app)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DemoVideoPlaceholder extends StatelessWidget {
  const _DemoVideoPlaceholder({
    required this.channelName,
    required this.channelNumber,
    required this.resolvedUrl,
    required this.sourceLabel,
  });

  final String channelName;
  final int channelNumber;
  final String resolvedUrl;
  final String sourceLabel;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          radius: 1.15,
          colors: [Color(0xFF1A2230), Color(0xFF0A0C10)],
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isCompact =
              constraints.maxHeight < 280 || constraints.maxWidth < 520;
          return Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: isCompact ? 16 : 28,
                vertical: isCompact ? 10 : 16,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 620),
                child: Container(
                  padding: EdgeInsets.all(isCompact ? 14 : 22),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.42),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.12),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.live_tv_rounded,
                            color: Color(0xFF9EC0E6),
                            size: 18,
                          ),
                          SizedBox(width: 8),
                          Text(
                            '离线演示 · 纯直播模式',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF9EC0E6),
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: isCompact ? 6 : 10),
                      Text(
                        '$channelNumber. $channelName',
                        style: TextStyle(
                          fontSize: isCompact ? 16 : 20,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (sourceLabel.isNotEmpty) ...[
                        SizedBox(height: isCompact ? 6 : 8),
                        QualityBadge(label: sourceLabel, onDarkVideo: true),
                      ],
                      SizedBox(height: isCompact ? 8 : 12),
                      Container(
                        width: double.infinity,
                        padding: EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: isCompact ? 6 : 9,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.46),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: SelectableText(
                          resolvedUrl,
                          maxLines: isCompact ? 2 : null,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11,
                            color: Colors.white70,
                          ),
                        ),
                      ),
                      if (!isCompact) ...[
                        const SizedBox(height: 10),
                        const Text(
                          'Ctrl+K 搜索频道 · L 展开/收起侧栏 · Q 切换画质 · Backspace 上一台 · F 收藏',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: Colors.white54,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
