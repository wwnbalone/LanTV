import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/relay_config.dart';
import '../platform/platform_bridge.dart';
import 'lan_probe_service.dart';
import 'source_input_helper.dart';

/// A reachable IPTV gateway discovered on the local network.
@immutable
class DiscoveredLanServer {
  const DiscoveredLanServer({
    required this.baseUrl,
    required this.relayType,
    required this.probeResult,
    required this.sourceLabel,
  });

  final String baseUrl;
  final RelayType relayType;
  final LanProbeResult probeResult;

  /// Where this candidate came from, e.g. `'网关探测'` or `'mDNS 发现'`.
  final String sourceLabel;

  String get suggestedName {
    if (probeResult.serverKind == 'iptv_manager_v2' ||
        probeResult.serverKind == 'iptv_manager_v1') {
      return probeResult.serverKindLabel;
    }
    final uri = Uri.tryParse(baseUrl);
    final host = uri?.host ?? baseUrl;
    return '${relayType.shortLabel} ($host)';
  }

  String get playlistUrl =>
      (probeResult.detectedPlaylistUrl?.trim().isNotEmpty ?? false)
          ? probeResult.detectedPlaylistUrl!.trim()
          : '$baseUrl/playlist.m3u';

  String get epgUrl => probeResult.detectedEpgUrl?.trim() ?? '';
}

/// Summary of a LAN discovery scan.
@immutable
class LanDiscoveryReport {
  const LanDiscoveryReport({
    required this.networkInfo,
    required this.servers,
    required this.scannedHostCount,
  });

  final LanNetworkInfo networkInfo;
  final List<DiscoveredLanServer> servers;
  final int scannedHostCount;
}

typedef LanNetworkInfoProvider = Future<LanNetworkInfo> Function();
typedef LanMdnsProvider = Future<List<DiscoveredMdnsService>> Function({
  int timeoutMs,
});

/// Discovers LAN IPTV servers (IPTV Manager / rtp2httpd / udpxy) using
/// zero-location-permission Android `LinkProperties` gateways, `NsdManager`
/// mDNS `_http._tcp.` services, and bounded parallel HTTP probes.
class LanDiscoveryService {
  LanDiscoveryService({
    LanProbeService? probeService,
    LanNetworkInfoProvider? networkInfoProvider,
    LanMdnsProvider? mdnsProvider,
  })  : _probeService = probeService ?? LanProbeService(),
        _networkInfoProvider =
            networkInfoProvider ?? PlatformBridge.getLanNetworkInfo,
        _mdnsProvider =
            mdnsProvider ?? PlatformBridge.discoverLanMdnsServices;

  final LanProbeService _probeService;
  final LanNetworkInfoProvider _networkInfoProvider;
  final LanMdnsProvider _mdnsProvider;

  /// Returns up to 6 private IPv4 candidate gateway/router hosts.
  Future<List<String>> collectCandidateHosts(LanNetworkInfo info) async {
    final ordered = <String>[];
    void addIfPrivate(String ip) {
      final clean = ip.trim();
      if (SourceInputHelper.isPrivateIpv4(clean) && !ordered.contains(clean)) {
        ordered.add(clean);
      }
    }

    for (final gw in info.gateways) {
      addIfPrivate(gw);
    }
    for (final dns in info.dnsServers) {
      addIfPrivate(dns);
    }
    for (final local in info.localIps) {
      final dot1 = _subnetDotOne(local);
      if (dot1 != null) addIfPrivate(dot1);
    }

    // Desktop fallback when Android ConnectivityManager isn't present.
    if (ordered.isEmpty && !kIsWeb && !Platform.isAndroid) {
      try {
        final interfaces = await NetworkInterface.list(
          type: InternetAddressType.IPv4,
          includeLinkLocal: false,
        );
        for (final iface in interfaces) {
          for (final addr in iface.addresses) {
            final dot1 = _subnetDotOne(addr.address);
            if (dot1 != null) addIfPrivate(dot1);
          }
        }
      } catch (_) {}
    }

    if (ordered.isEmpty) {
      ordered.addAll(const ['192.168.2.1', '192.168.1.1']);
    }
    return ordered.length > 6 ? ordered.sublist(0, 6) : ordered;
  }

  /// Runs a bounded parallel scan across detected gateways + mDNS HTTP services.
  Future<LanDiscoveryReport> discover({
    Duration perTargetTimeout = const Duration(milliseconds: 1400),
    int mdnsTimeoutMs = 1500,
  }) async {
    final netInfo = await _networkInfoProvider();
    final hostsFuture = collectCandidateHosts(netInfo);
    final mdnsFuture = _mdnsProvider(timeoutMs: mdnsTimeoutMs)
        .catchError((_) => const <DiscoveredMdnsService>[]);

    final hosts = await hostsFuture;

    // Kick off known-port probes immediately while mDNS finishes.
    final probeFutures = <Future<DiscoveredLanServer?>>[];
    final queuedUrls = <String>{};

    void enqueueProbe(String host, int port, RelayType type, String label) {
      final baseUrl = 'http://$host:$port';
      if (!queuedUrls.add(baseUrl)) return;
      probeFutures.add(
        _probeCandidate(
          baseUrl: baseUrl,
          relayType: type,
          sourceLabel: label,
          timeout: perTargetTimeout,
        ),
      );
    }

    for (final host in hosts) {
      enqueueProbe(host, 5000, RelayType.iptvManager, '网关探测');
      enqueueProbe(host, 5140, RelayType.rtp2httpd, '网关探测');
      enqueueProbe(host, 4022, RelayType.udpxy, '网关探测');
    }

    final mdnsServices = await mdnsFuture;
    final discoveredHosts = <String>{...hosts};
    for (final svc in mdnsServices) {
      final host = svc.host.trim();
      final port = svc.port;
      if (!SourceInputHelper.isPrivateIpv4(host) || port <= 0) continue;
      discoveredHosts.add(host);
      final inferredType = switch (port) {
        5000 => RelayType.iptvManager,
        5140 => RelayType.rtp2httpd,
        4022 => RelayType.udpxy,
        _ => svc.name.toLowerCase().contains('iptv')
            ? RelayType.iptvManager
            : svc.name.toLowerCase().contains('rtp')
                ? RelayType.rtp2httpd
                : RelayType.direct,
      };
      enqueueProbe(host, port, inferredType, 'mDNS 发现');
    }

    final results = await Future.wait(probeFutures);
    final byBaseUrl = <String, DiscoveredLanServer>{};
    for (final server in results) {
      if (server == null) continue;
      final existing = byBaseUrl[server.baseUrl];
      if (existing == null ||
          (!existing.probeResult.isReady && server.probeResult.isReady)) {
        byBaseUrl[server.baseUrl] = server;
      }
    }

    final servers = byBaseUrl.values.toList()
      ..sort((a, b) {
        if (a.probeResult.isReady != b.probeResult.isReady) {
          return a.probeResult.isReady ? -1 : 1;
        }
        return a.probeResult.latencyMs.compareTo(b.probeResult.latencyMs);
      });

    return LanDiscoveryReport(
      networkInfo: netInfo,
      servers: servers,
      scannedHostCount: discoveredHosts.length,
    );
  }

  Future<DiscoveredLanServer?> _probeCandidate({
    required String baseUrl,
    required RelayType relayType,
    required String sourceLabel,
    required Duration timeout,
  }) async {
    try {
      final res = await _probeService.probeRelay(
        RelayConfig(relayType: relayType, baseUrl: baseUrl),
        timeout: timeout,
      );
      if (!res.reachable) return null;
      final effectiveType = (res.serverKind == 'iptv_manager_v2' ||
              res.serverKind == 'iptv_manager_v1')
          ? RelayType.iptvManager
          : (res.serverKind == 'rtp2httpd'
              ? RelayType.rtp2httpd
              : (res.serverKind == 'udpxy' ? RelayType.udpxy : relayType));
      return DiscoveredLanServer(
        baseUrl: baseUrl,
        relayType: effectiveType,
        probeResult: res,
        sourceLabel: sourceLabel,
      );
    } catch (_) {
      return null;
    }
  }

  String? _subnetDotOne(String ip) {
    final parts = ip.trim().split('.');
    if (parts.length != 4) return null;
    final prefix = '${parts[0]}.${parts[1]}.${parts[2]}.1';
    return SourceInputHelper.isPrivateIpv4(prefix) ? prefix : null;
  }
}
