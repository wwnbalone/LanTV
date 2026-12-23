import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/relay_config.dart';
import '../../core/models/subscription.dart';
import '../../core/network/lan_probe_service.dart';
import '../../core/regions/region_registry.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';

/// Subscription manager and Beijing Unicom Quick Setup Wizard.
class SubscriptionsScreen extends StatefulWidget {
  const SubscriptionsScreen({super.key});

  @override
  State<SubscriptionsScreen> createState() => _SubscriptionsScreenState();
}

class _SubscriptionsScreenState extends State<SubscriptionsScreen> {
  final LanProbeService _probe = LanProbeService();

  Future<void> _openEditor([Subscription? existing]) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _SubscriptionEditorDialog(
        existing: existing,
        probeService: _probe,
      ),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('订阅已保存并同步')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final subs = app.subscriptions;

    return Scaffold(
      appBar: AppBar(
        title: const Text('订阅源与区域配置'),
        actions: [
          TextButton.icon(
            onPressed: app.isSyncing ? null : app.loadDemoBeijingUnicom,
            icon: const Icon(Icons.auto_awesome, size: 18),
            label: const Text('载入北京联通演示源'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(),
        icon: const Icon(Icons.add),
        label: const Text('添加订阅'),
      ),
      body: Column(
        children: [
          if (app.isSyncing)
            LinearProgressIndicator(
              backgroundColor: AppTheme.surface,
              color: AppTheme.accent,
            ),
          if (app.errorBanner.isNotEmpty)
            MaterialBanner(
              content: Text(app.errorBanner),
              backgroundColor: AppTheme.liveRed.withValues(alpha: 0.16),
              actions: [
                TextButton(
                  onPressed: app.clearError,
                  child: const Text('关闭'),
                ),
              ],
            ),
          Expanded(
            child: subs.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.router_outlined,
                            size: 48,
                            color: AppTheme.textMuted,
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            '尚未添加任何局域网 IPTV 订阅',
                            style: TextStyle(color: AppTheme.textSecondary),
                          ),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: () => _openEditor(),
                            icon: const Icon(Icons.add),
                            label: const Text('使用北京联通向导添加'),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
                    itemCount: subs.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, idx) {
                      final sub = subs[idx];
                      final region = RegionRegistry.byId(sub.regionId);
                      return Card(
                        child: ListTile(
                          leading: Icon(
                            sub.isActive
                                ? Icons.check_circle_rounded
                                : Icons.live_tv_outlined,
                            color: sub.isActive
                                ? AppTheme.accent
                                : AppTheme.textMuted,
                          ),
                          title: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  sub.name,
                                  style: const TextStyle(fontWeight: FontWeight.w600),
                                ),
                              ),
                              if (sub.isDemo)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppTheme.accentSoft,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: const Text(
                                    '演示',
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: AppTheme.accent,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              '${region.displayName} · ${sub.relayConfig.relayType.name} (${sub.relayConfig.baseUrl})\n'
                              '频道: ${sub.channelCount} · 回看时区: ${sub.relayConfig.timezoneMode.displayName}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppTheme.textSecondary,
                                height: 1.4,
                              ),
                            ),
                          ),
                          isThreeLine: true,
                          onTap: sub.id == null
                              ? null
                              : () => app.activateSubscription(sub.id!),
                          trailing: Wrap(
                            spacing: 4,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.refresh_rounded),
                                tooltip: '立即同步',
                                onPressed: app.isSyncing
                                    ? null
                                    : () => app.saveAndSyncSubscription(
                                          sub,
                                          activate: sub.isActive,
                                        ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.edit_outlined),
                                tooltip: '编辑',
                                onPressed: () => _openEditor(sub),
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline),
                                color: AppTheme.liveRed,
                                tooltip: '删除',
                                onPressed: sub.id == null
                                    ? null
                                    : () => app.deleteSubscription(sub.id!),
                              ),
                            ],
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
}

class _SubscriptionEditorDialog extends StatefulWidget {
  const _SubscriptionEditorDialog({
    this.existing,
    required this.probeService,
  });

  final Subscription? existing;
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
    final e = widget.existing;
    _regionId = e?.regionId ?? 'beijing_unicom';
    final relay = e?.relayConfig ?? RegionRegistry.byId(_regionId).defaultRelayConfig();
    _nameCtrl = TextEditingController(
      text: e?.name ?? '北京联通家庭 IPTV',
    );
    _urlCtrl = TextEditingController(
      text: e?.url ?? 'http://192.168.1.1:5140/playlist.m3u',
    );
    _epgCtrl = TextEditingController(
      text: e?.epgUrl ?? 'http://192.168.1.1:5140/epg.xml.gz',
    );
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

  Future<void> _testConnection() async {
    setState(() {
      _testing = true;
      _probeText = '正在探测局域网转发网关...';
    });
    final res = await widget.probeService.probeRelay(_buildRelay());
    if (!mounted) return;
    setState(() {
      _testing = false;
      _probeOk = res.reachable;
      _probeText = res.message;
      if (res.detectedPlaylistUrl != null && _urlCtrl.text.trim().isEmpty) {
        _urlCtrl.text = res.detectedPlaylistUrl!;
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
    final adapter = RegionRegistry.byId(_regionId);
    final templates = adapter.quickTemplates();

    return AlertDialog(
      title: Text(widget.existing == null ? '添加局域网 IPTV 订阅' : '编辑订阅与转发规则'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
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
                    if (v == null) return;
                    final next = RegionRegistry.byId(v).defaultRelayConfig();
                    setState(() {
                      _regionId = v;
                      _relayType = next.relayType;
                      _timezoneMode = next.timezoneMode;
                    });
                  },
                ),
                const SizedBox(height: 10),
                const Text(
                  '快速模板',
                  style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: templates.map((t) {
                    return ActionChip(
                      label: Text(t.title, style: const TextStyle(fontSize: 11)),
                      onPressed: () {
                        setState(() {
                          _nameCtrl.text = t.title;
                          _urlCtrl.text = t.playlistUrl;
                          _epgCtrl.text = t.epgUrl;
                          _relayType = t.defaultRelayConfig.relayType;
                          _baseUrlCtrl.text = t.defaultRelayConfig.baseUrl;
                          _catchupProtocol = t.defaultRelayConfig.catchupProtocol;
                          _timezoneMode = t.defaultRelayConfig.timezoneMode;
                          _forceRewriteProxyHost =
                              t.defaultRelayConfig.forceRewriteProxyHost;
                        });
                      },
                    );
                  }).toList(),
                ),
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
                    labelText: 'M3U / TXT 订阅地址 (支持 http:// 或本地文件路径)',
                  ),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? '请输入订阅地址' : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _epgCtrl,
                  decoration: const InputDecoration(
                    labelText: 'XMLTV EPG 地址 (可留空自动读取 x-tvg-url)',
                  ),
                ),
                const SizedBox(height: 14),
                const Divider(),
                const SizedBox(height: 10),
                DropdownButtonFormField<RelayType>(
                  initialValue: _relayType,
                  decoration: const InputDecoration(labelText: '转发服务类型'),
                  items: RelayType.values
                      .map(
                        (e) => DropdownMenuItem(
                          value: e,
                          child: Text(e.displayName),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _relayType = v);
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _baseUrlCtrl,
                        decoration: const InputDecoration(
                          labelText: '局域网转发网关地址',
                          hintText: 'http://192.168.1.1:5140',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonalIcon(
                      onPressed: _testing ? null : _testConnection,
                      icon: const Icon(Icons.network_check, size: 18),
                      label: const Text('测试'),
                    ),
                  ],
                ),
                if (_probeText.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    _probeText,
                    style: TextStyle(
                      fontSize: 12,
                      color: _probeOk ? AppTheme.catchupGreen : AppTheme.liveRed,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                DropdownButtonFormField<CatchupProtocol>(
                  initialValue: _catchupProtocol,
                  decoration: const InputDecoration(labelText: '回看协议策略'),
                  items: CatchupProtocol.values
                      .map(
                        (e) => DropdownMenuItem(
                          value: e,
                          child: Text(e.displayName),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _catchupProtocol = v);
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<CatchupTimezoneMode>(
                  initialValue: _timezoneMode,
                  decoration: const InputDecoration(labelText: '回看时间时区'),
                  items: CatchupTimezoneMode.values
                      .map(
                        (e) => DropdownMenuItem(
                          value: e,
                          child: Text(e.displayName),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _timezoneMode = v);
                  },
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final entry in const [(-28800, '-8h'), (0, '0h'), (28800, '+8h')])
                      ChoiceChip(
                        label: Text('回看偏移 ${entry.$2}'),
                        selected: _seekOffsetSeconds == entry.$1,
                        onSelected: (_) =>
                            setState(() => _seekOffsetSeconds = entry.$1),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _tokenCtrl,
                  decoration: const InputDecoration(
                    labelText: 'rtp2httpd r2h-token (可选)',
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
                  onChanged: (v) => setState(() => _forceRewriteProxyHost = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('注入 rtp2httpd 时区 User-Agent (TZ/UTC+8)'),
                  value: _injectTzUa,
                  onChanged: (v) => setState(() => _injectTzUa = v),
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
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('保存并同步'),
        ),
      ],
    );
  }
}
