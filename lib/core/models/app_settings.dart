import 'dart:convert';

import 'playback_state.dart';

/// Persistent application settings stored in SharedPreferences.
class AppSettings {
  const AppSettings({
    this.hwdecMode = HwdecMode.autoSafe,
    this.deinterlaceMode = DeinterlaceMode.auto,
    this.cacheProfile = PlayerCacheProfile.lowMemory,
    this.autoReconnect = true,
    this.tvModeOverride,
    this.epgRefreshHours = 12,
    this.epgRetentionDays = 8,
    this.defaultRegionId = 'beijing_unicom',
    this.defaultVolume = 100.0,
    this.resumeLastChannel = true,
  });

  final HwdecMode hwdecMode;
  final DeinterlaceMode deinterlaceMode;
  final PlayerCacheProfile cacheProfile;
  final bool autoReconnect;
  final bool? tvModeOverride;
  final int epgRefreshHours;
  final int epgRetentionDays;
  final String defaultRegionId;
  final double defaultVolume;
  final bool resumeLastChannel;

  AppSettings copyWith({
    HwdecMode? hwdecMode,
    DeinterlaceMode? deinterlaceMode,
    PlayerCacheProfile? cacheProfile,
    bool? autoReconnect,
    bool? tvModeOverride,
    bool clearTvModeOverride = false,
    int? epgRefreshHours,
    int? epgRetentionDays,
    String? defaultRegionId,
    double? defaultVolume,
    bool? resumeLastChannel,
  }) {
    return AppSettings(
      hwdecMode: hwdecMode ?? this.hwdecMode,
      deinterlaceMode: deinterlaceMode ?? this.deinterlaceMode,
      cacheProfile: cacheProfile ?? this.cacheProfile,
      autoReconnect: autoReconnect ?? this.autoReconnect,
      tvModeOverride:
          clearTvModeOverride ? null : (tvModeOverride ?? this.tvModeOverride),
      epgRefreshHours: epgRefreshHours ?? this.epgRefreshHours,
      epgRetentionDays: epgRetentionDays ?? this.epgRetentionDays,
      defaultRegionId: defaultRegionId ?? this.defaultRegionId,
      defaultVolume: defaultVolume ?? this.defaultVolume,
      resumeLastChannel: resumeLastChannel ?? this.resumeLastChannel,
    );
  }

  Map<String, dynamic> toMap() => {
        'hwdecMode': hwdecMode.name,
        'deinterlaceMode': deinterlaceMode.name,
        'cacheProfile': cacheProfile.name,
        'autoReconnect': autoReconnect,
        'tvModeOverride': tvModeOverride,
        'epgRefreshHours': epgRefreshHours,
        'epgRetentionDays': epgRetentionDays,
        'defaultRegionId': defaultRegionId,
        'defaultVolume': defaultVolume,
        'resumeLastChannel': resumeLastChannel,
      };

  factory AppSettings.fromMap(Map<String, dynamic> map) {
    return AppSettings(
      hwdecMode: HwdecMode.fromName(map['hwdecMode'] as String?),
      deinterlaceMode:
          DeinterlaceMode.fromName(map['deinterlaceMode'] as String?),
      cacheProfile:
          PlayerCacheProfile.fromName(map['cacheProfile'] as String?),
      autoReconnect: (map['autoReconnect'] as bool?) ?? true,
      tvModeOverride: map['tvModeOverride'] as bool?,
      epgRefreshHours: (map['epgRefreshHours'] as int?) ?? 12,
      epgRetentionDays: (map['epgRetentionDays'] as int?) ?? 8,
      defaultRegionId: (map['defaultRegionId'] as String?) ?? 'beijing_unicom',
      defaultVolume: (map['defaultVolume'] as num?)?.toDouble() ?? 100.0,
      resumeLastChannel: (map['resumeLastChannel'] as bool?) ?? true,
    );
  }

  String toJson() => jsonEncode(toMap());

  factory AppSettings.fromJson(String source) {
    final decoded = jsonDecode(source);
    if (decoded is Map<String, dynamic>) {
      return AppSettings.fromMap(decoded);
    }
    return const AppSettings();
  }
}
