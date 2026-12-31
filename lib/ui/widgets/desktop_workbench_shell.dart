import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/app_settings.dart';
import '../../core/models/channel.dart';
import '../../core/platform/platform_bridge.dart';
import '../state/app_controller.dart';
import '../theme/app_motion.dart';
import '../theme/app_theme.dart';
import 'app_brand_logo.dart';
import 'channel_logo.dart';
import 'command_palette_dialog.dart';
import 'epg_catchup_drawer.dart';
import 'frosted_surface.dart';
import 'player_osd_overlay.dart';
import 'quality_badge.dart';
import 'quality_switcher_sheet.dart';

/// Windows / wide-desktop IPTV workbench inspired by IPTVnator, open-tv,
/// and Simple Live:
/// - 44px minimal header bar with `Ctrl+K` Command Palette trigger
/// - Pure video viewport + 54px docked control bar (never obscures video)
/// - Collapsible 288px Material 3 tonal channel sidebar with inline quality switching
/// - Fullscreen borderless mode with floating bottom pill controls
class DesktopWorkbenchShell extends StatefulWidget {
  const DesktopWorkbenchShell({
    super.key,
    required this.app,
    required this.videoView,
    required this.showBufferingPill,
    required this.onOpenSubscriptions,
    required this.onOpenSettings,
  });

  final AppController app;
  final Widget videoView;
  final bool showBufferingPill;
  final VoidCallback onOpenSubscriptions;
  final VoidCallback onOpenSettings;

  @override
  State<DesktopWorkbenchShell> createState() => _DesktopWorkbenchShellState();
}

class _DesktopWorkbenchShellState extends State<DesktopWorkbenchShell> {
  final FocusNode _focusNode = FocusNode();
  final ScrollController _sidebarChannelScrollCtrl = ScrollController();
  final ScrollController _fullscreenChannelScrollCtrl = ScrollController();
  final GlobalKey _activeSidebarItemKey = GlobalKey();

  static const double _fullscreenChannelItemExtent = 58.0;

  bool _sidebarOpen = true;
  bool _sidebarShowEpg = false;
  bool _isFullscreen = false;
  bool _alwaysOnTop = false;
  bool _showPalette = false;
  bool _showQualityOverlay = false;
  bool _fullscreenHudVisible = false;
  bool _fullscreenDrawerOpen = false;
  bool _fullscreenEpgOpen = false;
  bool _volumeHudVisible = false;
  double _lastNonZeroVolume = 80;
  String _toastMessage = '';
  IconData _toastIcon = Icons.info_outline_rounded;
  String _zapDigits = '';
  String _lastShownStatusNotice = '';

  Timer? _toastTimer;
  Timer? _volumeHudTimer;
  Timer? _fullscreenHudTimer;
  Timer? _zapTimer;

  @override
  void initState() {
    super.initState();
    widget.app.playback.addListener(_onPlaybackNoticeCheck);
    _lastShownStatusNotice = widget.app.playback.statusNotice;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _focusNode.requestFocus();
        _scrollSidebarToActive();
      }
    });
  }

  @override
  void didUpdateWidget(covariant DesktopWorkbenchShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.app.playback != widget.app.playback) {
      oldWidget.app.playback.removeListener(_onPlaybackNoticeCheck);
      widget.app.playback.addListener(_onPlaybackNoticeCheck);
      _lastShownStatusNotice = widget.app.playback.statusNotice;
    }
  }

  void _onPlaybackNoticeCheck() {
    final notice = widget.app.playback.statusNotice;
    if (notice == _lastShownStatusNotice) return;
    _lastShownStatusNotice = notice;
    if (!mounted || notice.isEmpty || widget.app.playback.isDemoPlayback) {
      return;
    }
    _showToast(notice, icon: Icons.swap_horiz_rounded);
  }

  @override
  void dispose() {
    widget.app.playback.removeListener(_onPlaybackNoticeCheck);
    _toastTimer?.cancel();
    _volumeHudTimer?.cancel();
    _fullscreenHudTimer?.cancel();
    _zapTimer?.cancel();
    _sidebarChannelScrollCtrl.dispose();
    _fullscreenChannelScrollCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _showToast(String message, {IconData icon = Icons.info_outline_rounded}) {
    setState(() {
      _toastMessage = message;
      _toastIcon = icon;
    });
    _toastTimer?.cancel();
    _toastTimer = Timer(const Duration(milliseconds: 2200), () {
      if (mounted) setState(() => _toastMessage = '');
    });
  }

  void _adjustVolume(double delta) {
    final playback = widget.app.playback;
    final current = playback.engineState.volume;
    final next = (current + delta).clamp(0.0, 100.0);
    if (next > 0.5) _lastNonZeroVolume = next;
    playback.setVolume(next);
    unawaited(widget.app.saveDefaultVolume(next));
    setState(() => _volumeHudVisible = true);
    _volumeHudTimer?.cancel();
    _volumeHudTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _volumeHudVisible = false);
    });
  }

  void _toggleMute() {
    final playback = widget.app.playback;
    final current = playback.engineState.volume;
    if (current > 0.5) {
      _lastNonZeroVolume = current;
      playback.setVolume(0);
    } else {
      playback.setVolume(_lastNonZeroVolume > 0 ? _lastNonZeroVolume : 80);
    }
    setState(() => _volumeHudVisible = true);
    _volumeHudTimer?.cancel();
    _volumeHudTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _volumeHudVisible = false);
    });
  }

  void _toggleFullscreen() {
    final next = !_isFullscreen;
    setState(() {
      _isFullscreen = next;
      _fullscreenDrawerOpen = false;
      _fullscreenEpgOpen = false;
      if (next) _showFullscreenHudTemporarily();
    });
    unawaited(PlatformBridge.setFullscreen(next));
    if (!next && _sidebarOpen && !_sidebarShowEpg) {
      _scrollSidebarToActive();
    }
  }

  void _toggleSidebar() {
    final next = !_sidebarOpen;
    setState(() => _sidebarOpen = next);
    if (next && !_sidebarShowEpg) _scrollSidebarToActive();
  }

  void _openFullscreenDrawer() {
    final ch = widget.app.playback.currentChannel;
    if (ch != null) {
      widget.app.ensureChannelVisibleInFilter(ch);
    }
    _fullscreenHudTimer?.cancel();
    setState(() {
      _showQualityOverlay = false;
      _fullscreenEpgOpen = false;
      _fullscreenDrawerOpen = true;
      _fullscreenHudVisible = true;
    });
    _scrollFullscreenDrawerToActive();
  }

  void _toggleEpgPanel() {
    final ch = widget.app.playback.currentChannel;
    if (ch != null) {
      unawaited(widget.app.selectGuideChannel(ch));
    }
    if (_isFullscreen) {
      if (_fullscreenEpgOpen) {
        setState(() => _fullscreenEpgOpen = false);
        _showFullscreenHudTemporarily();
      } else {
        _fullscreenHudTimer?.cancel();
        setState(() {
          _showQualityOverlay = false;
          _fullscreenDrawerOpen = false;
          _fullscreenEpgOpen = true;
          _fullscreenHudVisible = true;
        });
      }
      return;
    }
    if (_sidebarOpen && _sidebarShowEpg) {
      setState(() => _sidebarShowEpg = false);
      _scrollSidebarToActive();
    } else {
      setState(() {
        _sidebarOpen = true;
        _sidebarShowEpg = true;
      });
    }
  }

  void _toggleFullscreenDrawer() {
    if (_fullscreenDrawerOpen) {
      setState(() => _fullscreenDrawerOpen = false);
      _showFullscreenHudTemporarily();
    } else {
      _openFullscreenDrawer();
    }
  }

  void _scrollFullscreenDrawerToActive() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_fullscreenDrawerOpen ||
          !_fullscreenChannelScrollCtrl.hasClients) {
        return;
      }
      final ch = widget.app.playback.currentChannel;
      if (ch == null) return;
      final idx =
          widget.app.filteredChannels.indexWhere((item) => item.id == ch.id);
      if (idx < 0) return;
      final pos = _fullscreenChannelScrollCtrl.position;
      final target = (idx * _fullscreenChannelItemExtent -
              pos.viewportDimension * 0.35)
          .clamp(0.0, pos.maxScrollExtent);
      _fullscreenChannelScrollCtrl.jumpTo(target);
    });
  }

  void _scrollSidebarToActive() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _isFullscreen ||
          !_sidebarOpen ||
          !_sidebarChannelScrollCtrl.hasClients) {
        return;
      }
      final ch = widget.app.playback.currentChannel;
      if (ch == null) return;
      final idx =
          widget.app.filteredChannels.indexWhere((item) => item.id == ch.id);
      if (idx < 0) return;
      final pos = _sidebarChannelScrollCtrl.position;
      final estTarget = (idx * 62.0 - pos.viewportDimension * 0.35)
          .clamp(0.0, pos.maxScrollExtent);
      _sidebarChannelScrollCtrl.jumpTo(estTarget);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _activeSidebarItemKey.currentContext;
        if (mounted && !_isFullscreen && _sidebarOpen && ctx != null) {
          Scrollable.ensureVisible(
            ctx,
            alignment: 0.35,
            duration: Duration.zero,
          );
        }
      });
    });
  }

  void _openQualityPicker() {
    final ch = widget.app.playback.currentChannel;
    if (ch == null || ch.sources.isEmpty) return;
    if (ch.sources.length <= 1) {
      _showToast('当前频道仅有一路直播源', icon: Icons.high_quality_rounded);
      return;
    }
    _fullscreenHudTimer?.cancel();
    setState(() {
      _fullscreenDrawerOpen = false;
      _fullscreenEpgOpen = false;
      _showQualityOverlay = true;
    });
  }

  void _showFullscreenHudTemporarily() {
    if (!_isFullscreen) return;
    setState(() => _fullscreenHudVisible = true);
    _fullscreenHudTimer?.cancel();
    if (_fullscreenDrawerOpen || _fullscreenEpgOpen || _showQualityOverlay) return;
    _fullscreenHudTimer = Timer(const Duration(milliseconds: 3000), () {
      if (mounted &&
          !_fullscreenDrawerOpen &&
          !_fullscreenEpgOpen &&
          !_showQualityOverlay) {
        setState(() => _fullscreenHudVisible = false);
      }
    });
  }

  void _toggleAlwaysOnTop() {
    final next = !_alwaysOnTop;
    setState(() => _alwaysOnTop = next);
    unawaited(PlatformBridge.setAlwaysOnTop(next));
    _showToast(next ? '已开启窗口置顶' : '已取消窗口置顶', icon: Icons.push_pin_rounded);
  }

  void _toggleThemeMode() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final next = isDark ? AppThemeModePref.light : AppThemeModePref.dark;
    unawaited(
      widget.app.updateSettings(
        widget.app.settings.copyWith(themeModePref: next),
      ),
    );
  }

  void _handleDigit(String digit) {
    final next = (_zapDigits + digit).length > 4 ? digit : _zapDigits + digit;
    setState(() => _zapDigits = next);
    _zapTimer?.cancel();
    _zapTimer = Timer(const Duration(milliseconds: 1400), () {
      final numVal = int.tryParse(_zapDigits);
      if (mounted) setState(() => _zapDigits = '');
      if (numVal != null) {
        widget.app.playChannelByNumber(numVal);
      }
    });
  }

  Future<void> _selectChannel(Channel ch) async {
    await widget.app.playChannel(ch);
    final src = widget.app.playback.activeSource;
    final tag = src?.displayTag ?? '';
    _showToast(
      '${ch.channelNumber.toString().padLeft(2, '0')} ${ch.name}${tag.isNotEmpty ? ' · $tag' : ''}',
      icon: Icons.live_tv_rounded,
    );
  }

  KeyEventResult _handleKeyEvent(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }

    final key = event.logicalKey;
    final isCtrlOrMeta = HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;

    // Ctrl+K / Cmd+K opens global command palette even when not focused inside text field.
    if (isCtrlOrMeta && key == LogicalKeyboardKey.keyK) {
      setState(() {
        _showPalette = !_showPalette;
        _showQualityOverlay = false;
      });
      return KeyEventResult.handled;
    }

    // Do not hijack keys while palette or text input is focused.
    if (_showPalette) {
      if (key == LogicalKeyboardKey.escape) {
        setState(() => _showPalette = false);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    final primaryFocus = FocusManager.instance.primaryFocus;
    if (primaryFocus?.context?.widget is EditableText) {
      return KeyEventResult.ignored;
    }

    if (key == LogicalKeyboardKey.slash) {
      setState(() {
        _showPalette = true;
        _showQualityOverlay = false;
      });
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.escape) {
      if (_showQualityOverlay) {
        setState(() => _showQualityOverlay = false);
        return KeyEventResult.handled;
      }
      if (_fullscreenEpgOpen) {
        setState(() => _fullscreenEpgOpen = false);
        return KeyEventResult.handled;
      }
      if (_fullscreenDrawerOpen) {
        setState(() => _fullscreenDrawerOpen = false);
        return KeyEventResult.handled;
      }
      if (_isFullscreen) {
        _toggleFullscreen();
        return KeyEventResult.handled;
      }
      if (!_sidebarOpen) {
        _toggleSidebar();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (key == LogicalKeyboardKey.keyL) {
      if (_isFullscreen) {
        _toggleFullscreenDrawer();
      } else {
        _toggleSidebar();
      }
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.keyQ) {
      setState(() => _showQualityOverlay = !_showQualityOverlay);
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.keyE) {
      _toggleEpgPanel();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.keyF) {
      final ch = widget.app.playback.currentChannel;
      if (ch != null) {
        final willFav = !ch.isFavorite;
        widget.app.toggleFavorite(ch);
        _showToast(
          willFav ? '已收藏 ${ch.name}' : '已取消收藏 ${ch.name}',
          icon: willFav ? Icons.star_rounded : Icons.star_outline_rounded,
        );
      }
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.backspace || key == LogicalKeyboardKey.keyP) {
      unawaited(widget.app.switchToPreviousChannel());
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.arrowUp) {
      unawaited(widget.app.playRelativeChannel(-1));
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.arrowDown) {
      unawaited(widget.app.playRelativeChannel(1));
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.space) {
      widget.app.playback.togglePlayPause();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.f11 ||
        key == LogicalKeyboardKey.numpadEnter) {
      _toggleFullscreen();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.keyM) {
      _toggleMute();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.equal ||
        key == LogicalKeyboardKey.add ||
        key == LogicalKeyboardKey.numpadAdd) {
      _adjustVolume(5);
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.minus ||
        key == LogicalKeyboardKey.numpadSubtract) {
      _adjustVolume(-5);
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.keyI) {
      widget.app.playback.toggleDiagnostics();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.keyA) {
      widget.app.playback.cycleAspectRatio();
      _showToast(
        '画面比例：${widget.app.playback.aspectRatioMode.displayName}',
        icon: Icons.aspect_ratio_rounded,
      );
      return KeyEventResult.handled;
    }

    final digit = _digitFromKey(key);
    if (digit != null) {
      _handleDigit(digit);
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  String? _digitFromKey(LogicalKeyboardKey key) {
    final map = <LogicalKeyboardKey, String>{
      LogicalKeyboardKey.digit0: '0',
      LogicalKeyboardKey.digit1: '1',
      LogicalKeyboardKey.digit2: '2',
      LogicalKeyboardKey.digit3: '3',
      LogicalKeyboardKey.digit4: '4',
      LogicalKeyboardKey.digit5: '5',
      LogicalKeyboardKey.digit6: '6',
      LogicalKeyboardKey.digit7: '7',
      LogicalKeyboardKey.digit8: '8',
      LogicalKeyboardKey.digit9: '9',
      LogicalKeyboardKey.numpad0: '0',
      LogicalKeyboardKey.numpad1: '1',
      LogicalKeyboardKey.numpad2: '2',
      LogicalKeyboardKey.numpad3: '3',
      LogicalKeyboardKey.numpad4: '4',
      LogicalKeyboardKey.numpad5: '5',
      LogicalKeyboardKey.numpad6: '6',
      LogicalKeyboardKey.numpad7: '7',
      LogicalKeyboardKey.numpad8: '8',
      LogicalKeyboardKey.numpad9: '9',
    };
    return map[key];
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.colorsOf(context);
    final app = widget.app;
    final playback = app.playback;
    final ch = playback.currentChannel;
    final src = playback.activeSource;
    final epg = ch != null ? app.currentProgramFor(ch) : null;
    final engineState = playback.engineState;

    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: Scaffold(
        backgroundColor: _isFullscreen ? Colors.black : c.surface,
        body: Stack(
          children: [
            Column(
              children: [
                if (!_isFullscreen) _buildTopBar(context, c),
                Expanded(
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          children: [
                            Expanded(
                              child: _buildVideoStage(
                                context,
                                c,
                                ch,
                                src?.displayTag ?? '',
                              ),
                            ),
                            if (!_isFullscreen)
                              _buildDockedControlBar(
                                context,
                                c,
                                ch,
                                src?.displayTag ?? '',
                                epg?.title ?? '',
                                engineState.volume,
                                engineState.isPlaying,
                              ),
                          ],
                        ),
                      ),
                      AnimatedSwitcher(
                        duration: AppMotion.resolve(context, AppMotion.standard),
                        transitionBuilder: AppMotion.slideFromRightTransition,
                        child: (!_isFullscreen && _sidebarOpen)
                            ? KeyedSubtree(
                                key: const ValueKey('desktop_sidebar_open'),
                                child: _buildChannelSidebar(context, c, ch),
                              )
                            : const SizedBox.shrink(
                                key: ValueKey('desktop_sidebar_closed'),
                              ),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            // Ctrl+K Global Command Palette
            Positioned.fill(
              child: AnimatedSwitcher(
                duration: AppMotion.resolve(context, AppMotion.fast),
                transitionBuilder: AppMotion.fadeScaleTransition,
                child: _showPalette
                    ? CommandPaletteDialog(
                        key: const ValueKey('desktop_command_palette'),
                        controller: app,
                        onSelect: _selectChannel,
                        onClose: () {
                          setState(() => _showPalette = false);
                          _focusNode.requestFocus();
                        },
                      )
                    : const SizedBox.shrink(
                        key: ValueKey('desktop_command_palette_closed'),
                      ),
              ),
            ),

            // Quality / Route Switcher Modal (`Q` / fullscreen quality pill)
            Positioned.fill(
              child: AnimatedSwitcher(
                duration: AppMotion.resolve(context, AppMotion.fast),
                transitionBuilder: AppMotion.fadeScaleTransition,
                child: _showQualityOverlay
                    ? QualitySwitcherOverlay(
                        key: const ValueKey('desktop_quality_overlay'),
                        controller: app,
                        onSelected: (idx) {
                          final sources = ch?.sources ?? const [];
                          if (idx >= 0 && idx < sources.length) {
                            _showToast(
                              '已切换画质：${sources[idx].displayTag}',
                              icon: Icons.high_quality_rounded,
                            );
                          }
                        },
                        onClose: () {
                          setState(() => _showQualityOverlay = false);
                          _focusNode.requestFocus();
                          if (_isFullscreen) _showFullscreenHudTemporarily();
                        },
                      )
                    : const SizedBox.shrink(
                        key: ValueKey('desktop_quality_overlay_closed'),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(BuildContext context, AppColors c) {
    final app = widget.app;
    final active = app.activeSubscription;
    final probe = app.activeServerStatus;
    final isDemo = active?.isDemo == true;
    final isOnline = isDemo || ((probe?.reachable ?? false) && (probe?.isReady ?? false));
    final serverLabel = isDemo
        ? '演示源 · ${app.allChannels.length} 台'
        : probe != null && probe.reachable && probe.isReady
            ? '${probe.latencyMs > 0 ? '${probe.latencyMs}ms · ' : ''}${app.allChannels.length} 台'
            : active != null
                ? '${app.allChannels.length} 台'
                : '未连接网关';

    final glass = AppTheme.glassOf(context);
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: glass.surfaceGlass,
        border: Border(bottom: BorderSide(color: glass.hairline)),
      ),
      child: Row(
        children: [
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              color: c.primary,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            'LanTV',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: c.onSurface,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(width: 6),
          Tooltip(
            message: '当前版本 ${app.appVersion.detailedVersion} · 打开系统设置检查更新',
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: widget.onOpenSettings,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: c.surfaceContainer,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: glass.hairline, width: 1),
                ),
                child: Text(
                  app.appVersion.displayVersion,
                  style: TextStyle(
                    fontSize: 11,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w500,
                    color: c.onSurfaceVar,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            flex: 0,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 190),
              child: ServerStatusPill(
                label: serverLabel,
                isOnline: isOnline,
                isWarning: isDemo,
                onTap: widget.onOpenSubscriptions,
              ),
            ),
          ),
          const Spacer(),
          // IPTVnator-style Ctrl+K search trigger
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 200, maxWidth: 300),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: c.surfaceContainer,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: glass.hairline, width: 1),
              ),
              child: Material(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(11),
                child: InkWell(
                  borderRadius: BorderRadius.circular(11),
                  onTap: () => setState(() => _showPalette = true),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5.5,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.search_rounded,
                          size: 16,
                          color: c.onSurfaceVar,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '搜索频道或节目...',
                            style: TextStyle(
                              fontSize: 12,
                              color: c.onSurfaceVar,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: c.surfaceHigh,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: glass.topHighlight.withValues(
                                alpha: glass.topHighlight.a * 0.65,
                              ),
                              width: 0.7,
                            ),
                          ),
                          child: Text(
                            'Ctrl+K',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w600,
                              color: c.onSurface,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const Spacer(),
          IconButton(
            tooltip: c.isDark ? '切换浅色模式' : '切换深色模式',
            icon: Icon(
              c.isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
              size: 19,
            ),
            color: c.onSurfaceVar,
            onPressed: _toggleThemeMode,
          ),
          IconButton(
            tooltip: _alwaysOnTop ? '取消置顶' : '窗口置顶',
            icon: Icon(
              _alwaysOnTop ? Icons.push_pin_rounded : Icons.push_pin_outlined,
              size: 18,
            ),
            color: _alwaysOnTop ? c.primary : c.onSurfaceVar,
            onPressed: _toggleAlwaysOnTop,
          ),
          IconButton(
            tooltip: _sidebarOpen ? '收起频道栏 (L)' : '展开频道栏 (L)',
            icon: const Icon(Icons.view_sidebar_rounded, size: 19),
            color: _sidebarOpen ? c.primary : c.onSurfaceVar,
            style: IconButton.styleFrom(
              backgroundColor:
                  _sidebarOpen ? c.primaryContainer : Colors.transparent,
            ),
            onPressed: _toggleSidebar,
          ),
          IconButton(
            tooltip: '订阅与网关',
            icon: const Icon(Icons.dns_rounded, size: 18),
            color: c.onSurfaceVar,
            onPressed: widget.onOpenSubscriptions,
          ),
          IconButton(
            tooltip: '系统设置',
            icon: const Icon(Icons.settings_rounded, size: 19),
            color: c.onSurfaceVar,
            onPressed: widget.onOpenSettings,
          ),
        ],
      ),
    );
  }

  Widget _buildVideoStage(
    BuildContext context,
    AppColors c,
    Channel? ch,
    String qualityLabel,
  ) {
    final playback = widget.app.playback;
    final errorMsg = playback.engineState.errorMessage;

    return MouseRegion(
      onHover: (_) => _showFullscreenHudTemporarily(),
      child: Listener(
        onPointerSignal: (event) {
          if (event is PointerScrollEvent &&
              widget.app.settings.mouseWheelVolume) {
            final delta = event.scrollDelta.dy < 0 ? 5.0 : -5.0;
            _adjustVolume(delta);
          }
        },
        child: ColoredBox(
          color: Colors.black,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ch == null
                  ? _buildDesktopIdleStage(c)
                  : GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        _focusNode.requestFocus();
                        if (_isFullscreen) _showFullscreenHudTemporarily();
                      },
                      onDoubleTap: _toggleFullscreen,
                      child: widget.videoView,
                    ),

                // Error banner (non-blocking)
                Positioned(
                  top: 16,
                  left: 16,
                  right: 16,
                  child: Center(
                    child: AnimatedSwitcher(
                      duration: AppMotion.resolve(context, AppMotion.fast),
                      transitionBuilder: AppMotion.fadeScaleTransition,
                      child: (errorMsg.isNotEmpty && !playback.isDemoPlayback)
                          ? FrostedSurface(
                              key: const ValueKey('desktop_error_banner'),
                              darkVideo: true,
                              blurSigma: 16,
                              borderRadius: BorderRadius.circular(14),
                              constraints: const BoxConstraints(maxWidth: 520),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.error_outline_rounded,
                                    size: 18,
                                    color: c.live,
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      friendlyPlaybackError(errorMsg),
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        color: Colors.white,
                                      ),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          : const SizedBox.shrink(
                              key: ValueKey('desktop_error_banner_none'),
                            ),
                    ),
                  ),
                ),

                // Delayed anti-flicker buffering pill
                Center(
                  child: AnimatedSwitcher(
                    duration: AppMotion.resolve(context, AppMotion.fast),
                    transitionBuilder: AppMotion.fadeScaleTransition,
                    child: widget.showBufferingPill
                        ? FrostedSurface(
                            key: const ValueKey('desktop_buffer_pill'),
                            darkVideo: true,
                            blurSigma: 16,
                            borderRadius: BorderRadius.circular(999),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                ),
                                SizedBox(width: 8),
                                Text(
                                  '正在缓冲直播流…',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          )
                        : const SizedBox.shrink(
                            key: ValueKey('desktop_buffer_pill_none'),
                          ),
                  ),
                ),

                // Transient bottom-left channel/action toast
                Positioned(
                  bottom: _isFullscreen ? 76 : 16,
                  left: 16,
                  child: AnimatedSwitcher(
                    duration: AppMotion.resolve(context, AppMotion.fast),
                    transitionBuilder: AppMotion.fadeScaleTransition,
                    child: _toastMessage.isNotEmpty
                        ? LiveToastBanner(
                            key: ValueKey(_toastMessage),
                            message: _toastMessage,
                            icon: _toastIcon,
                          )
                        : const SizedBox.shrink(
                            key: ValueKey('desktop_toast_none'),
                          ),
                  ),
                ),

                // Numeric zap indicator
                Positioned(
                  top: 18,
                  right: 20,
                  child: AnimatedSwitcher(
                    duration: AppMotion.resolve(context, AppMotion.fast),
                    transitionBuilder: AppMotion.fadeScaleTransition,
                    child: _zapDigits.isNotEmpty
                        ? FrostedSurface(
                            key: const ValueKey('desktop_zap_digits'),
                            darkVideo: true,
                            blurSigma: 16,
                            borderRadius: BorderRadius.circular(16),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 10,
                            ),
                            child: Text(
                              _zapDigits,
                              style: const TextStyle(
                                fontSize: 28,
                                fontFamily: 'monospace',
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                                letterSpacing: 3,
                              ),
                            ),
                          )
                        : const SizedBox.shrink(
                            key: ValueKey('desktop_zap_digits_none'),
                          ),
                  ),
                ),

                // Volume HUD
                Positioned(
                  right: 18,
                  bottom: _isFullscreen ? 78 : 18,
                  child: VolumeHudOverlay(
                    volume: playback.engineState.volume,
                    visible: _volumeHudVisible,
                  ),
                ),

                // Diagnostics HUD (`I` key)
                Positioned(
                  top: 14,
                  left: 14,
                  child: AnimatedSwitcher(
                    duration: AppMotion.resolve(context, AppMotion.fast),
                    transitionBuilder: AppMotion.fadeScaleTransition,
                    child: playback.showDiagnostics
                        ? FrostedSurface(
                            key: const ValueKey('desktop_diag_hud'),
                            darkVideo: true,
                            blurSigma: 16,
                            borderRadius: BorderRadius.circular(14),
                            padding: const EdgeInsets.all(12),
                            child: DefaultTextStyle(
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 11.5,
                                color: Colors.white,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('频道: ${ch?.name ?? "-"}'),
                                  Text(
                                    '画质: ${qualityLabel.isNotEmpty ? qualityLabel : "-"}',
                                  ),
                                  Text(
                                    '解码: ${playback.engineState.diagnostics.width}x${playback.engineState.diagnostics.height} '
                                    '@ ${playback.engineState.diagnostics.fps.toStringAsFixed(1)}fps',
                                  ),
                                  Text(
                                    '编码: ${playback.engineState.diagnostics.videoCodec} / ${playback.engineState.diagnostics.audioCodec}',
                                  ),
                                  Text(
                                    '码率: ${(playback.engineState.diagnostics.bitrateKbps / 1000).toStringAsFixed(2)} Mbps',
                                  ),
                                ],
                              ),
                            ),
                          )
                        : const SizedBox.shrink(
                            key: ValueKey('desktop_diag_hud_none'),
                          ),
                  ),
                ),

                // Floating pill transport bar when fullscreen & mouse moved
                Positioned(
                  bottom: 20,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: AnimatedSwitcher(
                      duration: AppMotion.resolve(context, AppMotion.standard),
                      transitionBuilder: AppMotion.slideFromBottomTransition,
                      child: (_isFullscreen && _fullscreenHudVisible)
                          ? FrostedSurface(
                              key: const ValueKey('desktop_fs_pill_bar'),
                              darkVideo: true,
                              isDock: true,
                              borderRadius: BorderRadius.circular(999),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              shadows: const [
                                BoxShadow(
                                  color: Colors.black45,
                                  blurRadius: 24,
                                  offset: Offset(0, 8),
                                ),
                              ],
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    icon: const Icon(Icons.skip_previous_rounded),
                                    color: Colors.white,
                                    iconSize: 20,
                                    onPressed: () =>
                                        widget.app.playRelativeChannel(-1),
                                  ),
                                  Text(
                                    ch?.name ?? 'LanTV',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  if (qualityLabel.isNotEmpty)
                                    InkWell(
                                      borderRadius: BorderRadius.circular(999),
                                      onTap: _openQualityPicker,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 4,
                                          vertical: 4,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            QualityBadge(
                                              label: qualityLabel,
                                              onDarkVideo: true,
                                            ),
                                            if ((ch?.sources.length ?? 0) > 1)
                                              const Icon(
                                                Icons.arrow_drop_down_rounded,
                                                size: 16,
                                                color: Colors.white70,
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  IconButton(
                                    icon: const Icon(Icons.skip_next_rounded),
                                    color: Colors.white,
                                    iconSize: 20,
                                    onPressed: () =>
                                        widget.app.playRelativeChannel(1),
                                  ),
                                  IconButton(
                                    tooltip: '节目单 (E)',
                                    icon: const Icon(Icons.event_note_rounded),
                                    color: _fullscreenEpgOpen
                                        ? AppTheme.darkColors.primary
                                        : Colors.white,
                                    iconSize: 20,
                                    onPressed: _toggleEpgPanel,
                                  ),
                                  IconButton(
                                    tooltip: '频道列表 (L)',
                                    icon: const Icon(Icons.list_rounded),
                                    color: Colors.white,
                                    iconSize: 20,
                                    onPressed: _toggleFullscreenDrawer,
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.fullscreen_exit_rounded),
                                    color: Colors.white,
                                    iconSize: 20,
                                    onPressed: _toggleFullscreen,
                                  ),
                                ],
                              ),
                            )
                          : const SizedBox.shrink(
                              key: ValueKey('desktop_fs_pill_bar_none'),
                            ),
                    ),
                  ),
                ),

                // Right-side translucent channel drawer in fullscreen mode
                Positioned(
                  top: 16,
                  bottom: 84,
                  right: 16,
                  width: 280,
                  child: AnimatedSwitcher(
                    duration: AppMotion.resolve(context, AppMotion.standard),
                    transitionBuilder: AppMotion.slideFromRightTransition,
                    child: (_isFullscreen && _fullscreenDrawerOpen)
                        ? FrostedSurface(
                            key: const ValueKey('desktop_fs_channel_drawer'),
                            darkVideo: true,
                            borderRadius: BorderRadius.circular(20),
                            padding: const EdgeInsets.all(12),
                            shadows: const [
                              BoxShadow(
                                color: Colors.black45,
                                blurRadius: 24,
                                offset: Offset(-4, 8),
                              ),
                            ],
                            child: Column(
                              children: [
                                Row(
                                  children: [
                                    const Expanded(
                                      child: Text(
                                        '频道列表',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(
                                        Icons.close_rounded,
                                        color: Colors.white70,
                                        size: 18,
                                      ),
                                      onPressed: () {
                                        setState(
                                          () => _fullscreenDrawerOpen = false,
                                        );
                                        _showFullscreenHudTemporarily();
                                      },
                                    ),
                                  ],
                                ),
                                Expanded(
                                  child: ListView.builder(
                                    controller: _fullscreenChannelScrollCtrl,
                                    itemExtent: _fullscreenChannelItemExtent,
                                    itemCount: widget.app.filteredChannels.length,
                                    itemBuilder: (context, idx) {
                                      final item = widget.app.filteredChannels[idx];
                                      final isActive = item.id == ch?.id;
                                      final epg =
                                          widget.app.currentProgramFor(item);
                                      return Padding(
                                        padding: const EdgeInsets.only(bottom: 4),
                                        child: Material(
                                          color: isActive
                                              ? Colors.white
                                              : Colors.transparent,
                                          borderRadius: BorderRadius.circular(10),
                                          child: InkWell(
                                            borderRadius: BorderRadius.circular(10),
                                            onTap: () => _selectChannel(item),
                                            child: Padding(
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 10,
                                              ),
                                              child: Row(
                                                children: [
                                                  SizedBox(
                                                    width: 26,
                                                    child: Text(
                                                      item.channelNumber
                                                          .toString()
                                                          .padLeft(2, '0'),
                                                      style: TextStyle(
                                                        fontSize: 11.5,
                                                        fontFamily: 'monospace',
                                                        fontWeight: FontWeight.w600,
                                                        color: isActive
                                                            ? Colors.black54
                                                            : Colors.white60,
                                                      ),
                                                    ),
                                                  ),
                                                  Expanded(
                                                    child: Column(
                                                      mainAxisAlignment:
                                                          MainAxisAlignment.center,
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment.start,
                                                      children: [
                                                        Text(
                                                          item.name,
                                                          style: TextStyle(
                                                            fontSize: 12.5,
                                                            fontWeight: isActive
                                                                ? FontWeight.w700
                                                                : FontWeight.w500,
                                                            color: isActive
                                                                ? Colors.black
                                                                : Colors.white,
                                                          ),
                                                          maxLines: 1,
                                                          overflow:
                                                              TextOverflow.ellipsis,
                                                        ),
                                                        if (epg != null &&
                                                            epg.title.isNotEmpty)
                                                          Text(
                                                            epg.title,
                                                            style: TextStyle(
                                                              fontSize: 11,
                                                              color: isActive
                                                                  ? Colors.black54
                                                                  : Colors.white60,
                                                            ),
                                                            maxLines: 1,
                                                            overflow: TextOverflow
                                                                .ellipsis,
                                                          ),
                                                      ],
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ],
                            ),
                          )
                        : const SizedBox.shrink(
                            key: ValueKey('desktop_fs_channel_drawer_none'),
                          ),
                  ),
                ),
                // Right-side translucent EPG drawer in fullscreen mode
                Positioned(
                  top: 16,
                  bottom: 84,
                  right: 16,
                  width: 340,
                  child: AnimatedSwitcher(
                    duration: AppMotion.resolve(context, AppMotion.standard),
                    transitionBuilder: AppMotion.slideFromRightTransition,
                    child: (_isFullscreen && _fullscreenEpgOpen)
                        ? FrostedSurface(
                            key: const ValueKey('desktop_fs_epg_drawer'),
                            darkVideo: true,
                            borderRadius: BorderRadius.circular(20),
                            shadows: const [
                              BoxShadow(
                                color: Colors.black45,
                                blurRadius: 24,
                                offset: Offset(-4, 8),
                              ),
                            ],
                            child: EpgCatchupDrawer(
                              controller: widget.app,
                              isEmbedded: true,
                              darkOverlay: true,
                              onConfigureEpg: widget.onOpenSubscriptions,
                              onClose: () {
                                setState(() => _fullscreenEpgOpen = false);
                                _showFullscreenHudTemporarily();
                              },
                            ),
                          )
                        : const SizedBox.shrink(
                            key: ValueKey('desktop_fs_epg_drawer_none'),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

  Widget _buildDesktopIdleStage(AppColors c) {
    final app = widget.app;
    final hasRecent = app.recentChannels.isNotEmpty;
    final target = hasRecent
        ? app.recentChannels.first
        : (app.allChannels.isNotEmpty ? app.allChannels.first : null);
    final activeSub = app.activeSubscription;

    return Container(
      key: const Key('desktop_idle_stage'),
      decoration: BoxDecoration(
        color: const Color(0xFF0C0E14),
        gradient: RadialGradient(
          center: const Alignment(0, -0.2),
          radius: 0.95,
          colors: [
            Color.lerp(const Color(0xFF0C0E14), c.primary, 0.22)!,
            Color.lerp(const Color(0xFF0C0E14), c.tertiary, 0.08)!,
            const Color(0xFF0C0E14),
          ],
          stops: const [0.0, 0.52, 1.0],
        ),
      ),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: FrostedSurface(
              darkVideo: true,
              blurSigma: 18,
              borderRadius: BorderRadius.circular(24),
              padding: const EdgeInsets.all(28),
              tintColor: Colors.white.withValues(alpha: 0.06),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const AppBrandLogo(size: 56, borderRadius: 16),
                  const SizedBox(height: 14),
                  if (activeSub != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 3.5,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${activeSub.name} · ${app.allChannels.length} 台',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                  const SizedBox(height: 12),
                  const Text(
                    '选择一个频道开始观看',
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    '点击右侧频道列表或按下快捷键即可秒开直播',
                    style: TextStyle(fontSize: 13, color: Colors.white60),
                    textAlign: TextAlign.center,
                  ),
                  if (target != null) ...[
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      key: const Key('desktop_idle_play_button'),
                      style: FilledButton.styleFrom(
                        backgroundColor: c.primary,
                        foregroundColor: c.onPrimary,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                      ),
                      icon: const Icon(Icons.play_arrow_rounded, size: 20),
                      label: Text(
                        hasRecent
                            ? '继续上次频道：${target.name}'
                            : '播放第一台：${target.name}',
                      ),
                      onPressed: () => unawaited(_selectChannel(target)),
                    ),
                  ],
                  const SizedBox(height: 16),
                  const Text(
                    'Ctrl+K 搜台 · ↑↓ 换台 · L 侧栏 · Q 切画质',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: Colors.white54,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDockedControlBar(
    BuildContext context,
    AppColors c,
    Channel? ch,
    String qualityLabel,
    String programTitle,
    double volume,
    bool isPlaying,
  ) {
    final playback = widget.app.playback;
    final hasMulti = (ch?.sources.length ?? 0) > 1;
    final isFav = ch?.isFavorite ?? false;

    final glass = AppTheme.glassOf(context);
    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: glass.surfaceGlass,
        border: Border(top: BorderSide(color: glass.topHighlight)),
      ),
      child: Row(
        children: [
          // Left: active channel metadata + favorite
          if (ch != null) ...[
            ChannelLogo(
              name: ch.name,
              logoUrl: ch.logoUrl,
              epgIconUrl: widget.app.epgIconFor(ch),
              width: 34,
              height: 28,
            ),
            const SizedBox(width: 10),
            Flexible(
              flex: 3,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          ch.name,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: c.onSurface,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 4),
                      InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () {
                          final willFav = !isFav;
                          widget.app.toggleFavorite(ch);
                          _showToast(
                            willFav ? '已收藏 ${ch.name}' : '已取消收藏 ${ch.name}',
                            icon: willFav
                                ? Icons.star_rounded
                                : Icons.star_outline_rounded,
                          );
                        },
                        child: Padding(
                          padding: const EdgeInsets.all(3),
                          child: Icon(
                            isFav
                                ? Icons.star_rounded
                                : Icons.star_outline_rounded,
                            size: 16,
                            color: isFav ? c.primary : c.onSurfaceVar,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    programTitle.isNotEmpty
                        ? programTitle
                        : 'CH ${ch.channelNumber.toString().padLeft(2, '0')} · ${ch.groupTitle}',
                    style: TextStyle(fontSize: 11.5, color: c.onSurfaceVar),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ] else
            Expanded(
              child: Text(
                '未选择频道',
                style: TextStyle(fontSize: 13, color: c.onSurfaceVar),
              ),
            ),

          const SizedBox(width: 12),

          // Center: prev / play-pause / next / volume
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: '上一台 (↑)',
                icon: const Icon(Icons.skip_previous_rounded, size: 20),
                color: c.onSurface,
                onPressed: () => widget.app.playRelativeChannel(-1),
              ),
              IconButton(
                tooltip: '播放 / 暂停 (Space)',
                icon: Icon(
                  isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: 22,
                ),
                color: c.onSurface,
                onPressed: playback.togglePlayPause,
              ),
              IconButton(
                tooltip: '下一台 (↓)',
                icon: const Icon(Icons.skip_next_rounded, size: 20),
                color: c.onSurface,
                onPressed: () => widget.app.playRelativeChannel(1),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: '静音 (M)',
                icon: Icon(
                  volume <= 0.5
                      ? Icons.volume_off_rounded
                      : Icons.volume_up_rounded,
                  size: 19,
                ),
                color: c.onSurfaceVar,
                onPressed: _toggleMute,
              ),
              SizedBox(
                width: 82,
                child: Slider(
                  value: volume.clamp(0.0, 100.0),
                  max: 100,
                  onChanged: (v) {
                    if (v > 0.5) _lastNonZeroVolume = v;
                    playback.setVolume(v);
                  },
                  onChangeEnd: (v) =>
                      unawaited(widget.app.saveDefaultVolume(v)),
                ),
              ),
            ],
          ),

          const Spacer(),

          // Right: telemetry + quality pill + fullscreen
          StreamTelemetryPill(diagnostics: playback.engineState.diagnostics),
          const SizedBox(width: 10),
          if (qualityLabel.isNotEmpty)
            Material(
              color: c.primaryContainer,
              borderRadius: BorderRadius.circular(999),
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () =>
                    setState(() => _showQualityOverlay = !_showQualityOverlay),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 5,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        qualityLabel,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: c.onPrimaryContainer,
                        ),
                      ),
                      if (hasMulti) ...[
                        const SizedBox(width: 2),
                        Icon(
                          Icons.arrow_drop_down_rounded,
                          size: 16,
                          color: c.onPrimaryContainer,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          const SizedBox(width: 4),
          IconButton(
            key: const Key('desktop_epg_button'),
            tooltip: '节目单与回看 (E)',
            icon: const Icon(Icons.event_note_rounded, size: 20),
            color: (_sidebarOpen && _sidebarShowEpg)
                ? c.primary
                : c.onSurfaceVar,
            onPressed: _toggleEpgPanel,
          ),
          IconButton(
            tooltip: '全屏 (Enter / F11)',
            icon: const Icon(Icons.fullscreen_rounded, size: 22),
            color: c.onSurfaceVar,
            onPressed: _toggleFullscreen,
          ),
        ],
      ),
    );
  }

  Widget _buildChannelSidebar(
    BuildContext context,
    AppColors c,
    Channel? activeChannel,
  ) {
    final app = widget.app;
    final playback = app.playback;
    final groups = app.groups;
    final channels = app.filteredChannels;

    final glass = AppTheme.glassOf(context);
    return Container(
      width: 288,
      decoration: BoxDecoration(
        color: c.surfaceContainer,
        border: Border(left: BorderSide(color: glass.hairline)),
      ),
      child: Column(
        children: [
          // Top 2-tab sliding pill switcher: Channels | Program Guide
          Container(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: glass.hairline)),
            ),
            child: SlidingPillSegment<bool>(
              height: 34,
              borderRadius: 11,
              selectedValue: _sidebarShowEpg,
              items: const [
                (
                  value: false,
                  label: '频道',
                  icon: Icons.live_tv_rounded,
                  key: Key('desktop_sidebar_channels_tab'),
                ),
                (
                  value: true,
                  label: '节目单',
                  icon: Icons.event_note_rounded,
                  key: Key('desktop_sidebar_epg_tab'),
                ),
              ],
              onSelected: (showEpg) {
                if (showEpg == _sidebarShowEpg) return;
                if (showEpg && activeChannel != null) {
                  unawaited(app.selectGuideChannel(activeChannel));
                }
                setState(() => _sidebarShowEpg = showEpg);
                if (!showEpg) _scrollSidebarToActive();
              },
            ),
          ),

          if (_sidebarShowEpg)
            Expanded(
              child: EpgCatchupDrawer(
                controller: app,
                isEmbedded: true,
                onConfigureEpg: widget.onOpenSubscriptions,
              ),
            )
          else ...[
          // Compact horizontal group strip
          Container(
            height: 46,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: c.outlineVariant)),
            ),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: groups.length,
              separatorBuilder: (_, _) => const SizedBox(width: 4),
              itemBuilder: (context, idx) {
                final g = groups[idx];
                final selected = g == app.selectedGroup;
                return AnimatedContainer(
                  duration: AppMotion.resolve(context, AppMotion.fast),
                  curve: AppMotion.standardCurve,
                  decoration: BoxDecoration(
                    color: selected ? c.primaryContainer : Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Material(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => app.selectGroup(g),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 4,
                        ),
                        child: Center(
                          child: Text(
                            g,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight:
                                  selected ? FontWeight.w600 : FontWeight.w400,
                              color: selected
                                  ? c.onPrimaryContainer
                                  : c.onSurfaceVar,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),

          // Tonal channel rows with inline quality quick-switch pills
          Expanded(
            child: channels.isEmpty
                ? Center(
                    child: Text(
                      '当前分组暂无频道',
                      style: TextStyle(fontSize: 12.5, color: c.onSurfaceVar),
                    ),
                  )
                : ListView.builder(
                    controller: _sidebarChannelScrollCtrl,
                    padding: const EdgeInsets.all(8),
                    itemCount: channels.length,
                    itemBuilder: (context, idx) {
                      final ch = channels[idx];
                      final isActive = ch.id == activeChannel?.id;
                      final epg = app.currentProgramFor(ch);
                      final firstTag = isActive
                          ? (playback.activeSource?.displayTag ?? '')
                          : (ch.primarySource?.displayTag ?? '');

                      return AnimatedContainer(
                        key: isActive ? _activeSidebarItemKey : null,
                        duration: AppMotion.resolve(context, AppMotion.fast),
                        curve: AppMotion.standardCurve,
                        margin: const EdgeInsets.only(bottom: 4),
                        decoration: BoxDecoration(
                          color: isActive
                              ? c.primaryContainer
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isActive
                                ? glass.topHighlight.withValues(
                                    alpha: glass.topHighlight.a * 0.5,
                                  )
                                : Colors.transparent,
                            width: 0.8,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => _selectChannel(ch),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 8,
                                ),
                                child: Row(
                                  children: [
                                    SizedBox(
                                      width: 24,
                                      child: Text(
                                        ch.channelNumber
                                            .toString()
                                            .padLeft(2, '0'),
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontFamily: 'monospace',
                                          fontWeight: isActive
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                          color: isActive
                                              ? c.onPrimaryContainer
                                              : c.onSurfaceVar,
                                        ),
                                      ),
                                    ),
                                    ChannelLogo(
                                      name: ch.name,
                                      logoUrl: ch.logoUrl,
                                      epgIconUrl: app.epgIconFor(ch),
                                      width: 32,
                                      height: 26,
                                      borderRadius: 7,
                                    ),
                                    const SizedBox(width: 9),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            ch.name,
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w600,
                                              color: isActive
                                                  ? c.onPrimaryContainer
                                                  : c.onSurface,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          Text(
                                            epg?.title.isNotEmpty == true
                                                ? epg!.title
                                                : ch.groupTitle,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              color: isActive
                                                  ? c.onPrimaryContainer
                                                      .withValues(alpha: 0.78)
                                                  : c.onSurfaceVar,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        InkWell(
                                          borderRadius:
                                              BorderRadius.circular(999),
                                          onTap: () {
                                            final willFav = !ch.isFavorite;
                                            unawaited(app.toggleFavorite(ch));
                                            _showToast(
                                              willFav
                                                  ? '已收藏 ${ch.name}'
                                                  : '已取消收藏 ${ch.name}',
                                              icon: willFav
                                                  ? Icons.star_rounded
                                                  : Icons.star_outline_rounded,
                                            );
                                          },
                                          child: Padding(
                                            padding: const EdgeInsets.all(2),
                                            child: Icon(
                                              ch.isFavorite
                                                  ? Icons.star_rounded
                                                  : Icons.star_outline_rounded,
                                              size: 15,
                                              color: ch.isFavorite
                                                  ? c.primary
                                                  : (isActive
                                                      ? c.onPrimaryContainer
                                                          .withValues(
                                                            alpha: 0.65,
                                                          )
                                                      : c.onSurfaceVar
                                                          .withValues(
                                                            alpha: 0.55,
                                                          )),
                                            ),
                                          ),
                                        ),
                                        Text(
                                          isActive ? '播放中' : firstTag,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: isActive
                                                ? FontWeight.w600
                                                : FontWeight.w400,
                                            color: isActive
                                                ? c.onPrimaryContainer
                                                : c.onSurfaceVar,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            // Inline multi-quality switcher on the active channel row
                            AnimatedSize(
                              duration: AppMotion.resolve(
                                context,
                                AppMotion.standard,
                              ),
                              curve: AppMotion.emphasizedCurve,
                              alignment: Alignment.topLeft,
                              child: (isActive && ch.sources.length > 1)
                                  ? Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        12,
                                        0,
                                        10,
                                        10,
                                      ),
                                      child: Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        children: [
                                          for (var i = 0;
                                              i < ch.sources.length;
                                              i++)
                                            Material(
                                              color: i ==
                                                      playback.activeSourceIndex
                                                  ? c.primary
                                                  : c.surfaceLow,
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                              child: InkWell(
                                                borderRadius:
                                                    BorderRadius.circular(999),
                                                onTap: () {
                                                  app.switchSourceLine(i);
                                                  _showToast(
                                                    '已切换画质：${ch.sources[i].displayTag}',
                                                    icon: Icons
                                                        .high_quality_rounded,
                                                  );
                                                },
                                                child: Padding(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 9,
                                                    vertical: 3.5,
                                                  ),
                                                  child: Text(
                                                    ch.sources[i].displayTag,
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: i ==
                                                              playback
                                                                  .activeSourceIndex
                                                          ? c.onPrimary
                                                          : c.onSurfaceVar,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
          ],
        ],
      ),
    );
  }
}
