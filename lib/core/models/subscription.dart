import 'relay_config.dart';

/// Represents a configured IPTV subscription / playlist source.
class Subscription {
  const Subscription({
    this.id,
    required this.name,
    required this.url,
    this.epgUrl = '',
    this.regionId = 'beijing_unicom',
    this.relayConfig = const RelayConfig(),
    this.userAgent = '',
    this.isActive = false,
    this.isDemo = false,
    this.lastSyncedAt,
    this.channelCount = 0,
  });

  final int? id;
  final String name;
  final String url;
  final String epgUrl;
  final String regionId;
  final RelayConfig relayConfig;
  final String userAgent;
  final bool isActive;
  final bool isDemo;
  final DateTime? lastSyncedAt;
  final int channelCount;

  Subscription copyWith({
    int? id,
    String? name,
    String? url,
    String? epgUrl,
    String? regionId,
    RelayConfig? relayConfig,
    String? userAgent,
    bool? isActive,
    bool? isDemo,
    DateTime? lastSyncedAt,
    int? channelCount,
  }) {
    return Subscription(
      id: id ?? this.id,
      name: name ?? this.name,
      url: url ?? this.url,
      epgUrl: epgUrl ?? this.epgUrl,
      regionId: regionId ?? this.regionId,
      relayConfig: relayConfig ?? this.relayConfig,
      userAgent: userAgent ?? this.userAgent,
      isActive: isActive ?? this.isActive,
      isDemo: isDemo ?? this.isDemo,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      channelCount: channelCount ?? this.channelCount,
    );
  }

  Map<String, dynamic> toDbMap() => {
        if (id != null) 'id': id,
        'name': name,
        'url': url,
        'epg_url': epgUrl,
        'region_id': regionId,
        'relay_config_json': relayConfig.toJson(),
        'user_agent': userAgent,
        'is_active': isActive ? 1 : 0,
        'is_demo': isDemo ? 1 : 0,
        'last_synced_at': lastSyncedAt?.millisecondsSinceEpoch,
        'channel_count': channelCount,
      };

  factory Subscription.fromDbMap(Map<String, dynamic> map) {
    final relayJson = (map['relay_config_json'] as String?) ?? '{}';
    final syncedMs = map['last_synced_at'] as int?;
    return Subscription(
      id: map['id'] as int?,
      name: (map['name'] as String?) ?? '未命名订阅',
      url: (map['url'] as String?) ?? '',
      epgUrl: (map['epg_url'] as String?) ?? '',
      regionId: (map['region_id'] as String?) ?? 'beijing_unicom',
      relayConfig: RelayConfig.fromJson(relayJson),
      userAgent: (map['user_agent'] as String?) ?? '',
      isActive: (map['is_active'] as int?) == 1,
      isDemo: (map['is_demo'] as int?) == 1,
      lastSyncedAt: syncedMs != null
          ? DateTime.fromMillisecondsSinceEpoch(syncedMs, isUtc: true)
          : null,
      channelCount: (map['channel_count'] as int?) ?? 0,
    );
  }

  Map<String, dynamic> toBackupMap() => {
        'name': name,
        'url': url,
        'epgUrl': epgUrl,
        'regionId': regionId,
        'relayConfig': relayConfig.toMap(),
        'userAgent': userAgent,
        'isActive': isActive,
        'isDemo': isDemo,
      };

  factory Subscription.fromBackupMap(Map<String, dynamic> map) {
    final rawRelay = map['relayConfig'];
    return Subscription(
      name: (map['name'] as String?) ?? '导入订阅',
      url: (map['url'] as String?) ?? '',
      epgUrl: (map['epgUrl'] as String?) ?? '',
      regionId: (map['regionId'] as String?) ?? 'beijing_unicom',
      relayConfig: rawRelay is Map<String, dynamic>
          ? RelayConfig.fromMap(rawRelay)
          : const RelayConfig(),
      userAgent: (map['userAgent'] as String?) ?? '',
      isActive: (map['isActive'] as bool?) ?? false,
      isDemo: (map['isDemo'] as bool?) ?? false,
    );
  }
}
