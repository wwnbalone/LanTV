import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/relay_config.dart';
import '../../core/models/subscription.dart';
import '../../core/network/lan_probe_service.dart';
import '../../core/regions/region_registry.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/focusable_card.dart';
import '../widgets/quality_badge.dart';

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

  Future<void> _openEditor([
    Subscription? existing,
    Subscription? preset,
  ]) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _SubscriptionEditorDialog(
        existing: existing,
        preset: preset,
        probeService: _probe,
      ),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('订阅已保存并同步')),
      );
    }
  }

  void _quickConnectPreset(RelayType relayType, String baseUrl, String name,
      String playlistUrl, String epgUrl) {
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
                padding: const EdgeInsets.fromLTRB(22, 22, 22, 48),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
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
                          ],
                        ),
                      ),
                      FilledButton.icon(
                        onPressed: () => _openEditor(),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('手动添加'),
                      ),
                    ],
                  ),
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
                              '192.168.2.1:5000 · 自动识别 /catalog.json 并合并多画质',
                          onTap: () => _quickConnectPreset(
                            RelayType.iptvManager,
                            'http://192.168.2.1:5000',
                            'IPTV Manager v2 局域网',
                            'http://192.168.2.1:5000/playlist.m3u',
                            '',
                          ),
                        ),
                        _QuickPresetCard(
                          icon: Icons.hub_rounded,
                          iconColor: const Color(0xFF5A9CC4),
                          title: 'IPTV Manager v1（聚合版）',
                          subtitle:
                              '192.168.2.1:5000 · 快速订阅（?fast=1）与内置 EPG',
                          onTap: () => _quickConnectPreset(
                            RelayType.iptvManager,
                            'http://192.168.2.1:5000',
                            'IPTV Manager v1 聚合源',
                            'http://192.168.2.1:5000/playlist.m3u?fast=1',
                            'http://192.168.2.1:5000/epg.xml',
                          ),
                        ),
                        _QuickPresetCard(
                          icon: Icons.router_rounded,
                          iconColor: c.uhdGold,
                          title: '北京联通 rtp2httpd / udpxy',
                          subtitle: '支持组播转单播、FCC 快速切台与多线自动容灾',
                          onTap: () => _quickConnectPreset(
                            RelayType.rtp2httpd,
                            'http://192.168.1.1:5140',
                            '北京联通家庭 IPTV',
                            'http://192.168.1.1:5140/playlist.m3u',
                            'http://192.168.1.1:5140/epg.xml.gz',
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

/// Streamlined two-section editor:
/// 1. Essentials: Service type pills, gateway URL with auto-probe & auto-fill, name, URL, optional EPG
/// 2. Advanced (collapsed by default): region, catchup protocol, timezone, offset, token, UA, host rewrite
class _SubscriptionEditorDialog extends StatefulWidget {
  const _SubscriptionEditorDialog({
    this.existing,
    this.preset,
    required this.probeService,
  });

  final Subscription? existing;
  final Subscription? preset;
  final LanProbeService probeService;

  @override
  State<_SubscriptionEditorDialog> createState() =>
      _SubscriptionEditorDialogState();
}

class _SubscriptionEditorDialogState extends State<_SubscriptionEditorDialog> {
  final _formKey = GlobalKey<FormState>();

  late String _regionId;
  late TextEditingController _nameCtrl;
  late TextEditingController _urlCtrl;
  late TextEditingController _epgCtrl;
  late TextEditingController _baseUrlCtrl;
  late TextEditingController _tokenCtrl;
  late TextEditingController _uaCtrl;
  late RelayType _relayType;
  late CatchupProtocol _catchupProtocol;
  late CatchupTimezoneMode _timezoneMode;
  late int _seekOffsetSeconds;
  late bool _injectTzUa;
  late bool _forceRewriteProxyHost;

  bool _testing = false;
  String _probeText = '';
  bool _probeOk = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing ?? widget.preset;
    _regionId = e?.regionId ?? 'beijing_unicom';
    final relay = e?.relayConfig ??
        const RelayConfig(
          relayType: RelayType.iptvManager,
          baseUrl: 'http://192.168.2.1:5000',
          timezoneMode: CatchupTimezoneMode.utcPlus8,
        );
    _nameCtrl = TextEditingController(text: e?.name ?? 'IPTV Manager 局域网');
    _urlCtrl = TextEditingController(
      text: e?.url ?? 'http://192.168.2.1:5000/playlist.m3u',
    );
    _epgCtrl = TextEditingController(text: e?.epgUrl ?? '');
    _baseUrlCtrl = TextEditingController(text: relay.baseUrl);
    _tokenCtrl = TextEditingController(text: relay.r2hToken);
    _uaCtrl = TextEditingController(text: e?.userAgent ?? '');
    _relayType = relay.relayType;
    _catchupProtocol = relay.catchupProtocol;
    _timezoneMode = relay.timezoneMode;
    _seekOffsetSeconds = relay.seekOffsetSeconds;
    _injectTzUa = relay.injectR2hTimezoneUa;
    _forceRewriteProxyHost = relay.forceRewriteProxyHost;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _urlCtrl.dispose();
    _epgCtrl.dispose();
    _baseUrlCtrl.dispose();
    _tokenCtrl.dispose();
    _uaCtrl.dispose();
    super.dispose();
  }

  RelayConfig _buildRelay() => RelayConfig(
        relayType: _relayType,
        baseUrl: _baseUrlCtrl.text.trim(),
        catchupProtocol: _catchupProtocol,
        timezoneMode: _timezoneMode,
        seekOffsetSeconds: _seekOffsetSeconds,
        injectR2hTimezoneUa: _injectTzUa,
        r2hToken: _tokenCtrl.text.trim(),
        forceRewriteProxyHost: _forceRewriteProxyHost,
        rewritePlaceholderHosts: const ['iptv.local', 'udpxy.local'],
      );

  Future<void> _testAndAutofill() async {
    setState(() {
      _testing = true;
      _probeText = '正在探测服务网关 /health ...';
    });
    final res = await widget.probeService.probeRelay(_buildRelay());
    if (!mounted) return;
    setState(() {
      _testing = false;
      _probeOk = res.reachable && res.isReady;
      _probeText = res.message;
      if (res.detectedPlaylistUrl != null &&
          res.detectedPlaylistUrl!.isNotEmpty) {
        _urlCtrl.text = res.detectedPlaylistUrl!;
      }
      if (res.detectedEpgUrl != null) {
        _epgCtrl.text = res.detectedEpgUrl!;
      }
      if (res.serverKind == 'iptv_manager_v2' ||
          res.serverKind == 'iptv_manager_v1') {
        _relayType = RelayType.iptvManager;
        if (_nameCtrl.text.trim().isEmpty ||
            _nameCtrl.text.startsWith('IPTV Manager')) {
          _nameCtrl.text = res.serverKindLabel;
        }
      }
    });
  }

  Future<void> _save({required bool syncNow}) async {
    if (!_formKey.currentState!.validate()) return;
    final app = context.read<AppController>();
    setState(() => _saving = true);
    try {
      final sub = Subscription(
        id: widget.existing?.id,
        name: _nameCtrl.text.trim(),
        url: _urlCtrl.text.trim(),
        epgUrl: _epgCtrl.text.trim(),
        regionId: _regionId,
        relayConfig: _buildRelay(),
        userAgent: _uaCtrl.text.trim(),
        isActive: true,
        isDemo: widget.existing?.isDemo ?? false,
      );
      await app.saveAndSyncSubscription(sub, activate: true, syncNow: syncNow);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _probeOk = false;
          _probeText = '保存/同步失败: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isIptvManager = _relayType == RelayType.iptvManager;

    return AlertDialog(
      title: Text(widget.existing == null ? '配置 IPTV 服务' : '编辑订阅与网关'),
      content: SizedBox(
        width: 580,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '服务类型',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppTheme.colorsOf(context).onSurfaceVar,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: RelayType.values.map((t) {
                    final colors = AppTheme.colorsOf(context);
                    final selected = t == _relayType;
                    return ChoiceChip(
                      label: Text(t.shortLabel),
                      selected: selected,
                      onSelected: (_) {
                        setState(() {
                          _relayType = t;
                          if (t == RelayType.iptvManager &&
                              _baseUrlCtrl.text.contains(':5140')) {
                            _baseUrlCtrl.text = 'http://192.168.2.1:5000';
                            _urlCtrl.text =
                                'http://192.168.2.1:5000/playlist.m3u';
                          } else if (t == RelayType.rtp2httpd &&
                              _baseUrlCtrl.text.contains(':5000')) {
                            _baseUrlCtrl.text = 'http://192.168.1.1:5140';
                            _urlCtrl.text =
                                'http://192.168.1.1:5140/playlist.m3u';
                          }
                        });
                      },
                      labelStyle: TextStyle(
                        fontSize: 12,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w400,
                        color: selected
                            ? colors.onPrimaryContainer
                            : colors.onSurfaceVar,
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _baseUrlCtrl,
                        decoration: InputDecoration(
                          labelText: '服务网关地址',
                          hintText: isIptvManager
                              ? 'http://192.168.2.1:5000'
                              : 'http://192.168.1.1:5140',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonalIcon(
                      onPressed: _testing ? null : _testAndAutofill,
                      icon: const Icon(Icons.radar_rounded, size: 18),
                      label: Text(_testing ? '探测中' : '自动探测'),
                    ),
                  ],
                ),
                if (_probeText.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Builder(
                    builder: (ctx) {
                      final colors = AppTheme.colorsOf(ctx);
                      return Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: _probeOk
                              ? colors.online.withValues(alpha: 0.14)
                              : colors.live.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          _probeText,
                          style: TextStyle(
                            fontSize: 12,
                            color: _probeOk ? colors.online : colors.uhdGold,
                          ),
                        ),
                      );
                    },
                  ),
                ],
                const SizedBox(height: 12),
                TextFormField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(labelText: '订阅名称'),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? '请输入订阅名称' : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _urlCtrl,
                  decoration: const InputDecoration(
                    labelText: '播放列表地址 (M3U / TXT / catalog.json)',
                  ),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? '请输入播放列表地址' : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _epgCtrl,
                  decoration: const InputDecoration(
                    labelText: 'XMLTV EPG 地址（可选，留空不影响播放）',
                  ),
                ),
                const SizedBox(height: 10),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(top: 6),
                  title: Text(
                    '高级转发选项',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.colorsOf(context).onSurfaceVar,
                    ),
                  ),
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: _regionId,
                      decoration: const InputDecoration(labelText: '区域运营商预设'),
                      items: RegionRegistry.all
                          .map(
                            (r) => DropdownMenuItem(
                              value: r.regionId,
                              child: Text(r.displayName),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _regionId = v);
                      },
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _tokenCtrl,
                      decoration: const InputDecoration(
                        labelText: 'rtp2httpd r2h-token (IPTV Manager 无需填写)',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: _uaCtrl,
                      decoration: const InputDecoration(
                        labelText: '自定义 User-Agent (可选)',
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('强行重写代理主机地址'),
                      subtitle: const Text('将 M3U 中其他 /rtp/ /rtsp/ 主机统一改为上述网关'),
                      value: _forceRewriteProxyHost,
                      onChanged: (v) =>
                          setState(() => _forceRewriteProxyHost = v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('注入 rtp2httpd 时区 UA (TZ/UTC+8)'),
                      value: _injectTzUa,
                      onChanged: (v) => setState(() => _injectTzUa = v),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: _saving ? null : () => _save(syncNow: false),
          child: const Text('仅保存'),
        ),
        FilledButton(
          onPressed: _saving ? null : () => _save(syncNow: true),
          child: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Color(0xFF04121E),
                  ),
                )
              : const Text('保存并同步'),
        ),
      ],
    );
  }
}
