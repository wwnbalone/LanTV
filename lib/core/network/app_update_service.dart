import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/app_version_info.dart';

/// Downloadable release artifact attached to a GitHub Release.
class ReleaseAsset {
  const ReleaseAsset({
    required this.name,
    required this.downloadUrl,
    this.sizeBytes = 0,
  });

  final String name;
  final String downloadUrl;
  final int sizeBytes;

  String get formattedSize {
    if (sizeBytes <= 0) return '';
    const kb = 1024.0;
    const mb = kb * 1024.0;
    if (sizeBytes >= mb) {
      return '${(sizeBytes / mb).toStringAsFixed(1)} MB';
    }
    return '${(sizeBytes / kb).toStringAsFixed(0)} KB';
  }
}

enum UpdateCheckStatus { upToDate, updateAvailable, error }

/// Result returned by a manual update check against GitHub Releases.
class AppUpdateCheckResult {
  const AppUpdateCheckResult({
    required this.status,
    required this.currentVersion,
    required this.checkedAt,
    this.latestVersion,
    this.releaseName,
    this.releaseNotes = '',
    this.releasePageUrl,
    this.publishedAt,
    this.assets = const [],
    this.recommendedAsset,
    this.errorMessage = '',
    this.isAheadOfLatest = false,
  });

  final UpdateCheckStatus status;
  final String currentVersion;
  final DateTime checkedAt;
  final String? latestVersion;
  final String? releaseName;
  final String releaseNotes;
  final String? releasePageUrl;
  final DateTime? publishedAt;
  final List<ReleaseAsset> assets;
  final ReleaseAsset? recommendedAsset;
  final String errorMessage;
  final bool isAheadOfLatest;

  bool get hasUpdate => status == UpdateCheckStatus.updateAvailable;
  bool get isError => status == UpdateCheckStatus.error;

  String get displayLatestVersion {
    final latest = latestVersion?.trim() ?? '';
    if (latest.isEmpty) return '';
    final normalized = AppUpdateService.normalizeVersion(latest);
    return normalized.isEmpty ? '' : 'v$normalized';
  }
}

/// Checks GitHub Releases (`wwnbalone/LanTV`) strictly on manual user action.
class AppUpdateService {
  AppUpdateService({
    http.Client? httpClient,
    String? apiUrl,
    String? redirectUrl,
    bool? isWindowsOverride,
    bool? isAndroidOverride,
  })  : _httpClient = httpClient ?? http.Client(),
        _apiUrl = apiUrl ?? latestReleaseApiUrl,
        _redirectUrl = redirectUrl ?? latestReleaseRedirectUrl,
        _defaultIsWindows = isWindowsOverride,
        _defaultIsAndroid = isAndroidOverride;

  static const String repoOwner = 'wwnbalone';
  static const String repoName = 'LanTV';
  static const String releasesPageUrl =
      'https://github.com/$repoOwner/$repoName/releases';
  static const String latestReleaseApiUrl =
      'https://api.github.com/repos/$repoOwner/$repoName/releases/latest';
  static const String latestReleaseRedirectUrl =
      'https://github.com/$repoOwner/$repoName/releases/latest';

  final http.Client _httpClient;
  final String _apiUrl;
  final String _redirectUrl;
  final bool? _defaultIsWindows;
  final bool? _defaultIsAndroid;

  /// Normalizes a version string by trimming, stripping leading `v`/`V`,
  /// and removing any `+build` metadata suffix.
  static String normalizeVersion(String raw) {
    var v = raw.trim();
    if (v.startsWith('v') || v.startsWith('V')) {
      v = v.substring(1);
    }
    final plusIdx = v.indexOf('+');
    if (plusIdx >= 0) {
      v = v.substring(0, plusIdx);
    }
    return v.trim();
  }

  /// Compares two SemVer 2.0.0 version strings.
  ///
  /// Returns `> 0` if [a] > [b], `0` if equal, `< 0` if [a] < [b].
  static int compareVersions(String a, String b) {
    final parsedA = _ParsedSemVer.parse(normalizeVersion(a));
    final parsedB = _ParsedSemVer.parse(normalizeVersion(b));

    for (var i = 0; i < 3; i++) {
      final diff = parsedA.core[i].compareTo(parsedB.core[i]);
      if (diff != 0) return diff;
    }

    final preA = parsedA.prerelease;
    final preB = parsedB.prerelease;
    if (preA.isEmpty && preB.isEmpty) return 0;
    if (preA.isEmpty) return 1;
    if (preB.isEmpty) return -1;

    final minLen = preA.length < preB.length ? preA.length : preB.length;
    for (var i = 0; i < minLen; i++) {
      final tokA = preA[i];
      final tokB = preB[i];
      if (tokA == tokB) continue;
      final numA = int.tryParse(tokA);
      final numB = int.tryParse(tokB);
      if (numA != null && numB != null) {
        return numA.compareTo(numB);
      }
      if (numA != null) return -1;
      if (numB != null) return 1;
      return tokA.compareTo(tokB);
    }
    return preA.length.compareTo(preB.length);
  }

  /// Picks the most appropriate release asset for the current OS and CPU ABI.
  static ReleaseAsset? selectRecommendedAsset(
    List<ReleaseAsset> assets, {
    required bool isWindows,
    required bool isAndroid,
    List<String> supportedAbis = const [],
  }) {
    if (assets.isEmpty) return null;

    if (isWindows) {
      for (final asset in assets) {
        final lower = asset.name.toLowerCase();
        if (lower.contains('windows') &&
            (lower.endsWith('.zip') ||
                lower.endsWith('.exe') ||
                lower.endsWith('.msix'))) {
          return asset;
        }
      }
      for (final asset in assets) {
        if (asset.name.toLowerCase().endsWith('.zip')) {
          return asset;
        }
      }
      return null;
    }

    if (isAndroid) {
      final apks = assets
          .where((a) => a.name.toLowerCase().endsWith('.apk'))
          .toList(growable: false);
      if (apks.isEmpty) return null;

      for (final abi in supportedAbis) {
        final normalizedAbi = abi.trim().toLowerCase();
        if (normalizedAbi.isEmpty) continue;
        for (final apk in apks) {
          if (apk.name.toLowerCase().contains(normalizedAbi)) {
            return apk;
          }
        }
      }

      for (final apk in apks) {
        if (apk.name.toLowerCase().contains('universal')) {
          return apk;
        }
      }
      return apks.first;
    }

    return null;
  }

  /// Performs a one-shot manual check for the latest published GitHub release.
  Future<AppUpdateCheckResult> checkForUpdate({
    required AppVersionInfo currentVersion,
    bool? isWindowsOverride,
    bool? isAndroidOverride,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final now = DateTime.now();
    final currentNorm = currentVersion.normalizedVersion;
    final apiUri = Uri.parse(_apiUrl);

    try {
      final resp = await _httpClient.get(
        apiUri,
        headers: {
          'Accept': 'application/vnd.github+json',
          'X-GitHub-Api-Version': '2022-11-28',
          'User-Agent': 'LanTV/$currentNorm',
        },
      ).timeout(timeout);

      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body);
        if (decoded is! Map) {
          return AppUpdateCheckResult(
            status: UpdateCheckStatus.error,
            currentVersion: currentNorm,
            checkedAt: now,
            errorMessage: '版本信息格式异常，请稍后重试',
          );
        }

        final tag = (decoded['tag_name'] as String?)?.trim() ?? '';
        final latestNorm = normalizeVersion(tag);
        if (latestNorm.isEmpty) {
          return AppUpdateCheckResult(
            status: UpdateCheckStatus.error,
            currentVersion: currentNorm,
            checkedAt: now,
            errorMessage: '未能解析最新版本号，请前往发布页查看',
          );
        }

        final releaseName = (decoded['name'] as String?)?.trim();
        final releaseNotes = (decoded['body'] as String?) ?? '';
        final htmlUrl = (decoded['html_url'] as String?)?.trim();
        final publishedRaw = (decoded['published_at'] as String?)?.trim();
        final publishedAt =
            publishedRaw != null && publishedRaw.isNotEmpty
                ? DateTime.tryParse(publishedRaw)?.toLocal()
                : null;

        final rawAssets = decoded['assets'];
        final assets = <ReleaseAsset>[
          if (rawAssets is List)
            for (final item in rawAssets)
              if (item is Map)
                if (((item['name'] as String?)?.trim() ?? '').isNotEmpty &&
                    ((item['browser_download_url'] as String?)?.trim() ?? '')
                        .isNotEmpty)
                  ReleaseAsset(
                    name: (item['name'] as String).trim(),
                    downloadUrl:
                        (item['browser_download_url'] as String).trim(),
                    sizeBytes: (item['size'] as num?)?.toInt() ?? 0,
                  ),
        ];

        final isWindows = isWindowsOverride ??
            _defaultIsWindows ??
            (!kIsWeb && Platform.isWindows);
        final isAndroid = isAndroidOverride ??
            _defaultIsAndroid ??
            (!kIsWeb && Platform.isAndroid);
        final recommended = selectRecommendedAsset(
          assets,
          isWindows: isWindows,
          isAndroid: isAndroid,
          supportedAbis: currentVersion.supportedAbis,
        );

        final cmp = compareVersions(latestNorm, currentNorm);
        return AppUpdateCheckResult(
          status: cmp > 0
              ? UpdateCheckStatus.updateAvailable
              : UpdateCheckStatus.upToDate,
          currentVersion: currentNorm,
          checkedAt: now,
          latestVersion: latestNorm,
          releaseName: releaseName,
          releaseNotes: releaseNotes,
          releasePageUrl: (htmlUrl != null && htmlUrl.isNotEmpty)
              ? htmlUrl
              : '$releasesPageUrl/tag/$tag',
          publishedAt: publishedAt,
          assets: List.unmodifiable(assets),
          recommendedAsset: recommended,
          isAheadOfLatest: cmp < 0,
        );
      }

      if (resp.statusCode == 403 || resp.statusCode == 429) {
        final fallback = await _tryRedirectFallback(
          currentNorm: currentNorm,
          checkedAt: now,
          timeout: timeout,
        );
        if (fallback != null) return fallback;
        return AppUpdateCheckResult(
          status: UpdateCheckStatus.error,
          currentVersion: currentNorm,
          checkedAt: now,
          errorMessage: 'GitHub API 请求受限，请稍后重试或手动打开发布页',
        );
      }

      if (resp.statusCode == 404) {
        return AppUpdateCheckResult(
          status: UpdateCheckStatus.error,
          currentVersion: currentNorm,
          checkedAt: now,
          errorMessage: '暂未找到已发布的版本信息',
        );
      }

      return AppUpdateCheckResult(
        status: UpdateCheckStatus.error,
        currentVersion: currentNorm,
        checkedAt: now,
        errorMessage: '检查更新失败 (HTTP ${resp.statusCode})',
      );
    } on TimeoutException {
      return AppUpdateCheckResult(
        status: UpdateCheckStatus.error,
        currentVersion: currentNorm,
        checkedAt: now,
        errorMessage: '连接 GitHub 超时，请检查网络或代理设置',
      );
    } catch (_) {
      return AppUpdateCheckResult(
        status: UpdateCheckStatus.error,
        currentVersion: currentNorm,
        checkedAt: now,
        errorMessage: '无法连接到 GitHub，请检查网络连接',
      );
    }
  }

  Future<AppUpdateCheckResult?> _tryRedirectFallback({
    required String currentNorm,
    required DateTime checkedAt,
    required Duration timeout,
  }) async {
    try {
      final req = http.Request('HEAD', Uri.parse(_redirectUrl))
        ..followRedirects = false
        ..headers['User-Agent'] = 'LanTV/$currentNorm';
      final streamed = await _httpClient.send(req).timeout(timeout);
      final location = streamed.headers.entries
          .where((e) => e.key.toLowerCase() == 'location')
          .map((e) => e.value)
          .firstOrNull;
      if (location == null || location.isEmpty) return null;

      final match = RegExp(r'/releases/tag/([^/?#]+)').firstMatch(location);
      if (match == null) return null;
      final tag = Uri.decodeComponent(match.group(1)!);
      final latestNorm = normalizeVersion(tag);
      if (latestNorm.isEmpty) return null;

      final cmp = compareVersions(latestNorm, currentNorm);
      return AppUpdateCheckResult(
        status: cmp > 0
            ? UpdateCheckStatus.updateAvailable
            : UpdateCheckStatus.upToDate,
        currentVersion: currentNorm,
        checkedAt: checkedAt,
        latestVersion: latestNorm,
        releasePageUrl: '$releasesPageUrl/tag/$tag',
        isAheadOfLatest: cmp < 0,
      );
    } catch (_) {
      return null;
    }
  }
}

class _ParsedSemVer {
  const _ParsedSemVer({required this.core, required this.prerelease});

  final List<int> core;
  final List<String> prerelease;

  factory _ParsedSemVer.parse(String raw) {
    final dashIdx = raw.indexOf('-');
    final corePart = dashIdx >= 0 ? raw.substring(0, dashIdx) : raw;
    final prePart = dashIdx >= 0 ? raw.substring(dashIdx + 1) : '';

    final segments = corePart.split('.');
    final core = List<int>.generate(3, (i) {
      if (i >= segments.length) return 0;
      return int.tryParse(segments[i].trim()) ?? 0;
    });

    final prerelease = prePart.trim().isEmpty
        ? const <String>[]
        : prePart
            .trim()
            .split('.')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList(growable: false);

    return _ParsedSemVer(core: core, prerelease: prerelease);
  }
}
