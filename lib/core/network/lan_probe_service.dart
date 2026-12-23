import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/relay_config.dart';

/// Diagnostic result of probing a LAN relay server (e.g. rtp2httpd / udpxy).
class LanProbeResult {
  const LanProbeResult({
    required this.reachable,
    required this.message,
    this.statusCode,
    this.latencyMs = 0,
    this.detectedPlaylistUrl,
  });

  final bool reachable;
  final String message;
  final int? statusCode;
  final int latencyMs;
  final String? detectedPlaylistUrl;
}

/// Utility service for testing LAN relay reachability and downloading playlists.
class LanProbeService {
  LanProbeService({http.Client? httpClient})
      : _httpClient = httpClient ?? http.Client();

  final http.Client _httpClient;

  /// Probes `/status` and `/playlist.m3u` (for rtp2httpd/udpxy) on [relay].
  Future<LanProbeResult> probeRelay(
    RelayConfig relay, {
    Duration timeout = const Duration(seconds: 4),
  }) async {
    final base = relay.normalizedBaseUrl;
    final baseUri = relay.baseUri;
    if (baseUri == null) {
      return const LanProbeResult(
        reachable: false,
        message: '转发网关地址格式无效，请以 http:// 开头',
      );
    }

    final candidates = <String>[
      if (relay.relayType == RelayType.rtp2httpd) '$base/status',
      if (relay.relayType == RelayType.rtp2httpd) '$base/playlist.m3u',
      if (relay.relayType == RelayType.udpxy) '$base/status',
      base,
    ];

    final stopwatch = Stopwatch()..start();
    String lastError = '无法连接到转发网关';

    for (final rawUrl in candidates) {
      try {
        final uri = Uri.parse(rawUrl);
        final headers = <String, String>{};
        if (relay.r2hToken.trim().isNotEmpty) {
          headers['Cookie'] = 'r2h-token=${relay.r2hToken.trim()}';
        }
        final resp = await _httpClient
            .get(uri, headers: headers)
            .timeout(timeout);
        if (resp.statusCode >= 200 && resp.statusCode < 400) {
          stopwatch.stop();
          final hasPlaylist = rawUrl.endsWith('/playlist.m3u') ||
              resp.body.contains('#EXTM3U');
          return LanProbeResult(
            reachable: true,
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
      latencyMs: stopwatch.elapsedMilliseconds,
      message: lastError,
    );
  }

  /// Downloads playlist text from HTTP(S) or reads from a local file path.
  Future<String> fetchPlaylistContent(
    String url, {
    String userAgent = '',
    Duration timeout = const Duration(seconds: 15),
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
