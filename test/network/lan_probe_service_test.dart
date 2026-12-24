import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lan_iptv_player/core/models/relay_config.dart';
import 'package:lan_iptv_player/core/network/lan_probe_service.dart';

void main() {
  group('LanProbeService', () {
    test('detects iptv-manager v2 ready response and catalog URL', () async {
      final client = MockClient((req) async {
        expect(req.url.toString(), 'http://192.168.2.1:5000/health');
        expect(req.headers.containsKey('Cookie'), isFalse);
        return http.Response(
          jsonEncode({
            'ready': true,
            'service': 'iptv-manager',
            'version': 2,
            'mode': 'lan-only',
            'channels': 147,
            'stations': 122,
            'activeClients': 1,
            'maxClients': 6,
            'playlists': {
              'm3u': '/playlist.m3u',
              'txt': '/playlist.txt',
              'catalog': '/catalog.json',
            },
            'capabilities': {'epg': false, 'catchup': false, 'multiQuality': true},
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final svc = LanProbeService(httpClient: client);
      final res = await svc.probeRelay(
        const RelayConfig(
          relayType: RelayType.iptvManager,
          baseUrl: 'http://192.168.2.1:5000',
        ),
      );
      expect(res.reachable, isTrue);
      expect(res.isReady, isTrue);
      expect(res.serverKind, 'iptv_manager_v2');
      expect(res.channelCount, 147);
      expect(res.stationCount, 122);
      expect(res.detectedPlaylistUrl, 'http://192.168.2.1:5000/playlist.m3u');
      expect(res.detectedCatalogUrl, 'http://192.168.2.1:5000/catalog.json');
      expect(res.detectedEpgUrl, '');
    });

    test('detects iptv-manager v2 not-ready 503 response', () async {
      final client = MockClient((req) async {
        return http.Response(
          jsonEncode({
            'ready': false,
            'service': 'iptv-manager',
            'version': 2,
            'channels': 0,
            'stations': 0,
          }),
          503,
          headers: {'content-type': 'application/json'},
        );
      });

      final svc = LanProbeService(httpClient: client);
      final res = await svc.probeRelay(
        const RelayConfig(
          relayType: RelayType.iptvManager,
          baseUrl: 'http://192.168.2.1:5000',
        ),
      );
      expect(res.reachable, isTrue);
      expect(res.isReady, isFalse);
      expect(res.serverKind, 'iptv_manager_v2');
    });

    test('detects iptv-manager v1 aggregator with EPG and fast mode', () async {
      final client = MockClient((req) async {
        return http.Response(
          jsonEncode({
            'ok': true,
            'service': 'iptv-manager',
            'version': 1,
            'mode': 'aggregator',
            'epg': {'enabled': true},
            'playlist': {'ready': true, 'channels': 200, 'lines': 450},
            'capabilities': {'catalog': true},
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final svc = LanProbeService(httpClient: client);
      final res = await svc.probeRelay(
        const RelayConfig(
          relayType: RelayType.iptvManager,
          baseUrl: 'http://192.168.2.1:5000',
        ),
      );
      expect(res.reachable, isTrue);
      expect(res.serverKind, 'iptv_manager_v1');
      expect(res.detectedPlaylistUrl, 'http://192.168.2.1:5000/playlist.m3u?fast=1');
      expect(res.detectedCatalogUrl, 'http://192.168.2.1:5000/catalog.json?fast=1');
      expect(res.detectedEpgUrl, 'http://192.168.2.1:5000/epg.xml');
    });

    test('fetchCatalogJson returns null on 404 for seamless M3U fallback', () async {
      final client = MockClient((req) async => http.Response('not found', 404));
      final svc = LanProbeService(httpClient: client);
      final res = await svc.fetchCatalogJson('http://192.168.2.1:5000/catalog.json');
      expect(res, isNull);
    });
  });
}
