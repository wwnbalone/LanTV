import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/app_settings.dart';
import '../../core/models/channel.dart';
import '../../core/network/app_update_service.dart';
import '../../core/platform/platform_bridge.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';
import 'channel_logo.dart';
import 'quality_badge.dart';
import 'quality_switcher_sheet.dart';
import 'update_check_dialog.dart';

enum _PhoneViewMode { browse, portraitPlayer, landscapeFullscreen }

/// Android phone shell inspired by Simple Live and M3UAndroid:
/// - Browse home: clean M3U Search Bar, list/2-col grid toggle, underline groups,
///   Mini Player resume bar, and pure 3-item Material 3 NavigationBar (`直播`/`收藏`/`我的`)
/// - Portrait player: edge-to-edge 16:9 player + inline quality strip + quick list
/// - Landscape fullscreen: brightness/volume vertical gestures + slide-over quick list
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

  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _landscapeChannelScrollCtrl = ScrollController();
  final ScrollController _portraitChannelScrollCtrl = ScrollController();

  _PhoneViewMode _viewMode = _PhoneViewMode.browse;
  int _navIndex = 0; // 0: 直播, 1: 收藏, 2: 我的
  bool _gridMode = false;
  bool _portraitControlsVisible = true;
  bool _landscapeControlsVisible = true;
  bool _landscapeDrawerOpen = false;
  bool _landscapeQualityOpen = false;
  bool _enteredLandscapeManually = false;
  bool _dragOnLeftSide = true;
  double _brightnessLevel = 1.0; // 0.25..1.0 overlay simulation
  String _gestureHudText = '';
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
    _lastShownStatusNotice = widget.app.playback.statusNotice;
    _clockTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      final now = DateTime.now();
      if (mounted && (now.minute != _now.minute || now.hour != _now.hour)) {
        setState(() => _now = now);
      }
    });
    unawaited(_initPipSupport());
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
    }
    if (oldWidget.isInPipMode && !widget.isInPipMode) {
      _pipExitGuardUntil = DateTime.now().add(const Duration(milliseconds: 600));
    }
    _syncPipConfig();
  }

  void _onPlaybackChanged() {
    _syncPipConfig();
    final notice = widget.app.playback.statusNotice;
    if (notice == _lastShownStatusNotice) return;
    _lastShownStatusNotice = notice;
    if (!mounted || notice.isEmpty) return;
    if (_viewMode != _PhoneViewMode.browse && !widget.app.playback.isDemoPlayback) {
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
        _viewMode != _PhoneViewMode.browse &&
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
    if (prev == null || prev == orientation) return;

    // Ignore orientation flips caused by entering or exiting PiP window.
    if (widget.isInPipMode ||
        (_pipExitGuardUntil != null &&
            DateTime.now().isBefore(_pipExitGuardUntil!))) {
      return;
    }

    if (prev == Orientation.portrait &&
        orientation == Orientation.landscape &&
        _viewMode == _PhoneViewMode.portraitPlayer) {
      _orientationUnlockTimer?.cancel();
      _portraitControlsHideTimer?.cancel();
      setState(() {
        _viewMode = _PhoneViewMode.landscapeFullscreen;
        _enteredLandscapeManually = false;
        _landscapeControlsVisible = true;
        _landscapeDrawerOpen = false;
        _landscapeQualityOpen = false;
      });
      unawaited(PlatformBridge.setFullscreen(true));
      _scheduleControlsHide();
    } else if (prev == Orientation.landscape &&
        orientation == Orientation.portrait &&
        _viewMode == _PhoneViewMode.landscapeFullscreen &&
        !_enteredLandscapeManually) {
      _controlsHideTimer?.cancel();
      setState(() {
        _viewMode = _PhoneViewMode.portraitPlayer;
        _landscapeDrawerOpen = false;
        _landscapeQualityOpen = false;
        _portraitControlsVisible = true;
      });
      unawaited(PlatformBridge.setFullscreen(false));
      _schedulePortraitControlsHide();
      _scrollPortraitToActive();
    }
  }

  @override
  void dispose() {
    widget.app.playback.removeListener(_onPlaybackChanged);
    _gestureHudTimer?.cancel();
    _portraitControlsHideTimer?.cancel();
    _controlsHideTimer?.cancel();
    _orientationUnlockTimer?.cancel();
    _clockTimer?.cancel();
    _searchCtrl.dispose();
    _landscapeChannelScrollCtrl.dispose();
    _portraitChannelScrollCtrl.dispose();
    if (_viewMode == _PhoneViewMode.landscapeFullscreen) {
      unawaited(PlatformBridge.setFullscreen(false));
    }
    unawaited(SystemChrome.setPreferredOrientations(const []));
    super.dispose();
  }

  void _openPlayer() {
    if (MediaQuery.orientationOf(context) == Orientation.landscape) {
      _enterLandscape(manualLock: false);
    } else {
      _enterPortraitPlayer();
    }
  }

  void _enterPortraitPlayer() {
    _controlsHideTimer?.cancel();
    setState(() {
      _viewMode = _PhoneViewMode.portraitPlayer;
      _landscapeDrawerOpen = false;
      _landscapeQualityOpen = false;
      _enteredLandscapeManually = false;
      _portraitControlsVisible = true;
    });
    _schedulePortraitControlsHide();
    _scrollPortraitToActive();
    _syncPipConfig();
  }

  void _returnToBrowse() {
    _portraitControlsHideTimer?.cancel();
    _controlsHideTimer?.cancel();
    _orientationUnlockTimer?.cancel();
    final wasFullscreen = _viewMode == _PhoneViewMode.landscapeFullscreen;
    setState(() {
      _viewMode = _PhoneViewMode.browse;
      _landscapeDrawerOpen = false;
      _landscapeQualityOpen = false;
      _enteredLandscapeManually = false;
    });
    if (wasFullscreen) {
      unawaited(PlatformBridge.setFullscreen(false));
    }
    unawaited(SystemChrome.setPreferredOrientations(const []));
    _syncPipConfig();
  }

  void _enterLandscape({bool manualLock = true}) {
    _portraitControlsHideTimer?.cancel();
    _orientationUnlockTimer?.cancel();
    setState(() {
      _viewMode = _PhoneViewMode.landscapeFullscreen;
      _enteredLandscapeManually = manualLock;
      _landscapeControlsVisible = true;
      _landscapeDrawerOpen = false;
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
  }

  void _exitLandscape() {
    _controlsHideTimer?.cancel();
    _orientationUnlockTimer?.cancel();
    setState(() {
      _viewMode = _PhoneViewMode.portraitPlayer;
      _landscapeDrawerOpen = false;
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
      if (mounted && _viewMode != _PhoneViewMode.landscapeFullscreen) {
        unawaited(SystemChrome.setPreferredOrientations(const []));
      }
    });
    _schedulePortraitControlsHide();
    _scrollPortraitToActive();
  }

  static const double _landscapeChannelItemExtent = 46.0;
  static const double _portraitChannelItemExtent = 52.0;

  void _openLandscapeDrawer() {
    final app = widget.app;
    final ch = app.playback.currentChannel;
    if (ch != null) {
      app.ensureChannelVisibleInFilter(ch);
      if (app.searchQuery.isEmpty && _searchCtrl.text.isNotEmpty) {
        _searchCtrl.clear();
      }
    }
    _controlsHideTimer?.cancel();
    setState(() {
      _landscapeQualityOpen = false;
      _landscapeDrawerOpen = true;
    });
    _scrollLandscapeDrawerToActive();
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
          _viewMode != _PhoneViewMode.portraitPlayer ||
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
      if (mounted && _viewMode == _PhoneViewMode.portraitPlayer) {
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
          _viewMode == _PhoneViewMode.landscapeFullscreen &&
          !_landscapeDrawerOpen &&
          !_landscapeQualityOpen) {
        setState(() => _landscapeControlsVisible = false);
      }
    });
  }

  void _showGestureHud(String text, IconData icon) {
    setState(() {
      _gestureHudText = text;
      _gestureHudIcon = icon;
    });
    _gestureHudTimer?.cancel();
    _gestureHudTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _gestureHudText = '');
    });
  }

  String _clockLabel() {
    return '${_now.hour.toString().padLeft(2, '0')}:${_now.minute.toString().padLeft(2, '0')}';
  }

  List<Channel> _channelsForBrowse() {
    final app = widget.app;
    if (_navIndex == 1) {
      final q = _searchCtrl.text.trim().toLowerCase();
      return app.allChannels.where((ch) {
        if (!ch.isFavorite) return false;
        if (q.isEmpty) return true;
        return ch.name.toLowerCase().contains(q) ||
            ch.channelNumber.toString() == q;
      }).toList(growable: false);
    }
    return app.filteredChannels;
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

    final child = switch (_viewMode) {
      _PhoneViewMode.landscapeFullscreen => _buildLandscapeFullscreen(context),
      _PhoneViewMode.portraitPlayer => _buildPortraitPlayer(context),
      _PhoneViewMode.browse => _buildBrowseScaffold(context),
    };
    return PopScope(
      canPop: _viewMode == _PhoneViewMode.browse,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_viewMode == _PhoneViewMode.landscapeFullscreen) {
          if (_landscapeQualityOpen) {
            setState(() => _landscapeQualityOpen = false);
            if (_landscapeControlsVisible) _scheduleControlsHide();
          } else if (_landscapeDrawerOpen) {
            setState(() => _landscapeDrawerOpen = false);
            if (_landscapeControlsVisible) _scheduleControlsHide();
          } else {
            _exitLandscape();
          }
        } else if (_viewMode == _PhoneViewMode.portraitPlayer) {
          _returnToBrowse();
        }
      },
      child: child,
    );
  }

  // -----------------------------------------------------------
  // State A: Browse Home (Simple Live + M3UAndroid)
  // -----------------------------------------------------------
  Widget _buildBrowseScaffold(BuildContext context) {
    final c = AppTheme.colorsOf(context);
    final app = widget.app;
    final activeCh = app.playback.currentChannel;

    return Scaffold(
      backgroundColor: c.surface,
      body: SafeArea(
        bottom: false,
        child: _navIndex == 2
            ? _buildMeTab(context, c)
            : Column(
                children: [
                  _buildSearchBar(c),
                  if (_navIndex == 0) _buildUnderlineGroups(c),
                  Expanded(child: _buildBrowseContent(c)),
                  if (activeCh != null) _buildMiniPlayerBar(c, activeCh),
                ],
              ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _navIndex,
        onDestinationSelected: (idx) => setState(() => _navIndex = idx),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.live_tv_outlined),
            selectedIcon: Icon(Icons.live_tv_rounded),
            label: '直播',
          ),
          NavigationDestination(
            icon: Icon(Icons.star_outline_rounded),
            selectedIcon: Icon(Icons.star_rounded),
            label: '收藏',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline_rounded),
            selectedIcon: Icon(Icons.person_rounded),
            label: '我的',
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar(AppColors c) {
    final app = widget.app;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
      child: Row(
        children: [
          Expanded(
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: c.surfaceContainer,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                children: [
                  Icon(Icons.search_rounded, size: 19, color: c.onSurfaceVar),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _searchCtrl,
                      style: TextStyle(fontSize: 13.5, color: c.onSurface),
                      decoration: InputDecoration(
                        filled: false,
                        isDense: true,
                        hintText: _navIndex == 1 ? '搜索收藏频道...' : '搜索频道...',
                        hintStyle: TextStyle(
                          fontSize: 13,
                          color: c.onSurfaceVar,
                        ),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: EdgeInsets.zero,
                      ),
                      onChanged: (v) {
                        if (_navIndex == 0) app.setSearchQuery(v);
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
                        size: 17,
                        color: c.onSurfaceVar,
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: _gridMode ? '切换列表视图' : '切换网格视图',
            style: IconButton.styleFrom(
              backgroundColor: c.surfaceContainer,
              minimumSize: const Size(44, 44),
            ),
            icon: Icon(
              _gridMode ? Icons.view_list_rounded : Icons.grid_view_rounded,
              size: 20,
              color: c.onSurface,
            ),
            onPressed: () => setState(() => _gridMode = !_gridMode),
          ),
        ],
      ),
    );
  }

  Widget _buildUnderlineGroups(AppColors c) {
    final app = widget.app;
    final groups = app.groups;
    return Container(
      height: 40,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.outlineVariant)),
      ),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: groups.length,
        separatorBuilder: (_, _) => const SizedBox(width: 18),
        itemBuilder: (context, idx) {
          final g = groups[idx];
          final selected = g == app.selectedGroup;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => app.selectGroup(g),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(
                  g,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected ? c.primary : c.onSurfaceVar,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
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
    );
  }

  Widget _buildBrowseContent(AppColors c) {
    final app = widget.app;
    final channels = _channelsForBrowse();
    final activeId = app.playback.currentChannel?.id;

    if (channels.isEmpty) {
      return Center(
        child: Text(
          _navIndex == 1 ? '还没有收藏的频道' : '当前分组暂无频道',
          style: TextStyle(fontSize: 13, color: c.onSurfaceVar),
        ),
      );
    }

    if (_gridMode) {
      return GridView.builder(
        padding: const EdgeInsets.all(12),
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
          final q = ch.sources.isNotEmpty ? ch.sources.first.displayTag : '';
          return Material(
            color: isActive ? c.primaryContainer : c.surfaceLow,
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () async {
                await app.playChannel(ch);
                if (mounted) _openPlayer();
              },
              child: Padding(
                padding: const EdgeInsets.all(12),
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
                          width: 34,
                          height: 28,
                        ),
                        if (q.isNotEmpty)
                          Text(
                            q,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color:
                                  isActive ? c.onPrimaryContainer : c.primary,
                            ),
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
              ),
            ),
          );
        },
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      itemCount: channels.length,
      itemBuilder: (context, idx) {
        final ch = channels[idx];
        final isActive = ch.id == activeId;
        final epg = app.currentProgramFor(ch);
        final q = ch.sources.isNotEmpty ? ch.sources.first.displayTag : '';

        return Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Material(
            color: isActive ? c.primaryContainer : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () async {
                await app.playChannel(ch);
                if (mounted) _openPlayer();
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    ChannelLogo(
                      name: ch.name,
                      logoUrl: ch.logoUrl,
                      width: 38,
                      height: 30,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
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
                              fontSize: 12,
                              color: isActive
                                  ? c.onPrimaryContainer.withValues(alpha: 0.78)
                                  : c.onSurfaceVar,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (q.isNotEmpty)
                      Text(
                        q,
                        style: TextStyle(
                          fontSize: 12,
                          color: isActive
                              ? c.onPrimaryContainer
                              : c.onSurfaceVar,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildMiniPlayerBar(AppColors c, Channel activeCh) {
    final app = widget.app;
    final epg = app.currentProgramFor(activeCh);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Material(
        color: c.surfaceHigh,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: _openPlayer,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: c.live,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '继续观看 · ${activeCh.name}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: c.onSurface,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (epg != null && epg.title.isNotEmpty)
                        Text(
                          epg.title,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: c.onSurfaceVar,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
                Text(
                  '进入',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: c.primary,
                  ),
                ),
              ],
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

    return ListView(
      padding: const EdgeInsets.all(16),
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
        Material(
          color: c.surfaceLow,
          borderRadius: BorderRadius.circular(18),
          child: Padding(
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
        ),
        const SizedBox(height: 14),
        Material(
          color: c.surfaceLow,
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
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
                subtitle: Text(app.settings.themeModePref.label),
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
                subtitle: const Text('解码、画质合并、备份导入导出'),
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
  // State B: Portrait Player (Simple Live style)
  // -----------------------------------------------------------
  Widget _buildPortraitPlayer(BuildContext context) {
    final c = AppTheme.colorsOf(context);
    final app = widget.app;
    final playback = app.playback;
    final ch = playback.currentChannel;
    final src = playback.activeSource;
    final epg = ch != null ? app.currentProgramFor(ch) : null;
    final isFav = ch?.isFavorite ?? false;

    return Scaffold(
      backgroundColor: c.surface,
      body: Column(
        children: [
          Container(
            color: Colors.black,
            child: SafeArea(
              bottom: false,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final videoHeight = math.min(
                    constraints.maxWidth * 9 / 16,
                    MediaQuery.sizeOf(context).height * 0.55,
                  );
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
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 180),
                            child: _portraitControlsVisible
                                ? Container(
                                    key: const ValueKey('portrait_top_bar'),
                                    padding: const EdgeInsets.fromLTRB(
                                      6,
                                      6,
                                      6,
                                      14,
                                    ),
                                    decoration: const BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [
                                          Colors.black54,
                                          Colors.transparent,
                                        ],
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        IconButton(
                                          style: IconButton.styleFrom(
                                            backgroundColor: Colors.black45,
                                          ),
                                          icon: const Icon(
                                            Icons.arrow_back_rounded,
                                            color: Colors.white,
                                            size: 20,
                                          ),
                                          onPressed: _returnToBrowse,
                                        ),
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (_pipSupported &&
                                                !playback.isDemoPlayback)
                                              IconButton(
                                                tooltip: '小窗播放',
                                                style: IconButton.styleFrom(
                                                  backgroundColor:
                                                      Colors.black45,
                                                ),
                                                icon: const Icon(
                                                  Icons
                                                      .picture_in_picture_alt_rounded,
                                                  color: Colors.white,
                                                  size: 20,
                                                ),
                                                onPressed: _enterPipManually,
                                              ),
                                            IconButton(
                                              style: IconButton.styleFrom(
                                                backgroundColor: Colors.black45,
                                              ),
                                              icon: const Icon(
                                                Icons.fullscreen_rounded,
                                                color: Colors.white,
                                                size: 22,
                                              ),
                                              onPressed: () => _enterLandscape(
                                                manualLock: true,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  )
                                : const SizedBox.shrink(
                                    key: ValueKey('portrait_top_bar_hidden'),
                                  ),
                          ),
                        ),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: IgnorePointer(
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 180),
                              child: _portraitControlsVisible
                                  ? Container(
                                      key: const ValueKey('portrait_bottom_bar'),
                                      padding: const EdgeInsets.fromLTRB(
                                        10,
                                        14,
                                        10,
                                        8,
                                      ),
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
                                          const SizedBox(width: 6),
                                          if (src != null &&
                                              src.displayTag.isNotEmpty)
                                            QualityBadge(
                                              label: src.displayTag,
                                              compact: true,
                                              onDarkVideo: true,
                                            ),
                                          const SizedBox(width: 6),
                                          StreamTelemetryPill(
                                            diagnostics:
                                                playback.engineState.diagnostics,
                                            onDarkVideo: true,
                                          ),
                                        ],
                                      ),
                                    )
                                  : const SizedBox.shrink(
                                      key: ValueKey(
                                        'portrait_bottom_bar_hidden',
                                      ),
                                    ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),

          // Channel info + favorite
          if (ch != null)
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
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
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: c.onSurface,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          epg?.title.isNotEmpty == true
                              ? epg!.title
                              : 'CH ${ch.channelNumber.toString().padLeft(2, '0')} · ${ch.groupTitle}',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: c.onSurfaceVar,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    style: IconButton.styleFrom(
                      backgroundColor: c.surfaceContainer,
                    ),
                    icon: Icon(
                      isFav ? Icons.star_rounded : Icons.star_outline_rounded,
                      color: isFav ? c.primary : c.onSurfaceVar,
                    ),
                    onPressed: () => app.toggleFavorite(ch),
                  ),
                ],
              ),
            ),

          // Multi-quality horizontal quick strip
          if (ch != null && ch.sources.length > 1)
            Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: c.surfaceLow,
                border: Border(bottom: BorderSide(color: c.outlineVariant)),
              ),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: ch.sources.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, idx) {
                  final active = idx == playback.activeSourceIndex;
                  return Material(
                    color: active ? c.primaryContainer : c.surfaceContainer,
                    borderRadius: BorderRadius.circular(999),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => app.switchSourceLine(idx),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 4,
                        ),
                        child: Center(
                          child: Text(
                            ch.sources[idx].displayTag,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: active
                                  ? c.onPrimaryContainer
                                  : c.onSurfaceVar,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),

          // Quick-switch group chips + channel list
          SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              itemCount: app.groups.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (context, idx) {
                final g = app.groups[idx];
                final selected = g == app.selectedGroup;
                return Material(
                  color: selected ? c.primary : c.surfaceContainer,
                  borderRadius: BorderRadius.circular(999),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => app.selectGroup(g),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Center(
                        child: Text(
                          g,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight:
                                selected ? FontWeight.w600 : FontWeight.w400,
                            color: selected ? c.onPrimary : c.onSurfaceVar,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),

          Expanded(
            child: ListView.builder(
              controller: _portraitChannelScrollCtrl,
              itemExtent: _portraitChannelItemExtent,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              itemCount: app.filteredChannels.length,
              itemBuilder: (context, idx) {
                final item = app.filteredChannels[idx];
                final active = item.id == ch?.id;
                final q = item.sources.isNotEmpty
                    ? item.sources.first.displayTag
                    : '';
                return Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Material(
                    color: active ? c.primaryContainer : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => app.playChannel(item),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 9,
                        ),
                        child: Row(
                          children: [
                            ChannelLogo(
                              name: item.name,
                              logoUrl: item.logoUrl,
                              width: 34,
                              height: 28,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                item.name,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: active
                                      ? c.onPrimaryContainer
                                      : c.onSurface,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (q.isNotEmpty)
                              Text(
                                q,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: active
                                      ? c.onPrimaryContainer
                                      : c.onSurfaceVar,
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
    );
  }

  // -----------------------------------------------------------
  // State C: Landscape Immersive Fullscreen with Gestures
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

              if (_gestureHudText.isNotEmpty)
                Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.darkColors.overlay,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(_gestureHudIcon, color: Colors.white, size: 20),
                        const SizedBox(width: 8),
                        Text(
                          _gestureHudText,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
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
                            ),
                            onPressed: () {
                              app.playRelativeChannel(1);
                              _scheduleControlsHide();
                            },
                            child: const Text('下一台'),
                          ),
                          const SizedBox(width: 8),
                          if (src != null && src.displayTag.isNotEmpty)
                            FilledButton.tonal(
                              style: FilledButton.styleFrom(
                                backgroundColor:
                                    Colors.white.withValues(alpha: 0.16),
                                foregroundColor: Colors.white,
                              ),
                              onPressed: () {
                                if (ch != null && ch.sources.length > 1) {
                                  _controlsHideTimer?.cancel();
                                  setState(() {
                                    _landscapeDrawerOpen = false;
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
                              ),
                            ),
                          const Spacer(),
                          FilledButton.tonal(
                            style: FilledButton.styleFrom(
                              backgroundColor:
                                  Colors.white.withValues(alpha: 0.2),
                              foregroundColor: Colors.white,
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
                        child: Container(
                          key: const Key('landscape_persistent_clock'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.34),
                            borderRadius: BorderRadius.circular(8),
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
              if (_landscapeDrawerOpen)
                Positioned(
                  top: 0,
                  bottom: 0,
                  right: 0,
                  width: 240,
                  child: Container(
                    color: AppTheme.darkColors.overlay,
                    padding: const EdgeInsets.all(12),
                    child: SafeArea(
                      left: false,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
                                  setState(() => _landscapeDrawerOpen = false);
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
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Material(
                                    color: active
                                        ? Colors.white
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(10),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(10),
                                      onTap: () => app.playChannel(item),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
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
                                            overflow: TextOverflow.ellipsis,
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
                  ),
                ),

              // Direct resolution/source switcher overlay
              if (_landscapeQualityOpen)
                Positioned.fill(
                  child: QualitySwitcherOverlay(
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
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
