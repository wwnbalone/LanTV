import '../models/channel.dart';
import '../models/epg_program.dart';
import '../regions/region_adapter.dart';

/// 3-tier EPG matcher:
/// 1. Exact `tvg-id` -> `epgId`
/// 2. Case-insensitive `tvg-name` or `channel.name` -> `display-name` / `epgId`
/// 3. Region-adapter normalized name -> normalized `display-name` / `epgId`
class EpgMatcher {
  EpgMatcher({
    required this.adapter,
    required List<EpgChannel> epgChannels,
  }) {
    for (final ch in epgChannels) {
      final id = ch.epgId.trim();
      if (id.isEmpty) continue;
      _byExactId[id] = id;
      _byLowerName.putIfAbsent(id.toLowerCase(), () => id);
      _byNormalized.putIfAbsent(
        adapter.normalizeChannelNameForEpg(id),
        () => id,
      );
      for (final dn in ch.displayNames) {
        final trimmed = dn.trim();
        if (trimmed.isEmpty) continue;
        _byLowerName.putIfAbsent(trimmed.toLowerCase(), () => id);
        final norm = adapter.normalizeChannelNameForEpg(trimmed);
        if (norm.isNotEmpty) {
          _byNormalized.putIfAbsent(norm, () => id);
        }
      }
    }
  }

  final RegionAdapter adapter;
  final Map<String, String> _byExactId = {};
  final Map<String, String> _byLowerName = {};
  final Map<String, String> _byNormalized = {};

  /// Returns the matched `epg_channel_id`, or `null` if unmatched.
  String? match(Channel channel) {
    // Tier 1: exact tvg-id
    final tvgId = channel.tvgId.trim();
    if (tvgId.isNotEmpty) {
      final hit = _byExactId[tvgId];
      if (hit != null) return hit;
    }

    // Tier 2: exact lower-case tvg-name or channel name
    for (final candidate in [channel.tvgName, channel.name, tvgId]) {
      final c = candidate.trim().toLowerCase();
      if (c.isEmpty) continue;
      final hit = _byLowerName[c];
      if (hit != null) return hit;
    }

    // Tier 3: region normalized match
    for (final candidate in [channel.tvgName, channel.name, tvgId]) {
      final c = candidate.trim();
      if (c.isEmpty) continue;
      final norm = adapter.normalizeChannelNameForEpg(c);
      if (norm.isEmpty) continue;
      final hit = _byNormalized[norm];
      if (hit != null) return hit;
    }

    return null;
  }
}
