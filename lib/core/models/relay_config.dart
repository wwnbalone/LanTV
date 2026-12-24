import 'dart:convert';

/// LAN IPTV forwarding / relay server protocol type.
enum RelayType {
  iptvManager,
  rtp2httpd,
  udpxy,
  msdLite,
  direct;

  static RelayType fromName(String? value) {
    return RelayType.values.firstWhere(
      (e) => e.name == value,
      orElse: () => RelayType.rtp2httpd,
    );
  }

  String get displayName => switch (this) {
        RelayType.iptvManager => 'IPTV Manager (v2 局域网 / v1 聚合服务)',
        RelayType.rtp2httpd => 'rtp2httpd (推荐，支持 FCC / RTSP 回看)',
        RelayType.udpxy => 'udpxy (组播转单播)',
        RelayType.msdLite => 'msd_lite (组播转单播)',
        RelayType.direct => '直连 / 保持原始地址',
      };

  String get shortLabel => switch (this) {
        RelayType.iptvManager => 'IPTV Manager',
        RelayType.rtp2httpd => 'rtp2httpd',
        RelayType.udpxy => 'udpxy',
        RelayType.msdLite => 'msd_lite',
        RelayType.direct => '直连',
      };
}

/// Strategy used when constructing catchup/replay URLs.
enum CatchupProtocol {
  followM3u,
  rtp2httpdRtsp,
  rtp2httpdTs2hls,
  directTs2hls;

  static CatchupProtocol fromName(String? value) {
    return CatchupProtocol.values.firstWhere(
      (e) => e.name == value,
      orElse: () => CatchupProtocol.followM3u,
    );
  }

  String get displayName => switch (this) {
        CatchupProtocol.followM3u => '跟随 M3U 定义',
        CatchupProtocol.rtp2httpdRtsp => 'rtp2httpd 代理 RTSP 回看',
        CatchupProtocol.rtp2httpdTs2hls => 'rtp2httpd 代理 TS2HLS 回看',
        CatchupProtocol.directTs2hls => '直连 TS2HLS 回看',
      };
}

/// Timezone format used when substituting catchup timestamps without explicit |UTC.
enum CatchupTimezoneMode {
  utcPlus8,
  utc;

  static CatchupTimezoneMode fromName(String? value) {
    return CatchupTimezoneMode.values.firstWhere(
      (e) => e.name == value,
      orElse: () => CatchupTimezoneMode.utcPlus8,
    );
  }

  String get displayName => switch (this) {
        CatchupTimezoneMode.utcPlus8 => 'UTC+8 (北京时间)',
        CatchupTimezoneMode.utc => 'UTC+0',
      };
}

/// Relay server configuration bound to a subscription.
class RelayConfig {
  const RelayConfig({
    this.relayType = RelayType.rtp2httpd,
    this.baseUrl = 'http://192.168.1.1:5140',
    this.appPathPrefix = '',
    this.rtpPath = 'rtp',
    this.rtspPath = 'rtsp',
    this.httpPath = 'http',
    this.catchupProtocol = CatchupProtocol.followM3u,
    this.timezoneMode = CatchupTimezoneMode.utcPlus8,
    this.seekOffsetSeconds = 0,
    this.injectR2hTimezoneUa = false,
    this.r2hToken = '',
    this.forceRewriteProxyHost = false,
    this.rewritePlaceholderHosts = const ['iptv.local', 'udpxy.local'],
  });

  final RelayType relayType;
  final String baseUrl;
  final String appPathPrefix;
  final String rtpPath;
  final String rtspPath;
  final String httpPath;
  final CatchupProtocol catchupProtocol;
  final CatchupTimezoneMode timezoneMode;
  final int seekOffsetSeconds;
  final bool injectR2hTimezoneUa;
  final String r2hToken;
  final bool forceRewriteProxyHost;
  final List<String> rewritePlaceholderHosts;

  /// Normalized base URL without trailing slash, including optional [appPathPrefix].
  String get normalizedBaseUrl {
    var base = baseUrl.trim();
    while (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    var prefix = appPathPrefix.trim();
    if (prefix.isNotEmpty) {
      if (!prefix.startsWith('/')) prefix = '/$prefix';
      while (prefix.endsWith('/')) {
        prefix = prefix.substring(0, prefix.length - 1);
      }
      base = '$base$prefix';
    }
    return base;
  }

  /// Parsed URI of [normalizedBaseUrl], or null if invalid.
  Uri? get baseUri {
    final normalized = normalizedBaseUrl;
    if (normalized.isEmpty) return null;
    final uri = Uri.tryParse(normalized);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return null;
    return uri;
  }

  RelayConfig copyWith({
    RelayType? relayType,
    String? baseUrl,
    String? appPathPrefix,
    String? rtpPath,
    String? rtspPath,
    String? httpPath,
    CatchupProtocol? catchupProtocol,
    CatchupTimezoneMode? timezoneMode,
    int? seekOffsetSeconds,
    bool? injectR2hTimezoneUa,
    String? r2hToken,
    bool? forceRewriteProxyHost,
    List<String>? rewritePlaceholderHosts,
  }) {
    return RelayConfig(
      relayType: relayType ?? this.relayType,
      baseUrl: baseUrl ?? this.baseUrl,
      appPathPrefix: appPathPrefix ?? this.appPathPrefix,
      rtpPath: rtpPath ?? this.rtpPath,
      rtspPath: rtspPath ?? this.rtspPath,
      httpPath: httpPath ?? this.httpPath,
      catchupProtocol: catchupProtocol ?? this.catchupProtocol,
      timezoneMode: timezoneMode ?? this.timezoneMode,
      seekOffsetSeconds: seekOffsetSeconds ?? this.seekOffsetSeconds,
      injectR2hTimezoneUa: injectR2hTimezoneUa ?? this.injectR2hTimezoneUa,
      r2hToken: r2hToken ?? this.r2hToken,
      forceRewriteProxyHost:
          forceRewriteProxyHost ?? this.forceRewriteProxyHost,
      rewritePlaceholderHosts:
          rewritePlaceholderHosts ?? this.rewritePlaceholderHosts,
    );
  }

  Map<String, dynamic> toMap() => {
        'relayType': relayType.name,
        'baseUrl': baseUrl,
        'appPathPrefix': appPathPrefix,
        'rtpPath': rtpPath,
        'rtspPath': rtspPath,
        'httpPath': httpPath,
        'catchupProtocol': catchupProtocol.name,
        'timezoneMode': timezoneMode.name,
        'seekOffsetSeconds': seekOffsetSeconds,
        'injectR2hTimezoneUa': injectR2hTimezoneUa,
        'r2hToken': r2hToken,
        'forceRewriteProxyHost': forceRewriteProxyHost,
        'rewritePlaceholderHosts': rewritePlaceholderHosts,
      };

  factory RelayConfig.fromMap(Map<String, dynamic> map) {
    final rawHosts = map['rewritePlaceholderHosts'];
    return RelayConfig(
      relayType: RelayType.fromName(map['relayType'] as String?),
      baseUrl: (map['baseUrl'] as String?) ?? 'http://192.168.1.1:5140',
      appPathPrefix: (map['appPathPrefix'] as String?) ?? '',
      rtpPath: (map['rtpPath'] as String?) ?? 'rtp',
      rtspPath: (map['rtspPath'] as String?) ?? 'rtsp',
      httpPath: (map['httpPath'] as String?) ?? 'http',
      catchupProtocol:
          CatchupProtocol.fromName(map['catchupProtocol'] as String?),
      timezoneMode:
          CatchupTimezoneMode.fromName(map['timezoneMode'] as String?),
      seekOffsetSeconds: (map['seekOffsetSeconds'] as num?)?.toInt() ?? 0,
      injectR2hTimezoneUa: (map['injectR2hTimezoneUa'] as bool?) ?? false,
      r2hToken: (map['r2hToken'] as String?) ?? '',
      forceRewriteProxyHost: (map['forceRewriteProxyHost'] as bool?) ?? false,
      rewritePlaceholderHosts: rawHosts is List
          ? rawHosts.map((e) => e.toString()).toList(growable: false)
          : const ['iptv.local', 'udpxy.local'],
    );
  }

  String toJson() => jsonEncode(toMap());

  factory RelayConfig.fromJson(String source) {
    final decoded = jsonDecode(source);
    if (decoded is Map<String, dynamic>) {
      return RelayConfig.fromMap(decoded);
    }
    return const RelayConfig();
  }
}
