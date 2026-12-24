import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/relay_config.dart';

/// Diagnostic result of probing a LAN IPTV server (iptv-manager / rtp2httpd / udpxy).
class LanProbeResult {
  const LanProbeResult({
    required this.reachable,
    required this.message,
    this.statusCode,
    this.latencyMs = 0,
    this.detectedPlaylistUrl,
    this.detectedCatalogUrl,
    this.detectedEpgUrl,
    this.serverKind = 'generic',
    this.channelCount,
    this.stationCount,
    this.activeClients,
    this.maxClients,
    this.snapshot,
    this.isReady = true,
  });

  final bool reachable;
  final String message;
  final int? statusCode;
  final int latencyMs;
  final String? detectedPlaylistUrl;
  final String? detectedCatalogUrl;
  final String? detectedEpgUrl;
  final String serverKind;
  final int? channelCount;
  final int? stationCount;
  final int? activeClients;
  final int? maxClients;
  final String? snapshot;
  final bool isReady;

  String get serverKindLabel => switch (serverKind) {
        'iptv_manager_v2' => 'IPTV Manager v2 (局域网)',
        'iptv_manager_v1' => 'IPTV Manager v1 (聚合)',
        'rtp2httpd' => 'rtp2httpd',
        'udpxy' => 'udpxy',
        _ => '通用服务',
      };
}

/// Utility service for testing LAN server reachability and downloading playlists/catalogs.
class LanProbeService {
  LanProbeService({http.Client? httpClient})
      : _httpClient = httpClient ?? http.Client();

  final http.Client _httpClient;

  /// Probes `/health`, `/status`, or `/playlist.m3u` on [relay].
  Future<LanProbeResult> probeRelay(
    RelayConfig relay, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final base = relay.normalizedBaseUrl;
    final baseUri = relay.baseUri;
    if (baseUri == null) {
      return const LanProbeResult(
        reachable: false,
        isReady: false,
        message: '服务网关地址格式无效，请以 http:// 开头',
      );
    }

    final candidates = <String>[
      if (relay.relayType == RelayType.iptvManager ||
          relay.relayType == RelayType.direct)
        '$base/health',
      if (relay.relayType == RelayType.rtp2httpd) '$base/status',
      if (relay.relayType == RelayType.rtp2httpd) '$base/playlist.m3u',
      if (relay.relayType == RelayType.udpxy) '$base/status',
      if (relay.relayType != RelayType.iptvManager &&
          relay.relayType != RelayType.direct)
        '$base/health',
      base,
    ];

    final stopwatch = Stopwatch()..start();
    String lastError = '无法连接到局域网服务';

    for (final rawUrl in candidates) {
      try {
        final uri = Uri.parse(rawUrl);
        final headers = <String, String>{};
        if (relay.relayType == RelayType.rtp2httpd &&
            relay.r2hToken.trim().isNotEmpty) {
          headers['Cookie'] = 'r2h-token=${relay.r2hToken.trim()}';
        }
        final resp = await _httpClient
            .get(uri, headers: headers)
            .timeout(timeout);

        if (rawUrl.endsWith('/health')) {
          final parsed = _tryParseHealthJson(
            base: base,
            statusCode: resp.statusCode,
            body: resp.body,
            latencyMs: stopwatch.elapsedMilliseconds,
          );
          if (parsed != null) {
            stopwatch.stop();
            return parsed;
          }
        }

        if (resp.statusCode >= 200 && resp.statusCode < 400) {
          stopwatch.stop();
          final hasPlaylist = rawUrl.endsWith('/playlist.m3u') ||
              resp.body.contains('#EXTM3U');
          final kind = switch (relay.relayType) {
            RelayType.rtp2httpd => 'rtp2httpd',
            RelayType.udpxy => 'udpxy',
            _ => 'generic',
          };
          return LanProbeResult(
            reachable: true,
            isReady: true,
            serverKind: kind,
            statusCode: resp.statusCode,
            latencyMs: stopwatch.elapsedMilliseconds,
            message:
                '连接成功 (HTTP ${resp.statusCode}, ${stopwatch.elapsedMilliseconds} ms)',
            detectedPlaylistUrl: hasPlaylist ? '$base/playlist.m3u' : null,
          );
        }
        lastError = '网关返回 HTTP ${resp.statusCode}';
      } catch (e) {
        lastError = '连接失败: $e';
      }
    }

    stopwatch.stop();
    return LanProbeResult(
      reachable: false,
      isReady: false,
      latencyMs: stopwatch.elapsedMilliseconds,
      message: lastError,
    );
  }

  LanProbeResult? _tryParseHealthJson({
    required String base,
    required int statusCode,
    required String body,
    required int latencyMs,
  }) {
    final trimmed = body.trim();
    if (!trimmed.startsWith('{')) return null;
    dynamic decoded;
    try {
      decoded = jsonDecode(trimmed);
    } catch (_) {
      return null;
    }
    if (decoded is! Map) return null;

    final service = decoded['service'];
    final version = (decoded['version'] as num?)?.toInt();
    final hasOk = decoded.containsKey('ok');
    final hasReady = decoded.containsKey('ready');

    // IPTV Manager v2 (lan-only-v2)
    final isV2 = (service == 'iptv-manager' && version == 2) ||
        (hasReady && decoded.containsKey('channels') && !hasOk);
    if (isV2) {
      final ready = decoded['ready'] == true;
      final channels = (decoded['channels'] as num?)?.toInt();
      final stations = (decoded['stations'] as num?)?.toInt();
      final activeClients = (decoded['activeClients'] as num?)?.toInt();
      final maxClients = (decoded['maxClients'] as num?)?.toInt();
      final snapshot = decoded['snapshot'] as String?;
      final playlists = decoded['playlists'];
      final catalogPath =
          playlists is Map ? (playlists['catalog'] as String?) : null;
      final m3uPath = playlists is Map
          ? ((playlists['m3u'] as String?) ?? '/playlist.m3u')
          : '/playlist.m3u';

      final msg = ready
          ? 'IPTV Manager v2 在线 · ${stations ?? channels ?? 0} 台'
              '${channels != null ? " ($channels 路)" : ""}'
              '${activeClients != null && maxClients != null ? " · 并发 $activeClients/$maxClients" : ""}'
              ' · $latencyMs ms'
          : '已检测到 IPTV Manager v2，但服务尚未就绪 (HTTP $statusCode)，请检查路由器 LuCI「接入诊断」';

      return LanProbeResult(
        reachable: true,
        isReady: ready,
        serverKind: 'iptv_manager_v2',
        statusCode: statusCode,
        latencyMs: latencyMs,
        detectedPlaylistUrl: '$base$m3uPath',
        detectedCatalogUrl:
            (catalogPath != null && catalogPath.isNotEmpty)
                ? '$base$catalogPath'
                : null,
        detectedEpgUrl: '',
        channelCount: channels,
        stationCount: stations,
        activeClients: activeClients,
        maxClients: maxClients,
        snapshot: snapshot,
        message: msg,
      );
    }

    // IPTV Manager v1 (aggregator)
    final playlistMap = decoded['playlist'];
    final isV1 = decoded['ok'] == true &&
        (service == 'iptv-manager' || playlistMap is Map);
    if (isV1) {
      final epgMap = decoded['epg'];
      final capsMap = decoded['capabilities'];
      final epgEnabled = epgMap is Map && epgMap['enabled'] == true;
      final hasCatalog = capsMap is Map && capsMap['catalog'] == true;
      final channels = playlistMap is Map
          ? (playlistMap['channels'] as num?)?.toInt()
          : null;
      final lines =
          playlistMap is Map ? (playlistMap['lines'] as num?)?.toInt() : null;
      final ready =
          playlistMap is Map ? (playlistMap['ready'] != false) : true;

      return LanProbeResult(
        reachable: true,
        isReady: ready,
        serverKind: 'iptv_manager_v1',
        statusCode: statusCode,
        latencyMs: latencyMs,
        detectedPlaylistUrl: '$base/playlist.m3u?fast=1',
        detectedCatalogUrl: hasCatalog ? '$base/catalog.json?fast=1' : null,
        detectedEpgUrl: epgEnabled ? '$base/epg.xml' : '',
        channelCount: lines,
        stationCount: channels,
        message: 'IPTV Manager v1 在线 · ${channels ?? 0} 台'
            '${lines != null ? " ($lines 路)" : ""}'
            '${epgEnabled ? " · 含 EPG" : " · 无 EPG"}'
            ' · $latencyMs ms',
      );
    }

    return null;
  }

  /// Fetches structured `/catalog.json` from an IPTV Manager server.
  /// Returns `null` on non-200 (e.g., older server without `/catalog.json`) or parse failure.
  Future<Map<String, dynamic>?> fetchCatalogJson(
    String url, {
    String userAgent = '',
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final trimmed = url.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return null;
    }
    try {
      final headers = <String, String>{
        if (userAgent.trim().isNotEmpty) 'User-Agent': userAgent.trim(),
      };
      final resp =
          await _httpClient.get(uri, headers: headers).timeout(timeout);
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        return null;
      }
      final decoded = jsonDecode(resp.body);
      if (decoded is Map<String, dynamic> && decoded['stations'] is List) {
        return decoded;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Downloads playlist text from HTTP(S) or reads from a local file path.
  Future<String> fetchPlaylistContent(
    String url, {
    String userAgent = '',
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final trimmed = url.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
      final headers = <String, String>{
        if (userAgent.trim().isNotEmpty) 'User-Agent': userAgent.trim(),
      };
      final resp =
          await _httpClient.get(uri, headers: headers).timeout(timeout);
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw HttpException('订阅拉取失败: HTTP ${resp.statusCode}', uri: uri);
      }
      return resp.body;
    }

    final filePath =
        uri != null && uri.scheme == 'file' ? uri.toFilePath() : trimmed;
    final file = File(filePath);
    if (!await file.exists()) {
      throw FileSystemException('本地订阅文件不存在', filePath);
    }
    return file.readAsString();
  }
}
