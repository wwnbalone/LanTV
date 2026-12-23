import 'package:flutter_test/flutter_test.dart';
import 'package:lan_iptv_player/core/models/relay_config.dart';
import 'package:lan_iptv_player/core/parsers/catchup_template_resolver.dart';

void main() {
  final startUtc = DateTime.utc(2026, 12, 22, 4, 0, 0); // 12:00:00 BJT
  final endUtc = DateTime.utc(2026, 12, 22, 5, 30, 0); // 13:30:00 BJT

  group('CatchupTemplateResolver', () {
    test('resolves \${(b)...} and \${(e)...} in UTC+8', () {
      final url = CatchupTemplateResolver.resolve(
        liveUrl: 'http://192.168.1.1:5140/rtp/239.3.1.1:8000',
        catchupMode: 'default',
        catchupSource:
            r'http://192.168.1.1:5140/rtsp/10.0.0.1/TVOD/1.smil?playseek=${(b)yyyyMMddHHmmss}-${(e)yyyyMMddHHmmss}',
        startUtc: startUtc,
        endUtc: endUtc,
        timezoneMode: CatchupTimezoneMode.utcPlus8,
      );
      expect(
        url,
        'http://192.168.1.1:5140/rtsp/10.0.0.1/TVOD/1.smil?playseek=20261222120000-20261222133000',
      );
    });

    test('honors explicit |UTC suffix even when default timezone is UTC+8', () {
      final url = CatchupTemplateResolver.resolve(
        liveUrl: 'http://host/live.m3u8',
        catchupMode: 'append',
        catchupSource:
            r'?start=${(b)yyyyMMdd|UTC}T${(b)HHmmss|UTC}&end=${(e)yyyyMMdd|UTC}T${(e)HHmmss|UTC}',
        startUtc: startUtc,
        endUtc: endUtc,
        timezoneMode: CatchupTimezoneMode.utcPlus8,
      );
      expect(
        url,
        'http://host/live.m3u8?start=20261222T040000&end=20261222T053000',
      );
    });

    test('resolves {utc:YmdHMS} and {utcend:YmdHMS} with timezone toggle and offset', () {
      final urlUtc = CatchupTemplateResolver.resolve(
        liveUrl: 'http://host/live',
        catchupMode: 'default',
        catchupSource:
            'http://192.168.1.1:5140/rtsp/a/b?playseek={utc:YmdHMS}-{utcend:YmdHMS}&dur={duration}',
        startUtc: startUtc,
        endUtc: endUtc,
        timezoneMode: CatchupTimezoneMode.utc,
        seekOffsetSeconds: 3600,
      );
      expect(
        urlUtc,
        'http://192.168.1.1:5140/rtsp/a/b?playseek=20261222050000-20261222063000&dur=5400',
      );
    });

    test('appends playseek automatically when template has no placeholders', () {
      final url = CatchupTemplateResolver.resolve(
        liveUrl: 'http://192.168.1.1:5140/rtp/239.3.1.1:8000',
        catchupMode: 'default',
        catchupSource: 'http://192.168.1.1:5140/rtsp/10.0.0.1/TVOD/1.smil?auth=abc',
        startUtc: startUtc,
        endUtc: endUtc,
        timezoneMode: CatchupTimezoneMode.utcPlus8,
      );
      expect(
        url,
        'http://192.168.1.1:5140/rtsp/10.0.0.1/TVOD/1.smil?auth=abc&playseek=20261222120000-20261222133000',
      );
    });
  });
}
