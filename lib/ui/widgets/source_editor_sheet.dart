import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/relay_config.dart';
import '../../core/models/subscription.dart';
import '../../core/network/lan_discovery_service.dart';
import '../../core/network/lan_probe_service.dart';
import '../../core/network/source_input_helper.dart';
import '../../core/platform/platform_bridge.dart';
import '../../core/regions/region_registry.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';

/// Opens the subscription / LAN gateway editor as an M3 draggable bottom sheet
/// on compact mobile screens and as a centered dialog on tablets, desktops, and TV.
Future<bool?> showSubscriptionEditor(
  BuildContext context, {
  Subscription? existing,
  Subscription? preset,
  LanProbeService? probeService,
  LanDiscoveryService? discoveryService,
  String? initialRawInput,
  PickedPlaylistFile? initialLocalFile,
}) {
  final size = MediaQuery.sizeOf(context);
  final isTv = context.read<AppController>().isTvMode;
  final useBottomSheet = !isTv && size.shortestSide < 600;
  final effectiveProbe = probeService ?? LanProbeService();
  final effectiveDiscovery =
      discoveryService ?? LanDiscoveryService(probeService: effectiveProbe);

  if (useBottomSheet) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      enableDrag: true,
      builder: (_) => _SourceEditorSurface(
        existing: existing,
        preset: preset,
        probeService: effectiveProbe,
        discoveryService: effectiveDiscovery,
        initialRawInput: initialRawInput,
        initialLocalFile: initialLocalFile,
        isBottomSheet: true,
      ),
    );
  }

  return showDialog<bool>(
    context: context,
    builder: (_) => Dialog(
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620, maxHeight: 720),
        child: _SourceEditorSurface(
          existing: existing,
          preset: preset,
          probeService: effectiveProbe,
          discoveryService: effectiveDiscovery,
          initialRawInput: initialRawInput,
          initialLocalFile: initialLocalFile,
          isBottomSheet: false,
        ),
      ),
    ),
  );
}

class _SourceEditorSurface extends StatefulWidget {
  const _SourceEditorSurface({
    this.existing,
    this.preset,
    required this.probeService,
    required this.discoveryService,
    this.initialRawInput,
    this.initialLocalFile,
    required this.isBottomSheet,
  });

  final Subscription? existing;
  final Subscription? preset;
  final LanProbeService probeService;
  final LanDiscoveryService discoveryService;
  final String? initialRawInput;
  final PickedPlaylistFile? initialLocalFile;
  final bool isBottomSheet;

  @override
  State<_SourceEditorSurface> createState() => _SourceEditorSurfaceState();
}

class _SourceEditorSurfaceState extends State<_SourceEditorSurface> {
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

  final FocusNode _gatewayFocus = FocusNode();
  final FocusNode _playlistFocus = FocusNode();
  final FocusNode _nameFocus = FocusNode();
  final FocusNode _epgFocus = FocusNode();

  bool _testing = false;
  String _probeText = '';
  bool _probeOk = false;
  bool _saving = false;

  bool _showClipboardHint = false;
  bool _scanningLan = false;
  String _scanNotice = '';
  List<DiscoveredLanServer> _discoveredServers = const [];
  List<String> _detectedGateways = const [];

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

    _baseUrlCtrl.addListener(_onFieldChanged);
    _urlCtrl.addListener(_onFieldChanged);
    _nameCtrl.addListener(_onFieldChanged);
    _epgCtrl.addListener(_onFieldChanged);

    if (widget.initialLocalFile != null) {
      _applyLocalFile(widget.initialLocalFile!);
    } else if (widget.initialRawInput != null &&
        widget.initialRawInput!.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final parsed = _applyRawText(widget.initialRawInput!);
        if (parsed != null && !parsed.isLocalFile && parsed.baseUrl.isNotEmpty) {
          unawaited(_testAndAutofill());
        }
      });
    } else if (widget.existing == null && widget.preset == null) {
      unawaited(_checkClipboardHint());
    }

    unawaited(_loadLanGateways());
  }

  void _onFieldChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _baseUrlCtrl.removeListener(_onFieldChanged);
    _urlCtrl.removeListener(_onFieldChanged);
    _nameCtrl.removeListener(_onFieldChanged);
    _epgCtrl.removeListener(_onFieldChanged);
    _nameCtrl.dispose();
    _urlCtrl.dispose();
    _epgCtrl.dispose();
    _baseUrlCtrl.dispose();
    _tokenCtrl.dispose();
    _uaCtrl.dispose();
    _gatewayFocus.dispose();
    _playlistFocus.dispose();
    _nameFocus.dispose();
    _epgFocus.dispose();
    super.dispose();
  }

  int get _advancedCustomCount {
    var count = 0;
    if (_regionId != 'beijing_unicom') count++;
    if (_tokenCtrl.text.trim().isNotEmpty) count++;
    if (_uaCtrl.text.trim().isNotEmpty) count++;
    if (_forceRewriteProxyHost) count++;
    if (_injectTzUa) count++;
    return count;
  }

  Future<void> _loadLanGateways() async {
    final info = await PlatformBridge.getLanNetworkInfo();
    if (!mounted) return;
    setState(() {
      _detectedGateways = info.gateways;
      if (widget.existing == null &&
          widget.preset == null &&
          widget.initialRawInput == null &&
          widget.initialLocalFile == null &&
          info.gateways.isNotEmpty &&
          _baseUrlCtrl.text.trim() == 'http://192.168.2.1:5000') {
        final gw = info.gateways.first;
        final port = _relayType == RelayType.rtp2httpd
            ? 5140
            : (_relayType == RelayType.udpxy ? 4022 : 5000);
        _baseUrlCtrl.text = 'http://$gw:$port';
        _urlCtrl.text = 'http://$gw:$port/playlist.m3u';
      }
    });
  }

  Future<void> _checkClipboardHint() async {
    final hint = await PlatformBridge.inspectClipboardUrlHint();
    if (!mounted) return;
    if (hint.hasUrl) {
      setState(() => _showClipboardHint = true);
    }
  }

  void _applyLocalFile(PickedPlaylistFile file) {
    final parsed = SourceInputHelper.parseRawInput(file.path, fileName: file.name);
    if (parsed == null) return;
    _relayType = RelayType.direct;
    _baseUrlCtrl.text = '';
    _urlCtrl.text = parsed.playlistUrl;
    _nameCtrl.text = parsed.suggestedName;
    _epgCtrl.text = '';
    _probeOk = true;
    _probeText = '已选择本地文件：${file.name}';
  }

  ParsedSourceInput? _applyRawText(String raw) {
    final parsed = SourceInputHelper.parseRawInput(raw);
    if (parsed == null) {
      // Fallback: put trimmed text directly into playlist URL.
      final fallback = raw.trim();
      if (fallback.isEmpty) return null;
      setState(() {
        _urlCtrl.text = fallback;
        _probeOk = false;
        _probeText = '已填入剪贴板内容，请核对地址格式';
      });
      return null;
    }

    setState(() {
      _relayType = parsed.relayType;
      if (parsed.baseUrl.isNotEmpty) {
        _baseUrlCtrl.text = parsed.baseUrl;
      }
      _urlCtrl.text = parsed.playlistUrl;
      if (parsed.epgUrl.isNotEmpty) {
        _epgCtrl.text = parsed.epgUrl;
      }
      if (_nameCtrl.text.trim().isEmpty ||
          _nameCtrl.text == 'IPTV Manager 局域网' ||
          _nameCtrl.text.startsWith('IPTV Manager (') ||
          _nameCtrl.text.startsWith('rtp2httpd (')) {
        _nameCtrl.text = parsed.suggestedName;
      }
      _showClipboardHint = false;
      _probeOk = parsed.isLocalFile;
      _probeText = '已智能识别：${parsed.displaySummary}';
    });
    unawaited(PlatformBridge.performHaptic(AndroidHapticType.confirm));
    return parsed;
  }

  Future<void> _pasteAndRecognize({bool autoProbe = true}) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (!mounted) return;
    if (text.isEmpty) {
      unawaited(PlatformBridge.performHaptic(AndroidHapticType.reject));
      setState(() {
        _probeOk = false;
        _probeText = '剪贴板为空，请先复制直播源链接或网关地址';
      });
      return;
    }
    final parsed = _applyRawText(text);
    if (autoProbe &&
        parsed != null &&
        !parsed.isLocalFile &&
        parsed.baseUrl.isNotEmpty) {
      await _testAndAutofill();
    }
  }

  Future<void> _pasteIntoController(
    TextEditingController ctrl, {
    bool isGateway = false,
  }) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (!mounted || text.isEmpty) return;
    ctrl.text = isGateway ? SourceInputHelper.normalizeGatewayInput(text) : text;
    unawaited(PlatformBridge.performHaptic(AndroidHapticType.click));
  }

  Future<void> _pickLocalFile() async {
    final picked = await PlatformBridge.pickPlaylistFile();
    if (!mounted || picked == null) return;
    setState(() {
      _applyLocalFile(picked);
      _showClipboardHint = false;
    });
    unawaited(PlatformBridge.performHaptic(AndroidHapticType.confirm));
  }

  Future<void> _scanLanServers() async {
    setState(() {
      _scanningLan = true;
      _scanNotice = '正在扫描当前局域网网关与 mDNS 服务...';
    });
    final report = await widget.discoveryService.discover();
    if (!mounted) return;
    setState(() {
      _scanningLan = false;
      _discoveredServers = report.servers;
      if (report.networkInfo.gateways.isNotEmpty) {
        _detectedGateways = report.networkInfo.gateways;
      }
      _scanNotice = report.servers.isEmpty
          ? '已扫描 ${report.scannedHostCount} 个内网地址，未发现运行中的 IPTV 服务'
          : '发现 ${report.servers.length} 个可用服务，点击即可自动填充';
    });
    unawaited(
      PlatformBridge.performHaptic(
        report.servers.isEmpty
            ? AndroidHapticType.reject
            : AndroidHapticType.confirm,
      ),
    );
  }

  void _applyDiscoveredServer(DiscoveredLanServer server) {
    setState(() {
      _relayType = server.relayType;
      _baseUrlCtrl.text = server.baseUrl;
      _urlCtrl.text = server.playlistUrl;
      _epgCtrl.text = server.epgUrl;
      _nameCtrl.text = server.suggestedName;
      _probeOk = server.probeResult.reachable && server.probeResult.isReady;
      _probeText = server.probeResult.message;
      _showClipboardHint = false;
    });
    unawaited(PlatformBridge.performHaptic(AndroidHapticType.confirm));
  }

  void _applyGatewayQuickChip(String token) {
    unawaited(PlatformBridge.performHaptic(AndroidHapticType.segmentTick));
    if (token.startsWith('http://')) {
      if (token == 'http://') {
        if (!_baseUrlCtrl.text.trim().startsWith('http')) {
          _baseUrlCtrl.text = 'http://${_baseUrlCtrl.text.trim()}';
        }
      } else {
        _baseUrlCtrl.text = token;
        _urlCtrl.text = '$token/playlist.m3u';
      }
      return;
    }
    if (token.startsWith(':')) {
      final raw = _baseUrlCtrl.text.trim();
      final normalized = SourceInputHelper.normalizeGatewayInput(
        raw.isEmpty ? '192.168.2.1' : raw,
      );
      final uri = Uri.tryParse(normalized);
      if (uri != null && uri.host.isNotEmpty) {
        final port = int.tryParse(token.substring(1));
        if (port != null) {
          final updated = '${uri.scheme}://${uri.host}:$port';
          _baseUrlCtrl.text = updated;
          if (_urlCtrl.text.trim().isEmpty ||
              _urlCtrl.text.contains('/playlist.m3u') ||
              _urlCtrl.text.contains('/catalog.json')) {
            _urlCtrl.text = '$updated/playlist.m3u';
          }
          return;
        }
      }
      _baseUrlCtrl.text = '$raw$token';
    }
  }

  void _applyPlaylistQuickChip(String token) {
    unawaited(PlatformBridge.performHaptic(AndroidHapticType.segmentTick));
    if (token.startsWith('http://') || token.startsWith('https://')) {
      _urlCtrl.text = token;
      return;
    }
    final origin = SourceInputHelper.normalizeGatewayInput(_baseUrlCtrl.text);
    _urlCtrl.text = origin.isNotEmpty ? '$origin$token' : token;
  }

  RelayConfig _buildRelay() => RelayConfig(
        relayType: _relayType,
        baseUrl: SourceInputHelper.normalizeGatewayInput(_baseUrlCtrl.text),
        catchupProtocol: _catchupProtocol,
        timezoneMode: _timezoneMode,
        seekOffsetSeconds: _seekOffsetSeconds,
        injectR2hTimezoneUa: _injectTzUa,
        r2hToken: _tokenCtrl.text.trim(),
        forceRewriteProxyHost: _forceRewriteProxyHost,
        rewritePlaceholderHosts: const ['iptv.local', 'udpxy.local'],
      );

  Future<void> _testAndAutofill() async {
    final normalized = SourceInputHelper.normalizeGatewayInput(_baseUrlCtrl.text);
    if (normalized.isNotEmpty && normalized != _baseUrlCtrl.text.trim()) {
      _baseUrlCtrl.text = normalized;
    }
    setState(() {
      _testing = true;
      _probeText = '正在探测服务网关 /health ...';
    });
    final res = await widget.probeService.probeRelay(_buildRelay());
    if (!mounted) return;
    final ok = res.reachable && res.isReady;
    unawaited(
      PlatformBridge.performHaptic(
        ok ? AndroidHapticType.confirm : AndroidHapticType.reject,
      ),
    );
    setState(() {
      _testing = false;
      _probeOk = ok;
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
    if (!_formKey.currentState!.validate()) {
      unawaited(PlatformBridge.performHaptic(AndroidHapticType.reject));
      return;
    }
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
      unawaited(PlatformBridge.performHaptic(AndroidHapticType.confirm));
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      unawaited(PlatformBridge.performHaptic(AndroidHapticType.reject));
      if (mounted) {
        setState(() {
          _saving = false;
          _probeOk = false;
          _probeText = '保存/同步失败: $e';
        });
      }
    }
  }

  Widget _buildQuickChips(
    AppColors c,
    List<String> chips,
    ValueChanged<String> onTap,
  ) {
    return SizedBox(
      height: 30,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: chips.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (_, idx) {
          final label = chips[idx];
          return ActionChip(
            label: Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontFamily: 'monospace',
                color: c.onSurfaceVar,
              ),
            ),
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onPressed: () => onTap(label),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.colorsOf(context);
    final isIptvManager = _relayType == RelayType.iptvManager;
    final bottomInset = widget.isBottomSheet
        ? MediaQuery.viewInsetsOf(context).bottom
        : 0.0;
    final title = widget.existing == null ? '配置 IPTV 服务' : '编辑订阅与网关';
    final gatewayChips =
        SourceInputHelper.buildGatewayQuickChips(_detectedGateways, _relayType);
    final playlistChips = SourceInputHelper.buildPlaylistQuickChips(
      _baseUrlCtrl.text,
      _relayType,
    );

    final formBody = SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Smart clipboard URL hint (only shown when OS classification confirms a URL)
            if (_showClipboardHint) ...[
              Container(
                key: const Key('clipboard_url_hint_banner'),
                padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                decoration: BoxDecoration(
                  color: c.primaryContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.content_paste_go_rounded,
                      size: 18,
                      color: c.onPrimaryContainer,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '检测到剪贴板中的链接，可一键填入并自动识别',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: c.onPrimaryContainer,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => unawaited(_pasteAndRecognize()),
                      child: const Text('识别填入'),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        Icons.close_rounded,
                        size: 16,
                        color: c.onPrimaryContainer,
                      ),
                      onPressed: () =>
                          setState(() => _showClipboardHint = false),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],

            // Quick tools strip
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  key: const Key('editor_scan_lan_button'),
                  onPressed: _scanningLan ? null : _scanLanServers,
                  icon: _scanningLan
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.radar_rounded, size: 17),
                  label: Text(_scanningLan ? '扫描中…' : '扫描局域网'),
                ),
                OutlinedButton.icon(
                  key: const Key('editor_smart_paste_button'),
                  onPressed: () => unawaited(_pasteAndRecognize()),
                  icon: const Icon(Icons.content_paste_rounded, size: 17),
                  label: const Text('剪贴板识别'),
                ),
                OutlinedButton.icon(
                  key: const Key('editor_pick_file_button'),
                  onPressed: () => unawaited(_pickLocalFile()),
                  icon: const Icon(Icons.folder_open_rounded, size: 17),
                  label: const Text('导入本地文件'),
                ),
              ],
            ),

            if (_scanNotice.isNotEmpty || _discoveredServers.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: c.surfaceContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_scanNotice.isNotEmpty)
                      Text(
                        _scanNotice,
                        style: TextStyle(fontSize: 12, color: c.onSurfaceVar),
                      ),
                    for (final srv in _discoveredServers) ...[
                      const SizedBox(height: 6),
                      Material(
                        color: c.surfaceLow,
                        borderRadius: BorderRadius.circular(10),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => _applyDiscoveredServer(srv),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.dns_rounded,
                                  size: 18,
                                  color: srv.probeResult.isReady
                                      ? c.online
                                      : c.uhdGold,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        srv.suggestedName,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: c.onSurface,
                                        ),
                                      ),
                                      Text(
                                        '${srv.baseUrl} · ${srv.probeResult.latencyMs}ms · ${srv.sourceLabel}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: c.onSurfaceVar,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Text(
                                  '填入',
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

            const SizedBox(height: 16),
            Text(
              '服务类型',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: c.onSurfaceVar,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: RelayType.values.map((t) {
                final selected = t == _relayType;
                return ChoiceChip(
                  label: Text(t.shortLabel),
                  selected: selected,
                  onSelected: (_) {
                    unawaited(
                      PlatformBridge.performHaptic(
                        AndroidHapticType.segmentTick,
                      ),
                    );
                    setState(() {
                      _relayType = t;
                      final host = _detectedGateways.isNotEmpty
                          ? _detectedGateways.first
                          : (t == RelayType.iptvManager
                              ? '192.168.2.1'
                              : '192.168.1.1');
                      if (t == RelayType.iptvManager &&
                          (_baseUrlCtrl.text.contains(':5140') ||
                              _baseUrlCtrl.text.contains(':4022'))) {
                        _baseUrlCtrl.text = 'http://$host:5000';
                        _urlCtrl.text = 'http://$host:5000/playlist.m3u';
                      } else if (t == RelayType.rtp2httpd &&
                          (_baseUrlCtrl.text.contains(':5000') ||
                              _baseUrlCtrl.text.contains(':4022'))) {
                        _baseUrlCtrl.text = 'http://$host:5140';
                        _urlCtrl.text = 'http://$host:5140/playlist.m3u';
                      } else if (t == RelayType.udpxy &&
                          (_baseUrlCtrl.text.contains(':5000') ||
                              _baseUrlCtrl.text.contains(':5140'))) {
                        _baseUrlCtrl.text = 'http://$host:4022';
                      }
                    });
                  },
                  labelStyle: TextStyle(
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected ? c.onPrimaryContainer : c.onSurfaceVar,
                  ),
                );
              }).toList(),
            ),

            if (_relayType != RelayType.direct) ...[
              const SizedBox(height: 14),
              TextFormField(
                key: const Key('editor_gateway_field'),
                controller: _baseUrlCtrl,
                focusNode: _gatewayFocus,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.next,
                autocorrect: false,
                enableSuggestions: false,
                autofillHints: const [AutofillHints.url],
                onFieldSubmitted: (_) => _playlistFocus.requestFocus(),
                decoration: InputDecoration(
                  labelText: '服务网关地址',
                  hintText: isIptvManager
                      ? 'http://192.168.2.1:5000'
                      : 'http://192.168.1.1:5140',
                  prefixIcon: const Icon(Icons.router_rounded, size: 19),
                  suffixIcon: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_baseUrlCtrl.text.isNotEmpty)
                        IconButton(
                          tooltip: '清空',
                          icon: const Icon(Icons.clear_rounded, size: 18),
                          onPressed: () => _baseUrlCtrl.clear(),
                        ),
                      IconButton(
                        tooltip: '粘贴',
                        icon: const Icon(Icons.content_paste_rounded, size: 18),
                        onPressed: () => unawaited(
                          _pasteIntoController(_baseUrlCtrl, isGateway: true),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              _buildQuickChips(c, gatewayChips, _applyGatewayQuickChip),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  onPressed: _testing ? null : _testAndAutofill,
                  icon: _testing
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.network_check_rounded, size: 18),
                  label: Text(_testing ? '正在探测网关…' : '自动探测网关并补全地址'),
                ),
              ),
            ],

            if (_probeText.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: _probeOk
                      ? c.online.withValues(alpha: 0.14)
                      : c.live.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      _probeOk
                          ? Icons.check_circle_outline_rounded
                          : Icons.info_outline_rounded,
                      size: 16,
                      color: _probeOk ? c.online : c.uhdGold,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _probeText,
                        style: TextStyle(
                          fontSize: 12,
                          color: _probeOk ? c.online : c.uhdGold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 14),
            TextFormField(
              key: const Key('editor_playlist_field'),
              controller: _urlCtrl,
              focusNode: _playlistFocus,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.next,
              autocorrect: false,
              enableSuggestions: false,
              autofillHints: const [AutofillHints.url],
              onFieldSubmitted: (_) => _nameFocus.requestFocus(),
              decoration: InputDecoration(
                labelText: '播放列表地址 (M3U / TXT / catalog.json)',
                prefixIcon: const Icon(Icons.link_rounded, size: 19),
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_urlCtrl.text.isNotEmpty)
                      IconButton(
                        tooltip: '清空',
                        icon: const Icon(Icons.clear_rounded, size: 18),
                        onPressed: () => _urlCtrl.clear(),
                      ),
                    IconButton(
                      tooltip: '粘贴',
                      icon: const Icon(Icons.content_paste_rounded, size: 18),
                      onPressed: () => unawaited(_pasteIntoController(_urlCtrl)),
                    ),
                  ],
                ),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? '请输入播放列表地址' : null,
            ),
            if (_relayType != RelayType.direct) ...[
              const SizedBox(height: 6),
              _buildQuickChips(c, playlistChips, _applyPlaylistQuickChip),
            ],

            const SizedBox(height: 12),
            TextFormField(
              key: const Key('editor_name_field'),
              controller: _nameCtrl,
              focusNode: _nameFocus,
              textInputAction: TextInputAction.next,
              onFieldSubmitted: (_) => _epgFocus.requestFocus(),
              decoration: InputDecoration(
                labelText: '订阅名称',
                prefixIcon: const Icon(Icons.label_outline_rounded, size: 19),
                suffixIcon: _nameCtrl.text.isNotEmpty
                    ? IconButton(
                        tooltip: '清空',
                        icon: const Icon(Icons.clear_rounded, size: 18),
                        onPressed: () => _nameCtrl.clear(),
                      )
                    : null,
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? '请输入订阅名称' : null,
            ),

            const SizedBox(height: 12),
            TextFormField(
              key: const Key('editor_epg_field'),
              controller: _epgCtrl,
              focusNode: _epgFocus,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.done,
              autocorrect: false,
              enableSuggestions: false,
              autofillHints: const [AutofillHints.url],
              decoration: InputDecoration(
                labelText: 'XMLTV EPG 地址（可选，留空自动使用内置公开节目单）',
                prefixIcon:
                    const Icon(Icons.event_note_outlined, size: 19),
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_epgCtrl.text.isNotEmpty)
                      IconButton(
                        tooltip: '清空',
                        icon: const Icon(Icons.clear_rounded, size: 18),
                        onPressed: () => _epgCtrl.clear(),
                      ),
                    IconButton(
                      tooltip: '粘贴',
                      icon: const Icon(Icons.content_paste_rounded, size: 18),
                      onPressed: () => unawaited(_pasteIntoController(_epgCtrl)),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 30,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final preset in const [
                    ('112114 节目单', 'https://epg.112114.xyz/pp.xml.gz'),
                    ('51zmt 节目单', 'http://epg.51zmt.top:8000/e.xml.gz'),
                    ('epg.pw 节目单', 'https://epg.pw/xmltv/epg_CN.xml.gz'),
                  ]) ...[
                    ActionChip(
                      label: Text(
                        preset.$1,
                        style: TextStyle(fontSize: 11.5, color: c.onSurfaceVar),
                      ),
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      onPressed: () => _epgCtrl.text = preset.$2,
                    ),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 12),
            Material(
              color: c.surfaceContainer,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: ExpansionTile(
                shape: const Border(),
                collapsedShape: const Border(),
                tilePadding: const EdgeInsets.symmetric(horizontal: 14),
                childrenPadding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
                title: Row(
                  children: [
                    Text(
                      '高级转发选项',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: c.onSurface,
                      ),
                    ),
                    if (_advancedCustomCount > 0) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: c.primaryContainer,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '$_advancedCustomCount 项已改',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: c.onPrimaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ],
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
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: const InputDecoration(
                      labelText: 'rtp2httpd r2h-token (IPTV Manager 无需填写)',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _uaCtrl,
                    autocorrect: false,
                    enableSuggestions: false,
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
            ),
          ],
        ),
      ),
    );

    final stickyActions = Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
      decoration: BoxDecoration(
        color: widget.isBottomSheet ? c.surfaceLow : c.surfaceHigh,
        border: Border(top: BorderSide(color: c.outlineVariant)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            OutlinedButton(
              onPressed: _saving ? null : () => _save(syncNow: false),
              child: const Text('仅保存'),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                onPressed: _saving ? null : () => _save(syncNow: true),
                child: _saving
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: c.onPrimary,
                        ),
                      )
                    : const Text('保存并同步'),
              ),
            ),
          ],
        ),
      ),
    );

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(20, widget.isBottomSheet ? 0 : 16, 12, 10),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: c.onSurface,
                  ),
                ),
              ),
              IconButton(
                tooltip: '关闭',
                icon: const Icon(Icons.close_rounded, size: 20),
                color: c.onSurfaceVar,
                onPressed: _saving
                    ? null
                    : () => Navigator.of(context).pop(false),
              ),
            ],
          ),
        ),
        Flexible(child: formBody),
        stickyActions,
      ],
    );

    if (widget.isBottomSheet) {
      return Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.9,
          ),
          child: content,
        ),
      );
    }

    return content;
  }
}
