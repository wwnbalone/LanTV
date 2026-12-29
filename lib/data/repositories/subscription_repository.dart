import 'package:flutter/foundation.dart';

import '../../core/epg/epg_sync_service.dart';
import '../../core/epg/streaming_xmltv_parser.dart';
import '../../core/fixtures/beijing_unicom_demo_data.dart';
import '../../core/models/channel.dart';
import '../../core/models/epg_program.dart';
import '../../core/models/relay_config.dart';
import '../../core/models/subscription.dart';
import '../../core/network/lan_probe_service.dart';
import '../../core/parsers/iptv_manager_catalog_parser.dart';
import '../../core/parsers/m3u_parser.dart';
import '../../core/regions/region_registry.dart';
import '../db/app_database.dart';

ParsedPlaylist _parsePlaylistIsolate((String raw, bool mergeQualityVariants) args) =>
    M3uParser.parse(args.$1, mergeQualityVariants: args.$2);

/// Coordinates playlist syncing, background isolate parsing, EPG sync, and favorites.
class SubscriptionRepository {
  SubscriptionRepository({
    required this.db,
    LanProbeService? probeService,
    EpgSyncService? epgSyncService,
  })  : probeService = probeService ?? LanProbeService(),
        epgSyncService = epgSyncService ?? EpgSyncService(db: db);

  final AppDatabase db;
  final LanProbeService probeService;
  final EpgSyncService epgSyncService;

  Future<List<Subscription>> getAll() => db.getSubscriptions();

  Future<Subscription?> getActive() => db.getActiveSubscription();

  Future<int> save(Subscription subscription) async {
    if (subscription.id == null) {
      return db.insertSubscription(subscription);
    }
    await db.updateSubscription(subscription);
    return subscription.id!;
  }

  Future<void> setActive(int subscriptionId) =>
      db.setActiveSubscription(subscriptionId);

  Future<void> delete(int subscriptionId) =>
      db.deleteSubscription(subscriptionId);

  /// Syncs a subscription's playlist (in a background isolate or via `/catalog.json`)
  /// and optionally its EPG (non-fatal if EPG fails).
  Future<Subscription> syncSubscription(
    Subscription subscription, {
    bool syncEpg = true,
    int epgRetentionDays = 8,
    bool mergeQualityVariants = true,
    bool allowBuiltinEpgFallback = true,
    List<String>? builtinEpgFallbackUrls,
    void Function(String warning)? onEpgWarning,
  }) async {
    if (subscription.isDemo || subscription.url.startsWith('demo://')) {
      return _syncDemoSubscription(
        subscription,
        syncEpg: syncEpg,
        epgRetentionDays: epgRetentionDays,
      );
    }

    ParsedPlaylist? parsed;
    final subId = subscription.id ?? await db.insertSubscription(subscription);
    final urlTrimmed = subscription.url.trim();
    final catalogCandidate = _deriveCatalogUrl(subscription, urlTrimmed);

    if (catalogCandidate != null) {
      final catalogJson = await probeService.fetchCatalogJson(
        catalogCandidate,
        userAgent: subscription.userAgent,
      );
      if (catalogJson != null) {
        parsed = IptvManagerCatalogParser.parse(
          catalogJson,
          subscriptionId: subId,
          mergeQualityVariants: mergeQualityVariants,
        );
      }
    }

    final ParsedPlaylist resolved;
    if (parsed != null) {
      resolved = parsed;
    } else {
      final rawContent = await probeService.fetchPlaylistContent(
        urlTrimmed,
        userAgent: subscription.userAgent,
      );
      resolved = await compute(
        _parsePlaylistIsolate,
        (rawContent, mergeQualityVariants),
      );
    }

    final effectiveEpgUrl = subscription.epgUrl.trim().isNotEmpty
        ? subscription.epgUrl.trim()
        : resolved.epgUrl.trim();
    final effectiveUa = subscription.userAgent.trim().isNotEmpty
        ? subscription.userAgent.trim()
        : resolved.userAgent.trim();

    await db.replaceChannels(
      subscriptionId: subId,
      channels: resolved.channels,
      detectedEpgUrl: effectiveEpgUrl,
      detectedUserAgent: effectiveUa,
    );

    if (syncEpg) {
      final candidateUrls = <String>[
        if (effectiveEpgUrl.isNotEmpty) effectiveEpgUrl,
        if (effectiveEpgUrl.isEmpty && allowBuiltinEpgFallback)
          ...(builtinEpgFallbackUrls ?? EpgSyncService.defaultPublicEpgUrls),
      ];
      if (candidateUrls.isNotEmpty) {
        final adapter = RegionRegistry.byId(subscription.regionId);
        try {
          await epgSyncService.syncWithFallbacks(
            subscriptionId: subId,
            candidateUrls: candidateUrls,
            adapter: adapter,
            userAgent: effectiveUa,
            retentionDays: epgRetentionDays,
          );
        } catch (e) {
          onEpgWarning?.call('频道已同步，但节目单加载失败：$e');
        }
      }
    }

    final updated = (await db.getSubscriptions())
        .firstWhere((s) => s.id == subId, orElse: () => subscription);
    return updated;
  }

  String? _deriveCatalogUrl(Subscription subscription, String rawUrl) {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return null;
    }
    if (uri.path.endsWith('/catalog.json')) {
      return rawUrl;
    }
    if (subscription.relayConfig.relayType != RelayType.iptvManager) {
      return null;
    }
    final isKnownPlaylist =
        uri.path.endsWith('/playlist.m3u') || uri.path.endsWith('/playlist.txt');
    if (!isKnownPlaylist) return null;
    final catalogUri = uri.replace(
      path: uri.path.replaceFirst(RegExp(r'/playlist\.(m3u|txt)$'), '/catalog.json'),
    );
    return catalogUri.toString();
  }

  /// Creates (or refreshes) the offline Beijing Unicom demo subscription.
  Future<Subscription> loadBeijingUnicomDemo() async {
    final existing = (await db.getSubscriptions())
        .where((s) => s.isDemo)
        .toList();
    final sub = existing.isNotEmpty
        ? existing.first.copyWith(isActive: true)
        : const Subscription(
            name: '北京联通演示源（离线体验）',
            url: 'demo://beijing-unicom.m3u',
            epgUrl: 'demo://beijing-unicom-epg.xml',
            regionId: 'beijing_unicom',
            relayConfig: RelayConfig(
              relayType: RelayType.rtp2httpd,
              baseUrl: 'http://192.168.1.1:5140',
              timezoneMode: CatchupTimezoneMode.utcPlus8,
              forceRewriteProxyHost: true,
            ),
            isActive: true,
            isDemo: true,
          );
    final subId = sub.id ?? await db.insertSubscription(sub);
    await db.setActiveSubscription(subId);
    return _syncDemoSubscription(
      sub.copyWith(id: subId),
      syncEpg: true,
      epgRetentionDays: 8,
    );
  }

  Future<Subscription> _syncDemoSubscription(
    Subscription subscription, {
    required bool syncEpg,
    required int epgRetentionDays,
  }) async {
    final subId = subscription.id ?? await db.insertSubscription(subscription);
    final parsed = M3uParser.parse(
      BeijingUnicomDemoData.sampleM3u,
      subscriptionId: subId,
    );
    await db.replaceChannels(
      subscriptionId: subId,
      channels: parsed.channels,
      detectedEpgUrl: 'demo://beijing-unicom-epg.xml',
    );
    if (syncEpg) {
      await epgSyncService.syncFromXmlString(
        subscriptionId: subId,
        xmlContent: BeijingUnicomDemoData.generateSampleXmltv(),
        adapter: RegionRegistry.byId(subscription.regionId),
        retentionDays: epgRetentionDays,
      );
    }
    return (await db.getSubscriptions())
        .firstWhere((s) => s.id == subId, orElse: () => subscription);
  }

  Future<List<Channel>> getChannels(
    int subscriptionId, {
    String? groupTitle,
    bool favoritesOnly = false,
    String? query,
  }) =>
      db.getChannels(
        subscriptionId,
        groupTitle: groupTitle,
        favoritesOnly: favoritesOnly,
        query: query,
      );

  Future<List<String>> getGroups(int subscriptionId) =>
      db.getGroups(subscriptionId);

  /// Refreshes only EPG data for [subscription] without replacing channels.
  Future<XmltvParseSummary> syncEpgOnly(
    Subscription subscription, {
    int epgRetentionDays = 8,
    bool allowBuiltinEpgFallback = true,
    List<String>? builtinEpgFallbackUrls,
  }) async {
    final subId = subscription.id;
    if (subId == null) {
      return const XmltvParseSummary(
        channelCount: 0,
        programCount: 0,
        skippedOutOfWindowCount: 0,
      );
    }
    final adapter = RegionRegistry.byId(subscription.regionId);
    if (subscription.isDemo || subscription.url.startsWith('demo://')) {
      return epgSyncService.syncFromXmlString(
        subscriptionId: subId,
        xmlContent: BeijingUnicomDemoData.generateSampleXmltv(),
        adapter: adapter,
        retentionDays: epgRetentionDays,
      );
    }
    final explicitUrl = subscription.epgUrl.trim();
    final candidateUrls = <String>[
      if (explicitUrl.isNotEmpty) explicitUrl,
      if (explicitUrl.isEmpty && allowBuiltinEpgFallback)
        ...(builtinEpgFallbackUrls ?? EpgSyncService.defaultPublicEpgUrls),
    ];
    if (candidateUrls.isEmpty) {
      return const XmltvParseSummary(
        channelCount: 0,
        programCount: 0,
        skippedOutOfWindowCount: 0,
      );
    }
    return epgSyncService.syncWithFallbacks(
      subscriptionId: subId,
      candidateUrls: candidateUrls,
      adapter: adapter,
      userAgent: subscription.userAgent.trim(),
      retentionDays: epgRetentionDays,
    );
  }

  Future<void> toggleFavorite(Channel channel) async {
    if (channel.id == null) return;
    await db.setChannelFavorite(channel.id!, !channel.isFavorite);
  }

  Future<void> setChannelFavorite(int channelId, bool isFavorite) =>
      db.setChannelFavorite(channelId, isFavorite);

  Future<void> setPreferredSource(int channelId, int sourceIndex) =>
      db.setPreferredSourceIndex(channelId, sourceIndex);

  Future<Map<int, String>> getMatchedEpgIds(int subscriptionId) =>
      db.getMatchedEpgIds(subscriptionId);

  Future<Map<String, String>> getEpgChannelIcons(int subscriptionId) =>
      db.getEpgChannelIcons(subscriptionId);

  Future<Map<String, EpgProgram>> getCurrentPrograms(
    int subscriptionId,
    Iterable<String> epgChannelIds, {
    DateTime? nowUtc,
  }) =>
      db.getCurrentPrograms(
        subscriptionId: subscriptionId,
        epgChannelIds: epgChannelIds,
        nowUtc: nowUtc,
      );

  Future<List<EpgProgram>> getProgramsForDay({
    required int subscriptionId,
    required String epgChannelId,
    required DateTime localDay,
  }) {
    final startLocal = DateTime(localDay.year, localDay.month, localDay.day);
    final endLocal = startLocal.add(const Duration(days: 1));
    return db.getProgramsForRange(
      subscriptionId: subscriptionId,
      epgChannelId: epgChannelId,
      rangeStartUtc: startLocal.toUtc(),
      rangeEndUtc: endLocal.toUtc(),
    );
  }

  Future<void> recordWatch(int subscriptionId, int channelId) =>
      db.recordWatchHistory(subscriptionId, channelId);

  Future<int?> getLastWatchedChannelId(int subscriptionId) =>
      db.getLastWatchedChannelId(subscriptionId);

  Future<List<int>> getRecentChannelIds(int subscriptionId, {int limit = 12}) =>
      db.getRecentChannelIds(subscriptionId, limit: limit);

  Future<void> clearEpg(int subscriptionId) =>
      db.clearEpgForSubscription(subscriptionId);

  Future<int> getEpgCount(int subscriptionId) =>
      db.getEpgProgramCount(subscriptionId);
}
