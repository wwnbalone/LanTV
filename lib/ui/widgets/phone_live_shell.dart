import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/app_settings.dart';
import '../../core/models/channel.dart';
import '../../core/network/app_update_service.dart';
import '../../core/platform/platform_bridge.dart';
import '../state/app_controller.dart';
import '../theme/app_motion.dart';
import '../theme/app_theme.dart';
import 'channel_logo.dart';
import 'epg_catchup_drawer.dart';
import 'frosted_surface.dart';
import 'quality_badge.dart';
import 'quality_switcher_sheet.dart';
import 'update_check_dialog.dart';

/// Android phone shell with a unified Live player home:
/// - Portrait Live tab (`直播`): docked edge-to-edge 16:9 player + compact
///   channel info/quality/favorite bar + underline groups with collapsible search
///   and list/2-col grid toggle
/// - Portrait Me tab (`我的`): subscription summary, settings, update check, and
///   a mini playback bar with play/pause and quick return to video
/// - Landscape fullscreen: brightness/volume vertical gestures, persistent clock,
///   quick channel slide-over, and quality picker overlay
class PhoneLiveShell extends StatefulWidget {
  const PhoneLiveShell({
    super.key,
    required this.app,
    required this.videoView,
    required this.showBufferingPill,
    this.isInPipMode = false,
    required this.onOpenSubscriptions,
    required this.onOpenSettings,
  });

  final AppController app;
  final Widget videoView;
  final bool showBufferingPill;
  final bool isInPipMode;
  final VoidCallback onOpenSubscriptions;
  final VoidCallback onOpenSettings;

  @override
  State<PhoneLiveShell> createState() => _PhoneLiveShellState();
}

class _PhoneLiveShellState extends State<PhoneLiveShell> {
  static const Duration _controlsAutoHideDelay = Duration(milliseconds: 3500);
  static const double _landscapeChannelItemExtent = 46.0;
  static const double _portraitChannelItemExtent = 60.0;

  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final ScrollController _landscapeChannelScrollCtrl = ScrollController();
  final ScrollController _portraitChannelScrollCtrl = ScrollController();

  bool _isLandscapeFullscreen = false;
  int _navIndex = 0; // 0: 直播, 1: 我的
  bool _gridMode = false;
  bool _searchExpanded = false;
  bool _portraitQualityOpen = false;
  int? _lastChannelId;
  bool _portraitControlsVisible = true;
  bool _landscapeControlsVisible = true;
  bool _landscapeDrawerOpen = false;
  bool _landscapeEpgOpen = false;
  bool _landscapeQualityOpen = false;
  bool _enteredLandscapeManually = false;
  bool _dragOnLeftSide = true;
  double _brightnessLevel = 1.0; // 0.25..1.0 overlay simulation
  String _gestureHudText = '';
  double? _gestureHudProgress;
  IconData _gestureHudIcon = Icons.volume_up_rounded;
  String _lastShownStatusNotice = '';
  Orientation? _lastOrientation;
  bool _pipSupported = false;
  String _lastPipConfigSig = '';
  DateTime? _pipExitGuardUntil;

  Timer? _gestureHudTimer;
  Timer? _portraitControlsHideTimer;
  Timer? _controlsHideTimer;
  Timer? _orientationUnlockTimer;
  Timer? _clockTimer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    widget.app.playback.addListener(_onPlaybackChanged);
    PlatformBridge.openPlayerSignal.addListener(_onOpenPlayerSignal);
    _lastShownStatusNotice = widget.app.playback.statusNotice;
    _lastChannelId = widget.app.playback.currentChannel?.id;
    if (_lastChannelId != null) {
      _schedulePortraitControlsHide();
      _scrollPortraitToActive();
    }
    _clockTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      final now = DateTime.now();
      if (mounted && (now.minute != _now.minute || now.hour != _now.hour)) {
        setState(() => _now = now);
      }
    });
    unawaited(_initPipSupport());
  }

  void _onOpenPlayerSignal() => _handlePendingOpenPlayer();

  void _handlePendingOpenPlayer({bool inBuildPhase = false}) {
    if (!mounted || !PlatformBridge.hasPendingOpenPlayer) return;
    if (widget.app.playback.currentChannel == null) return;
    if (!PlatformBridge.consumeOpenPlayerRequest()) return;
    if (_isLandscapeFullscreen) return;

    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    if (inBuildPhase) {
      _portraitControlsHideTimer?.cancel();
      _controlsHideTimer?.cancel();
      _landscapeDrawerOpen = false;
      _landscapeQualityOpen = false;
      _portraitQualityOpen = false;
      _enteredLandscapeManually = false;
      if (isLandscape) {
        _isLandscapeFullscreen = true;
        _landscapeControlsVisible = true;
        unawaited(PlatformBridge.setFullscreen(true));
        _scheduleControlsHide();
      } else {
        _navIndex = 0;
        _portraitControlsVisible = true;
        _schedulePortraitControlsHide();
        _scrollPortraitToActive();
      }
      _syncPipConfig();
      return;
    }

    if (isLandscape) {
      _enterLandscape(manualLock: false);
    } else {
      _switchToLiveTab();
    }
  }

  Future<void> _initPipSupport() async {
    final supported = await PlatformBridge.isPipSupported();
    if (!mounted) return;
    if (_pipSupported != supported) {
      setState(() => _pipSupported = supported);
    }
    _syncPipConfig();
  }

  @override
  void didUpdateWidget(covariant PhoneLiveShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.app.playback != widget.app.playback) {
      oldWidget.app.playback.removeListener(_onPlaybackChanged);
      widget.app.playback.addListener(_onPlaybackChanged);
      _lastShownStatusNotice = widget.app.playback.statusNotice;
      _lastChannelId = widget.app.playback.currentChannel?.id;
    }
    if (oldWidget.isInPipMode && !widget.isInPipMode) {
      _pipExitGuardUntil = DateTime.now().add(const Duration(milliseconds: 600));
    }
    _syncPipConfig();
  }

  void _onPlaybackChanged() {
    _handlePendingOpenPlayer();
    _syncPipConfig();

    final nextId = widget.app.playback.currentChannel?.id;
    if (nextId != _lastChannelId) {
      _lastChannelId = nextId;
      if (mounted && nextId != null && !_isLandscapeFullscreen && _navIndex == 0) {
        if (!_portraitControlsVisible) {
          setState(() => _portraitControlsVisible = true);
        }
        _schedulePortraitControlsHide();
        _scrollPortraitToActive();
      }
    }

    final notice = widget.app.playback.statusNotice;
    if (notice == _lastShownStatusNotice) return;
    _lastShownStatusNotice = notice;
    if (!mounted || notice.isEmpty) return;
    if ((_isLandscapeFullscreen || _navIndex == 0) &&
        !widget.app.playback.isDemoPlayback) {
      _showGestureHud(notice, Icons.swap_horiz_rounded);
    }
  }

  void _syncPipConfig() {
    if (!_pipSupported) return;
    final app = widget.app;
    final playback = app.playback;
    final ch = playback.currentChannel;
    final engine = playback.engineState;
    final autoEnter = app.settings.autoPipOnBackground &&
        (_isLandscapeFullscreen || _navIndex == 0) &&
        ch != null &&
        !playback.isDemoPlayback &&
        (engine.isPlaying || engine.isBuffering);
    final w = engine.diagnostics.width > 0 ? engine.diagnostics.width : 16;
    final h = engine.diagnostics.height > 0 ? engine.diagnostics.height : 9;
    final sig = '$autoEnter|${engine.isPlaying}|$w|$h';
    if (sig == _lastPipConfigSig) return;
    _lastPipConfigSig = sig;
    unawaited(
      PlatformBridge.setPipConfig(
        autoEnter: autoEnter,
        isPlaying: engine.isPlaying,
        aspectWidth: w,
        aspectHeight: h,
      ),
    );
  }

  Future<void> _enterPipManually() async {
    final playback = widget.app.playback;
    final engine = playback.engineState;
    final w = engine.diagnostics.width > 0 ? engine.diagnostics.width : 16;
    final h = engine.diagnostics.height > 0 ? engine.diagnostics.height : 9;
    final entered = await PlatformBridge.enterPictureInPicture(
      isPlaying: engine.isPlaying,
      aspectWidth: w,
      aspectHeight: h,
    );
    if (!entered && mounted) {
      _showGestureHud('当前设备不支持小窗播放', Icons.picture_in_picture_alt_rounded);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final orientation = MediaQuery.orientationOf(context);
    final prev = _lastOrientation;
    _lastOrientation = orientation;
    if (prev == null || prev == orientation) {
      _handlePendingOpenPlayer(inBuildPhase: true);
      return;
    }

    // Ignore orientation flips caused by entering or exiting PiP window.
    if (widget.isInPipMode ||
        (_pipExitGuardUntil != null &&
            DateTime.now().isBefore(_pipExitGuardUntil!))) {
      _handlePendingOpenPlayer(inBuildPhase: true);
      return;
    }

    if (prev == Orientation.portrait &&
        orientation == Orientation.landscape &&
        !_isLandscapeFullscreen &&
        _navIndex == 0 &&
        widget.app.playback.currentChannel != null) {
      _orientationUnlockTimer?.cancel();
      _portraitControlsHideTimer?.cancel();
      setState(() {
        _isLandscapeFullscreen = true;
        _enteredLandscapeManually = false;
        _portraitQualityOpen = false;
        _landscapeControlsVisible = true;
        _landscapeDrawerOpen = false;
        _landscapeEpgOpen = false;
        _landscapeQualityOpen = false;
      });
      unawaited(PlatformBridge.setFullscreen(true));
      _scheduleControlsHide();
      _syncPipConfig();
    } else if (prev == Orientation.landscape &&
        orientation == Orientation.portrait &&
        _isLandscapeFullscreen &&
        !_enteredLandscapeManually) {
      _controlsHideTimer?.cancel();
      setState(() {
        _isLandscapeFullscreen = false;
        _navIndex = 0;
        _landscapeDrawerOpen = false;
        _landscapeEpgOpen = false;
        _landscapeQualityOpen = false;
        _portraitControlsVisible = true;
      });
      unawaited(PlatformBridge.setFullscreen(false));
      _schedulePortraitControlsHide();
      _scrollPortraitToActive();
      _syncPipConfig();
    }
    _handlePendingOpenPlayer(inBuildPhase: true);
  }

  @override
  void dispose() {
    PlatformBridge.openPlayerSignal.removeListener(_onOpenPlayerSignal);
    widget.app.playback.removeListener(_onPlaybackChanged);
    _gestureHudTimer?.cancel();
    _portraitControlsHideTimer?.cancel();
    _controlsHideTimer?.cancel();
    _orientationUnlockTimer?.cancel();
    _clockTimer?.cancel();
    _searchCtrl.dispose();
    _searchFocusNode.dispose();
    _landscapeChannelScrollCtrl.dispose();
    _portraitChannelScrollCtrl.dispose();
    if (_isLandscapeFullscreen) {
      unawaited(PlatformBridge.setFullscreen(false));
    }
    unawaited(SystemChrome.setPreferredOrientations(const []));
    super.dispose();
  }

  void _switchToLiveTab() {
    _controlsHideTimer?.cancel();
    setState(() {
      _navIndex = 0;
      _portraitQualityOpen = false;
      _portraitControlsVisible = true;
    });
    if (widget.app.playback.currentChannel != null) {
      _schedulePortraitControlsHide();
      _scrollPortraitToActive();
    }
    _syncPipConfig();
  }

  void _onNavDestinationSelected(int idx) {
    if (idx == _navIndex) {
      if (idx == 0) _scrollPortraitToActive();
      return;
    }
    if (idx == 0) {
      _switchToLiveTab();
      return;
    }
    _portraitControlsHideTimer?.cancel();
    setState(() {
      _navIndex = idx;
      _portraitQualityOpen = false;
    });
    _syncPipConfig();
  }

  void _closeSearch() {
    _searchCtrl.clear();
    widget.app.setSearchQuery('');
    _searchFocusNode.unfocus();
    setState(() => _searchExpanded = false);
  }

  void _enterLandscape({bool manualLock = true}) {
    _portraitControlsHideTimer?.cancel();
    _orientationUnlockTimer?.cancel();
    setState(() {
      _isLandscapeFullscreen = true;
      _enteredLandscapeManually = manualLock;
      _portraitQualityOpen = false;
      _landscapeControlsVisible = true;
      _landscapeDrawerOpen = false;
      _landscapeEpgOpen = false;
      _landscapeQualityOpen = false;
    });
    unawaited(PlatformBridge.setFullscreen(true));
    if (manualLock) {
      unawaited(
        SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]),
      );
    }
    _scheduleControlsHide();
    _syncPipConfig();
  }

  void _exitLandscape() {
    _controlsHideTimer?.cancel();
    _orientationUnlockTimer?.cancel();
    setState(() {
      _isLandscapeFullscreen = false;
      _navIndex = 0;
      _landscapeDrawerOpen = false;
      _landscapeEpgOpen = false;
      _landscapeQualityOpen = false;
      _enteredLandscapeManually = false;
      _portraitControlsVisible = true;
    });
    unawaited(PlatformBridge.setFullscreen(false));
    unawaited(
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
      ]),
    );
    _orientationUnlockTimer = Timer(const Duration(milliseconds: 1500), () {
      if (mounted && !_isLandscapeFullscreen) {
        unawaited(SystemChrome.setPreferredOrientations(const []));
      }
    });
    _schedulePortraitControlsHide();
    _scrollPortraitToActive();
    _syncPipConfig();
  }

  void _openLandscapeDrawer() {
    final app = widget.app;
    final ch = app.playback.currentChannel;
    if (ch != null) {
      app.ensureChannelVisibleInFilter(ch);
      if (app.searchQuery.isEmpty &&
          (_searchCtrl.text.isNotEmpty || _searchExpanded)) {
        _searchCtrl.clear();
        _searchExpanded = false;
      }
    }
    _controlsHideTimer?.cancel();
    setState(() {
      _landscapeQualityOpen = false;
      _landscapeEpgOpen = false;
      _landscapeDrawerOpen = true;
    });
    _scrollLandscapeDrawerToActive();
  }

  void _openPortraitEpgSheet(BuildContext context) {
    final app = widget.app;
    final ch = app.playback.currentChannel;
    if (ch != null) {
      unawaited(app.selectGuideChannel(ch));
    }
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetCtx) => AnimatedBuilder(
        animation: app,
        builder: (_, _) => SizedBox(
          height: MediaQuery.sizeOf(sheetCtx).height * 0.72,
          child: EpgCatchupDrawer(
            controller: app,
            isEmbedded: true,
            onProgramSelected: (_) => Navigator.of(sheetCtx).pop(),
            onConfigureEpg: () {
              Navigator.of(sheetCtx).pop();
              widget.onOpenSubscriptions();
            },
          ),
        ),
      ),
    );
  }

  void _scrollLandscapeDrawerToActive() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_landscapeDrawerOpen ||
          !_landscapeChannelScrollCtrl.hasClients) {
        return;
      }
      final ch = widget.app.playback.currentChannel;
      if (ch == null) return;
      final idx =
          widget.app.filteredChannels.indexWhere((item) => item.id == ch.id);
      if (idx < 0) return;
      final pos = _landscapeChannelScrollCtrl.position;
      final target = (idx * _landscapeChannelItemExtent -
              pos.viewportDimension * 0.35)
          .clamp(0.0, pos.maxScrollExtent);
      _landscapeChannelScrollCtrl.jumpTo(target);
    });
  }

  void _scrollPortraitToActive() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _isLandscapeFullscreen ||
          _navIndex != 0 ||
          _gridMode ||
          !_portraitChannelScrollCtrl.hasClients) {
        return;
      }
      final ch = widget.app.playback.currentChannel;
      if (ch == null) return;
      final idx =
          widget.app.filteredChannels.indexWhere((item) => item.id == ch.id);
      if (idx < 0) return;
      final pos = _portraitChannelScrollCtrl.position;
      final target =
          (idx * _portraitChannelItemExtent - pos.viewportDimension * 0.35)
              .clamp(0.0, pos.maxScrollExtent);
      _portraitChannelScrollCtrl.jumpTo(target);
    });
  }

  void _schedulePortraitControlsHide() {
    _portraitControlsHideTimer?.cancel();
    _portraitControlsHideTimer = Timer(_controlsAutoHideDelay, () {
      if (mounted && !_isLandscapeFullscreen && _navIndex == 0) {
        setState(() => _portraitControlsVisible = false);
      }
    });
  }

  void _togglePortraitControls() {
    final nextVisible = !_portraitControlsVisible;
    setState(() => _portraitControlsVisible = nextVisible);
    if (nextVisible) {
      _schedulePortraitControlsHide();
    } else {
      _portraitControlsHideTimer?.cancel();
    }
  }

  void _scheduleControlsHide() {
    _controlsHideTimer?.cancel();
    _controlsHideTimer = Timer(_controlsAutoHideDelay, () {
      if (mounted &&
          _isLandscapeFullscreen &&
          !_landscapeDrawerOpen &&
          !_landscapeEpgOpen &&
          !_landscapeQualityOpen) {
        setState(() => _landscapeControlsVisible = false);
      }
    });
  }

  void _showGestureHud(
    String text,
    IconData icon, {
    double? progress,
  }) {
    setState(() {
      _gestureHudText = text;
      _gestureHudIcon = icon;
      _gestureHudProgress = progress?.clamp(0.0, 1.0);
    });
    _gestureHudTimer?.cancel();
    _gestureHudTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) {
        setState(() {
          _gestureHudText = '';
          _gestureHudProgress = null;
        });
      }
    });
  }

  String _clockLabel() {
    return '${_now.hour.toString().padLeft(2, '0')}:${_now.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isInPipMode) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            widget.videoView,
            if (widget.showBufferingPill)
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

    final child = _isLandscapeFullscreen
        ? _buildLandscapeFullscreen(context)
        : _buildPortraitMainScaffold(context);

    return PopScope(
      canPop: !_isLandscapeFullscreen &&
          !_portraitQualityOpen &&
          !_searchExpanded &&
          _navIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_isLandscapeFullscreen) {
          if (_landscapeQualityOpen) {
            setState(() => _landscapeQualityOpen = false);
            if (_landscapeControlsVisible) _scheduleControlsHide();
          } else if (_landscapeEpgOpen) {
            setState(() => _landscapeEpgOpen = false);
            if (_landscapeControlsVisible) _scheduleControlsHide();
          } else if (_landscapeDrawerOpen) {
            setState(() => _landscapeDrawerOpen = false);
            if (_landscapeControlsVisible) _scheduleControlsHide();
          } else {
            _exitLandscape();
          }
        } else if (_portraitQualityOpen) {
          setState(() => _portraitQualityOpen = false);
        } else if (_searchExpanded) {
          _closeSearch();
        } else if (_navIndex != 0) {
          _switchToLiveTab();
        }
      },
      child: child,
    );
  }

  // -----------------------------------------------------------
  // Unified Portrait Main Shell (`直播` + `我的`)
  // -----------------------------------------------------------
  Widget _buildPortraitMainScaffold(BuildContext context) {
    final c = AppTheme.colorsOf(context);
    final app = widget.app;
    final ch = app.playback.currentChannel;

    return Stack(
      children: [
        Scaffold(
          extendBody: true,
          backgroundColor: c.surface,
          body: AnimatedSwitcher(
            duration: AppMotion.resolve(context, AppMotion.fast),
            switchInCurve: AppMotion.standardCurve,
            switchOutCurve: Curves.easeInCubic,
            child: _navIndex == 1
                ? SafeArea(
                    key: const ValueKey('phone_tab_me'),
                    bottom: false,
                    child: Column(
                      children: [
                        Expanded(child: _buildMeTab(context, c)),
                        if (ch != null) _buildMiniPlayerBar(c, ch),
                      ],
                    ),
                  )
                : KeyedSubtree(
                    key: const ValueKey('phone_tab_live'),
                    child: _buildLiveTab(context, c),
                  ),
          ),
          bottomNavigationBar: FrostedSurface(
            isDock: true,
            borderRadius: BorderRadius.zero,
            showBorder: false,
            showTopHighlight: true,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: AppTheme.glassOf(context).hairline),
                ),
              ),
              child: NavigationBar(
                backgroundColor: Colors.transparent,
                height: 64,
                selectedIndex: _navIndex,
                onDestinationSelected: _onNavDestinationSelected,
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.live_tv_outlined),
                    selectedIcon: Icon(Icons.live_tv_rounded),
                    label: '直播',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.person_outline_rounded),
                    selectedIcon: Icon(Icons.person_rounded),
                    label: '我的',
                  ),
                ],
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: AnimatedSwitcher(
            duration: AppMotion.resolve(context, AppMotion.fast),
            transitionBuilder: AppMotion.fadeScaleTransition,
            child: _portraitQualityOpen
                ? QualitySwitcherOverlay(
                    key: const ValueKey('portrait_quality_overlay'),
                    controller: app,
                    onSelected: (idx) {
                      final selected =
                          ch != null && idx >= 0 && idx < ch.sources.length
                              ? ch.sources[idx].displayTag
                              : '';
                      if (selected.isNotEmpty) {
                        _showGestureHud(
                          '已切换画质：$selected',
                          Icons.high_quality_rounded,
                        );
                      }
                    },
                    onClose: () => setState(() => _portraitQualityOpen = false),
                  )
                : const SizedBox.shrink(
                    key: ValueKey('portrait_quality_overlay_closed'),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildLiveTab(BuildContext context, AppColors c) {
    final app = widget.app;
    final playback = app.playback;
    final ch = playback.currentChannel;

    return LayoutBuilder(
      builder: (context, constraints) {
        final bottomInset = MediaQuery.paddingOf(context).bottom;
        return Stack(
          children: [
            Column(
              children: [
                Container(
                  color: Colors.black,
                  child: SafeArea(
                    bottom: false,
                    child: ch != null
                        ? _buildPortraitVideoHeader(context, constraints, ch)
                        : _buildPortraitIdleBanner(c, constraints),
                  ),
                ),
                if (ch != null) _buildPortraitChannelInfoBar(c, ch),
                _buildGroupAndSearchBar(c),
                Expanded(
                  child: _buildChannelCollection(
                    c,
                    bottomPadding: bottomInset,
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _buildPortraitVideoHeader(
    BuildContext context,
    BoxConstraints constraints,
    Channel ch,
  ) {
    final playback = widget.app.playback;
    final src = playback.activeSource;
    final videoHeight = math.min(
      constraints.maxWidth * 9 / 16,
      math.max(180.0, constraints.maxHeight * 0.45),
    );
    final isPlaying = playback.engineState.isPlaying;

    return SizedBox(
      width: constraints.maxWidth,
      height: videoHeight,
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.videoView,
          Positioned.fill(
            child: GestureDetector(
              key: const Key('portrait_player_tap_area'),
              behavior: HitTestBehavior.opaque,
              onTap: _togglePortraitControls,
            ),
          ),
          if (widget.showBufferingPill)
            const Center(
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: Colors.white,
              ),
            ),
          Center(
            child: AnimatedSwitcher(
              duration: AppMotion.resolve(context, AppMotion.fast),
              transitionBuilder: AppMotion.fadeScaleTransition,
              child: _gestureHudText.isNotEmpty
                  ? IgnorePointer(
                      key: ValueKey(_gestureHudText),
                      child: FrostedSurface(
                        darkVideo: true,
                        blurSigma: 16,
                        borderRadius: BorderRadius.circular(16),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(_gestureHudIcon, color: Colors.white, size: 17),
                            const SizedBox(width: 6),
                            Text(
                              _gestureHudText,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : const SizedBox.shrink(
                      key: ValueKey('portrait_hud_none'),
                    ),
            ),
          ),
          if (_pipSupported && !playback.isDemoPlayback)
            Positioned(
              top: 6,
              right: 6,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: _portraitControlsVisible
                    ? IconButton(
                        key: const ValueKey('portrait_pip_button'),
                        tooltip: '小窗播放',
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.black45,
                        ),
                        icon: const Icon(
                          Icons.picture_in_picture_alt_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                        onPressed: () {
                          _schedulePortraitControlsHide();
                          unawaited(_enterPipManually());
                        },
                      )
                    : const SizedBox.shrink(
                        key: ValueKey('portrait_pip_hidden'),
                      ),
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              child: _portraitControlsVisible
                  ? Container(
                      key: const ValueKey('portrait_bottom_bar'),
                      padding: const EdgeInsets.fromLTRB(10, 14, 6, 6),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [
                            Colors.black54,
                            Colors.transparent,
                          ],
                        ),
                      ),
                      child: Row(
                        children: [
                          const LiveStatusPill(
                            isCatchup: false,
                            compact: true,
                          ),
                          if (src != null && src.displayTag.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            QualityBadge(
                              label: src.displayTag,
                              compact: true,
                              onDarkVideo: true,
                            ),
                          ],
                          const SizedBox(width: 6),
                          Expanded(
                            child: StreamTelemetryPill(
                              diagnostics: playback.engineState.diagnostics,
                              onDarkVideo: true,
                            ),
                          ),
                          IconButton(
                            key: const Key('portrait_play_pause_button'),
                            tooltip: isPlaying ? '暂停' : '播放',
                            visualDensity: VisualDensity.compact,
                            style: IconButton.styleFrom(
                              backgroundColor: Colors.black45,
                            ),
                            icon: Icon(
                              isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              color: Colors.white,
                              size: 20,
                            ),
                            onPressed: () {
                              _schedulePortraitControlsHide();
                              unawaited(playback.togglePlayPause());
                            },
                          ),
                          const SizedBox(width: 4),
                          IconButton(
                            tooltip: '全屏播放',
                            visualDensity: VisualDensity.compact,
                            style: IconButton.styleFrom(
                              backgroundColor: Colors.black45,
                            ),
                            icon: const Icon(
                              Icons.fullscreen_rounded,
                              color: Colors.white,
                              size: 22,
                            ),
                            onPressed: () => _enterLandscape(manualLock: true),
                          ),
                        ],
                      ),
                    )
                  : const SizedBox.shrink(
                      key: ValueKey('portrait_bottom_bar_hidden'),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPortraitIdleBanner(AppColors c, BoxConstraints constraints) {
    final app = widget.app;
    final hasRecent = app.recentChannels.isNotEmpty;
    final target = hasRecent
        ? app.recentChannels.first
        : (app.allChannels.isNotEmpty ? app.allChannels.first : null);
    final stageHeight = math.min(
      constraints.maxWidth * 9 / 16,
      math.max(180.0, constraints.maxHeight * 0.45),
    );
    final activeSub = app.activeSubscription;
    final probe = app.activeServerStatus;
    final isOnline =
        activeSub?.isDemo == true || (probe?.reachable == true && probe?.isReady == true);

    final quickPicks = <Channel>[];
    final seenIds = <int?>{};
    void addQuick(Channel ch) {
      if (target != null && ch.id == target.id) return;
      if (ch.id != null && !seenIds.add(ch.id)) return;
      if (quickPicks.length < 3) quickPicks.add(ch);
    }

    for (final ch in app.recentChannels) {
      addQuick(ch);
    }
    for (final ch in app.allChannels.where((e) => e.isFavorite)) {
      addQuick(ch);
    }
    for (final ch in app.allChannels) {
      addQuick(ch);
    }

    final targetEpg = target != null ? app.currentProgramFor(target) : null;

    return Container(
      key: const Key('portrait_idle_banner'),
      height: stageHeight,
      width: double.infinity,
      decoration: BoxDecoration(
        color: const Color(0xFF0C0E14),
        gradient: RadialGradient(
          center: const Alignment(0, -0.35),
          radius: 1.1,
          colors: [
            Color.lerp(const Color(0xFF0C0E14), c.primary, 0.24)!,
            Color.lerp(const Color(0xFF0C0E14), c.tertiary, 0.08)!,
            const Color(0xFF0C0E14),
          ],
          stops: const [0.0, 0.55, 1.0],
        ),
      ),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top status strip
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: activeSub?.isDemo == true
                      ? c.uhdGold
                      : (isOnline ? c.online : Colors.white54),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  activeSub != null
                      ? '${activeSub.name} · ${app.allChannels.length} 台'
                      : '${app.allChannels.length} 个频道就绪',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: Colors.white70,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Material(
                color: Colors.white.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(999),
                child: InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: widget.onOpenSubscriptions,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    child: Text(
                      '换源',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const Spacer(),
          // Center frosted hero play card
          if (target != null)
            FrostedSurface(
              darkVideo: true,
              blurSigma: 14,
              borderRadius: BorderRadius.circular(18),
              tintColor: Colors.white.withValues(alpha: 0.08),
              padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
              child: Row(
                children: [
                  ChannelLogo(
                    name: target.name,
                    logoUrl: target.logoUrl,
                    epgIconUrl: app.epgIconFor(target),
                    width: 44,
                    height: 34,
                    borderRadius: 9,
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          hasRecent ? '继续上次观看' : '选择一个频道开始观看',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: c.primary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 1),
                        Text(
                          target.name,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          targetEpg?.title.isNotEmpty == true
                              ? targetEpg!.title
                              : 'CH ${target.channelNumber.toString().padLeft(2, '0')} · ${target.groupTitle}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: Colors.white60,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    key: const Key('portrait_idle_play_button'),
                    style: FilledButton.styleFrom(
                      backgroundColor: c.primary,
                      foregroundColor: c.onPrimary,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      minimumSize: const Size(0, 36),
                    ),
                    onPressed: () => unawaited(app.playChannel(target)),
                    icon: const Icon(Icons.play_arrow_rounded, size: 18),
                    label: Text(
                      hasRecent ? '继续播放' : '立即播放',
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ),
                ],
              ),
            )
          else
            const Center(
              child: Text(
                '选择一个频道开始观看',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
          const Spacer(),
          // Bottom quick channel pills
          if (stageHeight >= 205 && quickPicks.isNotEmpty)
            SizedBox(
              height: 28,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: quickPicks.length,
                separatorBuilder: (_, _) => const SizedBox(width: 6),
                itemBuilder: (_, idx) {
                  final ch = quickPicks[idx];
                  return Material(
                    color: Colors.white.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(999),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => unawaited(app.playChannel(ch)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Center(
                          child: Text(
                            ch.name,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: Colors.white,
                              fontWeight: FontWeight.w500,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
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
    );
  }

  Widget _buildPortraitChannelInfoBar(AppColors c, Channel ch) {
    final app = widget.app;
    final src = app.playback.activeSource;
    final epg = app.currentProgramFor(ch);
    final isFav = ch.isFavorite;
    final hasMultiQuality = ch.sources.length > 1;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      decoration: BoxDecoration(
        color: c.surfaceLow,
        border: Border(bottom: BorderSide(color: c.outlineVariant)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ch.name,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: c.onSurface,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 1),
                Text(
                  epg?.title.isNotEmpty == true
                      ? epg!.title
                      : 'CH ${ch.channelNumber.toString().padLeft(2, '0')} · ${ch.groupTitle}',
                  style: TextStyle(
                    fontSize: 12,
                    color: c.onSurfaceVar,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (src != null && src.displayTag.isNotEmpty) ...[
            const SizedBox(width: 8),
            if (hasMultiQuality)
              Material(
                color: c.primaryContainer,
                borderRadius: BorderRadius.circular(999),
                child: InkWell(
                  key: const Key('portrait_quality_pill'),
                  borderRadius: BorderRadius.circular(999),
                  onTap: () => setState(() => _portraitQualityOpen = true),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          src.displayTag,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: c.onPrimaryContainer,
                          ),
                        ),
                        const SizedBox(width: 1),
                        Icon(
                          Icons.arrow_drop_down_rounded,
                          size: 15,
                          color: c.onPrimaryContainer,
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else
              QualityBadge(label: src.displayTag),
          ],
          const SizedBox(width: 4),
          IconButton(
            key: const Key('portrait_epg_button'),
            tooltip: '节目单与回看',
            visualDensity: VisualDensity.compact,
            style: IconButton.styleFrom(
              backgroundColor: c.surfaceContainer,
            ),
            icon: Icon(
              Icons.event_note_rounded,
              color: c.onSurfaceVar,
              size: 19,
            ),
            onPressed: () => _openPortraitEpgSheet(context),
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: isFav ? '取消收藏' : '收藏频道',
            visualDensity: VisualDensity.compact,
            style: IconButton.styleFrom(
              backgroundColor: c.surfaceContainer,
            ),
            icon: Icon(
              isFav ? Icons.star_rounded : Icons.star_outline_rounded,
              color: isFav ? c.primary : c.onSurfaceVar,
              size: 20,
            ),
            onPressed: () => app.toggleFavorite(ch),
          ),
        ],
      ),
    );
  }

  Widget _buildGroupAndSearchBar(AppColors c) {
    final app = widget.app;
    final showSearch = _searchExpanded || _searchCtrl.text.isNotEmpty;

    final glass = AppTheme.glassOf(context);
    return Container(
      height: 44,
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: glass.hairline)),
      ),
      child: AnimatedSwitcher(
        duration: AppMotion.resolve(context, AppMotion.fast),
        switchInCurve: AppMotion.standardCurve,
        child: showSearch
            ? Padding(
                key: const ValueKey('live_search_row'),
                padding: const EdgeInsets.fromLTRB(12, 5, 6, 5),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      height: 34,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: c.surfaceContainer,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.search_rounded,
                            size: 17,
                            color: c.onSurfaceVar,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: TextField(
                              key: const Key('live_search_field'),
                              controller: _searchCtrl,
                              focusNode: _searchFocusNode,
                              style: TextStyle(
                                fontSize: 13,
                                color: c.onSurface,
                              ),
                              decoration: InputDecoration(
                                filled: false,
                                isDense: true,
                                hintText: '搜索频道或台号...',
                                hintStyle: TextStyle(
                                  fontSize: 12.5,
                                  color: c.onSurfaceVar,
                                ),
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                contentPadding: EdgeInsets.zero,
                              ),
                              onChanged: (v) {
                                app.setSearchQuery(v);
                                setState(() {});
                              },
                            ),
                          ),
                          if (_searchCtrl.text.isNotEmpty)
                            InkWell(
                              onTap: () {
                                _searchCtrl.clear();
                                app.setSearchQuery('');
                                setState(() {});
                              },
                              child: Icon(
                                Icons.close_rounded,
                                size: 16,
                                color: c.onSurfaceVar,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _closeSearch,
                    child: const Text('取消'),
                  ),
                ],
              ),
            )
          : Row(
              key: const ValueKey('live_groups_row'),
              children: [
                Expanded(
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    itemCount: app.groups.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 16),
                    itemBuilder: (context, idx) {
                      final g = app.groups[idx];
                      final selected = g == app.selectedGroup;
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => app.selectGroup(g),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            AnimatedDefaultTextStyle(
                              duration: AppMotion.resolve(
                                context,
                                AppMotion.fast,
                              ),
                              curve: AppMotion.standardCurve,
                              style: Theme.of(context)
                                  .textTheme
                                  .labelLarge!
                                  .copyWith(
                                    fontSize: 13,
                                    fontWeight: selected
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                    color: selected ? c.primary : c.onSurfaceVar,
                                  ),
                              child: Text(g),
                            ),
                            const SizedBox(height: 8),
                            AnimatedContainer(
                              duration: AppMotion.resolve(
                                context,
                                AppMotion.standard,
                              ),
                              curve: AppMotion.emphasizedCurve,
                              height: 2.5,
                              width: selected ? 20 : 0,
                              decoration: BoxDecoration(
                                color: c.primary,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                IconButton(
                  key: const Key('live_search_toggle'),
                  tooltip: '搜索频道',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    Icons.search_rounded,
                    size: 20,
                    color: c.onSurfaceVar,
                  ),
                  onPressed: () {
                    setState(() => _searchExpanded = true);
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted && _searchExpanded) {
                        _searchFocusNode.requestFocus();
                      }
                    });
                  },
                ),
                IconButton(
                  key: const Key('live_grid_toggle'),
                  tooltip: _gridMode ? '切换列表视图' : '切换网格视图',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    _gridMode
                        ? Icons.view_list_rounded
                        : Icons.grid_view_rounded,
                    size: 20,
                    color: c.onSurfaceVar,
                  ),
                  onPressed: () {
                    final next = !_gridMode;
                    setState(() => _gridMode = next);
                    if (!next) _scrollPortraitToActive();
                  },
                ),
                const SizedBox(width: 4),
              ],
            ),
      ),
    );
  }

  Widget _buildChannelCollection(AppColors c, {double bottomPadding = 0}) {
    final app = widget.app;
    final channels = app.filteredChannels;
    final activeId = app.playback.currentChannel?.id;
    final isSearching = _searchCtrl.text.trim().isNotEmpty;

    Widget collection;
    if (channels.isEmpty) {
      final emptyMsg = isSearching
          ? '未找到匹配的频道'
          : app.selectedGroup == '收藏'
              ? '还没有收藏的频道'
              : '当前分组暂无频道';
      collection = Center(
        key: const ValueKey('phone_collection_empty'),
        child: Text(
          emptyMsg,
          style: TextStyle(fontSize: 13, color: c.onSurfaceVar),
        ),
      );
    } else if (_gridMode) {
      collection = GridView.builder(
        key: const ValueKey('phone_collection_grid'),
        padding: EdgeInsets.fromLTRB(12, 12, 12, 84 + bottomPadding),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.48,
        ),
        itemCount: channels.length,
        itemBuilder: (context, idx) {
          final ch = channels[idx];
          final isActive = ch.id == activeId;
          final q = isActive
              ? (app.playback.activeSource?.displayTag ?? '')
              : (ch.primarySource?.displayTag ?? '');
          return GlassCard(
            borderRadius: 16,
            color: isActive ? c.primaryContainer : null,
            padding: const EdgeInsets.all(12),
            onTap: () => unawaited(app.playChannel(ch)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    ChannelLogo(
                      name: ch.name,
                      logoUrl: ch.logoUrl,
                      epgIconUrl: app.epgIconFor(ch),
                      width: 34,
                      height: 28,
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (q.isNotEmpty)
                          Text(
                            q,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: isActive
                                  ? c.onPrimaryContainer
                                  : c.primary,
                            ),
                          ),
                        const SizedBox(width: 2),
                        InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () => unawaited(app.toggleFavorite(ch)),
                          child: Padding(
                            padding: const EdgeInsets.all(2),
                            child: Icon(
                              ch.isFavorite
                                  ? Icons.star_rounded
                                  : Icons.star_outline_rounded,
                              size: 16,
                              color: ch.isFavorite
                                  ? c.primary
                                  : (isActive
                                      ? c.onPrimaryContainer
                                          .withValues(alpha: 0.65)
                                      : c.onSurfaceVar
                                          .withValues(alpha: 0.6)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ch.name,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: isActive
                            ? c.onPrimaryContainer
                            : c.onSurface,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      app.currentProgramFor(ch)?.title ?? ch.groupTitle,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: isActive
                            ? c.onPrimaryContainer.withValues(alpha: 0.78)
                            : c.onSurfaceVar,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      );
    } else {
      collection = ListView.builder(
        key: const ValueKey('phone_collection_list'),
        controller: _portraitChannelScrollCtrl,
        itemExtent: _portraitChannelItemExtent,
        padding: EdgeInsets.fromLTRB(10, 6, 10, 80 + bottomPadding),
        itemCount: channels.length,
        itemBuilder: (context, idx) {
          final ch = channels[idx];
          final isActive = ch.id == activeId;
          final epg = app.currentProgramFor(ch);
          final q = isActive
              ? (app.playback.activeSource?.displayTag ?? '')
              : (ch.primarySource?.displayTag ?? '');

          return Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: AnimatedContainer(
              duration: AppMotion.resolve(context, AppMotion.fast),
              curve: AppMotion.standardCurve,
              decoration: BoxDecoration(
                color: isActive ? c.primaryContainer : Colors.transparent,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Material(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => unawaited(app.playChannel(ch)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    child: Row(
                      children: [
                        ChannelLogo(
                          name: ch.name,
                          logoUrl: ch.logoUrl,
                          epgIconUrl: app.epgIconFor(ch),
                          width: 38,
                          height: 30,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                ch.name,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: isActive
                                      ? c.onPrimaryContainer
                                      : c.onSurface,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 1),
                              Text(
                                epg?.title.isNotEmpty == true
                                    ? epg!.title
                                    : 'CH ${ch.channelNumber.toString().padLeft(2, '0')} · ${ch.groupTitle}',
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
                        if (q.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Text(
                            q,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: isActive
                                  ? c.onPrimaryContainer
                                  : c.onSurfaceVar,
                            ),
                          ),
                        ],
                        IconButton(
                          tooltip: ch.isFavorite ? '取消收藏' : '收藏频道',
                          visualDensity: VisualDensity.compact,
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          padding: EdgeInsets.zero,
                          icon: Icon(
                            ch.isFavorite
                                ? Icons.star_rounded
                                : Icons.star_outline_rounded,
                            size: 18,
                            color: ch.isFavorite
                                ? c.primary
                                : (isActive
                                    ? c.onPrimaryContainer
                                        .withValues(alpha: 0.65)
                                    : c.onSurfaceVar.withValues(alpha: 0.6)),
                          ),
                          onPressed: () => unawaited(app.toggleFavorite(ch)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
    }

    return AnimatedSwitcher(
      duration: AppMotion.resolve(context, AppMotion.fast),
      switchInCurve: AppMotion.standardCurve,
      child: collection,
    );
  }

  Widget _buildMiniPlayerBar(AppColors c, Channel activeCh) {
    final app = widget.app;
    final playback = app.playback;
    final engine = playback.engineState;
    final isPlaying = engine.isPlaying;
    final isLiveActive = isPlaying || engine.isBuffering || playback.isDemoPlayback;
    final epg = app.currentProgramFor(activeCh);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        12,
        4,
        12,
        78 + MediaQuery.paddingOf(context).bottom,
      ),
      child: FrostedSurface(
        key: const Key('me_mini_player_bar'),
        isDock: true,
        blurSigma: 16,
        borderRadius: BorderRadius.circular(18),
        shadows: [
          BoxShadow(
            color: Colors.black.withValues(alpha: c.isDark ? 0.30 : 0.08),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: _switchToLiveTab,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              child: Row(
                children: [
                  ChannelLogo(
                    name: activeCh.name,
                    logoUrl: activeCh.logoUrl,
                    epgIconUrl: app.epgIconFor(activeCh),
                    width: 38,
                    height: 30,
                    borderRadius: 8,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 6.5,
                              height: 6.5,
                              decoration: BoxDecoration(
                                color: isLiveActive ? c.live : c.onSurfaceVar,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '${isLiveActive ? "正在播放" : "已暂停"} · ${activeCh.name}',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: c.onSurface,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        if (epg != null && epg.title.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 1),
                            child: Text(
                              epg.title,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: c.onSurfaceVar,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const Key('mini_player_play_pause'),
                    tooltip: isPlaying ? '暂停' : '播放',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      color: c.onSurface,
                      size: 22,
                    ),
                    onPressed: () => unawaited(playback.togglePlayPause()),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4.5,
                    ),
                    decoration: BoxDecoration(
                      color: c.primaryContainer,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '回到画面',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: c.onPrimaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMeTab(BuildContext context, AppColors c) {
    final app = widget.app;
    final active = app.activeSubscription;
    final probe = app.activeServerStatus;
    final chExists = app.playback.currentChannel != null;

    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        chExists ? 16 : 84 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        Text(
          '我的',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            color: c.onSurface,
          ),
        ),
        const SizedBox(height: 16),
        GlassCard(
          borderRadius: 18,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.dns_rounded, color: c.primary, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      active?.name ?? '尚未配置订阅',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: c.onSurface,
                      ),
                    ),
                  ),
                  if (active != null && !active.isDemo)
                    Text(
                      probe != null && probe.reachable && probe.isReady
                          ? '在线 ${probe.latencyMs}ms'
                          : '待检测',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: (probe != null && probe.reachable && probe.isReady)
                            ? c.online
                            : c.onSurfaceVar,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '共 ${app.allChannels.length} 个频道 · 收藏 ${app.allChannels.where((e) => e.isFavorite).length} 个',
                style: TextStyle(fontSize: 12.5, color: c.onSurfaceVar),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        GlassCard(
          borderRadius: 18,
          child: Column(
            children: [
              ListTile(
                leading: Icon(Icons.playlist_play_rounded, color: c.primary),
                title: const Text('订阅与局域网网关'),
                subtitle: const Text('配置 IPTV Manager / rtp2httpd / M3U'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: widget.onOpenSubscriptions,
              ),
              Divider(height: 1, color: c.outlineVariant),
              ListTile(
                leading: Icon(
                  c.isDark ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
                  color: c.primary,
                ),
                title: const Text('外观主题'),
                subtitle: Text(
                  '${app.settings.themeModePref.label} · ${app.settings.surfaceMaterial.label}',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () {
                  final next = c.isDark
                      ? AppThemeModePref.light
                      : AppThemeModePref.dark;
                  unawaited(
                    app.updateSettings(
                      app.settings.copyWith(themeModePref: next),
                    ),
                  );
                },
              ),
              Divider(height: 1, color: c.outlineVariant),
              ListTile(
                leading: Icon(Icons.settings_rounded, color: c.primary),
                title: const Text('系统设置'),
                subtitle: const Text('解码、材质、画质合并与备份'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: widget.onOpenSettings,
              ),
              Divider(height: 1, color: c.outlineVariant),
              Builder(
                builder: (_) {
                  final last = app.lastUpdateResult;
                  final hasUpdate = last?.hasUpdate == true;
                  final isChecking = app.isCheckingUpdate;
                  final subtitleText = isChecking
                      ? '正在检查更新…'
                      : hasUpdate && last != null
                          ? '发现新版本 ${last.displayLatestVersion}'
                          : last?.status == UpdateCheckStatus.upToDate
                              ? '当前已是最新版本'
                              : '当前版本 ${app.appVersion.displayVersion}';

                  return ListTile(
                    leading: Icon(
                      hasUpdate
                          ? Icons.new_releases_rounded
                          : Icons.system_update_outlined,
                      color: c.primary,
                    ),
                    title: const Text('检查版本更新'),
                    subtitle: Text(
                      subtitleText,
                      style: TextStyle(
                        color: hasUpdate ? c.primary : null,
                      ),
                    ),
                    trailing: isChecking
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (hasUpdate && last != null)
                                Container(
                                  margin: const EdgeInsets.only(right: 4),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: c.primaryContainer,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    last.displayLatestVersion,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: c.onPrimaryContainer,
                                    ),
                                  ),
                                ),
                              const Icon(Icons.chevron_right_rounded),
                            ],
                          ),
                    onTap: isChecking
                        ? null
                        : () {
                            if (hasUpdate && last != null) {
                              unawaited(
                                showUpdateResultDialog(context, app, last),
                              );
                            } else {
                              unawaited(runManualUpdateCheck(context, app));
                            }
                          },
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Center(
          child: Text(
            'LanTV ${app.appVersion.detailedVersion}',
            style: TextStyle(fontSize: 12, color: c.onSurfaceVar),
          ),
        ),
      ],
    );
  }

  // -----------------------------------------------------------
  // Landscape Immersive Fullscreen with Gestures
  // -----------------------------------------------------------
  Widget _buildLandscapeFullscreen(BuildContext context) {
    final app = widget.app;
    final playback = app.playback;
    final ch = playback.currentChannel;
    final src = playback.activeSource;

    return Scaffold(
      backgroundColor: Colors.black,
      body: LayoutBuilder(
        builder: (context, constraints) {
          return Stack(
            fit: StackFit.expand,
            children: [
              widget.videoView,

              // Brightness dimming overlay
              IgnorePointer(
                child: ColoredBox(
                  color: Colors.black.withValues(
                    alpha: (1.0 - _brightnessLevel).clamp(0.0, 0.72),
                  ),
                ),
              ),

              // Gesture detector (tap to toggle controls, left swipe brightness, right swipe volume)
              GestureDetector(
                key: const Key('landscape_player_tap_area'),
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (_landscapeQualityOpen) {
                    setState(() => _landscapeQualityOpen = false);
                    if (_landscapeControlsVisible) _scheduleControlsHide();
                    return;
                  }
                  if (_landscapeEpgOpen) {
                    setState(() => _landscapeEpgOpen = false);
                    if (_landscapeControlsVisible) _scheduleControlsHide();
                    return;
                  }
                  if (_landscapeDrawerOpen) {
                    setState(() => _landscapeDrawerOpen = false);
                    if (_landscapeControlsVisible) _scheduleControlsHide();
                    return;
                  }
                  setState(
                    () =>
                        _landscapeControlsVisible = !_landscapeControlsVisible,
                  );
                  if (_landscapeControlsVisible) {
                    _scheduleControlsHide();
                  } else {
                    _controlsHideTimer?.cancel();
                  }
                },
                onVerticalDragStart: (details) {
                  _dragOnLeftSide =
                      details.localPosition.dx < constraints.maxWidth / 2;
                },
                onVerticalDragUpdate: (details) {
                  final delta = -details.delta.dy / 180.0;
                  if (_dragOnLeftSide) {
                    _brightnessLevel =
                        (_brightnessLevel + delta).clamp(0.28, 1.0);
                    _showGestureHud(
                      '亮度 ${(_brightnessLevel * 100).round()}%',
                      Icons.brightness_6_rounded,
                      progress: (_brightnessLevel - 0.28) / 0.72,
                    );
                  } else {
                    final nextVol =
                        (playback.engineState.volume + delta * 100)
                            .clamp(0.0, 100.0);
                    playback.setVolume(nextVol);
                    _showGestureHud(
                      '音量 ${nextVol.round()}%',
                      nextVol <= 0.5
                          ? Icons.volume_off_rounded
                          : Icons.volume_up_rounded,
                      progress: nextVol / 100.0,
                    );
                  }
                },
              ),

              if (widget.showBufferingPill)
                const Center(
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: Colors.white,
                  ),
                ),

              Center(
                child: AnimatedSwitcher(
                  duration: AppMotion.resolve(context, AppMotion.fast),
                  transitionBuilder: AppMotion.fadeScaleTransition,
                  child: _gestureHudText.isNotEmpty
                      ? IgnorePointer(
                          key: ValueKey('landscape_hud_$_gestureHudText'),
                          child: FrostedSurface(
                            darkVideo: true,
                            blurSigma: 16,
                            borderRadius: BorderRadius.circular(18),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 12,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      _gestureHudIcon,
                                      color: Colors.white,
                                      size: 20,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      _gestureHudText,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                        fontFeatures: [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                if (_gestureHudProgress != null) ...[
                                  const SizedBox(height: 8),
                                  SizedBox(
                                    width: 132,
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(3),
                                      child: LinearProgressIndicator(
                                        value: _gestureHudProgress!,
                                        minHeight: 4,
                                        backgroundColor:
                                            Colors.white.withValues(alpha: 0.22),
                                        valueColor:
                                            AlwaysStoppedAnimation<Color>(
                                          AppTheme.darkColors.primary,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        )
                      : const SizedBox.shrink(
                          key: ValueKey('landscape_hud_none'),
                        ),
                ),
              ),

              // Top & Bottom minimal bars
              if (_landscapeControlsVisible) ...[
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(12, 10, 16, 14),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.black87, Colors.transparent],
                      ),
                    ),
                    child: SafeArea(
                      bottom: false,
                      child: Row(
                        children: [
                          IconButton(
                            icon: const Icon(
                              Icons.arrow_back_rounded,
                              color: Colors.white,
                            ),
                            onPressed: _exitLandscape,
                          ),
                          Expanded(
                            child: Text(
                              ch?.name ?? 'LanTV',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (app.settings.showTvClock)
                            const SizedBox(width: 68),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [Colors.black87, Colors.transparent],
                      ),
                    ),
                    child: SafeArea(
                      top: false,
                      child: Row(
                        children: [
                          FilledButton.tonal(
                            style: FilledButton.styleFrom(
                              backgroundColor:
                                  Colors.white.withValues(alpha: 0.16),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              minimumSize: const Size(0, 36),
                            ),
                            onPressed: () {
                              app.playRelativeChannel(1);
                              _scheduleControlsHide();
                            },
                            child: const Text('下一台'),
                          ),
                          const SizedBox(width: 8),
                          if (src != null && src.displayTag.isNotEmpty)
                            Flexible(
                              child: FilledButton.tonal(
                                style: FilledButton.styleFrom(
                                  backgroundColor:
                                      Colors.white.withValues(alpha: 0.16),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 8,
                                  ),
                                  minimumSize: const Size(0, 36),
                                ),
                                onPressed: () {
                                  if (ch != null && ch.sources.length > 1) {
                                    _controlsHideTimer?.cancel();
                                    setState(() {
                                      _landscapeDrawerOpen = false;
                                      _landscapeEpgOpen = false;
                                      _landscapeQualityOpen =
                                          !_landscapeQualityOpen;
                                    });
                                    if (!_landscapeQualityOpen) {
                                      _scheduleControlsHide();
                                    }
                                  } else {
                                    _showGestureHud(
                                      '当前频道仅有一路直播源',
                                      Icons.high_quality_rounded,
                                    );
                                    _scheduleControlsHide();
                                  }
                                },
                                child: Text(
                                  ch != null && ch.sources.length > 1
                                      ? '${src.displayTag} ▾'
                                      : src.displayTag,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          const Spacer(),
                          FilledButton.tonal(
                            style: FilledButton.styleFrom(
                              backgroundColor:
                                  Colors.white.withValues(alpha: 0.16),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              minimumSize: const Size(0, 36),
                            ),
                            onPressed: () {
                              if (_landscapeEpgOpen) {
                                setState(() => _landscapeEpgOpen = false);
                                if (_landscapeControlsVisible) {
                                  _scheduleControlsHide();
                                }
                              } else {
                                if (ch != null) {
                                  unawaited(app.selectGuideChannel(ch));
                                }
                                _controlsHideTimer?.cancel();
                                setState(() {
                                  _landscapeQualityOpen = false;
                                  _landscapeDrawerOpen = false;
                                  _landscapeEpgOpen = true;
                                });
                              }
                            },
                            child: const Text('节目单'),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.tonal(
                            style: FilledButton.styleFrom(
                              backgroundColor:
                                  Colors.white.withValues(alpha: 0.2),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              minimumSize: const Size(0, 36),
                            ),
                            onPressed: () {
                              if (_landscapeDrawerOpen) {
                                setState(() => _landscapeDrawerOpen = false);
                                if (_landscapeControlsVisible) {
                                  _scheduleControlsHide();
                                }
                              } else {
                                _openLandscapeDrawer();
                              }
                            },
                            child: const Text('选台'),
                          ),
                          const SizedBox(width: 4),
                          if (_pipSupported && !playback.isDemoPlayback)
                            IconButton(
                              tooltip: '小窗播放',
                              icon: const Icon(
                                Icons.picture_in_picture_alt_rounded,
                                color: Colors.white,
                              ),
                              onPressed: _enterPipManually,
                            ),
                          IconButton(
                            tooltip: '退出全屏',
                            icon: const Icon(
                              Icons.fullscreen_exit_rounded,
                              color: Colors.white,
                            ),
                            onPressed: _exitLandscape,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],

              // Persistent top-right clock during landscape playback
              if (app.settings.showTvClock &&
                  !widget.isInPipMode &&
                  !_landscapeDrawerOpen &&
                  !_landscapeEpgOpen &&
                  !_landscapeQualityOpen)
                Positioned(
                  top: 0,
                  right: 0,
                  child: IgnorePointer(
                    child: SafeArea(
                      left: false,
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(0, 14, 18, 0),
                        child: FrostedSurface(
                          key: const Key('landscape_persistent_clock'),
                          darkVideo: true,
                          blurSigma: 12,
                          borderRadius: BorderRadius.circular(10),
                          tintColor: Colors.black.withValues(alpha: 0.34),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          child: Text(
                            _clockLabel(),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              fontFeatures: [FontFeature.tabularFigures()],
                              shadows: [
                                Shadow(
                                  color: Colors.black87,
                                  blurRadius: 6,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

              // Right-side quick channel slide-over
              Positioned(
                top: 0,
                bottom: 0,
                right: 0,
                width: 248,
                child: AnimatedSwitcher(
                  duration: AppMotion.resolve(context, AppMotion.standard),
                  transitionBuilder: AppMotion.slideFromRightTransition,
                  child: _landscapeDrawerOpen
                      ? FrostedSurface(
                          key: const ValueKey('landscape_channel_drawer'),
                          darkVideo: true,
                          borderRadius: const BorderRadius.horizontal(
                            left: Radius.circular(20),
                          ),
                          showBorder: true,
                          padding: const EdgeInsets.all(12),
                          child: SafeArea(
                            left: false,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Text(
                                      '快速选台',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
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
                                          () => _landscapeDrawerOpen = false,
                                        );
                                        if (_landscapeControlsVisible) {
                                          _scheduleControlsHide();
                                        }
                                      },
                                    ),
                                  ],
                                ),
                                Expanded(
                                  child: ListView.builder(
                                    controller: _landscapeChannelScrollCtrl,
                                    itemExtent: _landscapeChannelItemExtent,
                                    itemCount: app.filteredChannels.length,
                                    itemBuilder: (context, idx) {
                                      final item = app.filteredChannels[idx];
                                      final active = item.id == ch?.id;
                                      return Padding(
                                        padding:
                                            const EdgeInsets.only(bottom: 4),
                                        child: Material(
                                          color: active
                                              ? Colors.white
                                              : Colors.transparent,
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          child: InkWell(
                                            borderRadius:
                                                BorderRadius.circular(10),
                                            onTap: () => app.playChannel(item),
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 10,
                                              ),
                                              child: Align(
                                                alignment: Alignment.centerLeft,
                                                child: Text(
                                                  item.name,
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: active
                                                        ? FontWeight.w700
                                                        : FontWeight.w500,
                                                    color: active
                                                        ? Colors.black
                                                        : Colors.white,
                                                  ),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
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
                          ),
                        )
                      : const SizedBox.shrink(
                          key: ValueKey('landscape_channel_drawer_none'),
                        ),
                ),
              ),

              // Right-side translucent EPG slide-over in landscape fullscreen
              Positioned(
                top: 0,
                bottom: 0,
                right: 0,
                width: 304,
                child: AnimatedSwitcher(
                  duration: AppMotion.resolve(context, AppMotion.standard),
                  transitionBuilder: AppMotion.slideFromRightTransition,
                  child: _landscapeEpgOpen
                      ? FrostedSurface(
                          key: const ValueKey('landscape_epg_drawer'),
                          darkVideo: true,
                          borderRadius: const BorderRadius.horizontal(
                            left: Radius.circular(20),
                          ),
                          child: SafeArea(
                            left: false,
                            child: EpgCatchupDrawer(
                              controller: app,
                              isEmbedded: true,
                              darkOverlay: true,
                              onConfigureEpg: widget.onOpenSubscriptions,
                              onClose: () {
                                setState(() => _landscapeEpgOpen = false);
                                if (_landscapeControlsVisible) {
                                  _scheduleControlsHide();
                                }
                              },
                            ),
                          ),
                        )
                      : const SizedBox.shrink(
                          key: ValueKey('landscape_epg_drawer_none'),
                        ),
                ),
              ),

              // Direct resolution/source switcher overlay
              Positioned.fill(
                child: AnimatedSwitcher(
                  duration: AppMotion.resolve(context, AppMotion.fast),
                  transitionBuilder: AppMotion.fadeScaleTransition,
                  child: _landscapeQualityOpen
                      ? QualitySwitcherOverlay(
                          key: const ValueKey('landscape_quality_overlay'),
                          controller: app,
                          onSelected: (idx) {
                            final selected = ch != null &&
                                    idx >= 0 &&
                                    idx < ch.sources.length
                                ? ch.sources[idx].displayTag
                                : '';
                            if (selected.isNotEmpty) {
                              _showGestureHud(
                                '已切换画质：$selected',
                                Icons.high_quality_rounded,
                              );
                            }
                          },
                          onClose: () {
                            setState(() => _landscapeQualityOpen = false);
                            if (_landscapeControlsVisible) {
                              _scheduleControlsHide();
                            }
                          },
                        )
                      : const SizedBox.shrink(
                          key: ValueKey('landscape_quality_overlay_none'),
                        ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
