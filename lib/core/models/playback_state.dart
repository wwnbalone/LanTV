import 'package:flutter/foundation.dart';

enum PlaybackMode { live, catchup }

enum PlayerCacheProfile {
  lowMemory,
  balanced,
  stable;

  static PlayerCacheProfile fromName(String? value) {
    return PlayerCacheProfile.values.firstWhere(
      (e) => e.name == value,
      orElse: () => PlayerCacheProfile.lowMemory,
    );
  }

  String get displayName => switch (this) {
        PlayerCacheProfile.lowMemory => '低内存极速 (16MB / 4s)',
        PlayerCacheProfile.balanced => '均衡 (32MB / 6s)',
        PlayerCacheProfile.stable => '抗抖动稳定 (64MB / 10s)',
      };

  String get demuxerMaxBytes => switch (this) {
        PlayerCacheProfile.lowMemory => '16MiB',
        PlayerCacheProfile.balanced => '32MiB',
        PlayerCacheProfile.stable => '64MiB',
      };

  String get demuxerMaxBackBytes => switch (this) {
        PlayerCacheProfile.lowMemory => '4MiB',
        PlayerCacheProfile.balanced => '8MiB',
        PlayerCacheProfile.stable => '16MiB',
      };

  int get cacheSecs => switch (this) {
        PlayerCacheProfile.lowMemory => 4,
        PlayerCacheProfile.balanced => 6,
        PlayerCacheProfile.stable => 10,
      };
}

enum HwdecMode {
  autoSafe,
  auto,
  none;

  static HwdecMode fromName(String? value) {
    return HwdecMode.values.firstWhere(
      (e) => e.name == value,
      orElse: () => HwdecMode.autoSafe,
    );
  }

  String get mpvValue => switch (this) {
        HwdecMode.autoSafe => 'auto-safe',
        HwdecMode.auto => 'auto',
        HwdecMode.none => 'no',
      };

  String get displayName => switch (this) {
        HwdecMode.autoSafe => '硬解优先 (auto-safe)',
        HwdecMode.auto => '激进硬解 (auto)',
        HwdecMode.none => '纯软件解码 (CPU)',
      };
}

enum DeinterlaceMode {
  auto,
  yes,
  no;

  static DeinterlaceMode fromName(String? value) {
    return DeinterlaceMode.values.firstWhere(
      (e) => e.name == value,
      orElse: () => DeinterlaceMode.auto,
    );
  }

  String get displayName => switch (this) {
        DeinterlaceMode.auto => '自动反交错 (推荐 1080i)',
        DeinterlaceMode.yes => '始终开启',
        DeinterlaceMode.no => '关闭',
      };
}

enum AspectRatioMode {
  fit,
  ratio16x9,
  ratio4x3,
  fill;

  String get displayName => switch (this) {
        AspectRatioMode.fit => '适应屏幕',
        AspectRatioMode.ratio16x9 => '16:9',
        AspectRatioMode.ratio4x3 => '4:3',
        AspectRatioMode.fill => '铺满裁剪',
      };
}

@immutable
class AudioTrackInfo {
  const AudioTrackInfo({
    required this.id,
    this.title = '',
    this.language = '',
  });

  final String id;
  final String title;
  final String language;

  String get label {
    if (title.isNotEmpty && language.isNotEmpty) return '$title ($language)';
    if (title.isNotEmpty) return title;
    if (language.isNotEmpty) return language;
    return id == 'auto' ? '自动' : '音轨 $id';
  }
}

@immutable
class PlaybackDiagnostics {
  const PlaybackDiagnostics({
    this.videoCodec = '',
    this.audioCodec = '',
    this.width = 0,
    this.height = 0,
    this.fps = 0,
    this.hwdecCurrent = '',
    this.bitrateKbps = 0,
    this.activeUrl = '',
    this.lastError = '',
  });

  final String videoCodec;
  final String audioCodec;
  final int width;
  final int height;
  final double fps;
  final String hwdecCurrent;
  final double bitrateKbps;
  final String activeUrl;
  final String lastError;

  String get resolutionLabel =>
      width > 0 && height > 0 ? '${width}x$height' : '--';
}
