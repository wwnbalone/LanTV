import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/channel.dart';
import '../../core/models/relay_config.dart';
import '../../core/models/subscription.dart';
import '../../core/platform/platform_bridge.dart';
import '../../core/player/iptv_playback_controller.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/channel_drawer.dart';
import '../widgets/channel_logo.dart';
import '../widgets/epg_catchup_drawer.dart';
import '../widgets/focusable_card.dart';
import '../widgets/player_osd_overlay.dart';
import '../widgets/quality_badge.dart';
import '../widgets/quality_switcher_sheet.dart';
import '../widgets/zap_number_hud.dart';
import 'channels_hub_view.dart';
import 'settings_screen.dart';
import 'subscriptions_screen.dart';

enum _HubSection { channels, subscriptions, settings }

/// Adaptive live-first Obsidian Broadcast Cinema shell:
/// - Wide (>= 760px or TV mode): Full-bleed player with dual-pane channel drawer
///   (inline multi-quality switching), `Q` quality overlay, `Backspace`/`P`
///   previous channel recall, `F` favorite toggle, wheel/`+/-` volume HUD,
///   delayed anti-flicker buffering pill, and a clean 4-item Cinema Hub rail.
/// - Compact (< 760px phone): Full-screen welcome when empty, or clean 3-tab
///   bottom navigation (`直播` / `频道` / `更多`).
class HomePlayerScreen extends StatefulWidget {
  const HomePlayerScreen({super.key});

  @override
  State<HomePlayerScreen> createState() => _HomePlayerScreenState();
}

class _HomePlayerScreenState extends State<HomePlayerScreen> {
  final FocusNode _keyboardFocusNode = FocusNode();

  IptvPlaybackController? _attachedPlayback;
  bool _inHub = false;
  _HubSection _hubSection = _HubSection.channels;
  int _compactTab = 0;

  bool _showChannelsDrawer = false;
  bool _showEpgDrawer = false;
  bool _showQualityOverlay = false;
  bool _osdVisible = true;
  bool _zapBannerVisible = false;
  bool _showBufferingPill = false;
  bool _volumeHudVisible = false;
  bool _isFullscreen = false;
  String _zapDigits = '';
  String _toastMessage = '';
  IconData _toastIcon = Icons.info_outline_rounded;
  String _lastSeenNotice = '';

  Timer? _osdTimer;
  Timer? _zapBannerTimer;
  Timer? _zapTimer;
  Timer? _bufferDelayTimer;
  Timer? _volumeHudTimer;
  Timer? _toastTimer;

  @override
  void initState() {
    super.initState();
    _scheduleOsdHide();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final playback = context.read<IptvPlaybackController>();
    if (_attachedPlayback != playback) {
      _attachedPlayback?.removeListener(_onPlaybackChanged);
      _attachedPlayback = playback;
      _attachedPlayback?.addListener(_onPlaybackChanged);
      _syncBufferingState(playback.engineState.isBuffering && !playback.isDemoPlayback);
    }
  }

  @override
  void dispose() {
    _attachedPlayback?.removeListener(_onPlaybackChanged);
    _osdTimer?.cancel();
    _zapBannerTimer?.cancel();
    _zapTimer?.cancel();
    _bufferDelayTimer?.cancel();
    _volumeHudTimer?.cancel();
    _toastTimer?.cancel();
    _keyboardFocusNode.dispose();
    super.dispose();
  }

  void _onPlaybackChanged() {
    final playback = _attachedPlayback;
    if (!mounted || playback == null) return;
    _syncBufferingState(
      playback.engineState.isBuffering && !playback.isDemoPlayback,
    );
    final notice = playback.statusNotice;
    if (notice.isNotEmpty &&
        notice != _lastSeenNotice &&
        !playback.isDemoPlayback) {
      _lastSeenNotice = notice;
      _showToast(notice, icon: Icons.swap_horiz_rounded);
    }
  }

  void _syncBufferingState(bool isBuffering) {
    if (isBuffering) {
      if (!_showBufferingPill && (_bufferDelayTimer == null || !_bufferDelayTimer!.isActive)) {
        _bufferDelayTimer = Timer(const Duration(milliseconds: 350), () {
          if (!mounted) return;
          final pb = _attachedPlayback;
          if (pb != null && pb.engineState.isBuffering && !pb.isDemoPlayback) {
            setState(() => _showBufferingPill = true);
          }
        });
      }
    } else {
      _bufferDelayTimer?.cancel();
      if (_showBufferingPill && mounted) {
        setState(() => _showBufferingPill = false);
      }
    }
  }

  void _showToast(String message, {IconData icon = Icons.info_outline_rounded}) {
    if (!mounted) return;
    setState(() {
      _toastMessage = message;
      _toastIcon = icon;
    });
    _toastTimer?.cancel();
    _toastTimer = Timer(const Duration(milliseconds: 2800), () {
      if (!mounted) return;
      if (_toastMessage.isNotEmpty) {
        setState(() => _toastMessage = '');
      }
    });
  }

  void _adjustVolume(AppController app, IptvPlaybackController playback, double delta) {
    final next = (playback.engineState.volume + delta).clamp(0.0, 100.0);
    playback.setVolume(next);
    unawaited(app.saveDefaultVolume(next));
    setState(() => _volumeHudVisible = true);
    _volumeHudTimer?.cancel();
    _volumeHudTimer = Timer(const Duration(milliseconds: 1400), () {
      if (!mounted) return;
      setState(() => _volumeHudVisible = false);
    });
  }

  bool get _anyPlayerOverlayOpen =>
      _showChannelsDrawer || _showEpgDrawer || _showQualityOverlay;

  void _showOsdTemporarily() {
    if (!_osdVisible) {
      setState(() {
        _osdVisible = true;
        _zapBannerVisible = false;
      });
    }
    _scheduleOsdHide();
  }

  void _showZapBannerTemporarily() {
    setState(() {
      _osdVisible = false;
      _zapBannerVisible = true;
    });
    _zapBannerTimer?.cancel();
    _zapBannerTimer = Timer(const Duration(milliseconds: 3400), () {
      if (!mounted) return;
      if (_zapBannerVisible) {
        setState(() => _zapBannerVisible = false);
      }
    });
  }

  void _scheduleOsdHide() {
    _osdTimer?.cancel();
    _osdTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted) return;
      if (!_anyPlayerOverlayOpen && _osdVisible) {
        setState(() => _osdVisible = false);
      }
    });
  }

  void _toggleChannels() {
    setState(() {
      _showChannelsDrawer = !_showChannelsDrawer;
      if (_showChannelsDrawer) {
        _showQualityOverlay = false;
        _showEpgDrawer = false;
        _osdVisible = true;
      }
    });
    _scheduleOsdHide();
  }

  void _toggleEpgOrQuality(AppController app, {required bool isCompact}) {
    if (app.epgProgramCount <= 0) {
      _toggleQualitySwitcher(isCompact: isCompact);
      return;
    }
    setState(() {
      _showEpgDrawer = !_showEpgDrawer;
      if (_showEpgDrawer) {
        _showQualityOverlay = false;
        _showChannelsDrawer = false;
        _osdVisible = true;
      }
    });
    _scheduleOsdHide();
  }

  void _toggleQualitySwitcher({required bool isCompact}) {
    final app = context.read<AppController>();
    final ch = app.playback.currentChannel;
    if (ch == null || ch.sources.isEmpty) return;
    if (isCompact) {
      showQualitySwitcherSheet(context, app);
      return;
    }
    setState(() {
      _showQualityOverlay = !_showQualityOverlay;
      if (_showQualityOverlay) {
        _showChannelsDrawer = false;
        _showEpgDrawer = false;
      }
    });
  }

  void _toggleFavoriteCurrent(AppController app) {
    final ch = app.playback.currentChannel;
    if (ch == null) return;
    final willFav = !ch.isFavorite;
    app.toggleFavorite(ch);
    _showToast(
      willFav ? '已收藏 ${ch.name}' : '已取消收藏 ${ch.name}',
      icon: willFav ? Icons.star_rounded : Icons.star_outline_rounded,
    );
  }

  void _enterHub(_HubSection section) {
    setState(() {
      _showChannelsDrawer = false;
      _showEpgDrawer = false;
      _showQualityOverlay = false;
      _inHub = true;
      _hubSection = section;
    });
  }

  void _enterPlayer() {
    setState(() {
      _inHub = false;
      _osdVisible = true;
    });
    _scheduleOsdHide();
    _keyboardFocusNode.requestFocus();
  }

  Future<void> _playAndEnterPlayer(AppController app, Channel ch) async {
    await app.playChannel(ch);
    if (!mounted) return;
    _enterPlayer();
    _showZapBannerTemporarily();
  }

  Future<void> _toggleFullscreen() async {
    final next = !_isFullscreen;
    setState(() => _isFullscreen = next);
    await PlatformBridge.setFullscreen(next);
    _showOsdTemporarily();
  }

  void _openSubscriptions({required bool isWide}) {
    if (isWide && context.read<AppController>().allChannels.isNotEmpty) {
      _enterHub(_HubSection.subscriptions);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const SubscriptionsScreen()),
    );
  }

  void _openSettings({required bool isWide}) {
    if (isWide && context.read<AppController>().allChannels.isNotEmpty) {
      _enterHub(_HubSection.settings);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
    );
  }

  Future<void> _quickConnectIptvManager(AppController app) async {
    const baseUrl = 'http://192.168.2.1:5000';
    final sub = Subscription(
      name: 'IPTV Manager v2 局域网',
      url: '$baseUrl/playlist.m3u',
      epgUrl: '',
      regionId: 'beijing_unicom',
      relayConfig: const RelayConfig(
        relayType: RelayType.iptvManager,
        baseUrl: baseUrl,
        timezoneMode: CatchupTimezoneMode.utcPlus8,
      ),
      isActive: true,
    );
    try {
      await app.saveAndSyncSubscription(sub, activate: true, syncNow: true);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('未能直连 192.168.2.1:5000，已打开配置页供调整地址'),
        ),
      );
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const SubscriptionsScreen()),
      );
    }
  }

  void _handleDigit(AppController app, String digit) {
    setState(
      () => _zapDigits = '$_zapDigits$digit'.substring(
        _zapDigits.length >= 3 ? _zapDigits.length - 2 : 0,
      ),
    );
    _zapTimer?.cancel();
    _zapTimer = Timer(const Duration(milliseconds: 1000), () {
      if (!mounted) return;
      final number = int.tryParse(_zapDigits);
      setState(() => _zapDigits = '');
      if (number != null) {
        app.playChannelByNumber(number);
        _showZapBannerTemporarily();
      }
    });
  }

  KeyEventResult _onKeyEvent(
    KeyEvent event,
    AppController app,
    IptvPlaybackController playback,
  ) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    final focusedWidget = FocusManager.instance.primaryFocus?.context?.widget;
    if (focusedWidget is EditableText) {
      return KeyEventResult.ignored;
    }

    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.escape || key == LogicalKeyboardKey.goBack) {
      if (_inHub) {
        if (app.allChannels.isNotEmpty) {
          _enterPlayer();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      }
      if (_anyPlayerOverlayOpen) {
        setState(() {
          _showChannelsDrawer = false;
          _showEpgDrawer = false;
          _showQualityOverlay = false;
        });
        return KeyEventResult.handled;
      }
      if (_isFullscreen) {
        _toggleFullscreen();
        return KeyEventResult.handled;
      }
      if (app.allChannels.isNotEmpty) {
        _enterHub(_HubSection.channels);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (app.allChannels.isEmpty) return KeyEventResult.ignored;

    if (key == LogicalKeyboardKey.keyH) {
      if (_inHub) {
        _enterPlayer();
      } else {
        _enterHub(_HubSection.channels);
      }
      return KeyEventResult.handled;
    }

    if (_inHub) return KeyEventResult.ignored;

    // Numeric keys 0-9 for direct channel zapping
    final label = key.keyLabel;
    if (label.length == 1 && RegExp(r'^[0-9]$').hasMatch(label)) {
      _handleDigit(app, label);
      return KeyEventResult.handled;
    }

    final overlayOpen = _anyPlayerOverlayOpen;

    if (!overlayOpen) {
      if (key == LogicalKeyboardKey.arrowUp ||
          key == LogicalKeyboardKey.channelUp) {
        app.playRelativeChannel(-1);
        _showZapBannerTemporarily();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowDown ||
          key == LogicalKeyboardKey.channelDown) {
        app.playRelativeChannel(1);
        _showZapBannerTemporarily();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowLeft ||
          key == LogicalKeyboardKey.select) {
        _toggleChannels();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowRight) {
        _toggleEpgOrQuality(app, isCompact: false);
        return KeyEventResult.handled;
      }
    }

    if (key == LogicalKeyboardKey.backspace || key == LogicalKeyboardKey.keyP) {
      app.switchToPreviousChannel().then((ok) {
        if (ok && mounted) _showZapBannerTemporarily();
      });
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyF) {
      _toggleFavoriteCurrent(app);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyL) {
      _toggleChannels();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyE) {
      _toggleEpgOrQuality(app, isCompact: false);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyQ) {
      _toggleQualitySwitcher(isCompact: false);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyI) {
      playback.toggleDiagnostics();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.equal ||
        key == LogicalKeyboardKey.add ||
        key == LogicalKeyboardKey.numpadAdd) {
      _adjustVolume(app, playback, 5);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.minus ||
        key == LogicalKeyboardKey.numpadSubtract) {
      _adjustVolume(app, playback, -5);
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
      setState(() => _volumeHudVisible = true);
      _volumeHudTimer?.cancel();
      _volumeHudTimer = Timer(const Duration(milliseconds: 1400), () {
        if (!mounted) return;
        setState(() => _volumeHudVisible = false);
      });
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.space && !overlayOpen) {
      playback.togglePlayPause();
      _showOsdTemporarily();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.f11 ||
        (key == LogicalKeyboardKey.enter && !overlayOpen)) {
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
    final ch = playback.currentChannel;

    return Listener(
      onPointerSignal: (event) {
        if (isCompact ||
            !app.settings.mouseWheelVolume ||
            _anyPlayerOverlayOpen ||
            event is! PointerScrollEvent) {
          return;
        }
        final delta = event.scrollDelta.dy < 0 ? 5.0 : -5.0;
        _adjustVolume(app, playback, delta);
      },
      child: MouseRegion(
        onHover: (_) {
          if (!isCompact) _showOsdTemporarily();
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                setState(() {
                  _osdVisible = !_osdVisible;
                  _zapBannerVisible = false;
                });
                if (_osdVisible) _scheduleOsdHide();
              },
              onDoubleTap: isCompact ? null : _toggleFullscreen,
              child: playback.isDemoPlayback
                  ? _DemoVideoPlaceholder(
                      channelName: ch?.name ?? '',
                      channelNumber: ch?.channelNumber ?? 0,
                      resolvedUrl: playback.activeResolvedUrl,
                      sourceLabel: playback.activeSource?.displayTag ?? '',
                    )
                  : playback.buildVideoView(),
            ),

            // Delayed anti-flicker buffering pill (only after 350ms)
            if (_showBufferingPill &&
                playback.engineState.errorMessage.isEmpty &&
                !playback.isDemoPlayback)
              Positioned(
                bottom: isCompact ? 18 : 74,
                left: 0,
                right: 0,
                child: Center(
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.overlayBackdrop,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: AppTheme.borderStrong),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppTheme.accent,
                            ),
                          ),
                          const SizedBox(width: 9),
                          Text(
                            ch != null
                                ? '正在连接 ${ch.name}${playback.activeSource != null ? " · ${playback.activeSource!.displayTag}" : ""}...'
                                : '正在连接直播流...',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

            if (playback.engineState.errorMessage.isNotEmpty &&
                !playback.isDemoPlayback)
              Center(
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 440),
                  margin: const EdgeInsets.all(20),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 18,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.overlayBackdrop,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: AppTheme.liveRed.withValues(alpha: 0.7),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        color: AppTheme.liveRed,
                        size: 32,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        friendlyPlaybackError(
                          playback.engineState.errorMessage,
                        ),
                        style: const TextStyle(
                          color: AppTheme.textPrimary,
                          fontSize: 13.5,
                          height: 1.45,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: [
                          if (ch != null && ch.sources.length > 1)
                            FilledButton.tonal(
                              onPressed: playback.failoverToNextSource,
                              child: const Text('切换备用画质/线路'),
                            ),
                          FilledButton(
                            onPressed: () {
                              if (ch != null && activeSub != null) {
                                app.playChannel(ch);
                              }
                            },
                            child: const Text('重试'),
                          ),
                          if (!isCompact)
                            OutlinedButton(
                              onPressed: () => _enterHub(_HubSection.channels),
                              child: const Text('返回频道墙'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),

            PlayerOsdOverlay(
              appController: app,
              playback: playback,
              visible: _osdVisible,
              zapBannerVisible: _zapBannerVisible,
              isFullscreen: _isFullscreen,
              isCompact: isCompact,
              onToggleChannels: _toggleChannels,
              onOpenQualitySwitcher: () =>
                  _toggleQualitySwitcher(isCompact: isCompact),
              onToggleFavorite:
                  ch == null ? null : () => _toggleFavoriteCurrent(app),
              onOpenHub: isCompact ? null : () => _enterHub(_HubSection.channels),
              onOpenSubscriptions: () => _openSubscriptions(isWide: !isCompact),
              onOpenSettings: () => _openSettings(isWide: !isCompact),
              onToggleFullscreen: _toggleFullscreen,
            ),

            // Top-center toast banner (favorite, auto-failover, etc.)
            if (_toastMessage.isNotEmpty)
              Positioned(
                top: isCompact ? 12 : 68,
                left: 0,
                right: 0,
                child: Center(
                  child: LiveToastBanner(
                    message: _toastMessage,
                    icon: _toastIcon,
                  ),
                ),
              ),

            // Right-edge compact volume HUD
            if (!isCompact)
              Positioned(
                right: 24,
                bottom: 84,
                child: VolumeHudOverlay(
                  volume: playback.engineState.volume,
                  visible: _volumeHudVisible,
                ),
              ),

            Positioned(
              top: isCompact ? 42 : 76,
              left: isCompact ? 14 : 26,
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
                  onConfigureEpg: () => _enterHub(_HubSection.subscriptions),
                ),
              ),

            if (!isCompact && _showQualityOverlay)
              Positioned.fill(
                child: QualitySwitcherOverlay(
                  controller: app,
                  onClose: () => setState(() => _showQualityOverlay = false),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildWideHub(AppController app, double totalWidth) {
    final extendedRail = totalWidth >= 1040;
    final probe = app.activeServerStatus;
    final activeSub = app.activeSubscription;
    final serverOnline = activeSub == null
        ? false
        : (activeSub.isDemo ? true : (probe?.reachable ?? true));
    final serverWarn = activeSub != null &&
        (activeSub.isDemo ||
            (probe != null && probe.reachable && !probe.isReady));

    final sectionView = switch (_hubSection) {
      _HubSection.channels => ChannelsHubView(
          controller: app,
          onPlayAndEnterPlayer: (ch) => _playAndEnterPlayer(app, ch),
          onOpenQualitySwitcher: () => _toggleQualitySwitcher(isCompact: false),
          onOpenSubscriptions: () =>
              setState(() => _hubSection = _HubSection.subscriptions),
        ),
      _HubSection.subscriptions => const SubscriptionsScreen(embedded: true),
      _HubSection.settings => const SettingsScreen(embedded: true),
    };

    return Row(
      children: [
        // Streamlined 4-item Obsidian Cinema Navigation Rail
        Container(
          width: extendedRail ? 204 : 74,
          decoration: const BoxDecoration(
            color: AppTheme.surface,
            border: Border(right: BorderSide(color: AppTheme.border)),
          ),
          child: SafeArea(
            child: Column(
              crossAxisAlignment: extendedRail
                  ? CrossAxisAlignment.stretch
                  : CrossAxisAlignment.center,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    extendedRail ? 18 : 10,
                    20,
                    extendedRail ? 16 : 10,
                    18,
                  ),
                  child: Row(
                    mainAxisAlignment: extendedRail
                        ? MainAxisAlignment.start
                        : MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: AppTheme.accentSoft,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: AppTheme.accent.withValues(alpha: 0.45),
                          ),
                        ),
                        child: const Icon(
                          Icons.live_tv_rounded,
                          size: 19,
                          color: AppTheme.accent,
                        ),
                      ),
                      if (extendedRail) ...[
                        const SizedBox(width: 10),
                        const Text(
                          'LanTV',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.3,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: extendedRail ? 10 : 8,
                  ),
                  child: _RailItem(
                    icon: Icons.play_circle_filled_rounded,
                    label: '正在播放',
                    extended: extendedRail,
                    selected: false,
                    accentDot: true,
                    onTap: _enterPlayer,
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Divider(),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: extendedRail ? 10 : 8,
                  ),
                  child: Column(
                    children: [
                      _RailItem(
                        icon: Icons.grid_view_rounded,
                        label: '频道墙',
                        extended: extendedRail,
                        selected: _hubSection == _HubSection.channels,
                        onTap: () =>
                            setState(() => _hubSection = _HubSection.channels),
                      ),
                      const SizedBox(height: 4),
                      _RailItem(
                        icon: Icons.router_outlined,
                        label: '订阅与网关',
                        extended: extendedRail,
                        selected: _hubSection == _HubSection.subscriptions,
                        onTap: () => setState(
                          () => _hubSection = _HubSection.subscriptions,
                        ),
                      ),
                      const SizedBox(height: 4),
                      _RailItem(
                        icon: Icons.settings_outlined,
                        label: '系统设置',
                        extended: extendedRail,
                        selected: _hubSection == _HubSection.settings,
                        onTap: () =>
                            setState(() => _hubSection = _HubSection.settings),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                if (extendedRail)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 18),
                    child: ServerStatusPill(
                      label: activeSub?.isDemo == true
                          ? '演示模式'
                          : serverOnline
                              ? (serverWarn ? '未就绪' : '网关在线')
                              : '离线',
                      isOnline: serverOnline,
                      isWarning: serverWarn,
                      onTap: () => setState(
                        () => _hubSection = _HubSection.subscriptions,
                      ),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(bottom: 18),
                    child: Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: !serverOnline
                            ? AppTheme.liveRed
                            : serverWarn
                                ? AppTheme.warnAmber
                                : AppTheme.onlineGreen,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Expanded(
          child: Stack(
            children: [
              sectionView,
              if (_showQualityOverlay)
                Positioned.fill(
                  child: QualitySwitcherOverlay(
                    controller: app,
                    onClose: () => setState(() => _showQualityOverlay = false),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCompactPhone(
    AppController app,
    IptvPlaybackController playback,
  ) {
    final ch = playback.currentChannel;
    Widget body;

    switch (_compactTab) {
      case 1:
        body = ChannelDrawer(
          controller: app,
          isEmbedded: true,
          onChannelSelected: (_) => setState(() => _compactTab = 0),
        );
      case 2:
        body = _CompactManageTab(
          app: app,
          onOpenSubscriptions: () => _openSubscriptions(isWide: false),
          onOpenSettings: () => _openSettings(isWide: false),
        );
      default:
        body = Column(
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: _buildVideoStage(app, playback, isCompact: true),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  if (ch != null) ...[
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppTheme.surfaceElevated,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppTheme.borderSubtle),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              ChannelLogo(
                                name: ch.name,
                                logoUrl: ch.logoUrl,
                                width: 46,
                                height: 32,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${ch.channelNumber}. ${ch.name}',
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: AppTheme.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        Text(
                                          app.currentProgramFor(ch)?.title ??
                                              ch.groupTitle,
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: AppTheme.textSecondary,
                                          ),
                                        ),
                                        StreamTelemetryPill(
                                          diagnostics:
                                              playback.engineState.diagnostics,
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                icon: Icon(
                                  ch.isFavorite
                                      ? Icons.star_rounded
                                      : Icons.star_outline_rounded,
                                  color: ch.isFavorite
                                      ? Colors.amber
                                      : AppTheme.textMuted,
                                ),
                                onPressed: () => _toggleFavoriteCurrent(app),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: () => app.playRelativeChannel(-1),
                                  icon: const Icon(
                                    Icons.skip_previous_rounded,
                                    size: 18,
                                  ),
                                  label: const Text('上一台'),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: () => app.playRelativeChannel(1),
                                  icon: const Icon(
                                    Icons.skip_next_rounded,
                                    size: 18,
                                  ),
                                  label: const Text('下一台'),
                                ),
                              ),
                            ],
                          ),
                          if (ch.sources.length > 1) ...[
                            const SizedBox(height: 12),
                            const Text(
                              '画质与线路',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.textMuted,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (var i = 0; i < ch.sources.length; i++)
                                  ChoiceChip(
                                    label: Text(ch.sources[i].displayTag),
                                    selected: i == playback.activeSourceIndex,
                                    onSelected: (_) => app.switchSourceLine(i),
                                    visualDensity: VisualDensity.compact,
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  if (app.recentChannels.isNotEmpty) ...[
                    const Text(
                      '最近观看',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final item in app.recentChannels.take(6))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: FocusableCard(
                          isSelected: item.id == ch?.id,
                          backgroundColor: AppTheme.surfaceElevated,
                          borderColor: AppTheme.borderSubtle,
                          enableScale: false,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          onPressed: () => app.playChannel(item),
                          child: Row(
                            children: [
                              ChannelLogo(
                                name: item.name,
                                logoUrl: item.logoUrl,
                                width: 38,
                                height: 26,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  item.name,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: AppTheme.textPrimary,
                                  ),
                                ),
                              ),
                              if (item.bestQualityBadge.isNotEmpty)
                                QualityBadge(
                                  label: item.bestQualityBadge,
                                  compact: true,
                                ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ],
        );
    }

    return Column(
      children: [
        Expanded(child: body),
        Container(
          decoration: const BoxDecoration(
            color: AppTheme.surface,
            border: Border(top: BorderSide(color: AppTheme.border)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  _BottomNavItem(
                    icon: Icons.live_tv_rounded,
                    label: '直播',
                    selected: _compactTab == 0,
                    onTap: () => setState(() => _compactTab = 0),
                  ),
                  _BottomNavItem(
                    icon: Icons.list_rounded,
                    label: '频道',
                    selected: _compactTab == 1,
                    onTap: () => setState(() => _compactTab = 1),
                  ),
                  _BottomNavItem(
                    icon: Icons.dashboard_customize_outlined,
                    label: '更多',
                    selected: _compactTab == 2,
                    onTap: () => setState(() => _compactTab = 2),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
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
            final isWide = constraints.maxWidth >= 760 || app.isTvMode;

            if (app.allChannels.isEmpty) {
              return _EmptyWelcomeStage(
                isSyncing: app.isSyncing,
                syncStatus: app.syncStatus,
                onQuickConnectV2: () => _quickConnectIptvManager(app),
                onOpenSetup: () => _openSubscriptions(isWide: isWide),
                onLoadDemo: app.loadDemoBeijingUnicom,
              );
            }

            if (isWide) {
              return _inHub
                  ? _buildWideHub(app, constraints.maxWidth)
                  : _buildVideoStage(app, playback, isCompact: false);
            }

            return _buildCompactPhone(app, playback);
          },
        ),
      ),
    );
  }
}

class _RailItem extends StatelessWidget {
  const _RailItem({
    required this.icon,
    required this.label,
    required this.extended,
    required this.selected,
    this.accentDot = false,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool extended;
  final bool selected;
  final bool accentDot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected
        ? AppTheme.accent
        : accentDot
            ? AppTheme.textPrimary
            : AppTheme.textSecondary;

    return FocusableCard(
      isSelected: selected,
      enableScale: false,
      borderRadius: 11,
      padding: EdgeInsets.symmetric(
        horizontal: extended ? 12 : 10,
        vertical: 10,
      ),
      onPressed: onTap,
      child: Row(
        mainAxisAlignment:
            extended ? MainAxisAlignment.start : MainAxisAlignment.center,
        children: [
          Icon(
            icon,
            size: 20,
            color: accentDot ? AppTheme.liveRed : fg,
          ),
          if (extended) ...[
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: selected || accentDot
                      ? FontWeight.w700
                      : FontWeight.w500,
                  color: fg,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _BottomNavItem extends StatelessWidget {
  const _BottomNavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppTheme.accent : AppTheme.textMuted;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 21, color: color),
              const SizedBox(height: 2),
              Text(
                label,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyWelcomeStage extends StatelessWidget {
  const _EmptyWelcomeStage({
    required this.isSyncing,
    required this.syncStatus,
    required this.onQuickConnectV2,
    required this.onOpenSetup,
    required this.onLoadDemo,
  });

  final bool isSyncing;
  final String syncStatus;
  final VoidCallback onQuickConnectV2;
  final VoidCallback onOpenSetup;
  final VoidCallback onLoadDemo;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0, -0.3),
          radius: 1.15,
          colors: [Color(0xFF132238), AppTheme.bg],
        ),
      ),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: AppTheme.accentSoft,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: AppTheme.accent.withValues(alpha: 0.5),
                      width: 1.4,
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: AppTheme.accentGlow,
                        blurRadius: 24,
                        spreadRadius: -4,
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.live_tv_rounded,
                    size: 38,
                    color: AppTheme.accent,
                  ),
                ),
                const SizedBox(height: 20),
                const Text(
                  'LanTV · 纯高清局域网直播',
                  style: TextStyle(
                    fontSize: 25,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                    color: AppTheme.textPrimary,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 10),
                const Text(
                  '原生支持 IPTV Manager (v2 局域网 / v1 聚合) · rtp2httpd · udpxy\n自动合并同台 4K HDR / 1080P 多画质，低延迟极速换台与断流自动切备线',
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.6,
                    color: AppTheme.textSecondary,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 30),
                if (isSyncing) ...[
                  const CircularProgressIndicator(color: AppTheme.accent),
                  const SizedBox(height: 14),
                  Text(
                    syncStatus,
                    style: const TextStyle(color: AppTheme.textSecondary),
                  ),
                ] else ...[
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    alignment: WrapAlignment.center,
                    children: [
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 22,
                            vertical: 15,
                          ),
                        ),
                        onPressed: onQuickConnectV2,
                        icon: const Icon(Icons.lan_rounded),
                        label: const Text('连接 IPTV Manager (192.168.2.1)'),
                      ),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 15,
                          ),
                        ),
                        onPressed: onOpenSetup,
                        icon: const Icon(Icons.tune_rounded),
                        label: const Text('自定义订阅 / 模板'),
                      ),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 15,
                          ),
                          side: BorderSide(
                            color: AppTheme.catchupGreen.withValues(alpha: 0.5),
                          ),
                          foregroundColor: AppTheme.catchupGreen,
                        ),
                        onPressed: onLoadDemo,
                        icon: const Icon(Icons.play_circle_outline_rounded),
                        label: const Text('载入北京联通演示源'),
                      ),
                    ],
                  ),
                ],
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
          radius: 1.1,
          colors: [Color(0xFF142236), AppTheme.bg],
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
                constraints: const BoxConstraints(maxWidth: 680),
                child: Container(
                  padding: EdgeInsets.all(isCompact ? 14 : 22),
                  decoration: BoxDecoration(
                    color: AppTheme.overlayBackdrop,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppTheme.accent, width: 1.2),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.live_tv_rounded,
                            color: AppTheme.accent,
                            size: 18,
                          ),
                          SizedBox(width: 8),
                          Text(
                            '离线演示 · 纯直播模式',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: AppTheme.accent,
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: isCompact ? 6 : 10),
                      Text(
                        '$channelNumber. $channelName',
                        style: TextStyle(
                          fontSize: isCompact ? 16 : 19,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.textPrimary,
                        ),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (sourceLabel.isNotEmpty) ...[
                        SizedBox(height: isCompact ? 6 : 8),
                        QualityBadge(label: sourceLabel),
                      ],
                      SizedBox(height: isCompact ? 8 : 12),
                      Container(
                        width: double.infinity,
                        padding: EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: isCompact ? 6 : 10,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: SelectableText(
                          resolvedUrl,
                          maxLines: isCompact ? 2 : null,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11,
                            color: AppTheme.accent,
                          ),
                        ),
                      ),
                      if (!isCompact) ...[
                        const SizedBox(height: 8),
                        const Text(
                          'L 双栏频道 · Q 切换画质 · Backspace 上一台 · F 收藏 · H 频道墙大厅',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: AppTheme.textMuted,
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
    return ColoredBox(
      color: AppTheme.bg,
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          const Padding(
            padding: EdgeInsets.only(left: 4, bottom: 10),
            child: Text(
              '更多与管理',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppTheme.textPrimary,
              ),
            ),
          ),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(
                    Icons.router_outlined,
                    color: AppTheme.accent,
                  ),
                  title: const Text('订阅源与网关管理'),
                  subtitle: Text(app.activeSubscription?.name ?? '未配置订阅'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: onOpenSubscriptions,
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(
                    Icons.refresh_rounded,
                    color: AppTheme.catchupGreen,
                  ),
                  title: const Text('刷新当前订阅'),
                  subtitle: Text('当前已载入 ${app.allChannels.length} 个频道'),
                  onTap: app.activeSubscription == null
                      ? null
                      : app.syncActiveSubscription,
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.settings_outlined),
                  title: const Text('直播与解码设置'),
                  subtitle: Text(
                    '${app.settings.mergeQualityVariants ? "合并画质" : "平铺频道"} · ${app.settings.autoFailover ? "自动切备线" : "手动切线"}',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: onOpenSettings,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
