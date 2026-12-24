import 'dart:convert';

import '../models/channel.dart';

/// Parsed result of an M3U/M3U8 or TXT (#genre#) playlist.
class ParsedPlaylist {
  const ParsedPlaylist({
    required this.channels,
    this.epgUrl = '',
    this.userAgent = '',
  });

  final List<Channel> channels;
  final String epgUrl;
  final String userAgent;
}

/// Parsed station identity and quality metadata extracted from a playlist title.
class StationQualityInfo {
  const StationQualityInfo({
    required this.station,
    this.qualityTag = '',
    this.height = 0,
    this.range = '',
    this.lineSuffix = '',
  });

  final String station;
  final String qualityTag;
  final int height;
  final String range;
  final String lineSuffix;

  bool get hasQuality => qualityTag.isNotEmpty;
}

/// Pure-Dart, isolate-safe parser supporting M3U/M3U8, multi-line `$label` routes,
/// `#EXTVLCOPT` headers, catchup attributes, Chinese TXT `#genre#` and 3-column TXT
/// (`分组,频道名,url`), and optional merging of multi-quality variants.
class M3uParser {
  const M3uParser._();

  static final RegExp _attrPattern = RegExp(
    r'([\w-]+)\s*=\s*(?:"([^"]*)"|' "'" r"([^']*)'" r'|([^\s,]+))',
  );

  static final RegExp _lineSuffixPattern =
      RegExp(r'\s*[·•\-]\s*((?:线路|源)\s*\d+)\s*$');
  static final RegExp _dotQualityPattern = RegExp(
    r'^(.+?)\s*[·•]\s*([48][Kk]|[12]?\d{3}[PpIi])(?:\s+(HDR10\+?|HDR|SDR))?\s*$',
  );
  static final RegExp _bracketQualityPattern = RegExp(
    r'^(.+?)\s*\[([48][Kk]|[12]?\d{3}[PpIi])(?:\s+(HDR10\+?|HDR|SDR))?\]\s*$',
  );
  static final RegExp _streamSchemePattern =
      RegExp(r'^(?:https?|rtp|udp|rtsp)://', caseSensitive: false);

  /// Extracts clean station name and quality metadata from titles such as:
  /// - `BRTV北京卫视 · 4K HDR`
  /// - `BRTV北京卫视 · 1080P · 线路 1`
  /// - `湖南卫视 [4K HDR]`
  /// - `CCTV-3综艺 · 1080P`
  static StationQualityInfo extractStationAndQuality(String rawName) {
    var working = rawName.trim();
    if (working.isEmpty) {
      return const StationQualityInfo(station: '');
    }

    var lineSuffix = '';
    final lineMatch = _lineSuffixPattern.firstMatch(working);
    if (lineMatch != null) {
      lineSuffix = lineMatch.group(1)!.trim();
      working = working.substring(0, lineMatch.start).trim();
    }

    RegExpMatch? qMatch = _dotQualityPattern.firstMatch(working);
    qMatch ??= _bracketQualityPattern.firstMatch(working);
    if (qMatch != null) {
      final station = qMatch.group(1)!.trim();
      final resToken = qMatch.group(2)!.toUpperCase();
      final rangeToken = (qMatch.group(3) ?? '').toUpperCase();
      if (station.isNotEmpty) {
        final (normalizedTag, height) = _normalizeQualityToken(resToken, rangeToken);
        return StationQualityInfo(
          station: station,
          qualityTag: normalizedTag,
          height: height,
          range: rangeToken,
          lineSuffix: lineSuffix,
        );
      }
    }

    return StationQualityInfo(
      station: rawName.trim(),
      lineSuffix: lineSuffix,
    );
  }

  static (String tag, int height) _normalizeQualityToken(
    String resToken,
    String rangeToken,
  ) {
    String base;
    int height;
    if (resToken == '8K') {
      base = '8K';
      height = 4320;
    } else if (resToken == '4K') {
      base = '4K';
      height = 2160;
    } else {
      final digits = int.tryParse(resToken.substring(0, resToken.length - 1)) ?? 0;
      final scan = resToken.endsWith('I') ? 'i' : 'P';
      height = digits;
      base = '$digits$scan';
    }
    final tag = rangeToken.isNotEmpty ? '$base $rangeToken' : base;
    return (tag, height);
  }

  /// Parses playlist text into a [ParsedPlaylist].
  static ParsedPlaylist parse(
    String content, {
    int subscriptionId = 0,
    bool mergeQualityVariants = false,
  }) {
    final trimmed = content.replaceFirst('\uFEFF', '').trim();
    if (trimmed.isEmpty) {
      return const ParsedPlaylist(channels: []);
    }

    if (_looksLikeM3u(trimmed)) {
      return _parseM3u(
        trimmed,
        subscriptionId: subscriptionId,
        mergeQualityVariants: mergeQualityVariants,
      );
    }
    return _parseTxtGenre(
      trimmed,
      subscriptionId: subscriptionId,
      mergeQualityVariants: mergeQualityVariants,
    );
  }

  static bool _looksLikeM3u(String content) {
    final firstLine = const LineSplitter().convert(content).first.trim();
    return firstLine.startsWith('#EXTM3U') ||
        firstLine.startsWith('#EXTINF') ||
        content.contains('#EXTINF:');
  }

  static ParsedPlaylist _parseM3u(
    String content, {
    required int subscriptionId,
    required bool mergeQualityVariants,
  }) {
    final lines = const LineSplitter().convert(content);
    String epgUrl = '';
    String globalUa = '';

    final channels = <Channel>[];
    final mergeIndex = <String, int>{};

    Map<String, String>? pendingAttrs;
    String? pendingName;
    final pendingHeaders = <String, String>{};
    final pendingSources = <ChannelSource>[];

    void flushPending() {
      if (pendingAttrs == null || pendingName == null || pendingSources.isEmpty) {
        pendingAttrs = null;
        pendingName = null;
        pendingHeaders.clear();
        pendingSources.clear();
        return;
      }

      final attrs = pendingAttrs!;
      final rawName = pendingName!.trim();
      final qInfo = extractStationAndQuality(rawName);
      final shouldMergeQuality = mergeQualityVariants && qInfo.hasQuality;
      final channelName = shouldMergeQuality ? qInfo.station : rawName;
      final tvgId = attrs['tvg-id'] ?? '';
      final tvgName = attrs['tvg-name'] ?? '';
      final groupTitle = (attrs['group-title'] ?? '').trim().isNotEmpty
          ? attrs['group-title']!.trim()
          : '默认分组';
      final logoUrl = attrs['tvg-logo'] ?? '';
      final catchupMode = attrs['catchup'] ?? '';
      final catchupSource = attrs['catchup-source'] ?? '';
      final catchupDays =
          int.tryParse(attrs['catchup-days'] ?? attrs['timeshift'] ?? '') ?? 7;
      final explicitNo = int.tryParse(attrs['tvg-chno'] ?? '');

      final enrichedSources = pendingSources.map((src) {
        if (!qInfo.hasQuality) return src;
        final builtLabel = qInfo.lineSuffix.isNotEmpty
            ? '${qInfo.qualityTag} · ${qInfo.lineSuffix}'
            : qInfo.qualityTag;
        final effectiveLabel =
            (shouldMergeQuality || src.label.startsWith('线路'))
                ? builtLabel
                : src.label;
        return ChannelSource(
          url: src.url,
          label: effectiveLabel,
          headers: src.headers,
          qualityTag: qInfo.qualityTag,
          height: qInfo.height,
          range: qInfo.range,
          score: src.score,
          latencyMs: src.latencyMs,
        );
      }).toList(growable: false);

      final key = shouldMergeQuality
          ? 'station:$groupTitle|${qInfo.station}'
          : (tvgId.isNotEmpty
              ? 'id:$tvgId|$groupTitle|$rawName'
              : 'name:$groupTitle|$rawName');

      final existingIdx = mergeIndex[key];
      if (existingIdx != null) {
        final existing = channels[existingIdx];
        final mergedSources = List<ChannelSource>.from(existing.sources);
        for (final src in enrichedSources) {
          if (!mergedSources.any((e) => e.url == src.url)) {
            mergedSources.add(src);
          }
        }
        channels[existingIdx] = existing.copyWith(
          sources: mergedSources,
          catchupMode:
              existing.catchupMode.isNotEmpty ? existing.catchupMode : catchupMode,
          catchupSource: existing.catchupSource.isNotEmpty
              ? existing.catchupSource
              : catchupSource,
          logoUrl: existing.logoUrl.isNotEmpty ? existing.logoUrl : logoUrl,
        );
      } else {
        final index = channels.length;
        mergeIndex[key] = index;
        channels.add(
          Channel(
            subscriptionId: subscriptionId,
            channelNumber: shouldMergeQuality ? (index + 1) : (explicitNo ?? (index + 1)),
            name: channelName,
            groupTitle: groupTitle,
            tvgId: shouldMergeQuality ? (tvgId.isNotEmpty ? tvgId : '') : tvgId,
            tvgName: shouldMergeQuality ? qInfo.station : tvgName,
            logoUrl: logoUrl,
            sources: List<ChannelSource>.unmodifiable(enrichedSources),
            catchupMode: catchupMode,
            catchupSource: catchupSource,
            catchupDays: catchupDays > 0 ? catchupDays : 7,
            sortOrder: index,
          ),
        );
      }

      pendingAttrs = null;
      pendingName = null;
      pendingHeaders.clear();
      pendingSources.clear();
    }

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;

      if (line.startsWith('#EXTM3U')) {
        final headerAttrs = _parseAttributes(line);
        epgUrl = headerAttrs['x-tvg-url'] ??
            headerAttrs['url-tvg'] ??
            headerAttrs['epg-url'] ??
            epgUrl;
        if (headerAttrs['user-agent'] != null &&
            headerAttrs['user-agent']!.isNotEmpty) {
          globalUa = headerAttrs['user-agent']!;
        }
        continue;
      }

      if (line.startsWith('#UA-Hint:')) {
        final match = RegExp(r'User-Agent\s*设置为\s*([^\s，,]+)').firstMatch(line);
        if (match != null) {
          globalUa = match.group(1)!.trim();
        }
        continue;
      }

      if (line.startsWith('#EXTINF:')) {
        flushPending();
        final commaIdx = _findLastUnquotedComma(line);
        final metaPart =
            commaIdx >= 0 ? line.substring(0, commaIdx) : line;
        final namePart =
            commaIdx >= 0 ? line.substring(commaIdx + 1).trim() : '未命名频道';
        pendingAttrs = _parseAttributes(metaPart);
        pendingName = namePart.isEmpty
            ? (pendingAttrs!['tvg-name'] ?? '未命名频道')
            : namePart;
        continue;
      }

      if (line.startsWith('#EXTVLCOPT:')) {
        final opt = line.substring('#EXTVLCOPT:'.length).trim();
        final eq = opt.indexOf('=');
        if (eq > 0) {
          final key = opt.substring(0, eq).trim().toLowerCase();
          final value = opt.substring(eq + 1).trim();
          if (key == 'http-user-agent') {
            pendingHeaders['User-Agent'] = value;
          } else if (key == 'http-referrer' || key == 'http-referer') {
            pendingHeaders['Referer'] = value;
          } else if (key == 'http-origin') {
            pendingHeaders['Origin'] = value;
          }
        }
        continue;
      }

      if (line.startsWith('#KODIPROP:')) {
        continue;
      }

      if (line.startsWith('#')) {
        continue;
      }

      // Stream URL line (supports trailing `$label` and `#` multi-source separated by nothing else)
      if (pendingAttrs != null) {
        final (cleanUrl, label) = splitSourceLabel(line);
        if (cleanUrl.isNotEmpty) {
          final routeLabel = label.isNotEmpty
              ? label
              : _inferDefaultLabel(cleanUrl, pendingSources.length);
          pendingSources.add(
            ChannelSource(
              url: cleanUrl,
              label: routeLabel,
              headers: Map<String, String>.unmodifiable(pendingHeaders),
            ),
          );
        }
      }
    }

    flushPending();

    if (mergeQualityVariants) {
      _sortMergedSourcesDescending(channels);
    }

    return ParsedPlaylist(
      channels: channels,
      epgUrl: epgUrl,
      userAgent: globalUa,
    );
  }

  static void _sortMergedSourcesDescending(List<Channel> channels) {
    for (var i = 0; i < channels.length; i++) {
      final ch = channels[i];
      if (ch.sources.length <= 1) continue;
      if (!ch.sources.any((s) => s.qualityTag.isNotEmpty)) continue;
      final sorted = List<ChannelSource>.from(ch.sources)
        ..sort((a, b) {
          final q = b.qualityRank.compareTo(a.qualityRank);
          if (q != 0) return q;
          return b.score.compareTo(a.score);
        });
      channels[i] = ch.copyWith(sources: List<ChannelSource>.unmodifiable(sorted));
    }
  }

  static ParsedPlaylist _parseTxtGenre(
    String content, {
    required int subscriptionId,
    required bool mergeQualityVariants,
  }) {
    final lines = const LineSplitter().convert(content);
    var currentGroup = '默认分组';
    final channels = <Channel>[];
    final mergeIndex = <String, int>{};

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;

      if (line.endsWith(',#genre#')) {
        final group = line.substring(0, line.length - ',#genre#'.length).trim();
        currentGroup = group.isNotEmpty ? group : '默认分组';
        continue;
      }

      final firstComma = line.indexOf(',');
      if (firstComma <= 0) continue;

      String rowGroup = currentGroup;
      String rawName;
      String urlField;

      // Detect 3-column TXT format: `分组,频道名,url` (used by iptv_manager v1 /playlist.txt)
      final secondComma = line.indexOf(',', firstComma + 1);
      if (secondComma > firstComma) {
        final candidateUrl = line.substring(secondComma + 1).trim();
        if (_streamSchemePattern.hasMatch(candidateUrl)) {
          final parsedGroup = line.substring(0, firstComma).trim();
          rowGroup = parsedGroup.isNotEmpty ? parsedGroup : currentGroup;
          rawName = line.substring(firstComma + 1, secondComma).trim();
          urlField = candidateUrl;
        } else {
          rawName = line.substring(0, firstComma).trim();
          urlField = line.substring(firstComma + 1).trim();
        }
      } else {
        rawName = line.substring(0, firstComma).trim();
        urlField = line.substring(firstComma + 1).trim();
      }
      if (rawName.isEmpty || urlField.isEmpty) continue;

      final qInfo = extractStationAndQuality(rawName);
      final shouldMergeQuality = mergeQualityVariants && qInfo.hasQuality;
      final channelName = shouldMergeQuality ? qInfo.station : rawName;

      // Support multi-source separated by '#'
      final rawUrls = urlField.split('#');
      final parsedSources = <ChannelSource>[];
      for (var i = 0; i < rawUrls.length; i++) {
        final (cleanUrl, label) = splitSourceLabel(rawUrls[i].trim());
        if (cleanUrl.isEmpty) continue;
        final builtLabel = qInfo.hasQuality
            ? (qInfo.lineSuffix.isNotEmpty
                ? '${qInfo.qualityTag} · ${qInfo.lineSuffix}'
                : qInfo.qualityTag)
            : '';
        final effectiveLabel = label.isNotEmpty
            ? label
            : (builtLabel.isNotEmpty
                ? builtLabel
                : _inferDefaultLabel(cleanUrl, i));
        parsedSources.add(
          ChannelSource(
            url: cleanUrl,
            label: effectiveLabel,
            qualityTag: qInfo.qualityTag,
            height: qInfo.height,
            range: qInfo.range,
          ),
        );
      }
      if (parsedSources.isEmpty) continue;

      final key = shouldMergeQuality
          ? 'station:$rowGroup|${qInfo.station}'
          : 'name:$rowGroup|$rawName';
      final existingIdx = mergeIndex[key];
      if (existingIdx != null) {
        final existing = channels[existingIdx];
        final merged = List<ChannelSource>.from(existing.sources);
        for (final src in parsedSources) {
          if (!merged.any((e) => e.url == src.url)) {
            merged.add(src);
          }
        }
        channels[existingIdx] = existing.copyWith(sources: merged);
      } else {
        final idx = channels.length;
        mergeIndex[key] = idx;
        channels.add(
          Channel(
            subscriptionId: subscriptionId,
            channelNumber: idx + 1,
            name: channelName,
            groupTitle: rowGroup,
            tvgName: channelName,
            sources: parsedSources,
            sortOrder: idx,
          ),
        );
      }
    }

    if (mergeQualityVariants) {
      _sortMergedSourcesDescending(channels);
    }

    return ParsedPlaylist(channels: channels);
  }

  /// Splits trailing `$标签` suffix from a stream URL.
  static (String url, String label) splitSourceLabel(String rawUrl) {
    final trimmed = rawUrl.trim();
    final dollarIdx = trimmed.lastIndexOf(r'$');
    if (dollarIdx <= 0) return (trimmed, '');
    // Ignore `$` inside `${(b)...}` template markers if ever passed here.
    final before = trimmed.substring(0, dollarIdx);
    final after = trimmed.substring(dollarIdx + 1).trim();
    if (after.isEmpty || after.contains('{') || after.contains('}')) {
      return (trimmed, '');
    }
    return (before.trim(), after);
  }

  static String _inferDefaultLabel(String url, int index) {
    final lower = url.toLowerCase();
    if (lower.contains('/rtp/') || lower.startsWith('rtp://') || lower.startsWith('udp://')) {
      return index == 0 ? '组播' : '组播 ${index + 1}';
    }
    if (lower.contains('/rtsp/') || lower.startsWith('rtsp://')) {
      return index == 0 ? 'RTSP' : 'RTSP ${index + 1}';
    }
    if (lower.contains('.m3u8')) {
      return index == 0 ? 'HLS' : 'HLS ${index + 1}';
    }
    return '线路 ${index + 1}';
  }

  static Map<String, String> _parseAttributes(String line) {
    final result = <String, String>{};
    for (final match in _attrPattern.allMatches(line)) {
      final key = match.group(1)!.toLowerCase();
      final value = match.group(2) ?? match.group(3) ?? match.group(4) ?? '';
      result[key] = value;
    }
    return result;
  }

  static int _findLastUnquotedComma(String line) {
    var inDouble = false;
    var inSingle = false;
    var lastComma = -1;
    for (var i = 0; i < line.length; i++) {
      final ch = line[i];
      if (ch == '"' && !inSingle) {
        inDouble = !inDouble;
      } else if (ch == "'" && !inDouble) {
        inSingle = !inSingle;
      } else if (ch == ',' && !inDouble && !inSingle) {
        lastComma = i;
      }
    }
    return lastComma;
  }
}
