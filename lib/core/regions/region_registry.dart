import 'beijing_unicom_adapter.dart';
import 'generic_iptv_adapter.dart';
import 'region_adapter.dart';

/// Registry of available regional IPTV adapters.
///
/// New regions/carriers (e.g., Shanghai Telecom, Sichuan Telecom, Shandong Unicom)
/// can be registered here without changing playback or UI code.
class RegionRegistry {
  RegionRegistry._();

  static final List<RegionAdapter> _adapters = [
    const BeijingUnicomAdapter(),
    const GenericIptvAdapter(),
  ];

  static List<RegionAdapter> get all => List.unmodifiable(_adapters);

  static RegionAdapter byId(String regionId) {
    return _adapters.firstWhere(
      (a) => a.regionId == regionId,
      orElse: () => const GenericIptvAdapter(),
    );
  }
}
