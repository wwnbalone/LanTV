import 'package:flutter_test/flutter_test.dart';
import 'package:lan_iptv_player/core/models/relay_config.dart';
import 'package:lan_iptv_player/core/network/source_input_helper.dart';

void main() {
  group('SourceInputHelper', () {
    test('extracts IPTV Manager URL from noisy chat message', () {
      final parsed = SourceInputHelper.parseRawInput(
        '家庭源：http://192.168.2.1:5000/playlist.m3u，你试试看！',
      );
      expect(parsed, isNotNull);
      expect(parsed!.relayType, RelayType.iptvManager);
      expect(parsed.baseUrl, 'http://192.168.2.1:5000');
      expect(parsed.playlistUrl, 'http://192.168.2.1:5000/playlist.m3u');
      expect(parsed.isLocalFile, isFalse);
    });

    test('infers rtp2httpd and udpxy from bare ip:port', () {
      final r2h = SourceInputHelper.parseRawInput('192.168.1.1:5140');
      expect(r2h, isNotNull);
      expect(r2h!.relayType, RelayType.rtp2httpd);
      expect(r2h.baseUrl, 'http://192.168.1.1:5140');
      expect(r2h.playlistUrl, 'http://192.168.1.1:5140/playlist.m3u');

      final udpxy = SourceInputHelper.parseRawInput('10.0.0.1:4022');
      expect(udpxy, isNotNull);
      expect(udpxy!.relayType, RelayType.udpxy);
      expect(udpxy.baseUrl, 'http://10.0.0.1:4022');
    });

    test('handles catalog.json and generic HTTPS M3U URLs', () {
      final catalog = SourceInputHelper.parseRawInput(
        'http://192.168.10.2:8080/catalog.json',
      );
      expect(catalog, isNotNull);
      expect(catalog!.relayType, RelayType.iptvManager);
      expect(catalog.baseUrl, 'http://192.168.10.2:8080');

      final direct = SourceInputHelper.parseRawInput(
        'https://example.com/iptv/channels.m3u8',
      );
      expect(direct, isNotNull);
      expect(direct!.relayType, RelayType.direct);
      expect(direct.playlistUrl, 'https://example.com/iptv/channels.m3u8');
    });

    test('handles local SAF file paths cleanly', () {
      final local = SourceInputHelper.parseRawInput(
        '/data/user/0/com.lantv/files/playlists/imported_1_home.m3u',
        fileName: 'home_iptv.m3u',
      );
      expect(local, isNotNull);
      expect(local!.isLocalFile, isTrue);
      expect(local.relayType, RelayType.direct);
      expect(local.suggestedName, 'home_iptv');
      expect(
        local.playlistUrl,
        '/data/user/0/com.lantv/files/playlists/imported_1_home.m3u',
      );
    });

    test('builds gateway and playlist quick chips from detected gateway', () {
      final gwChips = SourceInputHelper.buildGatewayQuickChips(
        const ['192.168.31.1'],
        RelayType.iptvManager,
      );
      expect(gwChips.first, 'http://192.168.31.1:5000');
      expect(gwChips, contains(':5140'));

      final plChips = SourceInputHelper.buildPlaylistQuickChips(
        '192.168.31.1:5000',
        RelayType.iptvManager,
      );
      expect(plChips, contains('http://192.168.31.1:5000/catalog.json'));
      expect(plChips, contains('http://192.168.31.1:5000/playlist.m3u?fast=1'));
    });

    test('normalizes bare gateway input and detects private IPv4 ranges', () {
      expect(
        SourceInputHelper.normalizeGatewayInput(' 192.168.2.1:5000/ '),
        'http://192.168.2.1:5000',
      );
      expect(SourceInputHelper.isPrivateIpv4('192.168.2.1'), isTrue);
      expect(SourceInputHelper.isPrivateIpv4('10.0.0.1'), isTrue);
      expect(SourceInputHelper.isPrivateIpv4('172.16.5.1'), isTrue);
      expect(SourceInputHelper.isPrivateIpv4('8.8.8.8'), isFalse);
    });
  });
}
