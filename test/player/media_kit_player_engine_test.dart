import 'package:flutter_test/flutter_test.dart';
import 'package:lan_iptv_player/core/models/playback_state.dart';
import 'package:lan_iptv_player/core/player/media_kit_player_engine.dart';
import 'package:lan_iptv_player/ui/widgets/player_osd_overlay.dart';

void main() {
  group('MediaKitPlayerEngine deinterlace compatibility helpers', () {
    test('parseDeinterlaceAutoSupport rejects flag-only option and accepts auto choice', () {
      expect(
        MediaKitPlayerEngine.parseDeinterlaceAutoSupport(
          optionType: 'Flag',
          optionChoices: '',
        ),
        isFalse,
      );
      expect(
        MediaKitPlayerEngine.parseDeinterlaceAutoSupport(
          optionType: 'flag',
          optionChoices: 'no,yes,auto',
        ),
        isFalse,
      );
      expect(
        MediaKitPlayerEngine.parseDeinterlaceAutoSupport(
          optionType: 'Choice',
          optionChoices: 'no,yes,auto',
        ),
        isTrue,
      );
      expect(
        MediaKitPlayerEngine.parseDeinterlaceAutoSupport(
          optionType: 'Choice',
          optionChoices: 'no,yes',
        ),
        isFalse,
      );
      expect(
        MediaKitPlayerEngine.parseDeinterlaceAutoSupport(
          optionType: '',
          optionChoices: '',
        ),
        isFalse,
      );
    });

    test('resolveDeinterlacePropertyValue maps every mode cleanly', () {
      expect(
        MediaKitPlayerEngine.resolveDeinterlacePropertyValue(
          mode: DeinterlaceMode.yes,
          supportsAuto: false,
          isInterlacedFrame: false,
        ),
        'yes',
      );
      expect(
        MediaKitPlayerEngine.resolveDeinterlacePropertyValue(
          mode: DeinterlaceMode.yes,
          supportsAuto: true,
        ),
        'yes',
      );
      expect(
        MediaKitPlayerEngine.resolveDeinterlacePropertyValue(
          mode: DeinterlaceMode.no,
          supportsAuto: false,
          isInterlacedFrame: true,
        ),
        'no',
      );
      expect(
        MediaKitPlayerEngine.resolveDeinterlacePropertyValue(
          mode: DeinterlaceMode.no,
          supportsAuto: true,
        ),
        'no',
      );
      expect(
        MediaKitPlayerEngine.resolveDeinterlacePropertyValue(
          mode: DeinterlaceMode.auto,
          supportsAuto: true,
          isInterlacedFrame: false,
        ),
        'auto',
      );
      expect(
        MediaKitPlayerEngine.resolveDeinterlacePropertyValue(
          mode: DeinterlaceMode.auto,
          supportsAuto: false,
          isInterlacedFrame: true,
        ),
        'yes',
      );
      expect(
        MediaKitPlayerEngine.resolveDeinterlacePropertyValue(
          mode: DeinterlaceMode.auto,
          supportsAuto: false,
          isInterlacedFrame: false,
        ),
        'no',
      );
      expect(
        MediaKitPlayerEngine.resolveDeinterlacePropertyValue(
          mode: DeinterlaceMode.auto,
          supportsAuto: false,
          isInterlacedFrame: null,
        ),
        'no',
      );
    });
  });

  group('MediaKitPlayerEngine log filtering helpers', () {
    test('isFatalPlayerLog ignores mpv option/property errors and accepts real stream errors', () {
      expect(
        MediaKitPlayerEngine.isFatalPlayerLog(
          prefix: 'cplayer',
          level: 'error',
          text: 'Invalid parameter for deinterlace flag: auto',
        ),
        isFalse,
      );
      expect(
        MediaKitPlayerEngine.isFatalPlayerLog(
          prefix: 'cplayer',
          level: 'error',
          text: 'Error parsing option deinterlace (option parameter could not be parsed)',
        ),
        isFalse,
      );
      expect(
        MediaKitPlayerEngine.isFatalPlayerLog(
          prefix: 'cplayer',
          level: 'error',
          text: 'Property not found: video-frame-info/interlaced',
        ),
        isFalse,
      );
      expect(
        MediaKitPlayerEngine.isFatalPlayerLog(
          prefix: 'cplayer',
          level: 'error',
          text: 'Failed to open http://192.168.2.1:5000/live/test.ts.',
        ),
        isTrue,
      );
      expect(
        MediaKitPlayerEngine.isFatalPlayerLog(
          prefix: 'ffmpeg',
          level: 'error',
          text: 'tcp: Connection to tcp://192.168.2.1:5000 failed: Connection refused',
        ),
        isTrue,
      );
      expect(
        MediaKitPlayerEngine.isFatalPlayerLog(
          prefix: 'ffmpeg',
          level: 'error',
          text: 'Network is unreachable',
        ),
        isTrue,
      );
      expect(
        MediaKitPlayerEngine.isFatalPlayerLog(
          prefix: 'stream',
          level: 'fatal',
          text: 'Failed to open stream',
        ),
        isTrue,
      );
      expect(
        MediaKitPlayerEngine.isFatalPlayerLog(
          prefix: 'cplayer',
          level: 'warn',
          text: 'Failed to open http://192.168.2.1:5000/live/test.ts.',
        ),
        isFalse,
      );
    });

    test('isMatchingOpenError matches connection errors and active url', () {
      const url = 'http://192.168.2.1:5000/live/a2e1b1dbf4ba9b713906532e.ts';
      expect(
        MediaKitPlayerEngine.isMatchingOpenError(
          'tcp: Connection to tcp://192.168.2.1:5000 failed: Connection refused',
          activeUrl: url,
        ),
        isTrue,
      );
      expect(
        MediaKitPlayerEngine.isMatchingOpenError(
          'Connection timed out',
          activeUrl: url,
        ),
        isTrue,
      );
      expect(
        MediaKitPlayerEngine.isMatchingOpenError(
          'Failed to open stream',
          activeUrl: url,
        ),
        isTrue,
      );
      expect(
        MediaKitPlayerEngine.isMatchingOpenError(
          'Some error mentioning $url',
          activeUrl: url,
        ),
        isTrue,
      );
      expect(
        MediaKitPlayerEngine.isMatchingOpenError(
          'Unrelated internal message',
          activeUrl: url,
        ),
        isFalse,
      );
    });
  });

  group('friendlyPlaybackError', () {
    test('translates refused, unreachable, and failed-to-open errors', () {
      expect(
        friendlyPlaybackError(
          'tcp: Connection to tcp://192.168.2.1:5000 failed: Connection refused',
        ),
        '连接被拒绝，请确认 IPTV Manager / rtp2httpd 服务正在运行',
      );
      expect(
        friendlyPlaybackError('Network is unreachable'),
        '无法连接到播放服务器，请检查局域网连接与网关地址',
      );
      expect(
        friendlyPlaybackError('Failed to open http://192.168.2.1:5000/live/1.ts'),
        '无法打开直播流，请检查转发服务端口或尝试切换线路',
      );
    });
  });
}
