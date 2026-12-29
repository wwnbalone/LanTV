import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../data/db/app_database.dart';
import '../regions/region_adapter.dart';
import 'epg_matcher.dart';
import 'streaming_xmltv_parser.dart';

/// Streams XMLTV EPG from HTTP(S), local file, or inline text straight into SQLite.
class EpgSyncService {
  EpgSyncService({
    required this.db,
    http.Client? httpClient,
  }) : _httpClient = httpClient ?? http.Client();

  final AppDatabase db;
  final http.Client _httpClient;

  /// Default public Chinese XMLTV feeds used as a fallback when a subscription
  /// has no explicit `epgUrl` configured.
  static const List<String> defaultPublicEpgUrls = [
    'https://epg.112114.xyz/pp.xml.gz',
    'http://epg.51zmt.top:8000/e.xml.gz',
    'https://epg.pw/xmltv/epg_CN.xml.gz',
  ];

  /// Tries each candidate XMLTV URL in order and stops on the first feed that
  /// produces at least one program. Throws the last error only if all fail.
  Future<XmltvParseSummary> syncWithFallbacks({
    required int subscriptionId,
    required List<String> candidateUrls,
    required RegionAdapter adapter,
    String userAgent = '',
    int retentionDays = 8,
    Duration timeout = const Duration(seconds: 25),
  }) async {
    final cleaned = candidateUrls
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (cleaned.isEmpty) {
      return const XmltvParseSummary(
        channelCount: 0,
        programCount: 0,
        skippedOutOfWindowCount: 0,
      );
    }

    Object? lastError;
    XmltvParseSummary? lastSummary;
    for (final url in cleaned) {
      try {
        final summary = await syncFromUrl(
          subscriptionId: subscriptionId,
          url: url,
          adapter: adapter,
          userAgent: userAgent,
          retentionDays: retentionDays,
          timeout: timeout,
        );
        lastSummary = summary;
        if (summary.programCount > 0) {
          return summary;
        }
      } catch (e) {
        lastError = e;
      }
    }
    if (lastSummary != null) return lastSummary;
    throw lastError ?? const HttpException('全部 EPG 源均不可用');
  }

  /// Syncs XMLTV from [url] (supports `http://`, `https://`, `file://`, or plain path).
  Future<XmltvParseSummary> syncFromUrl({
    required int subscriptionId,
    required String url,
    required RegionAdapter adapter,
    String userAgent = '',
    int retentionDays = 8,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) {
      return const XmltvParseSummary(
        channelCount: 0,
        programCount: 0,
        skippedOutOfWindowCount: 0,
      );
    }

    final uri = Uri.tryParse(trimmed);
    Stream<List<int>> byteStream;
    bool? isGzipped;

    if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
      final request = http.Request('GET', uri);
      if (userAgent.trim().isNotEmpty) {
        request.headers['User-Agent'] = userAgent.trim();
      }
      final response = await _httpClient.send(request).timeout(timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException('EPG 下载失败: HTTP ${response.statusCode}', uri: uri);
      }
      final lowerPath = uri.path.toLowerCase();
      final contentEncoding =
          (response.headers['content-encoding'] ?? '').toLowerCase();
      // Note: http package usually auto-decompresses Content-Encoding: gzip,
      // so rely on magic-byte auto-detection unless the file path ends with .gz
      // and content-encoding is empty.
      if (lowerPath.endsWith('.gz') && contentEncoding.isEmpty) {
        isGzipped = null; // still auto-detect safely in case server decoded it
      }
      byteStream = response.stream;
    } else {
      final filePath =
          uri != null && uri.scheme == 'file' ? uri.toFilePath() : trimmed;
      final file = File(filePath);
      if (!await file.exists()) {
        throw FileSystemException('EPG 文件不存在', filePath);
      }
      isGzipped = null;
      byteStream = file.openRead();
    }

    return syncFromByteStream(
      subscriptionId: subscriptionId,
      byteStream: byteStream,
      adapter: adapter,
      isGzipped: isGzipped,
      retentionDays: retentionDays,
    );
  }

  /// Syncs XMLTV from an inline UTF-8 XML string (e.g. demo data).
  Future<XmltvParseSummary> syncFromXmlString({
    required int subscriptionId,
    required String xmlContent,
    required RegionAdapter adapter,
    int retentionDays = 8,
  }) {
    return syncFromByteStream(
      subscriptionId: subscriptionId,
      byteStream: Stream<List<int>>.value(utf8.encode(xmlContent)),
      adapter: adapter,
      isGzipped: false,
      retentionDays: retentionDays,
    );
  }

  /// Streams bytes straight into SQLite in batched transactions and updates channel matches.
  Future<XmltvParseSummary> syncFromByteStream({
    required int subscriptionId,
    required Stream<List<int>> byteStream,
    required RegionAdapter adapter,
    bool? isGzipped,
    int retentionDays = 8,
    DateTime? nowUtc,
  }) async {
    await db.clearEpgForSubscription(subscriptionId);

    final summary = await StreamingXmltvParser.parseStream(
      byteStream: byteStream,
      subscriptionId: subscriptionId,
      isGzipped: isGzipped,
      retentionDays: retentionDays,
      nowUtc: nowUtc,
      onChannelBatch: (channels) =>
          db.insertEpgChannelsBatch(subscriptionId, channels),
      onProgramBatch: (programs) => db.insertEpgProgramsBatch(programs),
    );

    await db.pruneExpiredEpg(
      subscriptionId: subscriptionId,
      retentionDays: retentionDays,
      nowUtc: nowUtc,
    );

    await _rebuildChannelMatches(subscriptionId, adapter);
    return summary;
  }

  Future<void> _rebuildChannelMatches(
    int subscriptionId,
    RegionAdapter adapter,
  ) async {
    final epgChannels = await db.getEpgChannels(subscriptionId);
    if (epgChannels.isEmpty) return;

    final matcher = EpgMatcher(adapter: adapter, epgChannels: epgChannels);
    final channels = await db.getChannels(subscriptionId);
    final matches = <int, String>{};
    for (final ch in channels) {
      if (ch.id == null) continue;
      final matchedId = matcher.match(ch);
      if (matchedId != null) {
        matches[ch.id!] = matchedId;
      }
    }
    await db.updateChannelEpgMatches(subscriptionId, matches);
  }
}
