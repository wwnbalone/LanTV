import 'dart:convert';

/// A single playable stream route/line of a channel (e.g. 超高清 / 高清 / 标清 / 单播).
class ChannelSource {
  const ChannelSource({
    required this.url,
    this.label = '默认线路',
    this.headers = const {},
  });

  final String url;
  final String label;
  final Map<String, String> headers;

  Map<String, dynamic> toMap() => {
        'url': url,
        'label': label,
        if (headers.isNotEmpty) 'headers': headers,
      };

  factory ChannelSource.fromMap(Map<String, dynamic> map) {
    final rawHeaders = map['headers'];
    final parsedHeaders = <String, String>{};
    if (rawHeaders is Map) {
      for (final entry in rawHeaders.entries) {
        parsedHeaders[entry.key.toString()] = entry.value.toString();
      }
    }
    return ChannelSource(
      url: (map['url'] as String?) ?? '',
      label: (map['label'] as String?) ?? '默认线路',
      headers: parsedHeaders,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ChannelSource && other.url == url && other.label == label;
  }

  @override
  int get hashCode => Object.hash(url, label);
}

/// IPTV channel entry parsed from M3U/TXT and persisted in SQLite.
class Channel {
  const Channel({
    this.id,
    required this.subscriptionId,
    required this.channelNumber,
    required this.name,
    this.groupTitle = '默认分组',
    this.tvgId = '',
    this.tvgName = '',
    this.logoUrl = '',
    this.sources = const [],
    this.catchupMode = '',
    this.catchupSource = '',
    this.catchupDays = 7,
    this.isFavorite = false,
    this.sortOrder = 0,
    this.preferredSourceIndex = 0,
  });

  final int? id;
  final int subscriptionId;
  final int channelNumber;
  final String name;
  final String groupTitle;
  final String tvgId;
  final String tvgName;
  final String logoUrl;
  final List<ChannelSource> sources;
  final String catchupMode;
  final String catchupSource;
  final int catchupDays;
  final bool isFavorite;
  final int sortOrder;
  final int preferredSourceIndex;

  /// Stable key used to preserve favorites across playlist re-syncs.
  String get stableKey =>
      tvgId.isNotEmpty ? 'id:$tvgId|$name' : 'name:$groupTitle|$name';

  bool get supportsCatchup =>
      catchupSource.trim().isNotEmpty || catchupMode.trim().isNotEmpty;

  ChannelSource? get primarySource {
    if (sources.isEmpty) return null;
    final idx = preferredSourceIndex.clamp(0, sources.length - 1);
    return sources[idx];
  }

  Channel copyWith({
    int? id,
    int? subscriptionId,
    int? channelNumber,
    String? name,
    String? groupTitle,
    String? tvgId,
    String? tvgName,
    String? logoUrl,
    List<ChannelSource>? sources,
    String? catchupMode,
    String? catchupSource,
    int? catchupDays,
    bool? isFavorite,
    int? sortOrder,
    int? preferredSourceIndex,
  }) {
    return Channel(
      id: id ?? this.id,
      subscriptionId: subscriptionId ?? this.subscriptionId,
      channelNumber: channelNumber ?? this.channelNumber,
      name: name ?? this.name,
      groupTitle: groupTitle ?? this.groupTitle,
      tvgId: tvgId ?? this.tvgId,
      tvgName: tvgName ?? this.tvgName,
      logoUrl: logoUrl ?? this.logoUrl,
      sources: sources ?? this.sources,
      catchupMode: catchupMode ?? this.catchupMode,
      catchupSource: catchupSource ?? this.catchupSource,
      catchupDays: catchupDays ?? this.catchupDays,
      isFavorite: isFavorite ?? this.isFavorite,
      sortOrder: sortOrder ?? this.sortOrder,
      preferredSourceIndex: preferredSourceIndex ?? this.preferredSourceIndex,
    );
  }

  Map<String, dynamic> toDbMap() => {
        if (id != null) 'id': id,
        'subscription_id': subscriptionId,
        'channel_number': channelNumber,
        'name': name,
        'group_title': groupTitle,
        'tvg_id': tvgId,
        'tvg_name': tvgName,
        'logo_url': logoUrl,
        'sources_json': jsonEncode(sources.map((e) => e.toMap()).toList()),
        'catchup_mode': catchupMode,
        'catchup_source': catchupSource,
        'catchup_days': catchupDays,
        'is_favorite': isFavorite ? 1 : 0,
        'sort_order': sortOrder,
        'preferred_source_index': preferredSourceIndex,
        'stable_key': stableKey,
      };

  factory Channel.fromDbMap(Map<String, dynamic> map) {
    final sourcesRaw = map['sources_json'] as String? ?? '[]';
    final decoded = jsonDecode(sourcesRaw);
    final sources = <ChannelSource>[];
    if (decoded is List) {
      for (final item in decoded) {
        if (item is Map<String, dynamic>) {
          sources.add(ChannelSource.fromMap(item));
        } else if (item is Map) {
          sources.add(
            ChannelSource.fromMap(
              item.map((k, v) => MapEntry(k.toString(), v)),
            ),
          );
        }
      }
    }
    return Channel(
      id: map['id'] as int?,
      subscriptionId: (map['subscription_id'] as int?) ?? 0,
      channelNumber: (map['channel_number'] as int?) ?? 1,
      name: (map['name'] as String?) ?? '',
      groupTitle: (map['group_title'] as String?) ?? '默认分组',
      tvgId: (map['tvg_id'] as String?) ?? '',
      tvgName: (map['tvg_name'] as String?) ?? '',
      logoUrl: (map['logo_url'] as String?) ?? '',
      sources: sources,
      catchupMode: (map['catchup_mode'] as String?) ?? '',
      catchupSource: (map['catchup_source'] as String?) ?? '',
      catchupDays: (map['catchup_days'] as int?) ?? 7,
      isFavorite: (map['is_favorite'] as int?) == 1,
      sortOrder: (map['sort_order'] as int?) ?? 0,
      preferredSourceIndex: (map['preferred_source_index'] as int?) ?? 0,
    );
  }
}
