import 'dart:convert';

import 'playback_state.dart';

/// Theme appearance preference persisted in SharedPreferences.
enum AppThemeModePref {
  dark('深色'),
  light('浅色'),
  system('跟随系统');

  const AppThemeModePref(this.label);
  final String label;

  static AppThemeModePref fromName(String? raw) {
    return AppThemeModePref.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => AppThemeModePref.dark,
    );
  }
}

/// Surface material preference for floating chrome (zero extra dependencies).
enum AppSurfaceMaterial {
  frosted('柔和毛玻璃'),
  solid('纯净实底');

  const AppSurfaceMaterial(this.label);
  final String label;

  static AppSurfaceMaterial fromName(String? raw) {
    return AppSurfaceMaterial.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => AppSurfaceMaterial.frosted,
    );
  }
}

/// Official Material Design 3 recommended seed color presets.
enum AppColorSeed {
  dynamicWallpaper(0xFF6750A4, '跟随壁纸'),
  m3Baseline(0xFF6750A4, 'M3 官方紫'),
  googleBlue(0xFF0B57D0, 'Google 蓝'),
  teal(0xFF006A6A, 'M3 青翠绿'),
  indigo(0xFF3F51B5, 'M3 靛蓝'),
  rose(0xFF9C4146, 'M3 暖绯红');

  const AppColorSeed(this.seedValue, this.label);
  final int seedValue;
  final String label;

  static AppColorSeed fromName(String? raw) {
    return AppColorSeed.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => AppColorSeed.m3Baseline,
    );
  }
}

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
    this.enableBuiltinEpgFallback = true,
    this.defaultRegionId = 'beijing_unicom',
    this.defaultVolume = 100.0,
    this.resumeLastChannel = true,
    this.mergeQualityVariants = true,
    this.autoFailover = true,
    this.defaultAspectRatio = AspectRatioMode.fit,
    this.mouseWheelVolume = true,
    this.themeModePref = AppThemeModePref.dark,
    this.surfaceMaterial = AppSurfaceMaterial.frosted,
    this.colorSeed = AppColorSeed.m3Baseline,
    this.showTvClock = true,
    this.autoPipOnBackground = true,
  });

  final HwdecMode hwdecMode;
  final DeinterlaceMode deinterlaceMode;
  final PlayerCacheProfile cacheProfile;
  final bool autoReconnect;
  final bool? tvModeOverride;
  final int epgRefreshHours;
  final int epgRetentionDays;
  final bool enableBuiltinEpgFallback;
  final String defaultRegionId;
  final double defaultVolume;
  final bool resumeLastChannel;
  final bool mergeQualityVariants;
  final bool autoFailover;
  final AspectRatioMode defaultAspectRatio;
  final bool mouseWheelVolume;
  final AppThemeModePref themeModePref;
  final AppSurfaceMaterial surfaceMaterial;
  final AppColorSeed colorSeed;
  final bool showTvClock;
  final bool autoPipOnBackground;

  AppSettings copyWith({
    HwdecMode? hwdecMode,
    DeinterlaceMode? deinterlaceMode,
    PlayerCacheProfile? cacheProfile,
    bool? autoReconnect,
    bool? tvModeOverride,
    bool clearTvModeOverride = false,
    int? epgRefreshHours,
    int? epgRetentionDays,
    bool? enableBuiltinEpgFallback,
    String? defaultRegionId,
    double? defaultVolume,
    bool? resumeLastChannel,
    bool? mergeQualityVariants,
    bool? autoFailover,
    AspectRatioMode? defaultAspectRatio,
    bool? mouseWheelVolume,
    AppThemeModePref? themeModePref,
    AppSurfaceMaterial? surfaceMaterial,
    AppColorSeed? colorSeed,
    bool? showTvClock,
    bool? autoPipOnBackground,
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
      enableBuiltinEpgFallback:
          enableBuiltinEpgFallback ?? this.enableBuiltinEpgFallback,
      defaultRegionId: defaultRegionId ?? this.defaultRegionId,
      defaultVolume: defaultVolume ?? this.defaultVolume,
      resumeLastChannel: resumeLastChannel ?? this.resumeLastChannel,
      mergeQualityVariants: mergeQualityVariants ?? this.mergeQualityVariants,
      autoFailover: autoFailover ?? this.autoFailover,
      defaultAspectRatio: defaultAspectRatio ?? this.defaultAspectRatio,
      mouseWheelVolume: mouseWheelVolume ?? this.mouseWheelVolume,
      themeModePref: themeModePref ?? this.themeModePref,
      surfaceMaterial: surfaceMaterial ?? this.surfaceMaterial,
      colorSeed: colorSeed ?? this.colorSeed,
      showTvClock: showTvClock ?? this.showTvClock,
      autoPipOnBackground: autoPipOnBackground ?? this.autoPipOnBackground,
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
        'enableBuiltinEpgFallback': enableBuiltinEpgFallback,
        'defaultRegionId': defaultRegionId,
        'defaultVolume': defaultVolume,
        'resumeLastChannel': resumeLastChannel,
        'mergeQualityVariants': mergeQualityVariants,
        'autoFailover': autoFailover,
        'defaultAspectRatio': defaultAspectRatio.name,
        'mouseWheelVolume': mouseWheelVolume,
        'themeModePref': themeModePref.name,
        'surfaceMaterial': surfaceMaterial.name,
        'colorSeed': colorSeed.name,
        'showTvClock': showTvClock,
        'autoPipOnBackground': autoPipOnBackground,
      };

  factory AppSettings.fromMap(Map<String, dynamic> map) {
    final rawRatio = map['defaultAspectRatio'] as String?;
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
      enableBuiltinEpgFallback:
          (map['enableBuiltinEpgFallback'] as bool?) ?? true,
      defaultRegionId: (map['defaultRegionId'] as String?) ?? 'beijing_unicom',
      defaultVolume: (map['defaultVolume'] as num?)?.toDouble() ?? 100.0,
      resumeLastChannel: (map['resumeLastChannel'] as bool?) ?? true,
      mergeQualityVariants: (map['mergeQualityVariants'] as bool?) ?? true,
      autoFailover: (map['autoFailover'] as bool?) ?? true,
      defaultAspectRatio: AspectRatioMode.values.firstWhere(
        (e) => e.name == rawRatio,
        orElse: () => AspectRatioMode.fit,
      ),
      mouseWheelVolume: (map['mouseWheelVolume'] as bool?) ?? true,
      themeModePref: AppThemeModePref.fromName(map['themeModePref'] as String?),
      surfaceMaterial:
          AppSurfaceMaterial.fromName(map['surfaceMaterial'] as String?),
      colorSeed: AppColorSeed.fromName(map['colorSeed'] as String?),
      showTvClock: (map['showTvClock'] as bool?) ?? true,
      autoPipOnBackground: (map['autoPipOnBackground'] as bool?) ?? true,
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
