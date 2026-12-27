import 'package:flutter/foundation.dart';

import '../models/relay_config.dart';

/// Structured result of smart-parsing a pasted URL, noisy chat message,
/// bare `ip:port` gateway address, or local playlist file path.
@immutable
class ParsedSourceInput {
  const ParsedSourceInput({
    required this.relayType,
    required this.baseUrl,
    required this.playlistUrl,
    this.epgUrl = '',
    required this.suggestedName,
    this.isLocalFile = false,
  });

  final RelayType relayType;
  final String baseUrl;
  final String playlistUrl;
  final String epgUrl;
  final String suggestedName;
  final bool isLocalFile;

  String get displaySummary {
    if (isLocalFile) return '本地文件 · $suggestedName';
    if (baseUrl.isNotEmpty) return '${relayType.shortLabel} · $baseUrl';
    return playlistUrl;
  }
}

/// Pure Dart helper for forgiving mobile URL / gateway input parsing and
/// contextual quick-insert chip generation.
class SourceInputHelper {
  SourceInputHelper._();

  static final RegExp _httpUrlPattern = RegExp(
    r"https?://[A-Za-z0-9\-._~:/?#\[\]@!$&'()*+,;=%]+",
    caseSensitive: false,
  );

  static final RegExp _bareHostPortPattern = RegExp(
    r'(?:^|[\s,，。；：:])((?:\d{1,3}\.){3}\d{1,3}(?::\d{1,5})?(?:/[^\s<>"\]\)]*)?)',
  );

  static final RegExp _trailingPunctPattern = RegExp(
    r'[，。；：、！？,.!?;:)"\x27\]}）】》」』]+$',
  );

  static final RegExp _localExtPattern = RegExp(
    r'\.(m3u8?|txt|json)$',
    caseSensitive: false,
  );

  /// Extracts a clean subscription suggestion from raw text or a local file path.
  static ParsedSourceInput? parseRawInput(String raw, {String? fileName}) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    // Explicit local file (e.g. from Android SAF picker)
    if (fileName != null && fileName.trim().isNotEmpty) {
      final cleanName = _stripExtension(fileName.trim());
      return ParsedSourceInput(
        relayType: RelayType.direct,
        baseUrl: '',
        playlistUrl: trimmed,
        suggestedName: cleanName.isEmpty ? '本地播放列表' : cleanName,
        isLocalFile: true,
      );
    }

    // 1. Extract first http/https URL even from noisy chat messages.
    final urlMatch = _httpUrlPattern.firstMatch(trimmed);
    if (urlMatch != null) {
      final cleaned = _stripTrailingPunct(urlMatch.group(0)!);
      final uri = Uri.tryParse(cleaned);
      if (uri != null && uri.host.isNotEmpty) {
        return _fromHttpUri(uri);
      }
    }

    // 2. Bare IPv4[:port][/path] input.
    final ipMatch = _bareHostPortPattern.firstMatch(trimmed);
    if (ipMatch != null) {
      final candidate = _stripTrailingPunct(ipMatch.group(1)!);
      final uri = Uri.tryParse('http://$candidate');
      if (uri != null && uri.host.isNotEmpty && _isValidIpv4(uri.host)) {
        return _fromHttpUri(uri);
      }
    }

    // 3. Local file path fallback.
    if (_looksLikeLocalFilePath(trimmed)) {
      final baseName = trimmed.split(RegExp(r'[/\\]')).last;
      final cleanName = _stripExtension(baseName);
      return ParsedSourceInput(
        relayType: RelayType.direct,
        baseUrl: '',
        playlistUrl: trimmed,
        suggestedName: cleanName.isEmpty ? '本地播放列表' : cleanName,
        isLocalFile: true,
      );
    }

    return null;
  }

  /// Normalizes a gateway field input by trimming junk punctuation and
  /// prepending `http://` when omitted.
  static String normalizeGatewayInput(String raw) {
    var value = raw.trim();
    if (value.isEmpty) return '';
    final urlMatch = _httpUrlPattern.firstMatch(value);
    if (urlMatch != null) {
      value = _stripTrailingPunct(urlMatch.group(0)!);
    } else {
      value = _stripTrailingPunct(value);
      if (!value.contains('://')) {
        value = 'http://$value';
      }
    }
    final uri = Uri.tryParse(value);
    if (uri != null && uri.hasScheme && uri.host.isNotEmpty) {
      return _originOf(uri);
    }
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }

  /// Generates quick-insert chips for the gateway URL field.
  static List<String> buildGatewayQuickChips(
    List<String> gateways,
    RelayType relayType,
  ) {
    final defaultPort = switch (relayType) {
      RelayType.iptvManager => 5000,
      RelayType.rtp2httpd => 5140,
      RelayType.udpxy => 4022,
      _ => 5000,
    };
    final chips = <String>[];
    for (final gw in gateways) {
      final trimmed = gw.trim();
      if (_isValidIpv4(trimmed)) {
        final suggested = 'http://$trimmed:$defaultPort';
        if (!chips.contains(suggested)) chips.add(suggested);
      }
      if (chips.length >= 2) break;
    }
    for (final token in ['http://', ':5000', ':5140', ':4022']) {
      if (!chips.contains(token)) chips.add(token);
    }
    return chips;
  }

  /// Generates quick-insert chips for the playlist URL field.
  static List<String> buildPlaylistQuickChips(
    String baseUrl,
    RelayType relayType,
  ) {
    final origin = normalizeGatewayInput(baseUrl);
    if (origin.isNotEmpty && relayType == RelayType.iptvManager) {
      return [
        '$origin/playlist.m3u',
        '$origin/catalog.json',
        '$origin/playlist.m3u?fast=1',
      ];
    }
    if (origin.isNotEmpty && relayType == RelayType.rtp2httpd) {
      return [
        '$origin/playlist.m3u',
        '$origin/epg.xml.gz',
      ];
    }
    return const [
      '/playlist.m3u',
      '/catalog.json',
      '/playlist.m3u?fast=1',
    ];
  }

  /// Returns true when [ip] is a private RFC-1918 IPv4 address.
  static bool isPrivateIpv4(String ip) {
    final parts = ip.split('.');
    if (parts.length != 4) return false;
    final nums = parts.map(int.tryParse).toList(growable: false);
    if (nums.any((n) => n == null || n < 0 || n > 255)) return false;
    final a = nums[0]!;
    final b = nums[1]!;
    if (a == 10) return true;
    if (a == 172 && b >= 16 && b <= 31) return true;
    if (a == 192 && b == 168) return true;
    return false;
  }

  static ParsedSourceInput _fromHttpUri(Uri uri) {
    final port = uri.hasPort ? uri.port : (uri.scheme == 'https' ? 443 : 80);
    final path = uri.path.toLowerCase();
    final origin = _originOf(uri);

    final RelayType relayType;
    if (port == 5000 ||
        path.contains('/catalog.json') ||
        path.contains('/live/')) {
      relayType = RelayType.iptvManager;
    } else if (port == 5140 ||
        path.contains('/rtp/') ||
        path.contains('/rtsp/')) {
      relayType = RelayType.rtp2httpd;
    } else if (port == 4022 || path.contains('/udp/')) {
      relayType = RelayType.udpxy;
    } else {
      relayType = RelayType.direct;
    }

    final isBareGateway = uri.path.isEmpty || uri.path == '/';
    final String playlistUrl;
    if (isBareGateway &&
        (relayType == RelayType.iptvManager ||
            relayType == RelayType.rtp2httpd)) {
      playlistUrl = '$origin/playlist.m3u';
    } else {
      playlistUrl = uri.toString();
    }

    final String baseUrl =
        (relayType == RelayType.direct && !isBareGateway) ? origin : origin;
    final suggestedName = switch (relayType) {
      RelayType.iptvManager => 'IPTV Manager (${uri.host})',
      RelayType.rtp2httpd => 'rtp2httpd (${uri.host})',
      RelayType.udpxy => 'udpxy (${uri.host})',
      _ => uri.host,
    };

    return ParsedSourceInput(
      relayType: relayType,
      baseUrl: baseUrl,
      playlistUrl: playlistUrl,
      epgUrl: '',
      suggestedName: suggestedName,
    );
  }

  static String _originOf(Uri uri) {
    final buffer = StringBuffer('${uri.scheme}://${uri.host}');
    if (uri.hasPort) {
      buffer.write(':${uri.port}');
    }
    return buffer.toString();
  }

  static String _stripTrailingPunct(String input) {
    return input.replaceAll(_trailingPunctPattern, '');
  }

  static String _stripExtension(String name) {
    final dot = name.lastIndexOf('.');
    if (dot <= 0) return name;
    return name.substring(0, dot);
  }

  static bool _looksLikeLocalFilePath(String input) {
    if (input.startsWith('file://')) return true;
    final isPath = input.startsWith('/') || RegExp(r'^[a-zA-Z]:\\').hasMatch(input);
    return isPath && _localExtPattern.hasMatch(input);
  }

  static bool _isValidIpv4(String input) {
    final parts = input.split('.');
    if (parts.length != 4) return false;
    for (final part in parts) {
      final value = int.tryParse(part);
      if (value == null || value < 0 || value > 255) return false;
    }
    return true;
  }
}
