import '../models/channel.dart';
import 'm3u_parser.dart';

/// Parses structured `/catalog.json` responses emitted by both
/// `iptv-manager` v2 (`lan-only`) and v1 (`aggregator`).
class IptvManagerCatalogParser {
  const IptvManagerCatalogParser._();

  /// Converts a decoded `/catalog.json` map into a [ParsedPlaylist].
  static ParsedPlaylist parse(
    Map<String, dynamic> json, {
    int subscriptionId = 0,
    bool mergeQualityVariants = true,
  }) {
    final rawStations = json['stations'];
    if (rawStations is! List) {
      return const ParsedPlaylist(channels: []);
    }

    final epgUrl = (json['epgUrl'] as String?)?.trim() ?? '';
    final channels = <Channel>[];

    for (final rawStation in rawStations) {
      if (rawStation is! Map) continue;
      final stationName = (rawStation['station'] as String?)?.trim() ?? '';
      final group = (rawStation['group'] as String?)?.trim() ?? '默认分组';
      final tvgId = (rawStation['tvgId'] as String?)?.trim() ?? '';
      final tvgName = (rawStation['tvgName'] as String?)?.trim() ?? stationName;
      final tvgLogo = (rawStation['tvgLogo'] as String?)?.trim() ?? '';
      final stationCatchupMode =
          (rawStation['catchupMode'] as String?)?.trim() ?? '';
      final stationCatchupSource =
          (rawStation['catchupSource'] as String?)?.trim() ?? '';
      final stationCatchupDays =
          (rawStation['catchupDays'] as num?)?.toInt() ?? 7;
      final rawVariants = rawStation['variants'];
      if (stationName.isEmpty || rawVariants is! List || rawVariants.isEmpty) {
        continue;
      }

      final parsedSources = <ChannelSource>[];
      final flatVariants = <_FlatVariant>[];

      for (var i = 0; i < rawVariants.length; i++) {
        final rawV = rawVariants[i];
        if (rawV is! Map) continue;
        final url = (rawV['url'] as String?)?.trim() ?? '';
        if (url.isEmpty) continue;

        final display = (rawV['display'] as String?)?.trim() ?? stationName;
        final quality = (rawV['quality'] as String?)?.trim() ?? '';
        final range = (rawV['range'] as String?)?.trim() ?? '';
        final alt = (rawV['alternate'] as num?)?.toInt() ?? 0;
        final score = (rawV['score'] as num?)?.toInt() ?? 0;
        final latency = (rawV['latency'] as num?)?.toInt() ?? -1;
        final vCatchupMode = (rawV['catchupMode'] as String?)?.trim() ?? '';
        final vCatchupSource = (rawV['catchupSource'] as String?)?.trim() ?? '';
        final vCatchupDays =
            (rawV['catchupDays'] as num?)?.toInt() ?? stationCatchupDays;
        var height = (rawV['height'] as num?)?.toInt() ?? 0;
        if (height <= 0) {
          height = _inferHeightFromResolution(
            (rawV['resolution'] as String?) ?? '',
            quality,
          );
        }

        final label = quality.isNotEmpty
            ? (alt > 0 ? '$quality · 线路 $alt' : quality)
            : (display != stationName && display.isNotEmpty
                ? display
                : '线路 ${i + 1}');

        final source = ChannelSource(
          url: url,
          label: label,
          qualityTag: quality,
          height: height,
          range: range,
          score: score,
          latencyMs: latency,
          catchupSource: vCatchupSource,
        );
        parsedSources.add(source);
        flatVariants.add(
          _FlatVariant(
            display: display,
            tvgId: (rawV['tvgId'] as String?)?.trim() ?? tvgId,
            catchupMode:
                vCatchupMode.isNotEmpty ? vCatchupMode : stationCatchupMode,
            catchupSource:
                vCatchupSource.isNotEmpty ? vCatchupSource : stationCatchupSource,
            catchupDays: vCatchupDays > 0 ? vCatchupDays : 7,
            source: source,
          ),
        );
      }

      if (parsedSources.isEmpty) continue;

      if (mergeQualityVariants) {
        final sorted = List<ChannelSource>.from(parsedSources)
          ..sort((a, b) {
            final q = b.qualityRank.compareTo(a.qualityRank);
            if (q != 0) return q;
            return b.score.compareTo(a.score);
          });
        final firstCatchupSource = sorted
            .map((s) => s.catchupSource)
            .firstWhere((c) => c.isNotEmpty, orElse: () => stationCatchupSource);
        final firstFlatCatchup = flatVariants.firstWhere(
          (v) => v.catchupSource.isNotEmpty,
          orElse: () => flatVariants.first,
        );
        final idx = channels.length;
        channels.add(
          Channel(
            subscriptionId: subscriptionId,
            channelNumber: idx + 1,
            name: stationName,
            groupTitle: group.isNotEmpty ? group : '默认分组',
            tvgId: tvgId,
            tvgName: tvgName.isNotEmpty ? tvgName : stationName,
            logoUrl: tvgLogo,
            sources: List<ChannelSource>.unmodifiable(sorted),
            catchupMode: firstCatchupSource.isNotEmpty
                ? (firstFlatCatchup.catchupMode.isNotEmpty
                    ? firstFlatCatchup.catchupMode
                    : 'default')
                : stationCatchupMode,
            catchupSource: firstCatchupSource,
            catchupDays: firstFlatCatchup.catchupDays,
            sortOrder: idx,
          ),
        );
      } else {
        for (final item in flatVariants) {
          final idx = channels.length;
          channels.add(
            Channel(
              subscriptionId: subscriptionId,
              channelNumber: idx + 1,
              name: item.display,
              groupTitle: group.isNotEmpty ? group : '默认分组',
              tvgId: item.tvgId,
              tvgName: stationName,
              logoUrl: tvgLogo,
              sources: List<ChannelSource>.unmodifiable([item.source]),
              catchupMode: item.catchupMode,
              catchupSource: item.catchupSource,
              catchupDays: item.catchupDays,
              sortOrder: idx,
            ),
          );
        }
      }
    }

    return ParsedPlaylist(
      channels: channels,
      epgUrl: epgUrl,
    );
  }

  static int _inferHeightFromResolution(String resolution, String quality) {
    final resMatch =
        RegExp(r'(\d+)\s*[xX*]\s*(\d+)').firstMatch(resolution.trim());
    if (resMatch != null) {
      return int.tryParse(resMatch.group(2)!) ?? 0;
    }
    final upper = quality.toUpperCase();
    if (upper.contains('8K')) return 4320;
    if (upper.contains('4K')) return 2160;
    if (upper.contains('1440')) return 1440;
    if (upper.contains('1080')) return 1080;
    if (upper.contains('720')) return 720;
    return 0;
  }
}

class _FlatVariant {
  const _FlatVariant({
    required this.display,
    required this.tvgId,
    required this.catchupMode,
    required this.catchupSource,
    required this.catchupDays,
    required this.source,
  });

  final String display;
  final String tvgId;
  final String catchupMode;
  final String catchupSource;
  final int catchupDays;
  final ChannelSource source;
}
