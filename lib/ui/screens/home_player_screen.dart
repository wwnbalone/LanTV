import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/models/playback_state.dart';
import '../../core/platform/platform_bridge.dart';
import '../../core/player/iptv_playback_controller.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/channel_drawer.dart';
import '../widgets/epg_catchup_drawer.dart';
import '../widgets/player_osd_overlay.dart';
import '../widgets/zap_number_hud.dart';
import 'settings_screen.dart';
import 'subscriptions_screen.dart';

/// Adaptive main screen:
/// - Wide (>= 760px, Windows / Tablet / Android TV): full-bleed player with
///   floating frosted channel/EPG drawers, auto-hiding OSD, and D-Pad/keyboard shortcuts.
/// - Compact (< 760px, Android phone): top 16:9 player + bottom tabs (频道 / 节目单 / 管理).
class HomePlayerScreen extends StatefulWidget {
  const HomePlayerScreen({super.key});

  @override
  State<HomePlayerScreen> createState() => _HomePlayerScreenState();
}

class _HomePlayerScreenState extends State<HomePlayerScreen> {
  final FocusNode _keyboardFocusNode = FocusNode();

  bool _showChannelsDrawer = false;
  bool _showEpgDrawer = false;
  bool _osdVisible = true;
  bool _isFullscreen = false;
  String _zapDigits = '';

  Timer? _osdTimer;
  Timer? _zapTimer;

  @override
  void initState() {
    super.initState();
    _scheduleOsdHide();
  }

  @override
  void dispose() {
    _osdTimer?.cancel();
    _zapTimer?.cancel();
    _keyboardFocusNode.dispose();
    super.dispose();
  }

  void _showOsdTemporarily() {
    if (!_osdVisible) {
      setState(() => _osdVisible = true);
    }
    _scheduleOsdHide();
  }

  void _scheduleOsdHide() {
    _osdTimer?.cancel();
    _osdTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted) return;
      if (!_showChannelsDrawer && !_showEpgDrawer && _osdVisible) {
        setState(() => _osdVisible = false);
      }
    });
  }

  void _toggleChannels() {
    setState(() {
      _showChannelsDrawer = !_showChannelsDrawer;
      if (_showChannelsDrawer) _osdVisible = true;
    });
    _scheduleOsdHide();
  }

  void _toggleEpg() {
    setState(() {
      _showEpgDrawer = !_showEpgDrawer;
      if (_showEpgDrawer) _osdVisible = true;
    });
    _scheduleOsdHide();
  }

  Future<void> _toggleFullscreen() async {
    final next = !_isFullscreen;
    setState(() => _isFullscreen = next);
    await PlatformBridge.setFullscreen(next);
    _showOsdTemporarily();
  }

  void _openSubscriptions() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const SubscriptionsScreen()),
    );
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
    );
  }

  void _handleDigit(AppController app, String digit) {
    setState(() => _zapDigits = '$_zapDigits$digit'.substring(
          _zapDigits.length >= 3 ? _zapDigits.length - 2 : 0,
        ));
    _zapTimer?.cancel();
    _zapTimer = Timer(const Duration(milliseconds: 1100), () {
      if (!mounted) return;
      final number = int.tryParse(_zapDigits);
      setState(() => _zapDigits = '');
      if (number != null) {
        app.playChannelByNumber(number);
      }
    });
  }

  KeyEventResult _onKeyEvent(
    KeyEvent event,
    AppController app,
    IptvPlaybackController playback,
  ) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    // Never steal typing from a TextField.
    final focusedWidget = FocusManager.instance.primaryFocus?.context?.widget;
    if (focusedWidget is EditableText) {
      return KeyEventResult.ignored;
    }

    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.escape ||
        key == LogicalKeyboardKey.goBack) {
      if (_showChannelsDrawer || _showEpgDrawer) {
        setState(() {
          _showChannelsDrawer = false;
          _showEpgDrawer = false;
        });
        return KeyEventResult.handled;
      }
      if (_isFullscreen) {
        _toggleFullscreen();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    // Numeric keys 0-9 for direct channel zapping
    final label = key.keyLabel;
    if (label.length == 1 && RegExp(r'^[0-9]$').hasMatch(label)) {
      _handleDigit(app, label);
      return KeyEventResult.handled;
    }

    // When drawers are open, let D-Pad navigate drawer items naturally.
    final drawerOpen = _showChannelsDrawer || _showEpgDrawer;

    if (!drawerOpen) {
      if (key == LogicalKeyboardKey.arrowUp ||
          key == LogicalKeyboardKey.channelUp) {
        app.playRelativeChannel(-1);
        _showOsdTemporarily();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowDown ||
          key == LogicalKeyboardKey.channelDown) {
        app.playRelativeChannel(1);
        _showOsdTemporarily();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowLeft) {
        _toggleChannels();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowRight) {
        _toggleEpg();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.select) {
        _toggleChannels();
        return KeyEventResult.handled;
      }
    }

    if (key == LogicalKeyboardKey.keyL) {
      _toggleChannels();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyE) {
      _toggleEpg();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyI) {
      playback.toggleDiagnostics();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyM) {
      final isMuted = playback.engineState.volume <= 0.01;
      final target = isMuted
          ? (playback.settings.defaultVolume > 0
              ? playback.settings.defaultVolume
              : 100.0)
          : 0.0;
      playback.setVolume(target);
      _showOsdTemporarily();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyR &&
        playback.mode == PlaybackMode.catchup) {
      playback.returnToLive();
      _showOsdTemporarily();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.space && !drawerOpen) {
      playback.togglePlayPause();
      _showOsdTemporarily();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.f11 ||
        (key == LogicalKeyboardKey.enter && !drawerOpen)) {
      _toggleFullscreen();
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  Widget _buildVideoStage(
    AppController app,
    IptvPlaybackController playback, {
    required bool isCompact,
  }) {
    final activeSub = app.activeSubscription;
    final hasChannels = app.allChannels.isNotEmpty;
    final ch = playback.currentChannel;

    return MouseRegion(
      onHover: (_) => _showOsdTemporarily(),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (!hasChannels)
            _EmptyWelcomeStage(
              isSyncing: app.isSyncing,
              syncStatus: app.syncStatus,
              onLoadDemo: app.loadDemoBeijingUnicom,
              onOpenSetup: _openSubscriptions,
            )
          else
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                setState(() => _osdVisible = !_osdVisible);
                if (_osdVisible) _scheduleOsdHide();
              },
              onDoubleTap: isCompact ? null : _toggleFullscreen,
              child: playback.isDemoPlayback
                  ? _DemoVideoPlaceholder(
                      channelName: ch?.name ?? '',
                      channelNumber: ch?.channelNumber ?? 0,
                      isCatchup: playback.mode == PlaybackMode.catchup,
                      catchupTitle: playback.catchupProgram?.title,
                      resolvedUrl: playback.activeResolvedUrl,
                      sourceLabel: playback.activeSource?.label ?? '',
                    )
                  : playback.buildVideoView(),
            ),

            if (playback.engineState.isBuffering && !playback.isDemoPlayback)
              const Center(
                child: CircularProgressIndicator(color: AppTheme.accent),
              ),

            if (playback.engineState.errorMessage.isNotEmpty &&
                !playback.isDemoPlayback)
              Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.82),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppTheme.liveRed),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.error_outline,
                        color: AppTheme.liveRed,
                        size: 30,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '播放失败：${playback.engineState.errorMessage}',
                        style: const TextStyle(color: Colors.white, fontSize: 13),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        children: [
                          if (ch != null && ch.sources.length > 1)
                            FilledButton.tonal(
                              onPressed: playback.failoverToNextSource,
                              child: const Text('切换备用线路'),
                            ),
                          FilledButton(
                            onPressed: () {
                              if (ch != null && activeSub != null) {
                                app.playChannel(ch);
                              }
                            },
                            child: const Text('重试'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),

            if (hasChannels)
              PlayerOsdOverlay(
                appController: app,
                playback: playback,
                visible: _osdVisible,
                isFullscreen: _isFullscreen,
                onToggleChannels: _toggleChannels,
                onToggleEpg: _toggleEpg,
                onOpenSubscriptions: _openSubscriptions,
                onOpenSettings: _openSettings,
                onToggleFullscreen: _toggleFullscreen,
              ),

            Positioned(
              top: 70,
              left: 24,
              child: ZapNumberHud(digits: _zapDigits),
            ),

            if (!isCompact && _showChannelsDrawer)
              Positioned(
                top: 0,
                bottom: 0,
                left: 0,
                child: ChannelDrawer(
                  controller: app,
                  onClose: () => setState(() => _showChannelsDrawer = false),
                ),
              ),

          if (!isCompact && _showEpgDrawer)
            Positioned(
              top: 0,
              bottom: 0,
              right: 0,
              child: EpgCatchupDrawer(
                controller: app,
                onClose: () => setState(() => _showEpgDrawer = false),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final playback = context.watch<IptvPlaybackController>();

    return Focus(
      focusNode: _keyboardFocusNode,
      autofocus: true,
      onKeyEvent: (_, event) => _onKeyEvent(event, app, playback),
      child: Scaffold(
        body: LayoutBuilder(
          builder: (context, constraints) {
            final isCompact = constraints.maxWidth < 760 && !app.isTvMode;
            if (!isCompact) {
              return _buildVideoStage(app, playback, isCompact: false);
            }

            // Compact Android phone layout: top 16:9 video + bottom tabs
            return Column(
              children: [
                AspectRatio(
                  aspectRatio: 16 / 9,
                  child: _buildVideoStage(app, playback, isCompact: true),
                ),
                Expanded(
                  child: DefaultTabController(
                    length: 3,
                    child: Column(
                      children: [
                        const ColoredBox(
                          color: AppTheme.surface,
                          child: TabBar(
                            tabs: [
                              Tab(text: '频道'),
                              Tab(text: '节目单 / 回看'),
                              Tab(text: '管理'),
                            ],
                          ),
                        ),
                        Expanded(
                          child: TabBarView(
                            children: [
                              ChannelDrawer(
                                controller: app,
                                isEmbedded: true,
                              ),
                              EpgCatchupDrawer(
                                controller: app,
                                isEmbedded: true,
                              ),
                              _CompactManageTab(
                                app: app,
                                onOpenSubscriptions: _openSubscriptions,
                                onOpenSettings: _openSettings,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _EmptyWelcomeStage extends StatelessWidget {
  const _EmptyWelcomeStage({
    required this.isSyncing,
    required this.syncStatus,
    required this.onLoadDemo,
    required this.onOpenSetup,
  });

  final bool isSyncing;
  final String syncStatus;
  final VoidCallback onLoadDemo;
  final VoidCallback onOpenSetup;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0E1624), Color(0xFF090C12)],
        ),
      ),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: AppTheme.accentSoft,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: AppTheme.accent.withValues(alpha: 0.5),
                    ),
                  ),
                  child: const Icon(
                    Icons.tv_rounded,
                    size: 34,
                    color: AppTheme.accent,
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'LanTV 局域网 IPTV 播放器',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                const Text(
                  '支持 rtp2httpd / udpxy 转发源、XMLTV 流式节目单与 7 天时移回看\n内置北京联通预设，兼容 Windows 与 Android 手机 / TV 遥控器',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: AppTheme.textSecondary,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                if (isSyncing) ...[
                  const CircularProgressIndicator(color: AppTheme.accent),
                  const SizedBox(height: 12),
                  Text(
                    syncStatus,
                    style: const TextStyle(color: AppTheme.textSecondary),
                  ),
                ] else
                  Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    alignment: WrapAlignment.center,
                    children: [
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 14,
                          ),
                        ),
                        onPressed: onOpenSetup,
                        icon: const Icon(Icons.add_link_rounded),
                        label: const Text('配置北京联通 / 局域网订阅'),
                      ),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 14,
                          ),
                          side: const BorderSide(color: AppTheme.border),
                        ),
                        onPressed: onLoadDemo,
                        icon: const Icon(Icons.play_circle_outline),
                        label: const Text('载入北京联通演示源'),
                      ),
                    ],
                  ),
              ],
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
    required this.isCatchup,
    required this.catchupTitle,
    required this.resolvedUrl,
    required this.sourceLabel,
  });

  final String channelName;
  final int channelNumber;
  final bool isCatchup;
  final String? catchupTitle;
  final String resolvedUrl;
  final String sourceLabel;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          radius: 1.1,
          colors: [Color(0xFF142236), Color(0xFF070A0F)],
        ),
      ),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppTheme.surface.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isCatchup ? AppTheme.catchupGreen : AppTheme.accent,
                  width: 1.2,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isCatchup ? Icons.history_rounded : Icons.live_tv_rounded,
                        color: isCatchup
                            ? AppTheme.catchupGreen
                            : AppTheme.accent,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        isCatchup ? '离线演示 · 回看模式' : '离线演示 · 直播模式',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: isCatchup
                              ? AppTheme.catchupGreen
                              : AppTheme.accent,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '$channelNumber. $channelName${catchupTitle != null ? " · $catchupTitle" : ""}',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  if (sourceLabel.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      '当前线路：$sourceLabel',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: SelectableText(
                      resolvedUrl,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                        color: AppTheme.accent,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    '接入真实局域网 rtp2httpd / udpxy 源后将由 libmpv 硬解播放',
                    style: TextStyle(fontSize: 11, color: AppTheme.textMuted),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CompactManageTab extends StatelessWidget {
  const _CompactManageTab({
    required this.app,
    required this.onOpenSubscriptions,
    required this.onOpenSettings,
  });

  final AppController app;
  final VoidCallback onOpenSubscriptions;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        ListTile(
          leading: const Icon(Icons.playlist_play_rounded, color: AppTheme.accent),
          title: const Text('订阅源与北京联通配置'),
          subtitle: Text(app.activeSubscription?.name ?? '未配置订阅'),
          trailing: const Icon(Icons.chevron_right),
          onTap: onOpenSubscriptions,
        ),
        ListTile(
          leading: const Icon(Icons.refresh_rounded, color: AppTheme.catchupGreen),
          title: const Text('刷新当前订阅与节目单'),
          subtitle: Text('已缓存节目条数: ${app.epgProgramCount}'),
          onTap: app.activeSubscription == null ? null : app.syncActiveSubscription,
        ),
        ListTile(
          leading: const Icon(Icons.settings_outlined),
          title: const Text('播放与性能设置'),
          subtitle: Text('${app.settings.hwdecMode.displayName} · ${app.settings.cacheProfile.displayName}'),
          trailing: const Icon(Icons.chevron_right),
          onTap: onOpenSettings,
        ),
      ],
    );
  }
}
