import '../models/channel.dart';
import '../models/relay_config.dart';
import '../parsers/catchup_template_resolver.dart';
import '../parsers/m3u_parser.dart';
import 'region_adapter.dart';

/// Generic standard M3U / XMLTV / rtp2httpd / udpxy adapter.
class GenericIptvAdapter extends RegionAdapter {
  const GenericIptvAdapter();

  @override
  String get regionId => 'generic';

  @override
  String get displayName => '通用局域网 IPTV';

  @override
  String get description => '适配标准 M3U/M3U8、XMLTV EPG 与 rtp2httpd/udpxy/msd_lite 转发';

  @override
  RelayConfig defaultRelayConfig() => const RelayConfig(
        relayType: RelayType.rtp2httpd,
        baseUrl: 'http://192.168.1.1:5140',
        timezoneMode: CatchupTimezoneMode.utcPlus8,
      );

  @override
  List<SubscriptionTemplate> quickTemplates() => [
        const SubscriptionTemplate(
          id: 'generic_iptv_manager_v2',
          title: 'IPTV Manager v2 局域网版 (192.168.2.1:5000)',
          description: '直连局域网 /live/<id>.ts 与 /catalog.json，零公网依赖',
          playlistUrl: 'http://192.168.2.1:5000/playlist.m3u',
          epgUrl: '',
          defaultRelayConfig: RelayConfig(
            relayType: RelayType.iptvManager,
            baseUrl: 'http://192.168.2.1:5000',
            timezoneMode: CatchupTimezoneMode.utcPlus8,
          ),
        ),
        const SubscriptionTemplate(
          id: 'generic_iptv_manager_v1',
          title: 'IPTV Manager v1 聚合版 (:5000 快速模式)',
          description: '连接聚合版快速订阅与内置 EPG',
          playlistUrl: 'http://192.168.2.1:5000/playlist.m3u?fast=1',
          epgUrl: 'http://192.168.2.1:5000/epg.xml',
          defaultRelayConfig: RelayConfig(
            relayType: RelayType.iptvManager,
            baseUrl: 'http://192.168.2.1:5000',
            timezoneMode: CatchupTimezoneMode.utcPlus8,
          ),
        ),
        SubscriptionTemplate(
          id: 'generic_rtp2httpd',
          title: 'rtp2httpd 内置播放列表',
          description: '直接拉取局域网 rtp2httpd 生成的 /playlist.m3u 与 /epg.xml.gz',
          playlistUrl: 'http://192.168.1.1:5140/playlist.m3u',
          epgUrl: 'http://192.168.1.1:5140/epg.xml.gz',
          defaultRelayConfig: defaultRelayConfig(),
        ),
        SubscriptionTemplate(
          id: 'generic_udpxy',
          title: '通用 udpxy / msd_lite',
          description: '使用自定义 M3U 并自动重写 rtp:// 组播地址为 HTTP 代理流',
          playlistUrl: 'http://192.168.1.1/iptv.m3u',
          epgUrl: '',
          defaultRelayConfig: const RelayConfig(
            relayType: RelayType.udpxy,
            baseUrl: 'http://192.168.1.1:4022',
            rtpPath: 'rtp',
          ),
        ),
      ];

  @override
  String rewriteLiveUrl(String rawUrl, RelayConfig relay) {
    final (clean, _) = M3uParser.splitSourceLabel(rawUrl);
    if (clean.isEmpty) return clean;
    if (relay.relayType == RelayType.direct ||
        relay.relayType == RelayType.iptvManager) {
      return clean;
    }

    final baseUri = relay.baseUri;
    if (baseUri == null) return clean;
    final normalizedBase = relay.normalizedBaseUrl;

    final uri = Uri.tryParse(clean);
    if (uri == null) return clean;
    final scheme = uri.scheme.toLowerCase();
    final qIdx = clean.indexOf('?');
    final rawQuery = qIdx >= 0 ? clean.substring(qIdx) : '';
    final pathOnly = qIdx >= 0 ? clean.substring(0, qIdx) : clean;
    final schemeEnd = pathOnly.indexOf('://');
    final pathStart = schemeEnd >= 0 ? pathOnly.indexOf('/', schemeEnd + 3) : -1;
    final rawPath = pathStart >= 0 ? pathOnly.substring(pathStart) : '';

    String rewritten = clean;
    if (scheme == 'rtp' || scheme == 'udp') {
      final pathSegment = scheme == 'udp' && relay.relayType != RelayType.rtp2httpd
          ? 'udp'
          : relay.rtpPath.trim().replaceAll('/', '');
      final authority = uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
      rewritten = '$normalizedBase/$pathSegment/$authority$rawQuery';
    } else if (scheme == 'rtsp' && relay.relayType == RelayType.rtp2httpd) {
      final rtspPath = relay.rtspPath.trim().replaceAll('/', '');
      final authority = uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
      rewritten = '$normalizedBase/$rtspPath/$authority$rawPath$rawQuery';
    } else if (scheme == 'http' || scheme == 'https') {
      final lowerHost = uri.host.toLowerCase();
      final isPlaceholder = relay.rewritePlaceholderHosts
          .any((h) => h.trim().toLowerCase() == lowerHost);
      final isProxyPath = rawPath.startsWith('/rtp/') ||
          rawPath.startsWith('/udp/') ||
          rawPath.startsWith('/rtsp/') ||
          rawPath.startsWith('/http/');
      if (isPlaceholder || (relay.forceRewriteProxyHost && isProxyPath)) {
        rewritten = '$normalizedBase$rawPath$rawQuery';
      }
    }

    return appendTokenIfNeeded(rewritten, relay);
  }

  @override
  String resolveCatchupUrl({
    required Channel channel,
    required ChannelSource source,
    required DateTime startUtc,
    required DateTime endUtc,
    required RelayConfig relay,
  }) {
    final rewrittenLive = rewriteLiveUrl(source.url, relay);
    final rawTemplate = source.catchupSource.trim().isNotEmpty
        ? source.catchupSource.trim()
        : channel.catchupSource.trim();
    final rewrittenTemplate = relay.relayType != RelayType.iptvManager &&
            rawTemplate.isNotEmpty &&
            !rawTemplate.startsWith('?') &&
            !rawTemplate.startsWith('&')
        ? rewriteLiveUrl(rawTemplate, relay)
        : rawTemplate;

    final resolved = CatchupTemplateResolver.resolve(
      liveUrl: rewrittenLive,
      catchupMode: channel.catchupMode,
      catchupSource: rewrittenTemplate,
      startUtc: startUtc,
      endUtc: endUtc,
      timezoneMode: relay.timezoneMode,
      seekOffsetSeconds: relay.seekOffsetSeconds,
    );
    return appendTokenIfNeeded(resolved, relay);
  }

  @override
  Map<String, String> buildPlaybackHeaders({
    required RelayConfig relay,
    String subscriptionUserAgent = '',
    Map<String, String> sourceHeaders = const {},
    bool isCatchup = false,
  }) {
    final headers = <String, String>{...sourceHeaders};
    var ua = headers['User-Agent'] ?? subscriptionUserAgent.trim();
    if (ua.isEmpty) {
      ua = 'LanTV/1.0';
    }
    if (relay.relayType == RelayType.iptvManager) {
      headers['User-Agent'] = ua;
      return headers;
    }
    if (relay.injectR2hTimezoneUa && relay.relayType == RelayType.rtp2httpd) {
      final tzTag =
          relay.timezoneMode == CatchupTimezoneMode.utc ? 'TZ/UTC' : 'TZ/UTC+8';
      if (!ua.contains('TZ/')) {
        ua = '$ua $tzTag';
      }
    }
    headers['User-Agent'] = ua;
    if (relay.r2hToken.trim().isNotEmpty &&
        relay.relayType == RelayType.rtp2httpd) {
      headers['Cookie'] = 'r2h-token=${relay.r2hToken.trim()}';
    }
    return headers;
  }

  @override
  String normalizeChannelNameForEpg(String name) {
    var s = name.toUpperCase().trim();
    s = s.replaceAll(RegExp(r'[\s\-_·•()（）\[\]【】]'), '');
    final cctvUhd = RegExp(r'^CCTV([48])K').firstMatch(s);
    if (cctvUhd != null) {
      return 'CCTV${cctvUhd.group(1)}K';
    }
    // Strip compound quality/route tokens before generic tokens so e.g. `4K SDR`
    // does not leave a stray `R` after stripping `SD`, and `超高清` does not leave `超`.
    s = s.replaceAll(
      RegExp(
        r'(HDR10\+?|HDR|SDR|4320P|2160P|1440P|1080P\d*|1080I\d*|720P\d*|576[PI]\d*|线路\d+|源\d+)',
      ),
      '',
    );
    s = s.replaceAll(
      RegExp(r'(ULTRAHD|UHD|FHD|HD|SD|4K|8K|50FPS|25FPS|超高清|高清|超清|标清|测试)'),
      '',
    );
    return s;
  }

  /// Appends `r2h-token` to URLs targeting the configured `rtp2httpd` host.
  static String appendTokenIfNeeded(String url, RelayConfig relay) {
    final token = relay.r2hToken.trim();
    if (token.isEmpty || relay.relayType != RelayType.rtp2httpd) return url;
    final baseUri = relay.baseUri;
    final targetUri = Uri.tryParse(url);
    if (baseUri == null || targetUri == null) return url;
    if (targetUri.host.toLowerCase() != baseUri.host.toLowerCase()) {
      return url;
    }
    if (url.contains('r2h-token=')) return url;
    final sep = url.contains('?') ? (url.endsWith('?') || url.endsWith('&') ? '' : '&') : '?';
    return '$url${sep}r2h-token=${Uri.encodeQueryComponent(token)}';
  }
}
