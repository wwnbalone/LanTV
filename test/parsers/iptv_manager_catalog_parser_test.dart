import 'package:flutter_test/flutter_test.dart';
import 'package:lan_iptv_player/core/parsers/iptv_manager_catalog_parser.dart';

void main() {
  group('IptvManagerCatalogParser', () {
    test('parses lan-only-v2 catalog.json in merged mode with descending quality order', () {
      final json = <String, dynamic>{
        'service': 'iptv-manager',
        'version': 2,
        'mode': 'lan-only',
        'groups': ['央视', '卫视'],
        'stations': [
          {
            'key': 'st-1',
            'station': 'CCTV-1综合',
            'group': '央视',
            'channelNumber': 1,
            'variants': [
              {
                'id': 'aaa',
                'tvgId': 'bjcu-aaa',
                'display': 'CCTV-1综合 · 1080P',
                'quality': '1080P',
                'height': 1080,
                'scan': 'p',
                'range': '',
                'alternate': 0,
                'url': 'http://192.168.2.1:5000/live/aaa.ts',
              },
            ],
          },
          {
            'key': 'st-2',
            'station': 'BRTV北京卫视',
            'group': '卫视',
            'channelNumber': 2,
            'variants': [
              {
                'id': 'bbb',
                'tvgId': 'bjcu-bbb',
                'display': 'BRTV北京卫视 · 1080i',
                'quality': '1080i',
                'height': 1080,
                'scan': 'i',
                'range': '',
                'alternate': 0,
                'url': 'http://192.168.2.1:5000/live/bbb.ts',
              },
              {
                'id': 'ccc',
                'tvgId': 'bjcu-ccc',
                'display': 'BRTV北京卫视 · 4K HDR',
                'quality': '4K HDR',
                'height': 2160,
                'scan': 'p',
                'range': 'HDR',
                'alternate': 0,
                'url': 'http://192.168.2.1:5000/live/ccc.ts',
              },
              {
                'id': 'ddd',
                'tvgId': 'bjcu-ddd',
                'display': 'BRTV北京卫视 · 4K SDR',
                'quality': '4K SDR',
                'height': 2160,
                'scan': 'p',
                'range': 'SDR',
                'alternate': 0,
                'url': 'http://192.168.2.1:5000/live/ddd.ts',
              },
            ],
          },
        ],
      };

      final merged = IptvManagerCatalogParser.parse(
        json,
        subscriptionId: 7,
        mergeQualityVariants: true,
      );
      expect(merged.channels.length, 2);
      final btv = merged.channels[1];
      expect(btv.name, 'BRTV北京卫视');
      expect(btv.groupTitle, '卫视');
      expect(btv.isUhd, isTrue);
      expect(btv.bestQualityBadge, '4K HDR');
      expect(btv.sources.map((s) => s.qualityTag).toList(), [
        '4K HDR',
        '4K SDR',
        '1080i',
      ]);

      final flat = IptvManagerCatalogParser.parse(
        json,
        subscriptionId: 7,
        mergeQualityVariants: false,
      );
      expect(flat.channels.length, 4);
      expect(flat.channels[1].name, 'BRTV北京卫视 · 1080i');
      expect(flat.channels[2].name, 'BRTV北京卫视 · 4K HDR');
    });

    test('parses v1 aggregator catalog.json with epgUrl, score, and latency', () {
      final json = <String, dynamic>{
        'service': 'iptv-manager',
        'version': 1,
        'mode': 'aggregator',
        'epgUrl': 'http://192.168.2.1:5000/epg.xml',
        'stations': [
          {
            'key': 'hunan',
            'station': '湖南卫视',
            'group': '卫视',
            'tvgId': 'hunan',
            'tvgLogo': 'http://img/hunan.png',
            'variants': [
              {
                'id': 'hunan-1',
                'display': '湖南卫视 [4K HDR]',
                'quality': '4K HDR',
                'resolution': '3840x2160',
                'score': 94,
                'latency': 42,
                'url': 'http://a/uhd.m3u8',
              },
              {
                'id': 'hunan-2',
                'display': '湖南卫视',
                'quality': '1080P',
                'resolution': '1920x1080',
                'score': 70,
                'latency': 110,
                'url': 'http://a/hd.m3u8',
              },
            ],
          },
        ],
      };

      final parsed = IptvManagerCatalogParser.parse(json, subscriptionId: 9);
      expect(parsed.epgUrl, 'http://192.168.2.1:5000/epg.xml');
      expect(parsed.channels.length, 1);
      final hunan = parsed.channels.single;
      expect(hunan.logoUrl, 'http://img/hunan.png');
      expect(hunan.sources.first.score, 94);
      expect(hunan.sources.first.latencyMs, 42);
      expect(hunan.sources.first.qualityTag, '4K HDR');
    });

    test('preserves per-variant DVR catchup metadata in merged and flat modes', () {
      final json = <String, dynamic>{
        'service': 'iptv-manager',
        'version': 2,
        'mode': 'lan-only',
        'dvrEnabled': true,
        'stations': [
          {
            'key': 'st-btv',
            'station': 'BRTV北京卫视',
            'group': '卫视',
            'catchupMode': 'default',
            'catchupDays': 1,
            'catchupSource': 'http://192.168.2.1:5000/catchup/aaa.m3u8?playseek=\${(b)yyyyMMddHHmmss}-\${(e)yyyyMMddHHmmss}',
            'variants': [
              {
                'id': 'bbb',
                'display': 'BRTV北京卫视 · 1080P',
                'quality': '1080P',
                'height': 1080,
                'url': 'http://192.168.2.1:5000/live/bbb.ts',
                'catchupMode': 'default',
                'catchupDays': 1,
                'catchupSource': 'http://192.168.2.1:5000/catchup/bbb.m3u8?playseek=\${(b)yyyyMMddHHmmss}-\${(e)yyyyMMddHHmmss}',
              },
              {
                'id': 'aaa',
                'display': 'BRTV北京卫视 · 4K HDR',
                'quality': '4K HDR',
                'height': 2160,
                'range': 'HDR',
                'url': 'http://192.168.2.1:5000/live/aaa.ts',
                'catchupMode': 'default',
                'catchupDays': 1,
                'catchupSource': 'http://192.168.2.1:5000/catchup/aaa.m3u8?playseek=\${(b)yyyyMMddHHmmss}-\${(e)yyyyMMddHHmmss}',
              },
            ],
          },
        ],
      };

      final merged = IptvManagerCatalogParser.parse(json, mergeQualityVariants: true);
      final btv = merged.channels.single;
      expect(btv.supportsCatchup, isTrue);
      expect(btv.catchupDays, 1);
      expect(btv.sources[0].catchupSource, contains('/catchup/aaa.m3u8'));
      expect(btv.sources[1].catchupSource, contains('/catchup/bbb.m3u8'));
    });

    test('ranks local 1080i ahead of official backup and preserves standalone official label', () {
      final json = <String, dynamic>{
        'service': 'iptv-manager',
        'version': 2,
        'mode': 'lan-only',
        'stations': [
          {
            'key': 'st-cctv1',
            'station': 'CCTV-1综合',
            'group': '央视',
            'channelNumber': 1,
            'variants': [
              {
                'id': 'off-cctv1',
                'display': 'CCTV-1综合 · 官方备线',
                'quality': '官方高清',
                'height': 1080,
                'scan': 'p',
                'range': '',
                'score': 85,
                'official': true,
                'url': 'http://192.168.2.1:5000/official/proxy/cctv1.m3u8',
              },
              {
                'id': 'loc-cctv1',
                'display': 'CCTV-1综合 · 1080i',
                'quality': '1080i',
                'height': 1080,
                'scan': 'i',
                'range': '',
                'score': 90,
                'url': 'http://192.168.2.1:5000/live/loc-cctv1.ts',
              },
            ],
          },
          {
            'key': 'st-gdws',
            'station': '广东卫视',
            'group': '卫视',
            'channelNumber': 2,
            'variants': [
              {
                'id': 'off-gdtv-43',
                'display': '广东卫视 · 官方高清',
                'quality': '官方高清',
                'height': 1080,
                'scan': 'p',
                'range': '',
                'score': 85,
                'official': true,
                'url': 'http://192.168.2.1:5000/official/proxy/gdtv-43.m3u8',
              },
            ],
          },
        ],
      };

      final parsed = IptvManagerCatalogParser.parse(json, mergeQualityVariants: true);
      final cctv1 = parsed.channels[0];
      expect(cctv1.sources.first.url, contains('/live/loc-cctv1.ts'));
      expect(cctv1.sources.first.isOfficial, isFalse);
      expect(cctv1.sources.last.isOfficial, isTrue);
      expect(cctv1.bestQualityBadge, '1080i');

      final gdws = parsed.channels[1];
      expect(gdws.sources.single.isOfficial, isTrue);
      expect(gdws.bestQualityBadge, '官方高清');
    });
  });
}
