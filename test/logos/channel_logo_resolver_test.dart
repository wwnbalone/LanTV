import 'package:flutter_test/flutter_test.dart';
import 'package:lan_iptv_player/core/logos/channel_logo_resolver.dart';

void main() {
  group('ChannelLogoResolver', () {
    test('normalizes canonical keys for CCTV, CGTN, BRTV, provincial, and education channels', () {
      expect(ChannelLogoResolver.canonicalLogoKey('CCTV-1综合'), 'CCTV1');
      expect(ChannelLogoResolver.canonicalLogoKey('CCTV-17农业农村'), 'CCTV17');
      expect(ChannelLogoResolver.canonicalLogoKey('CCTV-5+'), 'CCTV5+');
      expect(ChannelLogoResolver.canonicalLogoKey('CCTV 4K'), 'CCTV4K');
      expect(ChannelLogoResolver.canonicalLogoKey('CCTV 8K'), 'CCTV8K');
      expect(ChannelLogoResolver.canonicalLogoKey('CCTV-4 中文国际 欧洲'), 'CCTV4欧洲');
      expect(ChannelLogoResolver.canonicalLogoKey('CCTV-4 中文国际 美洲'), 'CCTV4美洲');
      expect(ChannelLogoResolver.canonicalLogoKey('CGTN 新闻'), 'CGTN');
      expect(ChannelLogoResolver.canonicalLogoKey('CGTN 记录'), 'CGTN纪录');
      expect(ChannelLogoResolver.canonicalLogoKey('CGTN 西班牙语'), 'CGTN西语');
      expect(ChannelLogoResolver.canonicalLogoKey('CGTN 法语'), 'CGTN法语');
      expect(ChannelLogoResolver.canonicalLogoKey('CGTN 阿拉伯语'), 'CGTN阿语');
      expect(ChannelLogoResolver.canonicalLogoKey('CGTN 俄语'), 'CGTN俄语');
      expect(ChannelLogoResolver.canonicalLogoKey('BRTV北京卫视 · 4K HDR'), '北京卫视');
      expect(ChannelLogoResolver.canonicalLogoKey('BRTV文艺'), '北京文艺');
      expect(ChannelLogoResolver.canonicalLogoKey('BRTV纪实科教'), '北京纪实科教');
      expect(ChannelLogoResolver.canonicalLogoKey('北京纪实'), '北京纪实科教');
      expect(ChannelLogoResolver.canonicalLogoKey('BRTV体育休闲'), '北京体育休闲');
      expect(ChannelLogoResolver.canonicalLogoKey('BRTV卡酷少儿'), '卡酷少儿');
      expect(ChannelLogoResolver.canonicalLogoKey('湖南卫视 [1080i]'), '湖南卫视');
      expect(ChannelLogoResolver.canonicalLogoKey('河南卫视高清'), '河南卫视');
      expect(ChannelLogoResolver.canonicalLogoKey('中国教育1台'), 'CETV1');
      expect(ChannelLogoResolver.canonicalLogoKey('爱上'), '爱上4K');
      expect(ChannelLogoResolver.canonicalLogoKey('北京IPTV'), '北京IPTV4K');
    });

    test('prioritizes explicit tvg-logo, then EPG iconUrl, then 51zmt and jsDelivr mirrors', () {
      final urls = ChannelLogoResolver.resolveCandidates(
        name: 'BRTV北京卫视',
        primaryLogoUrl: 'http://custom.local/bj.png',
        epgIconUrl: 'http://epg.local/bj-icon.png',
      );
      expect(urls.first, 'http://custom.local/bj.png');
      expect(urls[1], 'http://epg.local/bj-icon.png');
      expect(urls[2], 'http://epg.51zmt.top:8000/tb1/ws/beijing.png');
      expect(
        urls[3],
        'https://gcore.jsdelivr.net/gh/fanmingming/live@main/tv/${Uri.encodeComponent('北京卫视')}.png',
      );
      expect(
        urls[4],
        'https://fastly.jsdelivr.net/gh/fanmingming/live@main/tv/${Uri.encodeComponent('北京卫视')}.png',
      );
    });

    test('emits 51zmt first and jsDelivr backups, skipping 404 51zmt paths for CCTV4K/8K', () {
      final cctv5p = ChannelLogoResolver.resolveCandidates(name: 'CCTV-5+');
      expect(cctv5p, [
        'http://epg.51zmt.top:8000/tb1/CCTV/CCTV5%2B.png',
        'https://gcore.jsdelivr.net/gh/fanmingming/live@main/tv/CCTV5%2B.png',
        'https://fastly.jsdelivr.net/gh/fanmingming/live@main/tv/CCTV5%2B.png',
      ]);

      final cctv4k = ChannelLogoResolver.resolveCandidates(name: 'CCTV 4K');
      expect(cctv4k, [
        'https://gcore.jsdelivr.net/gh/fanmingming/live@main/tv/CCTV4K.png',
        'https://fastly.jsdelivr.net/gh/fanmingming/live@main/tv/CCTV4K.png',
      ]);

      final btvDoc = ChannelLogoResolver.resolveCandidates(name: 'BRTV纪实科教');
      expect(
        btvDoc.first,
        'http://epg.51zmt.top:8000/tb1/sheng/BTV%E7%A7%91%E6%95%99.png',
      );
      expect(
        btvDoc[1],
        'https://gcore.jsdelivr.net/gh/fanmingming/live@main/tv/${Uri.encodeComponent('北京纪实科教')}.png',
      );

      final kaku = ChannelLogoResolver.resolveCandidates(name: 'BRTV卡酷少儿');
      expect(kaku.first, 'http://epg.51zmt.top:8000/tb1/qt/kaku.png');

      final none = ChannelLogoResolver.resolveCandidates(
        name: 'CCTV-1',
        enableBuiltinFallback: false,
      );
      expect(none, isEmpty);
    });
  });
}
