import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lan_iptv_player/core/models/app_version_info.dart';
import 'package:lan_iptv_player/core/network/app_update_service.dart';

void main() {
  group('AppVersionInfo', () {
    test('normalizes version and formats display strings', () {
      const info = AppVersionInfo(
        version: 'v1.2.1+4',
        buildNumber: '2004',
        supportedAbis: ['arm64-v8a', 'armeabi-v7a'],
      );
      expect(info.normalizedVersion, '1.2.1');
      expect(info.displayVersion, 'v1.2.1');
      expect(info.detailedVersion, 'v1.2.1 (Build 2004)');
      expect(info.primaryAbi, 'arm64-v8a');
    });

    test('fromMap splits embedded build metadata and falls back when empty', () {
      final win = AppVersionInfo.fromMap({
        'version': '1.2.1+4',
        'buildNumber': '',
        'supportedAbis': <Object?>[],
      });
      expect(win.version, '1.2.1');
      expect(win.buildNumber, '4');
      expect(win.supportedAbis, isEmpty);

      final empty = AppVersionInfo.fromMap({});
      expect(empty.version, AppVersionInfo.fallback.version);
      expect(empty.displayVersion, AppVersionInfo.fallback.displayVersion);
    });
  });

  group('AppUpdateService.compareVersions', () {
    test('handles equality, prefixes, build metadata, and 2-part versions', () {
      expect(AppUpdateService.compareVersions('1.2.1', '1.2.1'), 0);
      expect(AppUpdateService.compareVersions('v1.2.1+4', '1.2.1'), 0);
      expect(AppUpdateService.compareVersions('V1.2', '1.2.0'), 0);
      expect(AppUpdateService.compareVersions('1.2.2', '1.2.1'), greaterThan(0));
      expect(AppUpdateService.compareVersions('1.3.0', '1.2.9'), greaterThan(0));
      expect(AppUpdateService.compareVersions('2.0.0', '1.9.9'), greaterThan(0));
      expect(AppUpdateService.compareVersions('1.2.0', '1.2.1'), lessThan(0));
    });

    test('handles SemVer prerelease ordering', () {
      expect(
        AppUpdateService.compareVersions('1.3.0-beta.1', '1.3.0'),
        lessThan(0),
      );
      expect(
        AppUpdateService.compareVersions('1.3.0', '1.3.0-rc.1'),
        greaterThan(0),
      );
      expect(
        AppUpdateService.compareVersions('1.3.0-beta.10', '1.3.0-beta.2'),
        greaterThan(0),
      );
      expect(
        AppUpdateService.compareVersions('1.3.0-alpha', '1.3.0-beta'),
        lessThan(0),
      );
      expect(
        AppUpdateService.compareVersions('1.3.0-1', '1.3.0-alpha'),
        lessThan(0),
      );
      expect(
        AppUpdateService.compareVersions('1.3.0-beta', '1.3.0-beta.1'),
        lessThan(0),
      );
    });
  });

  group('AppUpdateService.selectRecommendedAsset', () {
    const assets = [
      ReleaseAsset(
        name: 'LanTV-v1.3.0-android-arm64-v8a.apk',
        downloadUrl: 'https://example.com/arm64.apk',
        sizeBytes: 30 * 1024 * 1024,
      ),
      ReleaseAsset(
        name: 'LanTV-v1.3.0-android-armeabi-v7a.apk',
        downloadUrl: 'https://example.com/armv7.apk',
        sizeBytes: 25 * 1024 * 1024,
      ),
      ReleaseAsset(
        name: 'LanTV-v1.3.0-android-x86_64.apk',
        downloadUrl: 'https://example.com/x86_64.apk',
        sizeBytes: 31 * 1024 * 1024,
      ),
      ReleaseAsset(
        name: 'LanTV-v1.3.0-android-universal.apk',
        downloadUrl: 'https://example.com/universal.apk',
        sizeBytes: 60 * 1024 * 1024,
      ),
      ReleaseAsset(
        name: 'LanTV-v1.3.0-windows-x64.zip',
        downloadUrl: 'https://example.com/win.zip',
        sizeBytes: 42 * 1024 * 1024,
      ),
    ];

    test('picks Windows zip', () {
      final selected = AppUpdateService.selectRecommendedAsset(
        assets,
        isWindows: true,
        isAndroid: false,
      );
      expect(selected?.name, 'LanTV-v1.3.0-windows-x64.zip');
      expect(selected?.formattedSize, '42.0 MB');
    });

    test('picks matching Android ABI and falls back to universal', () {
      expect(
        AppUpdateService.selectRecommendedAsset(
          assets,
          isWindows: false,
          isAndroid: true,
          supportedAbis: const ['arm64-v8a', 'armeabi-v7a'],
        )?.name,
        'LanTV-v1.3.0-android-arm64-v8a.apk',
      );
      expect(
        AppUpdateService.selectRecommendedAsset(
          assets,
          isWindows: false,
          isAndroid: true,
          supportedAbis: const ['armeabi-v7a'],
        )?.name,
        'LanTV-v1.3.0-android-armeabi-v7a.apk',
      );
      expect(
        AppUpdateService.selectRecommendedAsset(
          assets,
          isWindows: false,
          isAndroid: true,
          supportedAbis: const ['x86_64'],
        )?.name,
        'LanTV-v1.3.0-android-x86_64.apk',
      );
      expect(
        AppUpdateService.selectRecommendedAsset(
          assets,
          isWindows: false,
          isAndroid: true,
          supportedAbis: const ['mips'],
        )?.name,
        'LanTV-v1.3.0-android-universal.apk',
      );
    });

    test('returns null for empty list or unsupported platform', () {
      expect(
        AppUpdateService.selectRecommendedAsset(
          const [],
          isWindows: true,
          isAndroid: false,
        ),
        isNull,
      );
      expect(
        AppUpdateService.selectRecommendedAsset(
          assets,
          isWindows: false,
          isAndroid: false,
        ),
        isNull,
      );
    });
  });

  group('AppUpdateService.checkForUpdate', () {
    const current = AppVersionInfo(
      version: '1.2.1',
      buildNumber: '4',
      supportedAbis: ['arm64-v8a'],
    );

    test('returns updateAvailable when GitHub has a newer release', () async {
      final client = MockClient((req) async {
        expect(req.url.toString(), AppUpdateService.latestReleaseApiUrl);
        expect(req.headers['Accept'], 'application/vnd.github+json');
        expect(req.headers['User-Agent'], 'LanTV/1.2.1');
        return http.Response(
          jsonEncode({
            'tag_name': 'v1.3.0',
            'name': 'LanTV v1.3.0',
            'body': '新增版本号显示与手动检查更新功能',
            'html_url': 'https://github.com/wwnbalone/LanTV/releases/tag/v1.3.0',
            'published_at': '2026-12-25T10:00:00Z',
            'assets': [
              {
                'name': 'LanTV-v1.3.0-android-arm64-v8a.apk',
                'browser_download_url':
                    'https://github.com/wwnbalone/LanTV/releases/download/v1.3.0/LanTV-v1.3.0-android-arm64-v8a.apk',
                'size': 28 * 1024 * 1024,
              },
              {
                'name': 'LanTV-v1.3.0-windows-x64.zip',
                'browser_download_url':
                    'https://github.com/wwnbalone/LanTV/releases/download/v1.3.0/LanTV-v1.3.0-windows-x64.zip',
                'size': 35 * 1024 * 1024,
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final service = AppUpdateService(httpClient: client);
      final result = await service.checkForUpdate(
        currentVersion: current,
        isWindowsOverride: false,
        isAndroidOverride: true,
      );

      expect(result.status, UpdateCheckStatus.updateAvailable);
      expect(result.hasUpdate, isTrue);
      expect(result.latestVersion, '1.3.0');
      expect(result.displayLatestVersion, 'v1.3.0');
      expect(result.releaseNotes, '新增版本号显示与手动检查更新功能');
      expect(
        result.releasePageUrl,
        'https://github.com/wwnbalone/LanTV/releases/tag/v1.3.0',
      );
      expect(result.publishedAt, isNotNull);
      expect(result.recommendedAsset?.name, 'LanTV-v1.3.0-android-arm64-v8a.apk');
      expect(result.isAheadOfLatest, isFalse);
    });

    test('returns upToDate when versions match', () async {
      final client = MockClient((_) async {
        return http.Response(
          jsonEncode({'tag_name': 'v1.2.1', 'body': ''}),
          200,
        );
      });

      final service = AppUpdateService(httpClient: client);
      final result = await service.checkForUpdate(currentVersion: current);

      expect(result.status, UpdateCheckStatus.upToDate);
      expect(result.hasUpdate, isFalse);
      expect(result.isAheadOfLatest, isFalse);
    });

    test('returns upToDate with isAheadOfLatest when local version is newer',
        () async {
      final client = MockClient((_) async {
        return http.Response(
          jsonEncode({'tag_name': 'v1.2.0', 'body': ''}),
          200,
        );
      });

      final service = AppUpdateService(httpClient: client);
      final result = await service.checkForUpdate(currentVersion: current);

      expect(result.status, UpdateCheckStatus.upToDate);
      expect(result.isAheadOfLatest, isTrue);
      expect(result.displayLatestVersion, 'v1.2.0');
    });

    test('falls back to HEAD redirect on 403 rate limit', () async {
      final client = MockClient((req) async {
        if (req.method == 'GET') {
          return http.Response('rate limit exceeded', 403);
        }
        expect(req.method, 'HEAD');
        expect(req.followRedirects, isFalse);
        return http.Response(
          '',
          302,
          headers: {
            'location':
                'https://github.com/wwnbalone/LanTV/releases/tag/v1.3.0',
          },
        );
      });

      final service = AppUpdateService(httpClient: client);
      final result = await service.checkForUpdate(currentVersion: current);

      expect(result.status, UpdateCheckStatus.updateAvailable);
      expect(result.latestVersion, '1.3.0');
      expect(
        result.releasePageUrl,
        'https://github.com/wwnbalone/LanTV/releases/tag/v1.3.0',
      );
    });

    test('returns friendly errors on 404, 500, SocketException, and timeout',
        () async {
      final notFound = AppUpdateService(
        httpClient: MockClient((_) async => http.Response('not found', 404)),
      );
      expect(
        (await notFound.checkForUpdate(currentVersion: current)).isError,
        isTrue,
      );

      final serverError = AppUpdateService(
        httpClient: MockClient((_) async => http.Response('err', 500)),
      );
      final res500 = await serverError.checkForUpdate(currentVersion: current);
      expect(res500.status, UpdateCheckStatus.error);
      expect(res500.errorMessage, contains('500'));

      final offline = AppUpdateService(
        httpClient: MockClient(
          (_) async => throw const SocketException('unreachable'),
        ),
      );
      final resOffline = await offline.checkForUpdate(currentVersion: current);
      expect(resOffline.status, UpdateCheckStatus.error);
      expect(resOffline.errorMessage, isNotEmpty);

      final timeout = AppUpdateService(
        httpClient: MockClient(
          (_) async => throw TimeoutException('timed out'),
        ),
      );
      final resTimeout = await timeout.checkForUpdate(currentVersion: current);
      expect(resTimeout.status, UpdateCheckStatus.error);
      expect(resTimeout.errorMessage, contains('超时'));
    });
  });
}
