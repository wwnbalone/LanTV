import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/channel.dart';
import '../state/app_controller.dart';
import '../theme/app_motion.dart';
import '../theme/app_theme.dart';
import 'app_brand_logo.dart';
import 'channel_logo.dart';
import 'epg_catchup_drawer.dart';
import 'focusable_card.dart';
import 'frosted_surface.dart';
import 'quality_badge.dart';
import 'quality_switcher_sheet.dart';

/// Android TV 10-foot shell inspired by my-tv-0 and mytv-android:
/// - Full-bleed live playback straight on launch
/// - `↑/↓` blind channel zap, `←/→` direct quality switching
/// - `OK`/`Enter`/`L` dual-pane translucent drawer (Material 3 Expressive)
/// - Long-press OK / `F` favorite, `0-9` numeric direct jump, top-right clock
class TvLeanbackShell extends StatefulWidget {
  const TvLeanbackShell({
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
  State<TvLeanbackShell> createState() => _TvLeanbackShellState();
}

class _TvLeanbackShellState extends State<TvLeanbackShell> {
  final FocusNode _focusNode = FocusNode();
  final ScrollController _tvGroupScrollCtrl = ScrollController();
  final ScrollController _tvChannelScrollCtrl = ScrollController();
  final FocusNode _activeTvChannelFocusNode = FocusNode();

  static const double _tvGroupItemExtent = 48.0;
  static const double _tvChannelItemExtent = 68.0;

  bool _drawerOpen = false;
  bool _epgDrawerOpen = false;
  bool _showQualityOverlay = false;
  bool _bannerVisible = true;
  String _toastMessage = '';
  String _zapDigits = '';
  String _lastShownStatusNotice = '';
  DateTime _now = DateTime.now();

  Timer? _bannerTimer;
  Timer? _toastTimer;
  Timer? _zapTimer;
  Timer? _clockTimer;

  @override
  void initState() {
    super.initState();
    widget.app.playback.addListener(_onPlaybackNoticeCheck);
    _lastShownStatusNotice = widget.app.playback.statusNotice;
    _showBannerTemporarily();
    _clockTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void didUpdateWidget(covariant TvLeanbackShell oldWidget) {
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
    _showToast(notice);
  }

  @override
  void dispose() {
    widget.app.playback.removeListener(_onPlaybackNoticeCheck);
    _bannerTimer?.cancel();
    _toastTimer?.cancel();
    _zapTimer?.cancel();
    _clockTimer?.cancel();
    _tvGroupScrollCtrl.dispose();
    _tvChannelScrollCtrl.dispose();
    _activeTvChannelFocusNode.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _openDrawer() {
    final ch = widget.app.playback.currentChannel;
    if (ch != null) {
      widget.app.ensureChannelVisibleInFilter(ch);
    }
    setState(() {
      _showQualityOverlay = false;
      _epgDrawerOpen = false;
      _drawerOpen = true;
    });
    _scrollDrawerToActive();
  }

  void _toggleEpgDrawer() {
    final ch = widget.app.playback.currentChannel;
    if (ch != null) {
      unawaited(widget.app.selectGuideChannel(ch));
    }
    setState(() {
      _showQualityOverlay = false;
      _drawerOpen = false;
      _epgDrawerOpen = !_epgDrawerOpen;
    });
  }

  void _scrollDrawerToActive() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_drawerOpen) return;
      final app = widget.app;
      if (_tvGroupScrollCtrl.hasClients) {
        final gIdx = app.groups.indexOf(app.selectedGroup);
        if (gIdx >= 0) {
          final pos = _tvGroupScrollCtrl.position;
          final target = (gIdx * _tvGroupItemExtent - pos.viewportDimension * 0.35)
              .clamp(0.0, pos.maxScrollExtent);
          _tvGroupScrollCtrl.jumpTo(target);
        }
      }
      if (_tvChannelScrollCtrl.hasClients) {
        final ch = app.playback.currentChannel;
        final activeIdx = ch == null
            ? -1
            : app.filteredChannels.indexWhere((item) => item.id == ch.id);
        if (activeIdx >= 0) {
          final pos = _tvChannelScrollCtrl.position;
          final target =
              (activeIdx * _tvChannelItemExtent - pos.viewportDimension * 0.35)
                  .clamp(0.0, pos.maxScrollExtent);
          _tvChannelScrollCtrl.jumpTo(target);
        }
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _drawerOpen && _activeTvChannelFocusNode.canRequestFocus) {
          _activeTvChannelFocusNode.requestFocus();
        }
      });
    });
  }

  void _showBannerTemporarily() {
    setState(() => _bannerVisible = true);
    _bannerTimer?.cancel();
    _bannerTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _bannerVisible = false);
    });
  }

  void _showToast(String message) {
    setState(() => _toastMessage = message);
    _toastTimer?.cancel();
    _toastTimer = Timer(const Duration(milliseconds: 2200), () {
      if (mounted) setState(() => _toastMessage = '');
    });
  }

  void _cycleQuality(int delta) {
    final playback = widget.app.playback;
    final ch = playback.currentChannel;
    if (ch == null || ch.sources.isEmpty) return;
    if (ch.sources.length <= 1) {
      _showToast('当前仅一路源：${ch.sources.first.displayTag}');
      return;
    }
    final nextIdx =
        (playback.activeSourceIndex + delta + ch.sources.length) %
            ch.sources.length;
    widget.app.switchSourceLine(nextIdx);
    _showToast('画质已切换：${ch.sources[nextIdx].displayTag}');
    _showBannerTemporarily();
  }

  void _handleDigit(String digit) {
    final next = (_zapDigits + digit).length > 4 ? digit : _zapDigits + digit;
    setState(() => _zapDigits = next);
    _zapTimer?.cancel();
    _zapTimer = Timer(const Duration(milliseconds: 1600), () {
      final numVal = int.tryParse(_zapDigits);
      if (mounted) setState(() => _zapDigits = '');
      if (numVal != null) {
        widget.app.playChannelByNumber(numVal);
        _showBannerTemporarily();
      }
    });
  }

  String _clockText() =>
      '${_now.hour.toString().padLeft(2, '0')}:${_now.minute.toString().padLeft(2, '0')}';

  KeyEventResult _handleKeyEvent(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.escape ||
        key == LogicalKeyboardKey.goBack) {
      if (_showQualityOverlay) {
        setState(() => _showQualityOverlay = false);
        return KeyEventResult.handled;
      }
      if (_epgDrawerOpen) {
        setState(() => _epgDrawerOpen = false);
        return KeyEventResult.handled;
      }
      if (_drawerOpen) {
        setState(() => _drawerOpen = false);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (key == LogicalKeyboardKey.keyL) {
      if (_drawerOpen) {
        setState(() => _drawerOpen = false);
      } else {
        _openDrawer();
      }
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.keyQ) {
      setState(() => _showQualityOverlay = !_showQualityOverlay);
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.keyE || key == LogicalKeyboardKey.info) {
      _toggleEpgDrawer();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.keyF) {
      final ch = widget.app.playback.currentChannel;
      if (ch != null) {
        final willFav = !ch.isFavorite;
        widget.app.toggleFavorite(ch);
        _showToast(willFav ? '已收藏 ${ch.name}' : '已取消收藏 ${ch.name}');
      }
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.keyS ||
        key == LogicalKeyboardKey.keyM ||
        key == LogicalKeyboardKey.contextMenu ||
        key == LogicalKeyboardKey.settings) {
      widget.onOpenSettings();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.backspace || key == LogicalKeyboardKey.keyP) {
      unawaited(widget.app.switchToPreviousChannel());
      _showBannerTemporarily();
      return KeyEventResult.handled;
    }

    // When drawer is closed, D-Pad maps directly to classic TV remote controls.
    if (!_drawerOpen && !_epgDrawerOpen && !_showQualityOverlay) {
      if (key == LogicalKeyboardKey.arrowUp) {
        unawaited(widget.app.playRelativeChannel(-1));
        _showBannerTemporarily();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowDown) {
        unawaited(widget.app.playRelativeChannel(1));
        _showBannerTemporarily();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowLeft) {
        if (event is KeyDownEvent) {
          _cycleQuality(-1);
        }
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowRight) {
        if (event is KeyDownEvent) {
          _cycleQuality(1);
        }
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.select ||
          key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.numpadEnter) {
        _openDrawer();
        return KeyEventResult.handled;
      }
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
    final app = widget.app;
    final playback = app.playback;
    final ch = playback.currentChannel;
    final src = playback.activeSource;
    final epg = ch != null ? app.currentProgramFor(ch) : null;

    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _showBannerTemporarily,
          child: Stack(
            fit: StackFit.expand,
            children: [
              widget.videoView,

              // Top-right minimal clock (my-tv-0)
              if (app.settings.showTvClock)
                Positioned(
                  top: 22,
                  right: 28,
                  child: Text(
                    _clockText(),
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                      shadows: [
                        Shadow(color: Colors.black54, blurRadius: 8),
                      ],
                    ),
                  ),
                ),

              // Top-right numeric zap HUD
              Positioned(
                top: 62,
                right: 28,
                child: AnimatedSwitcher(
                  duration: AppMotion.resolve(context, AppMotion.fast),
                  transitionBuilder: AppMotion.fadeScaleTransition,
                  child: _zapDigits.isNotEmpty
                      ? FrostedSurface(
                          key: const ValueKey('tv_zap_digits'),
                          darkVideo: true,
                          blurSigma: 18,
                          borderRadius: BorderRadius.circular(18),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 22,
                            vertical: 10,
                          ),
                          child: Text(
                            _zapDigits,
                            style: const TextStyle(
                              fontSize: 38,
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                              letterSpacing: 4,
                            ),
                          ),
                        )
                      : const SizedBox.shrink(
                          key: ValueKey('tv_zap_digits_none'),
                        ),
                ),
              ),

              // Top-center quality / favorite toast
              Positioned(
                top: 22,
                left: 0,
                right: 0,
                child: Center(
                  child: AnimatedSwitcher(
                    duration: AppMotion.resolve(context, AppMotion.fast),
                    transitionBuilder: AppMotion.fadeScaleTransition,
                    child: _toastMessage.isNotEmpty
                        ? LiveToastBanner(
                            key: ValueKey(_toastMessage),
                            message: _toastMessage,
                            icon: Icons.high_quality_rounded,
                          )
                        : const SizedBox.shrink(
                            key: ValueKey('tv_toast_none'),
                          ),
                  ),
                ),
              ),

              if (widget.showBufferingPill)
                const Center(
                  child: CircularProgressIndicator(
                    strokeWidth: 2.6,
                    color: Colors.white,
                  ),
                ),

              if (ch == null &&
                  !_drawerOpen &&
                  !_epgDrawerOpen &&
                  !_showQualityOverlay)
                Center(
                  child: FrostedSurface(
                    darkVideo: true,
                    blurSigma: 18,
                    borderRadius: BorderRadius.circular(24),
                    tintColor: Colors.white.withValues(alpha: 0.08),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 32,
                      vertical: 26,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const AppBrandLogo(size: 56, borderRadius: 16),
                        const SizedBox(height: 14),
                        const Text(
                          '按 OK 键打开频道列表选择频道',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 16),
                        FocusableCard(
                          autofocus: true,
                          isSelected: true,
                          tvInvertedFocus: true,
                          borderRadius: 14,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 10,
                          ),
                          onPressed: _openDrawer,
                          child: const Text(
                            '打开频道列表',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF111317),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

              // Minimal bottom-left channel banner (my-tv-0)
              Positioned(
                left: 28,
                bottom: 28,
                child: AnimatedSwitcher(
                  duration: AppMotion.resolve(context, AppMotion.standard),
                  transitionBuilder: AppMotion.slideFromBottomTransition,
                  child: (_bannerVisible &&
                          !_drawerOpen &&
                          !_epgDrawerOpen &&
                          ch != null)
                      ? FrostedSurface(
                          key: ValueKey('tv_banner_${ch.id}'),
                          darkVideo: true,
                          blurSigma: 20,
                          borderRadius: BorderRadius.circular(20),
                          constraints: const BoxConstraints(maxWidth: 540),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 22,
                            vertical: 16,
                          ),
                          shadows: const [
                            BoxShadow(
                              color: Colors.black45,
                              blurRadius: 24,
                              offset: Offset(0, 8),
                            ),
                          ],
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  ChannelLogo(
                                    name: ch.name,
                                    logoUrl: ch.logoUrl,
                                    epgIconUrl: app.epgIconFor(ch),
                                    width: 48,
                                    height: 36,
                                    borderRadius: 9,
                                  ),
                                  const SizedBox(width: 14),
                                  Text(
                                    ch.channelNumber.toString().padLeft(2, '0'),
                                    style: TextStyle(
                                      fontSize: 32,
                                      fontFamily: 'monospace',
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.darkColors.primary,
                                    ),
                                  ),
                                  const SizedBox(width: 16),
                                  Flexible(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Flexible(
                                              child: Text(
                                                ch.name,
                                                style: const TextStyle(
                                                  fontSize: 18,
                                                  fontWeight: FontWeight.w700,
                                                  color: Colors.white,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            if (src != null &&
                                                src.displayTag.isNotEmpty)
                                              QualityBadge(
                                                label: src.displayTag,
                                                onDarkVideo: true,
                                              ),
                                            if (ch.isFavorite) ...[
                                              const SizedBox(width: 6),
                                              Icon(
                                                Icons.star_rounded,
                                                size: 16,
                                                color:
                                                    AppTheme.darkColors.uhdGold,
                                              ),
                                            ],
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (epg != null &&
                                                epg.title.isNotEmpty) ...[
                                              Flexible(
                                                child: Text(
                                                  epg.title,
                                                  style: const TextStyle(
                                                    fontSize: 13,
                                                    color: Colors.white70,
                                                  ),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                              const SizedBox(width: 10),
                                            ],
                                            StreamTelemetryPill(
                                              diagnostics: playback
                                                  .engineState.diagnostics,
                                              onDarkVideo: true,
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              if (epg != null) ...[
                                const SizedBox(height: 10),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(3),
                                  child: LinearProgressIndicator(
                                    value: epg.progressAt(
                                      DateTime.now().toUtc(),
                                    ),
                                    minHeight: 3,
                                    backgroundColor:
                                        Colors.white.withValues(alpha: 0.16),
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                      AppTheme.darkColors.primary,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        )
                      : const SizedBox.shrink(
                          key: ValueKey('tv_banner_none'),
                        ),
                ),
              ),

              // OK-key dual-pane Expressive TV drawer
              Positioned(
                top: 24,
                bottom: 24,
                left: 24,
                child: AnimatedSwitcher(
                  duration: AppMotion.resolve(context, AppMotion.standard),
                  transitionBuilder: AppMotion.slideFromLeftTransition,
                  child: _drawerOpen
                      ? KeyedSubtree(
                          key: const ValueKey('tv_channel_drawer_open'),
                          child: _buildDualPaneDrawer(context, ch),
                        )
                      : const SizedBox.shrink(
                          key: ValueKey('tv_channel_drawer_none'),
                        ),
                ),
              ),

              // Right-side EPG overlay (`E` / `Info` / drawer button)
              Positioned(
                top: 24,
                bottom: 24,
                right: 24,
                child: AnimatedSwitcher(
                  duration: AppMotion.resolve(context, AppMotion.standard),
                  transitionBuilder: AppMotion.slideFromRightTransition,
                  child: _epgDrawerOpen
                      ? FrostedSurface(
                          key: const ValueKey('tv_epg_drawer_open'),
                          darkVideo: true,
                          width: 380,
                          borderRadius: BorderRadius.circular(24),
                          shadows: const [
                            BoxShadow(
                              color: Colors.black45,
                              blurRadius: 28,
                              offset: Offset(-4, 8),
                            ),
                          ],
                          child: EpgCatchupDrawer(
                            controller: app,
                            isEmbedded: true,
                            darkOverlay: true,
                            onConfigureEpg: widget.onOpenSubscriptions,
                            onClose: () {
                              setState(() => _epgDrawerOpen = false);
                              _focusNode.requestFocus();
                            },
                          ),
                        )
                      : const SizedBox.shrink(
                          key: ValueKey('tv_epg_drawer_none'),
                        ),
                ),
              ),

              Positioned.fill(
                child: AnimatedSwitcher(
                  duration: AppMotion.resolve(context, AppMotion.fast),
                  transitionBuilder: AppMotion.fadeScaleTransition,
                  child: _showQualityOverlay
                      ? QualitySwitcherOverlay(
                          key: const ValueKey('tv_quality_overlay'),
                          controller: app,
                          onClose: () {
                            setState(() => _showQualityOverlay = false);
                            _focusNode.requestFocus();
                          },
                        )
                      : const SizedBox.shrink(
                          key: ValueKey('tv_quality_overlay_none'),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDualPaneDrawer(BuildContext context, Channel? activeChannel) {
    final app = widget.app;
    final activeIdx = activeChannel == null
        ? -1
        : app.filteredChannels.indexWhere((c) => c.id == activeChannel.id);
    return FrostedSurface(
      darkVideo: true,
      blurSigma: 22,
      width: 440,
      borderRadius: BorderRadius.circular(24),
      shadows: const [
        BoxShadow(
          color: Colors.black45,
          blurRadius: 28,
          offset: Offset(4, 8),
        ),
      ],
      child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: Colors.white.withValues(alpha: 0.10),
                  ),
                ),
              ),
              child: Row(
                children: [
                  Text(
                    'LanTV ${app.appVersion.displayVersion}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Colors.white70,
                    ),
                  ),
                  const Spacer(),
                  FocusableCard(
                    tvInvertedFocus: false,
                    borderRadius: 10,
                    backgroundColor: Colors.white.withValues(alpha: 0.10),
                    borderColor: Colors.white.withValues(alpha: 0.16),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    onPressed: _toggleEpgDrawer,
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.event_note_rounded,
                          size: 14,
                          color: Colors.white,
                        ),
                        SizedBox(width: 5),
                        Text(
                          '节目单',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if ((activeChannel?.sources.length ?? 0) > 1) ...[
                    FocusableCard(
                      tvInvertedFocus: false,
                      borderRadius: 10,
                      backgroundColor: Colors.white.withValues(alpha: 0.10),
                      borderColor: Colors.white.withValues(alpha: 0.16),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      onPressed: () {
                        setState(() {
                          _drawerOpen = false;
                          _showQualityOverlay = true;
                        });
                      },
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.high_quality_rounded,
                            size: 14,
                            color: Colors.white,
                          ),
                          SizedBox(width: 5),
                          Text(
                            '画质',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  FocusableCard(
                    tvInvertedFocus: false,
                    borderRadius: 10,
                    backgroundColor: Colors.white.withValues(alpha: 0.10),
                    borderColor: Colors.white.withValues(alpha: 0.16),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    onPressed: widget.onOpenSettings,
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.settings_rounded,
                          size: 14,
                          color: Colors.white,
                        ),
                        SizedBox(width: 5),
                        Text(
                          '设置',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Row(
                children: [
                  // Left group rail
                  Container(
                    width: 132,
                    decoration: BoxDecoration(
                      border: Border(
                        right: BorderSide(
                          color: Colors.white.withValues(alpha: 0.10),
                        ),
                      ),
                    ),
                    child: ListView.builder(
                      controller: _tvGroupScrollCtrl,
                      itemExtent: _tvGroupItemExtent,
                      padding: const EdgeInsets.all(10),
                      itemCount: app.groups.length,
                      itemBuilder: (context, idx) {
                        final g = app.groups[idx];
                        final selected = g == app.selectedGroup;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: FocusableCard(
                            tvInvertedFocus: false,
                            isSelected: selected,
                            borderRadius: 14,
                            selectedColor: Colors.white.withValues(alpha: 0.18),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            onPressed: () => app.selectGroup(g),
                            child: Text(
                              g,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: selected ? Colors.white : Colors.white70,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  // Right channel list
                  Expanded(
                    child: ListView.builder(
                      controller: _tvChannelScrollCtrl,
                      itemExtent: _tvChannelItemExtent,
                      padding: const EdgeInsets.all(10),
                      itemCount: app.filteredChannels.length,
                      itemBuilder: (context, idx) {
                        final ch = app.filteredChannels[idx];
                        final isActive = ch.id == activeChannel?.id;
                        final epg = app.currentProgramFor(ch);
                        final q = isActive
                            ? (app.playback.activeSource?.displayTag ?? '')
                            : (ch.primarySource?.displayTag ?? '');

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: FocusableCard(
                            focusNode: idx == activeIdx
                                ? _activeTvChannelFocusNode
                                : null,
                            autofocus: isActive,
                            isSelected: isActive,
                            tvInvertedFocus: true,
                            borderRadius: 14,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            onPressed: () async {
                              await app.playChannel(ch);
                              if (mounted) {
                                setState(() => _drawerOpen = false);
                                _showBannerTemporarily();
                                _focusNode.requestFocus();
                              }
                            },
                            onLongPress: () {
                              final willFav = !ch.isFavorite;
                              app.toggleFavorite(ch);
                              _showToast(
                                willFav
                                    ? '已收藏 ${ch.name}'
                                    : '已取消收藏 ${ch.name}',
                              );
                            },
                            child: Row(
                              children: [
                                ChannelLogo(
                                  name: ch.name,
                                  logoUrl: ch.logoUrl,
                                  epgIconUrl: app.epgIconFor(ch),
                                  width: 34,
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
                                        '${ch.channelNumber.toString().padLeft(2, '0')} ${ch.name}',
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: isActive
                                              ? const Color(0xFF111317)
                                              : Colors.white,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      if (epg != null && epg.title.isNotEmpty)
                                        Text(
                                          epg.title,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: isActive
                                                ? const Color(0xFF111317)
                                                    .withValues(alpha: 0.7)
                                                : Colors.white60,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                    ],
                                  ),
                                ),
                                if (ch.isFavorite) ...[
                                  const SizedBox(width: 4),
                                  Icon(
                                    Icons.star_rounded,
                                    size: 14,
                                    color: isActive
                                        ? const Color(0xFF111317)
                                        : AppTheme.darkColors.uhdGold,
                                  ),
                                ],
                                if (q.isNotEmpty) ...[
                                  const SizedBox(width: 8),
                                  Text(
                                    q,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: isActive
                                          ? const Color(0xFF111317)
                                              .withValues(alpha: 0.78)
                                          : AppTheme.darkColors.primary,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(
                    color: Colors.white.withValues(alpha: 0.10),
                  ),
                ),
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '↑↓ 换台 · ←→ 切画质',
                    style: TextStyle(fontSize: 12, color: Colors.white60),
                  ),
                  Text(
                    '长按 OK 收藏 · 0-9 直达',
                    style: TextStyle(fontSize: 12, color: Colors.white60),
                  ),
                ],
              ),
            ),
          ],
        ),
    );
  }
}
