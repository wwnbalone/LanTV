import 'package:flutter_test/flutter_test.dart';
import 'package:lan_iptv_player/core/parsers/m3u_parser.dart';

void main() {
  group('M3uParser', () {
    test('parses M3U attributes, multi-line \$label routes, EXTVLCOPT, and catchup', () {
      const playlist = '''
#EXTM3U x-tvg-url="http://192.168.1.1:5140/epg.xml.gz"
#UA-Hint: 请将User-Agent 设置为 LanTVTest/2.0
#EXTINF:-1 tvg-id="CCTV1" tvg-name="CCTV-1" tvg-logo="http://img/cctv1.png" group-title="央视" catchup="default" catchup-days="7" catchup-source="http://iptv.local:8080/rtsp/10.0.0.1/TVOD/1.smil?playseek=\${(b)yyyyMMddHHmmss}-\${(e)yyyyMMddHHmmss}",CCTV-1 综合
#EXTVLCOPT:http-user-agent=CustomUA/1.0
#EXTVLCOPT:http-referrer=http://example.com
http://iptv.local:8080/rtp/239.3.1.1:8000?fcc=10.0.0.2:8027\$组播超清
rtsp://10.0.0.1/PLTV/1.smil\$单播备用
#EXTINF:-1 tvg-id="BTV1" group-title="北京台",BRTV 北京卫视
http://iptv.local:8080/rtp/239.3.2.1:8000
''';

      final parsed = M3uParser.parse(playlist, subscriptionId: 42);
      expect(parsed.epgUrl, 'http://192.168.1.1:5140/epg.xml.gz');
      expect(parsed.userAgent, 'LanTVTest/2.0');
      expect(parsed.channels.length, 2);

      final cctv1 = parsed.channels[0];
      expect(cctv1.subscriptionId, 42);
      expect(cctv1.channelNumber, 1);
      expect(cctv1.name, 'CCTV-1 综合');
      expect(cctv1.groupTitle, '央视');
      expect(cctv1.tvgId, 'CCTV1');
      expect(cctv1.logoUrl, 'http://img/cctv1.png');
      expect(cctv1.catchupMode, 'default');
      expect(cctv1.catchupDays, 7);
      expect(cctv1.supportsCatchup, isTrue);
      expect(cctv1.sources.length, 2);
      expect(cctv1.sources[0].url, 'http://iptv.local:8080/rtp/239.3.1.1:8000?fcc=10.0.0.2:8027');
      expect(cctv1.sources[0].label, '组播超清');
      expect(cctv1.sources[0].headers['User-Agent'], 'CustomUA/1.0');
      expect(cctv1.sources[0].headers['Referer'], 'http://example.com');
      expect(cctv1.sources[1].url, 'rtsp://10.0.0.1/PLTV/1.smil');
      expect(cctv1.sources[1].label, '单播备用');

      final btv = parsed.channels[1];
      expect(btv.channelNumber, 2);
      expect(btv.sources.single.label, '组播');
    });

    test('merges duplicate channel entries into multiple sources', () {
      const playlist = '''
#EXTM3U
#EXTINF:-1 tvg-id="CCTV5" group-title="央视",CCTV-5
http://192.168.1.1:5140/rtp/239.3.1.5:8000\$高清
#EXTINF:-1 tvg-id="CCTV5" group-title="央视",CCTV-5
http://192.168.1.1:5140/rtp/239.3.1.50:8000\$备用
''';
      final parsed = M3uParser.parse(playlist);
      expect(parsed.channels.length, 1);
      expect(parsed.channels.single.sources.length, 2);
      expect(parsed.channels.single.sources[1].label, '备用');
    });

    test('parses Chinese TXT #genre# format with # multi-sources', () {
      const txt = '''
央视,#genre#
CCTV-1,http://192.168.1.1:5140/rtp/239.3.1.1:8000\$超清#http://192.168.1.1:5140/rtp/239.3.1.101:8000\$标清
北京台,#genre#
北京卫视,http://192.168.1.1:5140/rtp/239.3.2.1:8000
''';
      final parsed = M3uParser.parse(txt);
      expect(parsed.channels.length, 2);
      expect(parsed.channels[0].groupTitle, '央视');
      expect(parsed.channels[0].sources.length, 2);
      expect(parsed.channels[0].sources[0].label, '超清');
      expect(parsed.channels[0].sources[1].label, '标清');
      expect(parsed.channels[1].groupTitle, '北京台');
    });

    test('extracts station name and quality tags without emptying CCTV 4K', () {
      final q1 = M3uParser.extractStationAndQuality('BRTV北京卫视 · 4K HDR');
      expect(q1.station, 'BRTV北京卫视');
      expect(q1.qualityTag, '4K HDR');
      expect(q1.height, 2160);
      expect(q1.range, 'HDR');

      final q2 = M3uParser.extractStationAndQuality('北京体育 · 1080P · 线路 2');
      expect(q2.station, '北京体育');
      expect(q2.qualityTag, '1080P');
      expect(q2.lineSuffix, '线路 2');

      final q3 = M3uParser.extractStationAndQuality('湖南卫视 [4K SDR]');
      expect(q3.station, '湖南卫视');
      expect(q3.qualityTag, '4K SDR');

      final q4 = M3uParser.extractStationAndQuality('CCTV 4K');
      expect(q4.station, 'CCTV 4K');
      expect(q4.hasQuality, isFalse);
    });

    test('merges lan-only-v2 multi-quality M3U entries when mergeQualityVariants=true', () {
      const m3u = '''
#EXTM3U
#EXTINF:-1 tvg-id="bjcu-1" tvg-name="BRTV北京卫视 · 1080P" group-title="卫视",BRTV北京卫视 · 1080P
http://192.168.2.1:5000/live/111111111111111111111111.ts
#EXTINF:-1 tvg-id="bjcu-2" tvg-name="BRTV北京卫视 · 4K SDR" group-title="卫视",BRTV北京卫视 · 4K SDR
http://192.168.2.1:5000/live/222222222222222222222222.ts
#EXTINF:-1 tvg-id="bjcu-3" tvg-name="BRTV北京卫视 · 4K HDR" group-title="卫视",BRTV北京卫视 · 4K HDR
http://192.168.2.1:5000/live/333333333333333333333333.ts
#EXTINF:-1 tvg-id="bjcu-4" tvg-name="CCTV-3综艺 · 1080P" group-title="央视",CCTV-3综艺 · 1080P
http://192.168.2.1:5000/live/444444444444444444444444.ts
''';
      final merged = M3uParser.parse(m3u, mergeQualityVariants: true);
      expect(merged.channels.length, 2);
      expect(merged.channels[0].name, 'BRTV北京卫视');
      expect(merged.channels[0].sources.map((s) => s.qualityTag).toList(), [
        '4K HDR',
        '4K SDR',
        '1080P',
      ]);

      final flat = M3uParser.parse(m3u, mergeQualityVariants: false);
      expect(flat.channels.length, 4);
    });

    test('parses iptv_manager v1 3-column TXT format (group,name,url)', () {
      const txt = '''
央视,CCTV-1,http://192.168.2.1:5000/live/cctv1.m3u8
卫视,湖南卫视 [4K HDR],http://192.168.2.1:5000/live/hunan-4k.m3u8
卫视,湖南卫视,http://192.168.2.1:5000/live/hunan-hd.m3u8
''';
      final parsed = M3uParser.parse(txt);
      expect(parsed.channels.length, 3);
      expect(parsed.channels[0].groupTitle, '央视');
      expect(parsed.channels[0].name, 'CCTV-1');
      expect(parsed.channels[0].sources.single.url, 'http://192.168.2.1:5000/live/cctv1.m3u8');
      expect(parsed.channels[1].groupTitle, '卫视');
      expect(parsed.channels[1].name, '湖南卫视 [4K HDR]');
    });
  });
}
