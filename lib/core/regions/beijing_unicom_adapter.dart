import '../models/channel.dart';
import '../models/relay_config.dart';
import '../parsers/catchup_template_resolver.dart';
import '../parsers/m3u_parser.dart';
import 'generic_iptv_adapter.dart';
import 'region_adapter.dart';

/// First-class region adapter for Beijing Unicom (北京联通) IPTV.
///
/// Supports:
/// - `rtp2httpd` multicast-to-HTTP proxy (`/rtp/...`) with FCC query preservation
/// - `iptv.local` / `udpxy.local` placeholder host rewriting
/// - `rtp2httpd` RTSP-to-HTTP catchup (`/rtsp/...`) with `playseek`
/// - `ts2hls` catchup conversion (proxied via `/http/...` or direct)
/// - `UTC+8` Beijing time default & `r2h-token` / `TZ/UTC+8` support
/// - CCTV / BRTV / Beijing local channel EPG normalization
class BeijingUnicomAdapter extends GenericIptvAdapter {
  const BeijingUnicomAdapter();

  static const Map<String, String> _chineseNumToDigit = {
    '一': '1',
    '二': '2',
    '三': '3',
    '四': '4',
    '五': '5',
    '六': '6',
    '七': '7',
    '八': '8',
    '九': '9',
    '十': '10',
    '十一': '11',
    '十二': '12',
    '十三': '13',
    '十四': '14',
    '十五': '15',
    '十六': '16',
    '十七': '17',
  };

  static const Map<String, String> _beijingAliases = {
    '北京台': '北京卫视',
    'BRTV北京卫视': '北京卫视',
    'BTV北京卫视': '北京卫视',
    'BTV北京': '北京卫视',
    'BRTV北京': '北京卫视',
    'BRTV文艺': 'BTV文艺',
    '北京文艺': 'BTV文艺',
    'BRTV科教': 'BTV纪实科教',
    'BTV科教': 'BTV纪实科教',
    '北京科教': 'BTV纪实科教',
    '北京纪实': 'BTV纪实科教',
    '北京纪实科教': 'BTV纪实科教',
    'BRTV影视': 'BTV影视',
    '北京影视': 'BTV影视',
    'BRTV财经': 'BTV财经',
    '北京财经': 'BTV财经',
    'BRTV体育休闲': 'BTV体育休闲',
    'BTV体育': 'BTV体育休闲',
    '北京体育': 'BTV体育休闲',
    '北京体育休闲': 'BTV体育休闲',
    'BRTV冬奥纪实': 'BTV纪实科教',
    'BRTV纪实科教': 'BTV纪实科教',
    'BTV冬奥纪实': 'BTV纪实科教',
    'BRTV生活': 'BTV生活',
    '北京生活': 'BTV生活',
    'BRTV青年': 'BTV青年',
    '北京青年': 'BTV青年',
    'BRTV新闻': 'BTV新闻',
    '北京新闻': 'BTV新闻',
    'BRTV国际频道': 'BTV国际',
    'BTV国际频道': 'BTV国际',
    '北京国际': 'BTV国际',
    '北京卡酷少儿': '卡酷少儿',
    'BRTV卡酷少儿': '卡酷少儿',
    'BTV卡酷少儿': '卡酷少儿',
    '卡酷动画': '卡酷少儿',
    '北京卡酷动画': '卡酷少儿',
    'BRTV卡酷动画': '卡酷少儿',
    'BTV卡酷动画': '卡酷少儿',
    'CCTV5PLUS': 'CCTV5+',
    'CCTV5体育赛事': 'CCTV5+',
    'CCTV体育赛事': 'CCTV5+',
    'CGTN新闻': 'CGTN',
    'CGTN英语': 'CGTN',
    'CGTN主频': 'CGTN',
    'CGTN记录': 'CGTN纪录',
    'CGTNDOCUMENTARY': 'CGTN纪录',
    'CGTN西语': 'CGTN西班牙语',
    'CGTNES': 'CGTN西班牙语',
    'CGTNFR': 'CGTN法语',
    'CGTN阿语': 'CGTN阿拉伯语',
    'CGTNAR': 'CGTN阿拉伯语',
    'CGTNRU': 'CGTN俄语',
    '中国教育1台': 'CETV1',
    '中国教育1': 'CETV1',
    '中国教育一套': 'CETV1',
    '中国教育电视台1套': 'CETV1',
    '中国教育2台': 'CETV2',
    '中国教育3台': 'CETV3',
    '中国教育4台': 'CETV4',
    '求索记录': '求索纪录',
    '上海东方卫视': '东方卫视',
    '内蒙卫视': '内蒙古卫视',
    '新疆兵团卫视': '兵团卫视',
    '湖南金鹰纪实': '金鹰纪实',
    '凤凰中文': '凤凰卫视中文台',
    '凤凰资讯': '凤凰卫视资讯台',
  };

  @override
  String get regionId => 'beijing_unicom';

  @override
  String get displayName => '北京联通 IPTV';

  @override
  String get description =>
      '内置北京联通组播转发、iptv.local/udpxy.local 重写、playseek/ts2hls 回看及 CCTV/BRTV 台标 EPG 匹配';

  @override
  RelayConfig defaultRelayConfig() => const RelayConfig(
        relayType: RelayType.rtp2httpd,
        baseUrl: 'http://192.168.1.1:5140',
        rtpPath: 'rtp',
        rtspPath: 'rtsp',
        httpPath: 'http',
        catchupProtocol: CatchupProtocol.followM3u,
        timezoneMode: CatchupTimezoneMode.utcPlus8,
        seekOffsetSeconds: 0,
        injectR2hTimezoneUa: false,
        rewritePlaceholderHosts: ['iptv.local', 'udpxy.local'],
      );

  @override
  List<SubscriptionTemplate> quickTemplates() => [
        const SubscriptionTemplate(
          id: 'bj_unicom_iptv_manager_v2',
          title: 'IPTV Manager v2 局域网版 (192.168.2.1:5000)',
          description: '适配 lan-only-v2，自动识别 /catalog.json 并合并同台 4K/1080P 画质',
          playlistUrl: 'http://192.168.2.1:5000/playlist.m3u',
          epgUrl: '',
          defaultRelayConfig: RelayConfig(
            relayType: RelayType.iptvManager,
            baseUrl: 'http://192.168.2.1:5000',
            timezoneMode: CatchupTimezoneMode.utcPlus8,
          ),
        ),
        const SubscriptionTemplate(
          id: 'bj_unicom_iptv_manager_v1',
          title: 'IPTV Manager v1 聚合版 (:5000 快速模式)',
          description: '连接聚合版快速订阅（?fast=1）并同步内置 XMLTV EPG',
          playlistUrl: 'http://192.168.2.1:5000/playlist.m3u?fast=1',
          epgUrl: 'http://192.168.2.1:5000/epg.xml',
          defaultRelayConfig: RelayConfig(
            relayType: RelayType.iptvManager,
            baseUrl: 'http://192.168.2.1:5000',
            timezoneMode: CatchupTimezoneMode.utcPlus8,
          ),
        ),
        SubscriptionTemplate(
          id: 'bj_unicom_rtp2httpd_local',
          title: '局域网 rtp2httpd 直连列表（推荐）',
          description: '从本地 OpenWrt / NAS 的 rtp2httpd 拉取已转换的 /playlist.m3u 与 EPG',
          playlistUrl: 'http://192.168.1.1:5140/playlist.m3u',
          epgUrl: 'http://192.168.1.1:5140/epg.xml.gz',
          defaultRelayConfig: defaultRelayConfig(),
        ),
        SubscriptionTemplate(
          id: 'bj_unicom_github_unicast',
          title: '北京联通公开列表 (iptv.local 自动重写)',
          description: '使用社区维护的 iptv-unicast.m3u，自动把 iptv.local 替换为你的转发网关',
          playlistUrl:
              'https://raw.githubusercontent.com/zzzz0317/beijing-unicom-iptv-playlist/main/iptv-unicast.m3u',
          epgUrl:
              'https://raw.githubusercontent.com/zzzz0317/beijing-unicom-iptv-playlist/main/epg.xml.gz',
          defaultRelayConfig: defaultRelayConfig().copyWith(
            forceRewriteProxyHost: true,
          ),
        ),
        SubscriptionTemplate(
          id: 'bj_unicom_github_multicast',
          title: '北京联通组播原始列表 (rtp:// 转 HTTP)',
          description: '使用 iptv-multicast.m3u，自动将 rtp:// 组播与 rtsp:// 回看通过 rtp2httpd 代理',
          playlistUrl:
              'https://raw.githubusercontent.com/zzzz0317/beijing-unicom-iptv-playlist/main/iptv-multicast.m3u',
          epgUrl:
              'https://raw.githubusercontent.com/zzzz0317/beijing-unicom-iptv-playlist/main/epg.xml.gz',
          defaultRelayConfig: defaultRelayConfig(),
        ),
        SubscriptionTemplate(
          id: 'bj_unicom_udpxy_ts2hls',
          title: 'udpxy 直播 + TS2HLS 回看',
          description: '适合仅部署 udpxy / msd_lite 的场景，直播走 HTTP 组播代理，回看转 TS2HLS',
          playlistUrl: 'http://192.168.1.1/iptv.m3u',
          epgUrl: 'http://192.168.1.1/epg.xml.gz',
          defaultRelayConfig: const RelayConfig(
            relayType: RelayType.udpxy,
            baseUrl: 'http://192.168.1.1:4022',
            rtpPath: 'rtp',
            catchupProtocol: CatchupProtocol.directTs2hls,
            timezoneMode: CatchupTimezoneMode.utcPlus8,
            rewritePlaceholderHosts: ['iptv.local', 'udpxy.local'],
          ),
        ),
      ];

  @override
  String resolveCatchupUrl({
    required Channel channel,
    required ChannelSource source,
    required DateTime startUtc,
    required DateTime endUtc,
    required RelayConfig relay,
  }) {
    final rewrittenLive = rewriteLiveUrl(source.url, relay);
    var rawTemplate = source.catchupSource.trim().isNotEmpty
        ? source.catchupSource.trim()
        : channel.catchupSource.trim();
    if (rawTemplate.isEmpty) {
      rawTemplate = source.url;
    }

    final (cleanTemplate, _) = M3uParser.splitSourceLabel(rawTemplate);
    if (relay.relayType == RelayType.iptvManager) {
      return CatchupTemplateResolver.resolve(
        liveUrl: rewrittenLive,
        catchupMode: channel.catchupMode,
        catchupSource: cleanTemplate,
        startUtc: startUtc,
        endUtc: endUtc,
        timezoneMode: relay.timezoneMode,
        seekOffsetSeconds: relay.seekOffsetSeconds,
      );
    }
    String preparedTemplate;
    switch (relay.catchupProtocol) {
      case CatchupProtocol.followM3u:
        preparedTemplate = cleanTemplate.startsWith('?') ||
                cleanTemplate.startsWith('&')
            ? cleanTemplate
            : rewriteLiveUrl(cleanTemplate, relay);
      case CatchupProtocol.rtp2httpdRtsp:
        preparedTemplate = _ensureRtp2httpdRtsp(cleanTemplate, relay);
      case CatchupProtocol.rtp2httpdTs2hls:
        final ts2hls = convertRtspToTs2hls(cleanTemplate);
        preparedTemplate = _wrapHttpProxy(ts2hls, relay);
      case CatchupProtocol.directTs2hls:
        preparedTemplate = convertRtspToTs2hls(cleanTemplate);
    }

    final resolved = CatchupTemplateResolver.resolve(
      liveUrl: rewrittenLive,
      catchupMode: channel.catchupMode,
      catchupSource: preparedTemplate,
      startUtc: startUtc,
      endUtc: endUtc,
      timezoneMode: relay.timezoneMode,
      seekOffsetSeconds: relay.seekOffsetSeconds,
    );

    return GenericIptvAdapter.appendTokenIfNeeded(resolved, relay);
  }

  /// Converts a Beijing Unicom RTSP URL (raw `rtsp://...` or proxied `/rtsp/...`)
  /// into an HTTP TS2HLS URL, leaving already-HTTP HLS URLs untouched.
  static String convertRtspToTs2hls(String url) {
    var source = url.trim();
    // Unwrap rtp2httpd /rtsp/ proxy prefix if present.
    final proxiedMatch =
        RegExp(r'^https?://[^/]+(?:/[^/]+)*/rtsp/(.+)$', caseSensitive: false)
            .firstMatch(source);
    if (proxiedMatch != null) {
      source = 'rtsp://${proxiedMatch.group(1)}';
    }

    if (!source.toLowerCase().startsWith('rtsp://')) {
      return url.trim();
    }

    final uri = Uri.tryParse(source);
    if (uri == null || uri.host.isEmpty) return url.trim();

    final portPart = uri.hasPort && uri.port != 554 ? ':${uri.port}' : '';
    var path = uri.path;
    if (path.toLowerCase().endsWith('.smil')) {
      path = '${path.substring(0, path.length - 5)}.m3u8';
    } else if (!path.toLowerCase().contains('.m3u8')) {
      path = '$path/index.m3u8';
    }
    final qIdx = source.indexOf('?');
    final rawQuery = qIdx >= 0 ? source.substring(qIdx) : '';
    return 'http://${uri.host}$portPart$path$rawQuery';
  }

  String _ensureRtp2httpdRtsp(String template, RelayConfig relay) {
    if (template.startsWith('?') || template.startsWith('&')) {
      return template;
    }
    final normalizedBase = relay.normalizedBaseUrl;
    if (template.toLowerCase().startsWith('rtsp://')) {
      final uri = Uri.tryParse(template);
      if (uri != null && normalizedBase.isNotEmpty) {
        final qIdx = template.indexOf('?');
        final rawQuery = qIdx >= 0 ? template.substring(qIdx) : '';
        final rtspPath = relay.rtspPath.trim().replaceAll('/', '');
        final authority = uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
        return '$normalizedBase/$rtspPath/$authority${uri.path}$rawQuery';
      }
    }
    return rewriteLiveUrl(template, relay);
  }

  String _wrapHttpProxy(String url, RelayConfig relay) {
    final normalizedBase = relay.normalizedBaseUrl;
    if (normalizedBase.isEmpty || !url.toLowerCase().startsWith('http://')) {
      return url;
    }
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) return url;
    final baseUri = relay.baseUri;
    if (baseUri != null &&
        uri.host.toLowerCase() == baseUri.host.toLowerCase() &&
        uri.path.startsWith('/${relay.httpPath}/')) {
      return url;
    }
    final qIdx = url.indexOf('?');
    final rawQuery = qIdx >= 0 ? url.substring(qIdx) : '';
    final httpPath = relay.httpPath.trim().replaceAll('/', '');
    final authority = uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
    return '$normalizedBase/$httpPath/$authority${uri.path}$rawQuery';
  }

  @override
  String normalizeChannelNameForEpg(String name) {
    final compact = name.toUpperCase().trim().replaceAll(
          RegExp(r'[\s\-_·•()（）\[\]【】]'),
          '',
        );
    final cctvUhd = RegExp(r'^CCTV([48])K').firstMatch(compact);
    if (cctvUhd != null) {
      return 'CCTV${cctvUhd.group(1)}K';
    }
    if (compact.startsWith('CCTV4EUO') ||
        compact.contains('CCTV4欧洲') ||
        (compact.startsWith('CCTV4') && compact.contains('欧洲'))) {
      return 'CCTV4欧洲';
    }
    if (compact.startsWith('CCTV4AME') ||
        compact.contains('CCTV4美洲') ||
        (compact.startsWith('CCTV4') && compact.contains('美洲'))) {
      return 'CCTV4美洲';
    }

    var s = super.normalizeChannelNameForEpg(name);
    if (s == 'CCTV4K' || s == 'CCTV8K') {
      return s;
    }

    // Strip common Beijing Unicom suffixes such as 综合/财经/综艺 only after CCTV handling.
    final centralMatch =
        RegExp(r'^中央(十一|十二|十三|十四|十五|十六|十七|[一二三四五六七八九十]|\d+)台?').firstMatch(s);
    if (centralMatch != null) {
      final token = centralMatch.group(1)!;
      final numStr = _chineseNumToDigit[token] ?? token;
      final rest = s.substring(centralMatch.end);
      s = 'CCTV$numStr$rest';
    }

    if (s.startsWith('CCTV5PLUS') || s.startsWith('CCTV5体育赛事')) {
      return 'CCTV5+';
    }

    // Normalize CCTV-1综合 -> CCTV1, CCTV5+体育赛事 -> CCTV5+
    final cctvPlus = RegExp(r'^CCTV(\d+\+?)').firstMatch(s);
    if (cctvPlus != null) {
      return 'CCTV${cctvPlus.group(1)}';
    }

    // Normalize BRTV / BTV and common Chinese IPTV aliases
    for (final entry in _beijingAliases.entries) {
      if (s == entry.key) return entry.value;
    }
    if (s.startsWith('BRTV') && s != 'BRTV') {
      s = 'BTV${s.substring(4)}';
    }
    for (final entry in _beijingAliases.entries) {
      if (s == entry.key) return entry.value;
    }

    return s;
  }
}
