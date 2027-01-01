/// Immutable metadata describing the installed LanTV application version.
class AppVersionInfo {
  const AppVersionInfo({
    required this.version,
    this.buildNumber = '',
    this.supportedAbis = const [],
  });

  /// Fallback version kept aligned with `pubspec.yaml` for web, tests, or
  /// environments where the native platform channel is unavailable.
  static const AppVersionInfo fallback = AppVersionInfo(
    version: '1.8.1',
    buildNumber: '11',
  );

  final String version;
  final String buildNumber;
  final List<String> supportedAbis;

  /// Normalized SemVer string without leading `v`/`V` or `+build` metadata.
  String get normalizedVersion {
    var v = version.trim();
    if (v.startsWith('v') || v.startsWith('V')) {
      v = v.substring(1);
    }
    final plusIdx = v.indexOf('+');
    if (plusIdx >= 0) {
      v = v.substring(0, plusIdx);
    }
    return v.trim();
  }

  /// Display string such as `v1.2.1`.
  String get displayVersion {
    final norm = normalizedVersion;
    return norm.isEmpty ? 'v0.0.0' : 'v$norm';
  }

  /// Detailed string such as `v1.2.1 (Build 4)`.
  String get detailedVersion {
    final build = buildNumber.trim();
    return build.isNotEmpty ? '$displayVersion (Build $build)' : displayVersion;
  }

  /// Primary native CPU ABI (Android only), or empty string otherwise.
  String get primaryAbi => supportedAbis.isNotEmpty ? supportedAbis.first : '';

  factory AppVersionInfo.fromMap(Map<Object?, Object?> map) {
    final rawVersion = (map['version'] as String?)?.trim() ?? '';
    final rawBuild = (map['buildNumber']?.toString() ?? '').trim();
    final rawAbis = map['supportedAbis'];
    final abis = <String>[
      if (rawAbis is List)
        for (final item in rawAbis)
          if (item is String && item.trim().isNotEmpty) item.trim(),
    ];

    var version = rawVersion;
    var buildNumber = rawBuild;
    final plusIdx = version.indexOf('+');
    if (plusIdx >= 0) {
      final embeddedBuild = version.substring(plusIdx + 1).trim();
      version = version.substring(0, plusIdx).trim();
      if (buildNumber.isEmpty && embeddedBuild.isNotEmpty) {
        buildNumber = embeddedBuild;
      }
    }

    return AppVersionInfo(
      version: version.isNotEmpty ? version : fallback.version,
      buildNumber: buildNumber,
      supportedAbis: List.unmodifiable(abis),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! AppVersionInfo) return false;
    if (version != other.version || buildNumber != other.buildNumber) {
      return false;
    }
    if (supportedAbis.length != other.supportedAbis.length) return false;
    for (var i = 0; i < supportedAbis.length; i++) {
      if (supportedAbis[i] != other.supportedAbis[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
        version,
        buildNumber,
        Object.hashAll(supportedAbis),
      );
}
