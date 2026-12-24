import 'package:flutter_test/flutter_test.dart';
import 'package:lan_iptv_player/core/models/channel.dart';
import 'package:lan_iptv_player/core/models/relay_config.dart';
import 'package:lan_iptv_player/core/regions/beijing_unicom_adapter.dart';

void main() {
  const adapter = BeijingUnicomAdapter();
  final startUtc = DateTime.utc(2026, 12, 22, 4, 0, 0);
  final endUtc = DateTime.utc(2026, 12, 22, 5, 0, 0);

  group('BeijingUnicomAdapter', () {
    test('rewrites rtp://, rtsp://, and iptv.local URLs with FCC and r2h-token', () {
      const relay = RelayConfig(
        relayType: RelayType.rtp2httpd,
        baseUrl: 'http://10.0.0.2:5140',
        r2hToken: 'secret123',
      );

      expect(
        adapter.rewriteLiveUrl('rtp://239.3.1.1:8000?fcc=10.200.1.1:8027\$超清', relay),
        'http://10.0.0.2:5140/rtp/239.3.1.1:8000?fcc=10.200.1.1:8027&r2h-token=secret123',
      );
      expect(
        adapter.rewriteLiveUrl('http://iptv.local:8080/rtp/239.3.1.2:8000', relay),
        'http://10.0.0.2:5140/rtp/239.3.1.2:8000?r2h-token=secret123',
      );
      expect(
        adapter.rewriteLiveUrl('rtsp://10.200.1.10/PLTV/1.smil', relay),
        'http://10.0.0.2:5140/rtsp/10.200.1.10/PLTV/1.smil?r2h-token=secret123',
      );
    });

    test('converts RTSP catchup to direct and proxied TS2HLS', () {
      const ch = Channel(
        subscriptionId: 1,
        channelNumber: 1,
        name: 'CCTV-1',
        sources: [ChannelSource(url: 'http://iptv.local:8080/rtp/239.3.1.1:8000')],
        catchupMode: 'default',
        catchupSource: 'rtsp://10.200.1.10/TVOD/88888890/index.smil',
      );

      final directTs2hls = adapter.resolveCatchupUrl(
        channel: ch,
        source: ch.sources.first,
        startUtc: startUtc,
        endUtc: endUtc,
        relay: const RelayConfig(
          relayType: RelayType.udpxy,
          baseUrl: 'http://192.168.1.1:4022',
          catchupProtocol: CatchupProtocol.directTs2hls,
        ),
      );
      expect(
        directTs2hls,
        'http://10.200.1.10/TVOD/88888890/index.m3u8?playseek=20261222120000-20261222130000',
      );

      final proxiedTs2hls = adapter.resolveCatchupUrl(
        channel: ch,
        source: ch.sources.first,
        startUtc: startUtc,
        endUtc: endUtc,
        relay: const RelayConfig(
          relayType: RelayType.rtp2httpd,
          baseUrl: 'http://192.168.1.1:5140',
          catchupProtocol: CatchupProtocol.rtp2httpdTs2hls,
        ),
      );
      expect(
        proxiedTs2hls,
        'http://192.168.1.1:5140/http/10.200.1.10/TVOD/88888890/index.m3u8?playseek=20261222120000-20261222130000',
      );
    });

    test('injects TZ/UTC+8 User-Agent and Cookie token when enabled', () {
      final headers = adapter.buildPlaybackHeaders(
        relay: const RelayConfig(
          relayType: RelayType.rtp2httpd,
          injectR2hTimezoneUa: true,
          timezoneMode: CatchupTimezoneMode.utcPlus8,
          r2hToken: 'abc',
        ),
        subscriptionUserAgent: 'CustomPlayer/1.0',
      );
      expect(headers['User-Agent'], 'CustomPlayer/1.0 TZ/UTC+8');
      expect(headers['Cookie'], 'r2h-token=abc');
    });

    test('normalizes CCTV and BRTV channel names for EPG matching', () {
      expect(adapter.normalizeChannelNameForEpg('中央一台 综合高清'), 'CCTV1');
      expect(adapter.normalizeChannelNameForEpg('CCTV-5+ 体育赛事 HD'), 'CCTV5+');
      expect(adapter.normalizeChannelNameForEpg('CCTV5PLUS'), 'CCTV5+');
      expect(adapter.normalizeChannelNameForEpg('BRTV 北京卫视 4K'), '北京卫视');
      expect(adapter.normalizeChannelNameForEpg('BRTV 体育休闲 HD'), 'BTV体育休闲');
      expect(adapter.normalizeChannelNameForEpg('BTV冬奥纪实'), 'BTV纪实科教');
      expect(adapter.normalizeChannelNameForEpg('BRTV北京卫视 · 4K SDR'), '北京卫视');
      expect(adapter.normalizeChannelNameForEpg('BRTV北京卫视 · 1080P · 线路 1'), '北京卫视');
      expect(adapter.normalizeChannelNameForEpg('CCTV-3综艺 · 1080P'), 'CCTV3');
    });

    test('passes IPTV Manager URLs through unchanged without adding r2h-token or TZ UA', () {
      const relay = RelayConfig(
        relayType: RelayType.iptvManager,
        baseUrl: 'http://192.168.2.1:5000',
        r2hToken: 'should_not_attach',
        injectR2hTimezoneUa: true,
        forceRewriteProxyHost: true,
      );
      const url = 'http://192.168.2.1:5000/live/0123456789abcdef01234567.ts';
      expect(adapter.rewriteLiveUrl(url, relay), url);
      final headers = adapter.buildPlaybackHeaders(
        relay: relay,
        subscriptionUserAgent: 'LanTV/1.0',
      );
      expect(headers['User-Agent'], 'LanTV/1.0');
      expect(headers.containsKey('Cookie'), isFalse);

      final catchupCh = const Channel(
        subscriptionId: 1,
        channelNumber: 1,
        name: 'BRTV北京卫视',
        catchupMode: 'default',
        catchupSource: 'http://192.168.2.1:5000/catchup/fallback.m3u8?playseek=\${(b)yyyyMMddHHmmss}-\${(e)yyyyMMddHHmmss}',
        sources: [
          ChannelSource(
            url: url,
            qualityTag: '4K HDR',
            catchupSource: 'http://192.168.2.1:5000/catchup/0123456789abcdef01234567.m3u8?playseek=\${(b)yyyyMMddHHmmss}-\${(e)yyyyMMddHHmmss}',
          ),
        ],
      );
      expect(
        adapter.resolveCatchupUrl(
          channel: catchupCh,
          source: catchupCh.sources.first,
          startUtc: startUtc,
          endUtc: endUtc,
          relay: relay,
        ),
        'http://192.168.2.1:5000/catchup/0123456789abcdef01234567.m3u8?playseek=20261222120000-20261222130000',
      );
    });
  });
}
