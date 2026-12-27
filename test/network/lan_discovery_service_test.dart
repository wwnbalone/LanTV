import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lan_iptv_player/core/models/relay_config.dart';
import 'package:lan_iptv_player/core/network/lan_discovery_service.dart';
import 'package:lan_iptv_player/core/network/lan_probe_service.dart';
import 'package:lan_iptv_player/core/platform/platform_bridge.dart';

void main() {
  test(
      'LanDiscoveryService discovers gateways and mDNS targets, deduplicates, and sorts by readiness and latency',
      () async {
    final mockClient = MockClient((req) async {
      final url = req.url.toString();
      if (url == 'http://192.168.2.1:5000/health') {
        return http.Response(
          jsonEncode({
            'ready': true,
            'service': 'iptv-manager',
            'version': 2,
            'channels': 140,
            'stations': 110,
            'playlists': {'m3u': '/playlist.m3u', 'catalog': '/catalog.json'},
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (url == 'http://192.168.2.10:8080/health') {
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
      }
      if (url == 'http://192.168.2.1:5140/status') {
        return http.Response('#EXTM3U\n', 200);
      }
      return http.Response('not found', 404);
    });

    final service = LanDiscoveryService(
      probeService: LanProbeService(httpClient: mockClient),
      networkInfoProvider: () async => const LanNetworkInfo(
        gateways: ['192.168.2.1'],
        localIps: ['192.168.2.50'],
        dnsServers: ['192.168.2.1'],
        isWifi: true,
      ),
      mdnsProvider: ({int timeoutMs = 1600}) async => const [
        DiscoveredMdnsService(
          name: 'LanTV-IPTV',
          host: '192.168.2.1',
          port: 5000,
        ),
        DiscoveredMdnsService(
          name: 'IPTV-NAS',
          host: '192.168.2.10',
          port: 8080,
        ),
      ],
    );

    final report = await service.discover();
    expect(report.servers.length, 3);
    // Deduplicated 192.168.2.1:5000 appears only once.
    expect(
      report.servers.where((s) => s.baseUrl == 'http://192.168.2.1:5000').length,
      1,
    );
    // Not-ready server sorts last.
    expect(report.servers.last.baseUrl, 'http://192.168.2.10:8080');
    expect(report.servers.last.probeResult.isReady, isFalse);

    final v2 = report.servers.firstWhere(
      (s) => s.baseUrl == 'http://192.168.2.1:5000',
    );
    expect(v2.relayType, RelayType.iptvManager);
    expect(v2.playlistUrl, 'http://192.168.2.1:5000/playlist.m3u');
  });
}
