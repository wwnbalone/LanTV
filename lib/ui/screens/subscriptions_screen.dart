import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/relay_config.dart';
import '../../core/models/subscription.dart';
import '../../core/network/lan_discovery_service.dart';
import '../../core/network/lan_probe_service.dart';
import '../../core/platform/platform_bridge.dart';
import '../../core/regions/region_registry.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/focusable_card.dart';
import '../widgets/quality_badge.dart';
import '../widgets/source_editor_sheet.dart';

/// Subscription & LAN gateway manager supporting both standalone route and
/// embedded cinema hub shell.
class SubscriptionsScreen extends StatefulWidget {
  const SubscriptionsScreen({
    super.key,
    this.embedded = false,
  });

  final bool embedded;

  @override
  State<SubscriptionsScreen> createState() => _SubscriptionsScreenState();
}

class _SubscriptionsScreenState extends State<SubscriptionsScreen> {
  final LanProbeService _probe = LanProbeService();
  late final LanDiscoveryService _discovery =
      LanDiscoveryService(probeService: _probe);

  List<String> _detectedGateways = const [];
  bool _scanning = false;
  String _scanMessage = '';
  List<DiscoveredLanServer> _discovered = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_loadGateways());
  }

  Future<void> _loadGateways() async {
    final info = await PlatformBridge.getLanNetworkInfo();
    if (!mounted || info.gateways.isEmpty) return;
    setState(() => _detectedGateways = info.gateways);
  }

  Future<void> _scanLan() async {
    setState(() {
      _scanning = true;
      _scanMessage = '正在扫描当前局域网网关与 mDNS 服务...';
    });
    final report = await _discovery.discover();
    if (!mounted) return;
    setState(() {
      _scanning = false;
      _discovered = report.servers;
      if (report.networkInfo.gateways.isNotEmpty) {
        _detectedGateways = report.networkInfo.gateways;
      }
      _scanMessage = report.servers.isEmpty
          ? '已扫描 ${report.scannedHostCount} 个内网地址，未发现运行中的 IPTV 服务'
          : '发现 ${report.servers.length} 个可用服务';
    });
    unawaited(
      PlatformBridge.performHaptic(
        report.servers.isEmpty
            ? AndroidHapticType.reject
            : AndroidHapticType.confirm,
      ),
    );
  }

  Future<void> _importLocalFile() async {
    final picked = await PlatformBridge.pickPlaylistFile();
    if (!mounted || picked == null) return;
    await _openEditorWithFile(initialLocalFile: picked);
  }

  Future<void> _openEditor([
    Subscription? existing,
    Subscription? preset,
  ]) async {
    await _openEditorWithFile(existing: existing, preset: preset);
  }

  Future<void> _openEditorWithFile({
    Subscription? existing,
    Subscription? preset,
    PickedPlaylistFile? initialLocalFile,
  }) async {
    final saved = await showSubscriptionEditor(
      context,
      existing: existing,
      preset: preset,
      probeService: _probe,
      discoveryService: _discovery,
      initialLocalFile: initialLocalFile,
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('订阅已保存并同步')),
      );
    }
  }

  void _quickConnectPreset(
    RelayType relayType,
    String baseUrl,
    String name,
    String playlistUrl,
    String epgUrl,
  ) {
    _openEditor(
      null,
      Subscription(
        name: name,
        url: playlistUrl,
        epgUrl: epgUrl,
        regionId: 'beijing_unicom',
        relayConfig: RelayConfig(
          relayType: relayType,
          baseUrl: baseUrl,
          timezoneMode: CatchupTimezoneMode.utcPlus8,
        ),
        isActive: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.colorsOf(context);
    final app = context.watch<AppController>();
    final subs = app.subscriptions;
    final active = app.activeSubscription;
    final probe = app.activeServerStatus;
    final primaryGw = _detectedGateways.isNotEmpty
        ? _detectedGateways.first
        : null;
    final iptvHost = primaryGw ?? '192.168.2.1';
    final r2hHost = primaryGw ?? '192.168.1.1';

    final content = Column(
      children: [
        if (app.isSyncing)
          LinearProgressIndicator(
            backgroundColor: c.surfaceContainer,
            color: c.primary,
          ),
        if (app.errorBanner.isNotEmpty)
          MaterialBanner(
            content: Text(app.errorBanner),
            backgroundColor: c.live.withValues(alpha: 0.14),
            actions: [
              TextButton(
                onPressed: app.clearError,
                child: const Text('关闭'),
              ),
            ],
          ),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 980),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 48),
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '订阅与网关',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: c.onSurface,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '管理 IPTV Manager (v2/v1)、rtp2httpd 与 udpxy 订阅源',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: c.onSurfaceVar,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            onPressed: () => _openEditor(),
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('手动添加'),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: _scanning ? null : _scanLan,
                            icon: _scanning
                                ? const SizedBox(
                                    width: 15,
                                    height: 15,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.radar_rounded, size: 18),
                            label: Text(_scanning ? '扫描中…' : '扫描局域网'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _importLocalFile,
                            icon: const Icon(
                              Icons.folder_open_rounded,
                              size: 18,
                            ),
                            label: const Text('导入文件'),
                          ),
                        ],
                      ),
                    ],
                  ),

                  if (_scanMessage.isNotEmpty || _discovered.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: c.surfaceLow,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: c.outlineVariant),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.wifi_tethering_rounded,
                                  size: 18, color: c.primary),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _scanMessage,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: c.onSurface,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          for (final srv in _discovered) ...[
                            const SizedBox(height: 10),
                            Material(
                              color: c.surfaceContainer,
                              borderRadius: BorderRadius.circular(12),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => _quickConnectPreset(
                                  srv.relayType,
                                  srv.baseUrl,
                                  srv.suggestedName,
                                  srv.playlistUrl,
                                  srv.epgUrl,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.dns_rounded,
                                        color: srv.probeResult.isReady
                                            ? c.online
                                            : c.uhdGold,
                                        size: 20,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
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
                          ],
                        ],
                      ),
                    ),
                  ],

                  const SizedBox(height: 18),

                  // Active server live status card
                  if (active != null) ...[
                    _ActiveServerCard(
                      subscription: active,
                      probe: probe,
                      isProbing: app.isProbingServer,
                      isSyncing: app.isSyncing,
                      onProbe: app.probeActiveServer,
                      onSync: app.syncActiveSubscription,
                      onEdit: () => _openEditor(active),
                    ),
                    const SizedBox(height: 22),
                  ],

                  // Quick connect cards
                  Text(
                    '快速接入模板',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: c.onSurfaceVar,
                    ),
                  ),
                  const SizedBox(height: 10),
                  LayoutBuilder(
                    builder: (_, constraints) {
                      final cols = constraints.maxWidth >= 700 ? 2 : 1;
                      final cards = [
                        _QuickPresetCard(
                          icon: Icons.lan_rounded,
                          iconColor: c.primary,
                          title: 'IPTV Manager v2（局域网版）',
                          subtitle:
                              '$iptvHost:5000 · 自动识别 /catalog.json 并合并多画质',
                          onTap: () => _quickConnectPreset(
                            RelayType.iptvManager,
                            'http://$iptvHost:5000',
                            'IPTV Manager v2 局域网',
                            'http://$iptvHost:5000/playlist.m3u',
                            '',
                          ),
                        ),
                        _QuickPresetCard(
                          icon: Icons.hub_rounded,
                          iconColor: const Color(0xFF5A9CC4),
                          title: 'IPTV Manager v1（聚合版）',
                          subtitle:
                              '$iptvHost:5000 · 快速订阅（?fast=1）与内置 EPG',
                          onTap: () => _quickConnectPreset(
                            RelayType.iptvManager,
                            'http://$iptvHost:5000',
                            'IPTV Manager v1 聚合源',
                            'http://$iptvHost:5000/playlist.m3u?fast=1',
                            'http://$iptvHost:5000/epg.xml',
                          ),
                        ),
                        _QuickPresetCard(
                          icon: Icons.router_rounded,
                          iconColor: c.uhdGold,
                          title: '北京联通 rtp2httpd / udpxy',
                          subtitle:
                              '$r2hHost:5140 · 支持组播转单播、FCC 快速切台与多线自动容灾',
                          onTap: () => _quickConnectPreset(
                            RelayType.rtp2httpd,
                            'http://$r2hHost:5140',
                            '北京联通家庭 IPTV',
                            'http://$r2hHost:5140/playlist.m3u',
                            'http://$r2hHost:5140/epg.xml.gz',
                          ),
                        ),
                        _QuickPresetCard(
                          icon: Icons.auto_awesome_rounded,
                          iconColor: c.online,
                          title: '载入北京联通演示源（离线）',
                          subtitle: '无需内网网关，立即体验频道列表、多画质切换与极速换台',
                          onTap: app.isSyncing
                              ? null
                              : app.loadDemoBeijingUnicom,
                        ),
                      ];

                      if (cols == 1) {
                        return Column(
                          children: [
                            for (var i = 0; i < cards.length; i++) ...[
                              cards[i],
                              if (i < cards.length - 1)
                                const SizedBox(height: 10),
                            ],
                          ],
                        );
                      }

                      return Column(
                        children: [
                          Row(
                            children: [
                              Expanded(child: cards[0]),
                              const SizedBox(width: 12),
                              Expanded(child: cards[1]),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(child: cards[2]),
                              const SizedBox(width: 12),
                              Expanded(child: cards[3]),
                            ],
                          ),
                        ],
                      );
                    },
                  ),

                  const SizedBox(height: 24),
                  Text(
                    '已保存的订阅',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: c.onSurfaceVar,
                    ),
                  ),
                  const SizedBox(height: 10),

                  if (subs.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(28),
                      decoration: BoxDecoration(
                        color: c.surfaceLow,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        children: [
                          Icon(
                            Icons.playlist_add_rounded,
                            size: 40,
                            color: c.onSurfaceVar,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            '尚未添加任何订阅，点击上方模板即可快速接入',
                            style: TextStyle(color: c.onSurfaceVar),
                          ),
                        ],
                      ),
                    )
                  else
                    for (final sub in subs) ...[
                      _SavedSubscriptionCard(
                        subscription: sub,
                        isSyncing: app.isSyncing,
                        onActivate: sub.id == null
                            ? null
                            : () => app.activateSubscription(sub.id!),
                        onSync: () => app.saveAndSyncSubscription(
                          sub,
                          activate: sub.isActive,
                        ),
                        onEdit: () => _openEditor(sub),
                        onDelete: sub.id == null
                            ? null
                            : () => app.deleteSubscription(sub.id!),
                      ),
                      const SizedBox(height: 10),
                    ],
                ],
              ),
            ),
          ),
        ),
      ],
    );

    if (widget.embedded) {
      return ColoredBox(color: c.surface, child: content);
    }

    return Scaffold(
      appBar: AppBar(title: const Text('订阅与网关')),
      body: content,
    );
  }
}

class _ActiveServerCard extends StatelessWidget {
  const _ActiveServerCard({
    required this.subscription,
    required this.probe,
    required this.isProbing,
    required this.isSyncing,
    required this.onProbe,
    required this.onSync,
    required this.onEdit,
  });

  final Subscription subscription;
  final LanProbeResult? probe;
  final bool isProbing;
  final bool isSyncing;
  final VoidCallback onProbe;
  final VoidCallback onSync;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final isDemo = subscription.isDemo;
    final online = isDemo ? true : (probe?.reachable ?? true);
    final warn = isDemo || (probe != null && probe!.reachable && !probe!.isReady);
    final badgeText = isDemo
        ? '离线演示'
        : isProbing
            ? '探测中...'
            : probe == null
                ? subscription.relayConfig.relayType.shortLabel
                : probe!.reachable
                    ? (probe!.isReady
                        ? '${probe!.serverKindLabel} · ${probe!.latencyMs} ms'
                        : '服务未就绪')
                    : '连接异常';

    final c = AppTheme.colorsOf(context);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: c.surfaceLow,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 14,
        runSpacing: 12,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ServerStatusPill(
                    label: badgeText,
                    isOnline: online,
                    isWarning: warn,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '当前激活',
                    style: TextStyle(fontSize: 11.5, color: c.onSurfaceVar),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                subscription.name,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: c.onSurface,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '${subscription.channelCount} 个频道 · ${subscription.url}',
                style: TextStyle(fontSize: 12, color: c.onSurfaceVar),
              ),
              if (probe != null && probe!.message.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  probe!.message,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: probe!.reachable && probe!.isReady
                        ? c.online
                        : c.uhdGold,
                  ),
                ),
              ],
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!isDemo)
                OutlinedButton.icon(
                  onPressed: isProbing ? null : onProbe,
                  icon: const Icon(Icons.network_check_rounded, size: 17),
                  label: const Text('探测状态'),
                ),
              OutlinedButton.icon(
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined, size: 17),
                label: const Text('编辑'),
              ),
              FilledButton.icon(
                onPressed: isSyncing ? null : onSync,
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: const Text('立即同步'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _QuickPresetCard extends StatelessWidget {
  const _QuickPresetCard({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.colorsOf(context);
    return FocusableCard(
      backgroundColor: c.surfaceLow,
      borderRadius: 16,
      padding: const EdgeInsets.all(16),
      onPressed: onTap,
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: iconColor, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: c.onSurface,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: c.onSurfaceVar,
                    height: 1.35,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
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
    );
  }
}

class _SavedSubscriptionCard extends StatelessWidget {
  const _SavedSubscriptionCard({
    required this.subscription,
    required this.isSyncing,
    this.onActivate,
    required this.onSync,
    required this.onEdit,
    this.onDelete,
  });

  final Subscription subscription;
  final bool isSyncing;
  final VoidCallback? onActivate;
  final VoidCallback onSync;
  final VoidCallback onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.colorsOf(context);
    final region = RegionRegistry.byId(subscription.regionId);
    final syncedAt = subscription.lastSyncedAt?.toLocal();
    final syncText = syncedAt == null
        ? '未同步'
        : '${syncedAt.month}/${syncedAt.day} ${syncedAt.hour.toString().padLeft(2, '0')}:${syncedAt.minute.toString().padLeft(2, '0')}';

    return FocusableCard(
      isSelected: subscription.isActive,
      backgroundColor: c.surfaceLow,
      selectedColor: c.primaryContainer,
      borderRadius: 16,
      enableScale: false,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      onPressed: onActivate,
      child: Row(
        children: [
          Icon(
            subscription.isActive
                ? Icons.check_circle_rounded
                : Icons.live_tv_outlined,
            color: subscription.isActive ? c.primary : c.onSurfaceVar,
            size: 22,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        subscription.name,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: subscription.isActive
                              ? c.onPrimaryContainer
                              : c.onSurface,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: subscription.isActive
                            ? c.surfaceLow.withValues(alpha: 0.65)
                            : c.surfaceContainer,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        subscription.isDemo
                            ? '演示'
                            : subscription.relayConfig.relayType.shortLabel,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: c.onSurfaceVar,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${region.displayName} · ${subscription.channelCount} 台 · 上次同步 $syncText',
                  style: TextStyle(
                    fontSize: 12,
                    color: subscription.isActive
                        ? c.onPrimaryContainer.withValues(alpha: 0.78)
                        : c.onSurfaceVar,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded, size: 19),
            tooltip: '立即同步',
            onPressed: isSyncing ? null : onSync,
          ),
          IconButton(
            icon: const Icon(Icons.edit_outlined, size: 19),
            tooltip: '编辑',
            onPressed: onEdit,
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline_rounded, size: 19),
            color: c.live,
            tooltip: '删除',
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}
