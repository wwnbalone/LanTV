import '../models/channel.dart';
import '../models/relay_config.dart';

/// Quick setup template displayed by the subscription wizard for a region.
class SubscriptionTemplate {
  const SubscriptionTemplate({
    required this.id,
    required this.title,
    required this.description,
    required this.playlistUrl,
    required this.epgUrl,
    required this.defaultRelayConfig,
  });

  final String id;
  final String title;
  final String description;
  final String playlistUrl;
  final String epgUrl;
  final RelayConfig defaultRelayConfig;
}

/// Extensible regional IPTV operator adapter.
abstract class RegionAdapter {
  const RegionAdapter();

  String get regionId;
  String get displayName;
  String get description;

  RelayConfig defaultRelayConfig();
  List<SubscriptionTemplate> quickTemplates();

  /// Rewrites a live channel source URL according to [relay] rules.
  String rewriteLiveUrl(String rawUrl, RelayConfig relay);

  /// Builds a catchup playback URL for [channel] covering [startUtc]..[endUtc].
  String resolveCatchupUrl({
    required Channel channel,
    required ChannelSource source,
    required DateTime startUtc,
    required DateTime endUtc,
    required RelayConfig relay,
  });

  /// Builds HTTP headers (e.g. User-Agent, r2h-token cookie) for playback requests.
  Map<String, String> buildPlaybackHeaders({
    required RelayConfig relay,
    String subscriptionUserAgent = '',
    Map<String, String> sourceHeaders = const {},
    bool isCatchup = false,
  });

  /// Normalizes channel names to improve XMLTV EPG matching accuracy.
  String normalizeChannelNameForEpg(String name);
}
