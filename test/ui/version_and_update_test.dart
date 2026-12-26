import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lan_iptv_player/app.dart';
import 'package:lan_iptv_player/core/models/app_settings.dart';
import 'package:lan_iptv_player/core/models/app_version_info.dart';
import 'package:lan_iptv_player/core/models/playback_state.dart';
import 'package:lan_iptv_player/core/network/app_update_service.dart';
import 'package:lan_iptv_player/core/player/iptv_playback_controller.dart';
import 'package:lan_iptv_player/core/player/player_engine.dart';
import 'package:lan_iptv_player/data/db/app_database.dart';
import 'package:lan_iptv_player/data/repositories/settings_repository.dart';
import 'package:lan_iptv_player/data/repositories/subscription_repository.dart';
import 'package:lan_iptv_player/ui/state/app_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubEngine implements PlayerEngine {
  final _ctrl = StreamController<EngineState>.broadcast();
  @override
  EngineState get currentState => const EngineState();
  @override
  Stream<EngineState> get stateStream => _ctrl.stream;
  @override
  Future<void> applySettings(
    AppSettings settings, {
    PlaybackMode mode = PlaybackMode.live,
  }) async {}
  @override
  Widget buildVideoView({required AspectRatioMode aspectRatioMode}) =>
      const ColoredBox(color: Colors.black);
  @override
  Future<void> dispose() => _ctrl.close();
  @override
  Future<void> openStream({
    required String url,
    Map<String, String> headers = const {},
    required PlaybackMode mode,
    required AppSettings settings,
  }) async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> play() async {}
  @override
  Future<void> seek(Duration position) async {}
  @override
  Future<void> setAudioTrack(String trackId) async {}
  @override
  Future<void> setVolume(double volume) async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> togglePlayPause() async {}
}

Future<AppController> _createAppController({
  required AppUpdateService updateService,
  AppVersionInfo version = const AppVersionInfo(
    version: '1.2.1',
    buildNumber: '4',
  ),
  bool? tvModeOverride,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final db = await AppDatabase.openInMemory();
  final playback = IptvPlaybackController(
    engine: _StubEngine(),
    enableWakelock: false,
  );
  final app = AppController(
    db: db,
    subscriptionRepo: SubscriptionRepository(db: db),
    settingsRepo: SettingsRepository(prefs),
    playback: playback,
    autoDetectPlatformTv: false,
    updateService: updateService,
    initialAppVersion: version,
  );
  if (tvModeOverride != null) {
    await app.updateSettings(
      app.settings.copyWith(tvModeOverride: tvModeOverride),
    );
  }
  return app;
}

void main() {
  test('AppController.initialize never checks for updates automatically',
      () async {
    var calls = 0;
    final updateService = AppUpdateService(
      httpClient: MockClient((_) async {
        calls++;
        return http.Response(jsonEncode({'tag_name': 'v1.3.0'}), 200);
      }),
    );

    final app = await _createAppController(updateService: updateService);
    addTearDown(() async {
      await app.db.close();
      app.playback.dispose();
    });

    await app.initialize();
    expect(calls, 0);
    expect(app.lastUpdateResult, isNull);

    await app.checkForUpdate();
    expect(calls, 1);
    expect(app.lastUpdateResult?.hasUpdate, isTrue);
  });

  testWidgets(
      'desktop shows version on welcome/top bar and checks updates manually in settings',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final updateService = AppUpdateService(
      isWindowsOverride: true,
      isAndroidOverride: false,
      httpClient: MockClient((_) async {
        return http.Response(
          jsonEncode({
            'tag_name': 'v1.3.0',
            'name': 'LanTV v1.3.0',
            'body': '新增版本号显示与手动检查更新',
            'html_url': 'https://github.com/wwnbalone/LanTV/releases/tag/v1.3.0',
            'published_at': '2026-12-25T10:00:00Z',
            'assets': [
              {
                'name': 'LanTV-v1.3.0-windows-x64.zip',
                'browser_download_url':
                    'https://github.com/wwnbalone/LanTV/releases/download/v1.3.0/LanTV-v1.3.0-windows-x64.zip',
                'size': 36 * 1024 * 1024,
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );

    final app = await _createAppController(updateService: updateService);
    addTearDown(() async {
      await app.db.close();
      app.playback.dispose();
    });

    await tester.pumpWidget(
      LanTvApp(appController: app, playbackController: app.playback),
    );
    await tester.pump();

    // Welcome screen shows installed version and manual update trigger
    expect(find.text('v1.2.1'), findsOneWidget);
    expect(find.text('检查版本更新'), findsOneWidget);

    await tester.tap(find.text('载入北京联通演示源'));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();

    // Desktop top bar shows version pill
    expect(find.text('v1.2.1'), findsOneWidget);

    // Open Settings dialog and scroll to "关于与更新"
    await tester.tap(find.byIcon(Icons.settings_rounded));
    await tester.pumpAndSettle();

    final listView = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.text('关于与更新'),
      300,
      scrollable: listView.first,
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('v1.2.1 (Build 4)'), findsOneWidget);
    expect(find.text('检查更新'), findsOneWidget);

    await tester.tap(find.text('检查更新'));
    await tester.pumpAndSettle();

    expect(find.text('发现新版本'), findsOneWidget);
    expect(find.text('v1.3.0'), findsOneWidget);
    expect(find.text('新增版本号显示与手动检查更新'), findsOneWidget);
    expect(find.text('LanTV-v1.3.0-windows-x64.zip'), findsOneWidget);
  });

  testWidgets(
      'phone Me tab displays version and handles up-to-date and error dialogs',
      (tester) async {
    tester.view.physicalSize = const Size(420, 840);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    var shouldFail = false;
    final updateService = AppUpdateService(
      httpClient: MockClient((_) async {
        if (shouldFail) {
          throw const SocketException('offline');
        }
        return http.Response(
          jsonEncode({'tag_name': 'v1.2.1', 'body': ''}),
          200,
        );
      }),
    );

    final app = await _createAppController(updateService: updateService);
    addTearDown(() async {
      await app.db.close();
      app.playback.dispose();
    });

    await tester.pumpWidget(
      LanTvApp(appController: app, playbackController: app.playback),
    );
    await tester.pump();

    await tester.tap(find.text('载入北京联通演示源'));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();

    // Switch to "我的" tab
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();

    expect(find.text('当前版本 v1.2.1'), findsOneWidget);
    expect(find.text('LanTV v1.2.1 (Build 4)'), findsOneWidget);

    // Up-to-date check
    await tester.tap(find.text('检查版本更新'));
    await tester.pumpAndSettle();
    expect(find.text('已是最新版本'), findsOneWidget);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();

    // Error check
    shouldFail = true;
    await tester.tap(find.text('检查版本更新'));
    await tester.pumpAndSettle();
    expect(find.text('检查更新失败'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
  });

  testWidgets('TV leanback drawer shows version and settings entry',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final updateService = AppUpdateService(
      httpClient: MockClient((_) async => http.Response('{}', 500)),
    );

    final app = await _createAppController(
      updateService: updateService,
      tvModeOverride: true,
    );
    addTearDown(() async {
      await app.db.close();
      app.playback.dispose();
    });

    await tester.pumpWidget(
      LanTvApp(appController: app, playbackController: app.playback),
    );
    await tester.pump();

    await tester.tap(find.text('载入北京联通演示源'));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.pumpAndSettle();

    expect(find.text('LanTV v1.2.1'), findsOneWidget);
    expect(find.text('设置'), findsOneWidget);
  });
}
