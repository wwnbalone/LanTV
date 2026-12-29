/// Pure-Dart resolver generating ordered candidate logo URLs for Chinese IPTV
/// channels, prioritizing playlist `tvg-logo`, XMLTV `<icon src>`, fast direct
/// `epg.51zmt.top` mirror, and jsDelivr CDN mirrors of `fanmingming/live`.
class ChannelLogoResolver {
  const ChannelLogoResolver._();

  static const String _zmtBase = 'http://epg.51zmt.top:8000/tb1';
  static const String _cdnPrimaryBase =
      'https://gcore.jsdelivr.net/gh/fanmingming/live@main/tv';
  static const String _cdnBackupBase =
      'https://fastly.jsdelivr.net/gh/fanmingming/live@main/tv';

  static const Map<String, String> _exactAliases = {
    'BRTV北京卫视': '北京卫视',
    'BTV北京卫视': '北京卫视',
    'BTV北京': '北京卫视',
    'BRTV北京': '北京卫视',
    '北京台': '北京卫视',
    '北京IPTV': '北京IPTV4K',
    '北京IPTV4K': '北京IPTV4K',
    'BRTV文艺': '北京文艺',
    'BTV文艺': '北京文艺',
    '北京文艺': '北京文艺',
    'BRTV纪实科教': '北京纪实科教',
    'BRTV科教': '北京纪实科教',
    'BTV科教': '北京纪实科教',
    'BRTV冬奥纪实': '北京纪实科教',
    'BTV冬奥纪实': '北京纪实科教',
    '北京纪实科教': '北京纪实科教',
    '北京纪实': '北京纪实科教',
    'BRTV影视': '北京影视',
    'BTV影视': '北京影视',
    '北京影视': '北京影视',
    'BRTV财经': '北京财经',
    'BTV财经': '北京财经',
    '北京财经': '北京财经',
    'BRTV体育休闲': '北京体育休闲',
    'BRTV体育': '北京体育休闲',
    'BTV体育休闲': '北京体育休闲',
    'BTV体育': '北京体育休闲',
    '北京体育休闲': '北京体育休闲',
    'BRTV生活': '北京生活',
    'BTV生活': '北京生活',
    '北京生活': '北京生活',
    'BRTV青年': '北京青年',
    'BTV青年': '北京青年',
    '北京青年': '北京青年',
    'BRTV新闻': '北京新闻',
    'BTV新闻': '北京新闻',
    '北京新闻': '北京新闻',
    'BRTV卡酷少儿': '卡酷少儿',
    'BTV卡酷少儿': '卡酷少儿',
    '卡酷少儿': '卡酷少儿',
    '卡酷动画': '卡酷少儿',
    '北京卡酷少儿': '卡酷少儿',
    'BRTV国际频道': 'BRTV国际',
    'BTV国际频道': 'BRTV国际',
    'BRTV国际': 'BRTV国际',
    'CGTN新闻': 'CGTN',
    'CGTN英语': 'CGTN',
    'CGTN': 'CGTN',
    'CGTN记录': 'CGTN纪录',
    'CGTN纪录': 'CGTN纪录',
    'CGTNDOCUMENTARY': 'CGTN纪录',
    'CGTN西班牙语': 'CGTN西语',
    'CGTN西语': 'CGTN西语',
    'CGTN法语': 'CGTN法语',
    'CGTN阿拉伯语': 'CGTN阿语',
    'CGTN阿语': 'CGTN阿语',
    'CGTN俄语': 'CGTN俄语',
    '中国教育1台': 'CETV1',
    '中国教育1': 'CETV1',
    '中国教育电视台1套': 'CETV1',
    'CETV1': 'CETV1',
    '中国教育2台': 'CETV2',
    'CETV2': 'CETV2',
    '中国教育3台': 'CETV3',
    'CETV3': 'CETV3',
    '中国教育4台': 'CETV4',
    'CETV4': 'CETV4',
    '上海东方卫视': '东方卫视',
    '内蒙卫视': '内蒙古卫视',
    '新疆兵团卫视': '兵团卫视',
    '湖南金鹰纪实': '金鹰纪实',
    '金鹰纪实': '金鹰纪实',
    'CHC动作电影': 'CHC动作电影',
    'CHC家庭影院': 'CHC家庭影院',
    'CHC影迷电影': 'CHC影迷电影',
    '四海钓鱼': '四海钓鱼',
    '环球旅游': '环球旅游',
    '求索纪录': '求索纪录',
    '求索记录': '求索纪录',
    '重温经典': '重温经典',
    '中国天气': '中国天气',
    '中国交通': '中国交通',
    '凤凰中文': '凤凰卫视中文台',
    '凤凰卫视中文台': '凤凰卫视中文台',
    '凤凰资讯': '凤凰卫视资讯台',
    '凤凰卫视资讯台': '凤凰卫视资讯台',
  };

  static const Map<String, String> _zmtPaths = {
    'CCTV1': 'CCTV/CCTV1.png',
    'CCTV2': 'CCTV/CCTV2.png',
    'CCTV3': 'CCTV/CCTV3.png',
    'CCTV4': 'CCTV/CCTV4.png',
    'CCTV4欧洲': 'CCTV/CCTV4EUO.png',
    'CCTV4美洲': 'CCTV/CCTV4AME.png',
    'CCTV5': 'CCTV/CCTV5.png',
    'CCTV5+': 'CCTV/CCTV5+.png',
    'CCTV6': 'CCTV/CCTV6.png',
    'CCTV7': 'CCTV/CCTV7.png',
    'CCTV8': 'CCTV/CCTV8.png',
    'CCTV9': 'CCTV/CCTV9.png',
    'CCTV10': 'CCTV/CCTV10.png',
    'CCTV11': 'CCTV/CCTV11.png',
    'CCTV12': 'CCTV/CCTV12.png',
    'CCTV13': 'CCTV/CCTV13.png',
    'CCTV14': 'CCTV/CCTV14.png',
    'CCTV15': 'CCTV/CCTV15.png',
    'CCTV16': 'CCTV/CCTV16.png',
    'CCTV17': 'CCTV/CCTV17.png',
    '北京卫视': 'ws/beijing.png',
    '湖南卫视': 'ws/hunan.png',
    '江苏卫视': 'ws/jiangsu.png',
    '东方卫视': 'ws/dongfang.png',
    '浙江卫视': 'ws/zhejiang.png',
    '湖北卫视': 'ws/hubei.png',
    '天津卫视': 'ws/tianjin.png',
    '山东卫视': 'ws/shandong.png',
    '辽宁卫视': 'ws/liaoning.png',
    '安徽卫视': 'ws/anhui.png',
    '黑龙江卫视': 'ws/heilongjiang.png',
    '贵州卫视': 'ws/guizhou.png',
    '东南卫视': 'ws/dongnan.png',
    '重庆卫视': 'ws/chongqing.png',
    '江西卫视': 'ws/jiangxi.png',
    '河南卫视': 'ws/henan.png',
    '海南卫视': 'ws/hainan.png',
    '甘肃卫视': 'ws/gansu.png',
    '西藏卫视': 'ws/xizang.png',
    '新疆卫视': 'ws/xinjiang.png',
    '兵团卫视': 'ws/bingtuan.png',
    '宁夏卫视': 'ws/ningxia.png',
    '广东卫视': 'ws/guangdong.png',
    '河北卫视': 'ws/hebei.png',
    '深圳卫视': 'ws/shenzhen.png',
    '内蒙古卫视': 'ws/neimenggu.png',
    '吉林卫视': 'ws/jilin.png',
    '陕西卫视': 'ws/shanxi1.png',
    '四川卫视': 'ws/sichuan.png',
    '广西卫视': 'ws/guangxi.png',
    '云南卫视': 'ws/yunnan.png',
    '山西卫视': 'ws/shanxi.png',
    '青海卫视': 'ws/qinghai.png',
    '北京文艺': 'sheng/BTV文艺.png',
    '北京纪实科教': 'sheng/BTV科教.png',
    '北京影视': 'sheng/BTV影视.png',
    '北京财经': 'sheng/BTV财经.png',
    '北京体育休闲': 'sheng/BTV体育.png',
    '北京生活': 'sheng/BTV生活.png',
    '北京新闻': 'sheng/BTV新闻.png',
    '卡酷少儿': 'qt/kaku.png',
  };

  static const Set<String> _knownWeishi = {
    '北京卫视', '湖南卫视', '江苏卫视', '东方卫视', '浙江卫视', '湖北卫视', '天津卫视',
    '山东卫视', '辽宁卫视', '安徽卫视', '黑龙江卫视', '贵州卫视', '东南卫视', '重庆卫视',
    '江西卫视', '河南卫视', '海南卫视', '甘肃卫视', '西藏卫视', '新疆卫视', '兵团卫视',
    '宁夏卫视', '广东卫视', '河北卫视', '深圳卫视', '内蒙古卫视', '吉林卫视', '陕西卫视',
    '四川卫视', '广西卫视', '云南卫视', '山西卫视', '青海卫视',
  };

  /// Returns an ordered, deduplicated list of HTTP(S) candidate logo URLs.
  static List<String> resolveCandidates({
    required String name,
    String primaryLogoUrl = '',
    String epgIconUrl = '',
    bool enableBuiltinFallback = true,
  }) {
    final urls = <String>[];
    final seen = <String>{};

    void addUrl(String raw) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) return;
      if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
        return;
      }
      if (seen.add(trimmed)) {
        urls.add(trimmed);
      }
    }

    addUrl(primaryLogoUrl);
    addUrl(epgIconUrl);

    if (enableBuiltinFallback) {
      final canonical = canonicalLogoKey(name);
      if (canonical != null && canonical.isNotEmpty) {
        final zmtRel = _zmtPaths[canonical];
        if (zmtRel != null) {
          final encodedPath =
              zmtRel.split('/').map(Uri.encodeComponent).join('/');
          addUrl('$_zmtBase/$encodedPath');
        }
        final encodedCanonical = Uri.encodeComponent(canonical);
        addUrl('$_cdnPrimaryBase/$encodedCanonical.png');
        addUrl('$_cdnBackupBase/$encodedCanonical.png');
      }
    }

    return urls;
  }

  /// Normalizes a playlist channel name to its canonical logo identifier.
  static String? canonicalLogoKey(String rawName) {
    var working = rawName.trim();
    if (working.isEmpty) return null;

    // Strip trailing route/quality suffixes while keeping core station names.
    working = working.replaceAll(RegExp(r'\s*[·•]\s*.*$'), '');
    working = working.replaceAll(RegExp(r'\[[^\]]*\]'), '');
    working = working.replaceAll(RegExp(r'[（(][^）)]*[）)]'), '');
    working = working.replaceAll(RegExp(r'\s+'), '');

    final upper = working.toUpperCase();

    // Preserve CCTV 4K / 8K and 爱上4K before generic resolution stripping.
    final cctvUhd = RegExp(r'^CCTV[-_]?([48])K').firstMatch(upper);
    if (cctvUhd != null) return 'CCTV${cctvUhd.group(1)}K';
    if (working.startsWith('爱上4K') || working == '爱上') return '爱上4K';

    // Preserve CCTV-4 Europe / America variants before collapsing CCTV-4.
    if (upper.startsWith('CCTV4EUO') ||
        (upper.startsWith('CCTV4') && working.contains('欧洲')) ||
        (upper.startsWith('CCTV-4') && working.contains('欧洲'))) {
      return 'CCTV4欧洲';
    }
    if (upper.startsWith('CCTV4AME') ||
        (upper.startsWith('CCTV4') && working.contains('美洲')) ||
        (upper.startsWith('CCTV-4') && working.contains('美洲'))) {
      return 'CCTV4美洲';
    }

    // Strip quality tags.
    var cleaned = working
        .replaceAll(
          RegExp(
            r'(HDR10\+?|HDR|SDR|4320[Pp]|2160[Pp]|1440[Pp]|1080[PpIi]|720[PpIi]|576[PpIi]|ULTRAHD|UHD|FHD|HD|SD|4K|8K|超高清|高清|超清|标清|官方高清|官方备线|备线)$',
            caseSensitive: false,
          ),
          '',
        )
        .replaceAll(RegExp(r'[-_]+$'), '');
    if (cleaned.isEmpty) return null;

    // Exact alias table lookup (case-insensitive for ASCII prefixes).
    final exactHit = _exactAliases[cleaned] ?? _exactAliases[cleaned.toUpperCase()];
    if (exactHit != null) return exactHit;

    // CCTV channels (CCTV-1综合 -> CCTV1, CCTV-5+ -> CCTV5+).
    final cctv = RegExp(r'^CCTV[-_]?(\d+\+?)', caseSensitive: false).firstMatch(cleaned);
    if (cctv != null) {
      return 'CCTV${cctv.group(1)}';
    }

    // Central Chinese aliases (中央一台 -> CCTV1).
    const cnDigits = {
      '一': '1', '二': '2', '三': '3', '四': '4', '五': '5', '六': '6',
      '七': '7', '八': '8', '九': '9', '十': '10', '十一': '11', '十二': '12',
      '十三': '13', '十四': '14', '十五': '15', '十六': '16', '十七': '17',
    };
    final central = RegExp(r'^中央(十一|十二|十三|十四|十五|十六|十七|[一二三四五六七八九十]|\d+)台?')
        .firstMatch(cleaned);
    if (central != null) {
      final token = central.group(1)!;
      return 'CCTV${cnDigits[token] ?? token}';
    }

    // Provincial satellite TV channels.
    if (_knownWeishi.contains(cleaned)) return cleaned;
    final weishiMatch = RegExp(r'([\u4e00-\u9fa5]{2,4}卫视)').firstMatch(cleaned);
    if (weishiMatch != null) {
      final candidate = weishiMatch.group(1)!;
      final mapped = _exactAliases[candidate] ?? candidate;
      if (_knownWeishi.contains(mapped)) return mapped;
    }

    // Strip redundant `高清`/`HD` suffixes one more time if stacked (e.g. `河南卫视高清`).
    cleaned = cleaned.replaceAll(
      RegExp(r'(超高清|高清|超清|标清|HD|FHD|4K)$', caseSensitive: false),
      '',
    );
    if (cleaned.isEmpty) return null;

    return _exactAliases[cleaned] ?? _exactAliases[cleaned.toUpperCase()] ?? cleaned;
  }
}
