import 'dart:convert';

/// A single playable stream route/line of a channel (e.g. 4K HDR / 1080P / 1080i / 单播).
class ChannelSource {
  const ChannelSource({
    required this.url,
    this.label = '默认线路',
    this.headers = const {},
    this.qualityTag = '',
    this.height = 0,
    this.range = '',
    this.score = 0,
    this.latencyMs = -1,
    this.catchupSource = '',
    this.isOfficial = false,
  });

  final String url;
  final String label;
  final Map<String, String> headers;
  final String qualityTag;
  final int height;
  final String range;
  final int score;
  final int latencyMs;
  final String catchupSource;
  final bool isOfficial;

  /// Priority comparator preferring non-official (local multicast) lines over
  /// official backup lines, then higher [qualityRank], then higher [score].
  static int comparePriority(ChannelSource a, ChannelSource b) {
    if (a.isOfficial != b.isOfficial) {
      return a.isOfficial ? 1 : -1;
    }
    final q = b.qualityRank.compareTo(a.qualityRank);
    if (q != 0) return q;
    return b.score.compareTo(a.score);
  }

  /// Short display badge prioritizing structured [qualityTag] over [label].
  String get displayTag => qualityTag.trim().isNotEmpty ? qualityTag.trim() : label;

  /// True when this source represents a 4K/8K UHD stream.
  bool get isUhd {
    if (height >= 2160) return true;
    final upper = '$qualityTag $label'.toUpperCase();
    return upper.contains('4K') || upper.contains('8K') || upper.contains('UHD');
  }

  /// Descending sort key ranking 8K HDR > 4K HDR > 4K SDR > 4K > 1440P > 1080P > 1080i > 720P.
  int get qualityRank {
    final tag = qualityTag.trim().toUpperCase();
    final combined = '$tag ${label.toUpperCase()}';
    var h = height;
    if (h <= 0) {
      if (tag.contains('8K')) {
        h = 4320;
      } else if (tag.contains('4K') || tag.contains('UHD')) {
        h = 2160;
      } else if (tag.contains('1440')) {
        h = 1440;
      } else if (tag.contains('1080')) {
        h = 1080;
      } else if (tag.contains('720')) {
        h = 720;
      } else if (tag.contains('576')) {
        h = 576;
      }
    }

    final isOfficialLike =
        isOfficial || tag.contains('官方') || combined.contains('备线');
    int base;
    if (isOfficialLike && h <= 1080) {
      base = 350;
    } else if (h >= 4320) {
      base = 800;
    } else if (h >= 2160) {
      base = 600;
    } else if (h >= 1440) {
      base = 500;
    } else if (h >= 1080) {
      base = 400;
    } else if (h >= 720) {
      base = 300;
    } else if (h > 0) {
      base = (h ~/ 10).clamp(1, 299);
    } else if (combined.contains('4K')) {
      base = 590;
    } else if (combined.contains('1080P')) {
      base = 395;
    } else if (combined.contains('1080I')) {
      base = 385;
    } else {
      base = 100;
    }

    final isInterlaced = tag.endsWith('I') || RegExp(r'\b\d{3,4}I\b').hasMatch(tag);
    final scanBonus = (isInterlaced || (isOfficialLike && h <= 1080)) ? 0 : 10;

    final upperRange = range.trim().toUpperCase();
    final hasHdr = upperRange.contains('HDR') || tag.contains('HDR');
    final hasSdr = upperRange.contains('SDR') || tag.contains('SDR');
    final rangeBonus = hasHdr ? 30 : (hasSdr ? 15 : 0);

    return base + scanBonus + rangeBonus;
  }

  Map<String, dynamic> toMap() => {
        'url': url,
        'label': label,
        if (headers.isNotEmpty) 'headers': headers,
        if (qualityTag.isNotEmpty) 'qualityTag': qualityTag,
        if (height > 0) 'height': height,
        if (range.isNotEmpty) 'range': range,
        if (score > 0) 'score': score,
        if (latencyMs >= 0) 'latencyMs': latencyMs,
        if (catchupSource.isNotEmpty) 'catchupSource': catchupSource,
        if (isOfficial) 'official': true,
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
      qualityTag: (map['qualityTag'] as String?) ?? '',
      height: (map['height'] as num?)?.toInt() ?? 0,
      range: (map['range'] as String?) ?? '',
      score: (map['score'] as num?)?.toInt() ?? 0,
      latencyMs: (map['latencyMs'] as num?)?.toInt() ?? -1,
      catchupSource: (map['catchupSource'] as String?) ?? '',
      isOfficial: (map['official'] as bool?) ?? false,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ChannelSource &&
        other.url == url &&
        other.label == label &&
        other.qualityTag == qualityTag &&
        other.height == height &&
        other.range == range &&
        other.score == score &&
        other.latencyMs == latencyMs &&
        other.catchupSource == catchupSource &&
        other.isOfficial == isOfficial;
  }

  @override
  int get hashCode => Object.hash(
        url,
        label,
        qualityTag,
        height,
        range,
        score,
        latencyMs,
        catchupSource,
        isOfficial,
      );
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

  bool get hasMultipleQualities => sources.length > 1;

  bool get isUhd => sources.any((s) => s.isUhd);

  /// Best quality badge across all sources, preferring explicit quality tags.
  String get bestQualityBadge {
    if (sources.isEmpty) return '';
    final sorted = List<ChannelSource>.from(sources)
      ..sort(ChannelSource.comparePriority);
    final best = sorted.first;
    if (best.qualityTag.trim().isNotEmpty) return best.qualityTag.trim();
    final upper = '$name ${best.label}'.toUpperCase();
    if (upper.contains('8K HDR')) return '8K HDR';
    if (upper.contains('8K')) return '8K';
    if (upper.contains('4K HDR')) return '4K HDR';
    if (upper.contains('4K SDR')) return '4K SDR';
    if (upper.contains('4K')) return '4K';
    if (upper.contains('1440P')) return '1440P';
    if (upper.contains('1080P')) return '1080P';
    if (upper.contains('1080I')) return '1080i';
    return '';
  }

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
