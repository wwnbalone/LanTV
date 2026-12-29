import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/relay_config.dart';
import '../../core/models/subscription.dart';
import '../../core/network/lan_discovery_service.dart';
import '../../core/platform/platform_bridge.dart';
import '../../core/player/iptv_playback_controller.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/app_brand_logo.dart';
import '../widgets/desktop_workbench_shell.dart';
import '../widgets/phone_live_shell.dart';
import '../widgets/quality_badge.dart';
import '../widgets/source_editor_sheet.dart';
import '../widgets/tv_leanback_shell.dart';
import '../widgets/update_check_dialog.dart';
import 'settings_screen.dart';
import 'subscriptions_screen.dart';

/// Adaptive root shell that dispatches to three dedicated platform experiences:
/// - Android TV (`app.isTvMode`) -> `TvLeanbackShell` (my-tv-0 / mytv-android)
/// - Windows / wide desktop (`width >= 760px`) or large tablet (`shortestSide >= 700px`) -> `DesktopWorkbenchShell` (IPTVnator / open-tv)
/// - Phone / compact tablet -> `PhoneLiveShell` (unified Live player + 2-tab shell)
class HomePlayerScreen extends StatefulWidget {
  const HomePlayerScreen({
    super.key,
    this.discoveryService,
  });

  final LanDiscoveryService? discoveryService;

  @override
  State<HomePlayerScreen> createState() => _HomePlayerScreenState();
}

class _HomePlayerScreenState extends State<HomePlayerScreen> {
  IptvPlaybackController? _attachedPlayback;
  bool _showBufferingPill = false;
  bool _handlingSharedSource = false;
  Timer? _bufferDelayTimer;
  Timer? _epgClockTimer;

  @override
  void initState() {
    super.initState();
    PlatformBridge.openPlayerSignal.addListener(_onOpenPlayerRequested);
    PlatformBridge.sharedSourceSignal.addListener(_onSharedSourceReceived);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _checkPendingSharedSource();
    });
    _epgClockTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) {
        unawaited(context.read<AppController>().refreshCurrentProgramsIfNeeded());
      }
    });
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

  void _onSharedSourceReceived() {
    if (!mounted) return;
    _checkPendingSharedSource();
  }

  void _checkPendingSharedSource() {
    if (!mounted || _handlingSharedSource) return;
    final payload = PlatformBridge.consumeSharedSource();
    if (payload == null) return;
    _handlingSharedSource = true;
    Navigator.of(context).popUntil((route) => route.isFirst);
    unawaited(_openSharedSourceEditor(payload));
  }

  Future<void> _openSharedSourceEditor(SharedSourcePayload payload) async {
    try {
      final saved = await showSubscriptionEditor(
        context,
        discoveryService: widget.discoveryService,
        initialRawInput: payload.isFile ? null : payload.value,
        initialLocalFile: payload.isFile
            ? PickedPlaylistFile(
                path: payload.value,
                name: payload.name.isNotEmpty ? payload.name : 'playlist.m3u',
              )
            : null,
      );
      if (saved == true && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已导入分享源并完成同步')),
        );
      }
    } finally {
      _handlingSharedSource = false;
      if (mounted && PlatformBridge.pendingSharedSource != null) {
        _checkPendingSharedSource();
      }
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
    PlatformBridge.sharedSourceSignal.removeListener(_onSharedSourceReceived);
    _attachedPlayback?.removeListener(_onPlaybackChanged);
    _bufferDelayTimer?.cancel();
    _epgClockTimer?.cancel();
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
      final asDialog = _useDesktopWorkbench(MediaQuery.sizeOf(context));
      return _WelcomeEmptyScreen(
        app: app,
        discoveryService: widget.discoveryService,
        onConfigure: () => _openSubscriptions(context, asDialog: asDialog),
        onOpenSettings: () => _openSettings(context, asDialog: asDialog),
      );
    }

    final video = _buildVideoContent(app);

    return ValueListenableBuilder<bool>(
      valueListenable: PlatformBridge.isInPipMode,
      builder: (context, isInPip, _) {
        return LayoutBuilder(
          builder: (context, constraints) {
            if (isInPip &&
                (app.isTvMode || _useDesktopWorkbench(constraints.biggest))) {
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

/// Redesigned M3 Expressive onboarding / empty home screen with:
/// - Clean top bar (brand, version pill, update check, settings)
/// - Smart clipboard URL suggestion banner (zero Android 13+ paste toast)
/// - Primary LAN auto-discovery card with inline one-tap server connect
/// - Quick entry row (manual/preset editor + Android SAF local M3U/TXT import)
/// - Lightweight Beijing Unicom offline demo experience card
class _WelcomeEmptyScreen extends StatefulWidget {
  const _WelcomeEmptyScreen({
    required this.app,
    this.discoveryService,
    required this.onConfigure,
    required this.onOpenSettings,
  });

  final AppController app;
  final LanDiscoveryService? discoveryService;
  final VoidCallback onConfigure;
  final VoidCallback onOpenSettings;

  @override
  State<_WelcomeEmptyScreen> createState() => _WelcomeEmptyScreenState();
}

class _WelcomeEmptyScreenState extends State<_WelcomeEmptyScreen> {
  late final LanDiscoveryService _discovery =
      widget.discoveryService ?? LanDiscoveryService();

  bool _showClipboardHint = false;
  List<String> _detectedGateways = const [];
  bool _scanning = false;
  bool _hasScanned = false;
  int _scannedCount = 0;
  List<DiscoveredLanServer> _servers = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_loadEnvironmentHints());
  }

  Future<void> _loadEnvironmentHints() async {
    final results = await Future.wait<Object>([
      PlatformBridge.inspectClipboardUrlHint(),
      PlatformBridge.getLanNetworkInfo(),
    ]);
    if (!mounted) return;
    final clipHint = results[0] as ClipboardUrlHint;
    final netInfo = results[1] as LanNetworkInfo;
    setState(() {
      _showClipboardHint = clipHint.hasUrl;
      _detectedGateways = netInfo.gateways;
    });
  }

  Future<void> _scanLan() async {
    setState(() => _scanning = true);
    final report = await _discovery.discover();
    if (!mounted) return;
    setState(() {
      _scanning = false;
      _hasScanned = true;
      _scannedCount = report.scannedHostCount;
      _servers = report.servers;
      if (report.networkInfo.gateways.isNotEmpty) {
        _detectedGateways = report.networkInfo.gateways;
      }
    });
    unawaited(
      PlatformBridge.performHaptic(
        report.servers.isEmpty
            ? AndroidHapticType.reject
            : AndroidHapticType.confirm,
      ),
    );
  }

  Future<void> _connectDiscovered(DiscoveredLanServer server) async {
    await showSubscriptionEditor(
      context,
      discoveryService: _discovery,
      preset: Subscription(
        name: server.suggestedName,
        url: server.playlistUrl,
        epgUrl: server.epgUrl,
        regionId: 'beijing_unicom',
        relayConfig: RelayConfig(
          relayType: server.relayType,
          baseUrl: server.baseUrl,
          timezoneMode: CatchupTimezoneMode.utcPlus8,
        ),
        isActive: true,
      ),
    );
  }

  Future<void> _pasteClipboardAndOpen() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = data?.text?.trim() ?? '';
    if (!mounted) return;
    if (raw.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('剪贴板为空，请先复制直播源链接')),
      );
      return;
    }
    setState(() => _showClipboardHint = false);
    await showSubscriptionEditor(
      context,
      discoveryService: _discovery,
      initialRawInput: raw,
    );
  }

  Future<void> _importLocalFile() async {
    final picked = await PlatformBridge.pickPlaylistFile();
    if (!mounted || picked == null) return;
    await showSubscriptionEditor(
      context,
      discoveryService: _discovery,
      initialLocalFile: picked,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.colorsOf(context);
    final app = widget.app;
    final gwText = _detectedGateways.isNotEmpty
        ? '已识别当前网关 ${_detectedGateways.first}'
        : '自动探测 IPTV Manager (5000) / rtp2httpd (5140) / udpxy (4022)';

    final topBar = Row(
      children: [
        const AppBrandLogo(size: 30, borderRadius: 8),
        const SizedBox(width: 8),
        Text(
          'LanTV',
          style: TextStyle(
            fontSize: 15.5,
            fontWeight: FontWeight.w700,
            color: c.onSurface,
            letterSpacing: -0.2,
          ),
        ),
        const SizedBox(width: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: c.surfaceContainer,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            app.appVersion.displayVersion,
            style: TextStyle(
              fontSize: 10.5,
              fontFamily: 'monospace',
              fontWeight: FontWeight.w500,
              color: c.onSurfaceVar,
            ),
          ),
        ),
        const Spacer(),
        TextButton.icon(
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.compact,
          ),
          icon: app.isCheckingUpdate
              ? const SizedBox(
                  width: 13,
                  height: 13,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.system_update_outlined, size: 15),
          label: Text(
            app.isCheckingUpdate ? '检查中…' : '检查版本更新',
            style: const TextStyle(fontSize: 12),
          ),
          onPressed: app.isCheckingUpdate
              ? null
              : () => unawaited(runManualUpdateCheck(context, app)),
        ),
        IconButton(
          tooltip: '系统设置',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.settings_outlined, size: 20),
          color: c.onSurfaceVar,
          onPressed: widget.onOpenSettings,
        ),
      ],
    );

    final hero = Column(
      children: [
        const AppBrandLogo(size: 62, borderRadius: 18),
        const SizedBox(height: 14),
        Text(
          '准备接入家庭直播源',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            color: c.onSurface,
            letterSpacing: -0.3,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 6),
        Text(
          '支持局域网自动发现、剪贴板链接识别与多画质秒切',
          style: TextStyle(
            fontSize: 13,
            height: 1.45,
            color: c.onSurfaceVar,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );

    final discoveryCard = Container(
      key: const Key('welcome_lan_discovery_card'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: c.surfaceLow,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: c.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: c.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.radar_rounded,
                  color: c.onPrimaryContainer,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '局域网一键发现',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: c.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      gwText,
                      style: TextStyle(
                        fontSize: 12,
                        color: c.onSurfaceVar,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (_hasScanned) ...[
            const SizedBox(height: 12),
            if (_servers.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: c.surfaceContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '已扫描 $_scannedCount 个内网地址，暂未发现服务，可点击下方手动配置',
                  style: TextStyle(fontSize: 12, color: c.onSurfaceVar),
                ),
              )
            else
              for (final srv in _servers) ...[
                Material(
                  color: c.surfaceContainer,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => unawaited(_connectDiscovered(srv)),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.dns_rounded,
                            size: 19,
                            color: srv.probeResult.isReady
                                ? c.online
                                : c.uhdGold,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  srv.suggestedName,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: c.onSurface,
                                  ),
                                ),
                                Text(
                                  '${srv.baseUrl} · ${srv.probeResult.latencyMs}ms · ${srv.sourceLabel}',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: c.onSurfaceVar,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            '一键接入',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: c.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
          ],
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const Key('welcome_scan_lan_button'),
              icon: _scanning
                  ? SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: c.onPrimary,
                      ),
                    )
                  : const Icon(Icons.wifi_find_rounded, size: 18),
              label: Text(_scanning ? '正在扫描局域网…' : '扫描局域网服务'),
              onPressed: (_scanning || app.isSyncing) ? null : _scanLan,
            ),
          ),
        ],
      ),
    );

    final quickActions = Row(
      children: [
        Expanded(
          child: _WelcomeActionTile(
            key: const Key('welcome_manual_config_tile'),
            icon: Icons.edit_note_rounded,
            title: '手动配置 / 预设',
            subtitle: '输入网关或 M3U 地址',
            onTap: app.isSyncing ? null : widget.onConfigure,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _WelcomeActionTile(
            key: const Key('welcome_import_file_tile'),
            icon: Icons.folder_open_rounded,
            title: '导入本地文件',
            subtitle: '选择 .m3u / .txt',
            onTap: app.isSyncing ? null : () => unawaited(_importLocalFile()),
          ),
        ),
      ],
    );

    final demoCard = Material(
      color: c.surfaceLow,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: app.isSyncing
            ? null
            : () => unawaited(app.loadDemoBeijingUnicom()),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: c.online.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.play_circle_outline_rounded,
                  color: c.online,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '载入北京联通演示源',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: c.onSurface,
                      ),
                    ),
                    Text(
                      '离线体验频道列表、多画质与回看模板',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: c.onSurfaceVar,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: c.onSurfaceVar,
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );

    final clipboardBanner = _showClipboardHint
        ? Container(
            key: const Key('welcome_clipboard_hint_banner'),
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
            decoration: BoxDecoration(
              color: c.primaryContainer,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.content_paste_go_rounded,
                  size: 19,
                  color: c.onPrimaryContainer,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '检测到剪贴板中有直播源链接',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: c.onPrimaryContainer,
                    ),
                  ),
                ),
                FilledButton.tonal(
                  onPressed: () => unawaited(_pasteClipboardAndOpen()),
                  child: const Text('一键导入'),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    Icons.close_rounded,
                    size: 16,
                    color: c.onPrimaryContainer,
                  ),
                  onPressed: () => setState(() => _showClipboardHint = false),
                ),
              ],
            ),
          )
        : null;

    return Scaffold(
      backgroundColor: c.surface,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0, -0.82),
            radius: 1.05,
            colors: [
              c.primary.withValues(alpha: c.isDark ? 0.14 : 0.08),
              c.surface,
            ],
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 780;
              return SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  isWide ? 36 : 18,
                  12,
                  isWide ? 36 : 18,
                  24,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: isWide ? 820 : 480),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        topBar,
                        if (app.isSyncing) ...[
                          const SizedBox(height: 12),
                          const LinearProgressIndicator(),
                          if (app.syncStatus.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              app.syncStatus,
                              style: TextStyle(
                                fontSize: 12,
                                color: c.onSurfaceVar,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ],
                        if (app.errorBanner.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: c.live.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              app.errorBanner,
                              style: TextStyle(fontSize: 12.5, color: c.live),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ],
                        SizedBox(height: isWide ? 48 : 26),
                        if (isWide)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                flex: 5,
                                child: Padding(
                                  padding: const EdgeInsets.only(right: 28),
                                  child: Column(
                                    children: [
                                      hero,
                                      const SizedBox(height: 18),
                                      demoCard,
                                    ],
                                  ),
                                ),
                              ),
                              Expanded(
                                flex: 6,
                                child: Column(
                                  children: [
                                    if (clipboardBanner != null) ...[
                                      clipboardBanner,
                                      const SizedBox(height: 12),
                                    ],
                                    discoveryCard,
                                    const SizedBox(height: 12),
                                    quickActions,
                                  ],
                                ),
                              ),
                            ],
                          )
                        else ...[
                          hero,
                          const SizedBox(height: 20),
                          if (clipboardBanner != null) ...[
                            clipboardBanner,
                            const SizedBox(height: 12),
                          ],
                          discoveryCard,
                          const SizedBox(height: 10),
                          quickActions,
                          const SizedBox(height: 10),
                          demoCard,
                        ],
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _WelcomeActionTile extends StatelessWidget {
  const _WelcomeActionTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.colorsOf(context);
    return Material(
      color: c.surfaceLow,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: c.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 22, color: c.primary),
              const SizedBox(height: 8),
              Text(
                title,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: c.onSurface,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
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
