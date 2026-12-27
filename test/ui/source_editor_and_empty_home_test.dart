import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lan_iptv_player/app.dart';
import 'package:lan_iptv_player/core/models/app_settings.dart';
import 'package:lan_iptv_player/core/models/channel.dart';
import 'package:lan_iptv_player/core/models/playback_state.dart';
import 'package:lan_iptv_player/core/models/subscription.dart';
import 'package:lan_iptv_player/core/network/lan_discovery_service.dart';
import 'package:lan_iptv_player/core/network/lan_probe_service.dart';
import 'package:lan_iptv_player/core/platform/platform_bridge.dart';
import 'package:lan_iptv_player/core/player/iptv_playback_controller.dart';
import 'package:lan_iptv_player/core/player/player_engine.dart';
import 'package:lan_iptv_player/data/db/app_database.dart';
import 'package:lan_iptv_player/data/repositories/settings_repository.dart';
import 'package:lan_iptv_player/data/repositories/subscription_repository.dart';
import 'package:lan_iptv_player/ui/screens/home_player_screen.dart';
import 'package:lan_iptv_player/ui/state/app_controller.dart';
import 'package:lan_iptv_player/ui/theme/app_theme.dart';
import 'package:lan_iptv_player/ui/widgets/source_editor_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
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

Future<AppController> _createAppController() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final db = await AppDatabase.openInMemory();
  final playback = IptvPlaybackController(
    engine: _StubEngine(),
    enableWakelock: false,
  );
  return AppController(
    db: db,
    subscriptionRepo: SubscriptionRepository(db: db),
    settingsRepo: SettingsRepository(prefs),
    playback: playback,
    autoDetectPlatformTv: false,
  );
}

void main() {
  test('AppColorSeed.dynamicWallpaper applies provided wallpaper seed color',
      () {
    const wallpaperSeed = Color(0xFF00796B);
    final dynamicTheme =
        AppTheme.dark(AppColorSeed.dynamicWallpaper, wallpaperSeed);
    final baselineTheme = AppTheme.dark(AppColorSeed.m3Baseline);
    expect(
      dynamicTheme.colorScheme.primary,
      isNot(equals(baselineTheme.colorScheme.primary)),
    );
  });

  testWidgets(
      'phone 16:9 cinema idle stage matches video header height (zero jump) and starts playback',
      (tester) async {
    tester.view.physicalSize = const Size(420, 840);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final appController = await _createAppController();
    addTearDown(() async {
      await appController.db.close();
      appController.playback.dispose();
    });

    final subId = await appController.subscriptionRepo.save(
      const Subscription(
        name: '家庭 IPTV',
        url: 'http://192.168.2.1:5000/playlist.m3u',
        isActive: true,
        isDemo: true,
      ),
    );
    await appController.db.replaceChannels(
      subscriptionId: subId,
      channels: [
        for (var i = 1; i <= 4; i++)
          Channel(
            subscriptionId: subId,
            channelNumber: i,
            name: 'CCTV-$i',
            groupTitle: '央视',
            sources: [
              ChannelSource(
                url: 'http://192.168.2.1:5000/live/$i.ts',
                qualityTag: '1080P',
              ),
            ],
            sortOrder: i - 1,
          ),
      ],
    );
    await appController.reloadSubscriptions();

    await tester.pumpWidget(
      LanTvApp(
        appController: appController,
        playbackController: appController.playback,
      ),
    );
    await tester.pumpAndSettle();

    final idleSize =
        tester.getSize(find.byKey(const Key('portrait_idle_banner')));
    expect(idleSize.height, closeTo(420 * 9 / 16, 0.5));
    expect(find.textContaining('家庭 IPTV'), findsOneWidget);
    expect(find.byKey(const Key('portrait_idle_play_button')), findsOneWidget);
    expect(find.text('CCTV-2'), findsWidgets);

    await tester.tap(find.byKey(const Key('portrait_idle_play_button')));
    await tester.pumpAndSettle();

    final playingSize =
        tester.getSize(find.byKey(const Key('portrait_player_tap_area')));
    expect(playingSize.height, closeTo(idleSize.height, 0.5));
    expect(appController.playback.currentChannel?.name, 'CCTV-1');
  });

  testWidgets('desktop idle stage renders friendly cinema card when ch is null',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final appController = await _createAppController();
    addTearDown(() async {
      await appController.db.close();
      appController.playback.dispose();
    });

    final subId = await appController.subscriptionRepo.save(
      const Subscription(
        name: 'Desktop Idle Sub',
        url: 'http://192.168.2.1:5000/playlist.m3u',
        isActive: true,
        isDemo: true,
      ),
    );
    await appController.db.replaceChannels(
      subscriptionId: subId,
      channels: [
        Channel(
          subscriptionId: subId,
          channelNumber: 1,
          name: 'BRTV 北京卫视',
          groupTitle: '卫视',
          sources: const [
            ChannelSource(
              url: 'http://192.168.2.1:5000/live/1.ts',
              qualityTag: '4K',
            ),
          ],
        ),
      ],
    );
    await appController.reloadSubscriptions();

    await tester.pumpWidget(
      LanTvApp(
        appController: appController,
        playbackController: appController.playback,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('desktop_idle_stage')), findsOneWidget);
    expect(find.text('选择一个频道开始观看'), findsOneWidget);
    await tester.tap(find.byKey(const Key('desktop_idle_play_button')));
    await tester.pumpAndSettle();
    expect(appController.playback.currentChannel?.name, 'BRTV 北京卫视');
  });

  testWidgets(
      'welcome empty screen scans LAN and displays discovered server with one-tap connect',
      (tester) async {
    tester.view.physicalSize = const Size(420, 840);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final appController = await _createAppController();
    addTearDown(() async {
      await appController.db.close();
      appController.playback.dispose();
    });

    final mockClient = MockClient((req) async {
      if (req.url.toString() == 'http://192.168.2.1:5000/health') {
        return http.Response(
          jsonEncode({
            'ready': true,
            'service': 'iptv-manager',
            'version': 2,
            'channels': 96,
            'stations': 80,
            'playlists': {'m3u': '/playlist.m3u'},
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('no', 404);
    });

    final discovery = LanDiscoveryService(
      probeService: LanProbeService(httpClient: mockClient),
      networkInfoProvider: () async => const LanNetworkInfo(
        gateways: ['192.168.2.1'],
        isWifi: true,
      ),
      mdnsProvider: ({int timeoutMs = 1600}) async => const [],
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AppController>.value(value: appController),
          ChangeNotifierProvider<IptvPlaybackController>.value(
            value: appController.playback,
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: HomePlayerScreen(discoveryService: discovery),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('welcome_lan_discovery_card')), findsOneWidget);
    expect(find.text('检查版本更新'), findsOneWidget);
    expect(find.text('载入北京联通演示源'), findsOneWidget);

    await tester.tap(find.byKey(const Key('welcome_scan_lan_button')));
    await tester.pumpAndSettle();

    expect(find.text('IPTV Manager v2 (局域网)'), findsOneWidget);
    expect(find.text('一键接入'), findsOneWidget);
  });

  testWidgets(
      'mobile source editor opens as bottom sheet with URL keyboard and parses shared text',
      (tester) async {
    PlatformBridge.resetCache();
    addTearDown(PlatformBridge.resetCache);

    tester.view.physicalSize = const Size(420, 840);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final appController = await _createAppController();
    addTearDown(() async {
      await appController.db.close();
      appController.playback.dispose();
    });

    final mockClient = MockClient((req) async {
      return http.Response('no', 404);
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AppController>.value(value: appController),
          ChangeNotifierProvider<IptvPlaybackController>.value(
            value: appController.playback,
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => unawaited(
                    showSubscriptionEditor(
                      ctx,
                      probeService: LanProbeService(httpClient: mockClient),
                      initialRawInput:
                          '家庭源：http://192.168.50.1:5000/playlist.m3u 试试',
                    ),
                  ),
                  child: const Text('打开编辑器'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('打开编辑器'));
    await tester.pumpAndSettle();

    // Opens as BottomSheet, not AlertDialog
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);

    final gatewayField = tester.widget<TextField>(
      find.descendant(
        of: find.byKey(const Key('editor_gateway_field')),
        matching: find.byType(TextField),
      ),
    );
    expect(gatewayField.keyboardType, TextInputType.url);
    expect(gatewayField.autocorrect, isFalse);
    expect(gatewayField.controller?.text, 'http://192.168.50.1:5000');

    final playlistField = tester.widget<TextField>(
      find.descendant(
        of: find.byKey(const Key('editor_playlist_field')),
        matching: find.byType(TextField),
      ),
    );
    expect(playlistField.controller?.text,
        'http://192.168.50.1:5000/playlist.m3u');

    // Save without syncing persists subscription cleanly
    await tester.tap(find.text('仅保存'));
    await tester.pumpAndSettle();
    expect(appController.subscriptions.length, 1);
    expect(
      appController.subscriptions.first.url,
      'http://192.168.50.1:5000/playlist.m3u',
    );
  });

  testWidgets(
      'deliverSharedSource opens pre-filled mobile bottom sheet automatically',
      (tester) async {
    PlatformBridge.resetCache();
    addTearDown(PlatformBridge.resetCache);

    tester.view.physicalSize = const Size(420, 840);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final appController = await _createAppController();
    addTearDown(() async {
      await appController.db.close();
      appController.playback.dispose();
    });

    await tester.pumpWidget(
      LanTvApp(
        appController: appController,
        playbackController: appController.playback,
      ),
    );
    await tester.pumpAndSettle();

    PlatformBridge.deliverSharedSource(
      const SharedSourcePayload(
        kind: 'url',
        value: 'http://192.168.8.1:5140/playlist.m3u',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(BottomSheet), findsOneWidget);
    final gwField = tester.widget<TextField>(
      find.descendant(
        of: find.byKey(const Key('editor_gateway_field')),
        matching: find.byType(TextField),
      ),
    );
    expect(gwField.controller?.text, 'http://192.168.8.1:5140');
    expect(PlatformBridge.pendingSharedSource, isNull);
  });

  test('PlatformBridge clipboard/lan/shared methods gracefully degrade off-Android',
      () async {
    PlatformBridge.resetCache();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('lan_iptv/platform'),
      (_) async => null,
    );
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('lan_iptv/platform'),
        null,
      );
    });

    expect((await PlatformBridge.inspectClipboardUrlHint()).hasUrl, isFalse);
    expect((await PlatformBridge.getLanNetworkInfo()).gateways, isEmpty);
    expect(await PlatformBridge.discoverLanMdnsServices(), isEmpty);
    expect(await PlatformBridge.pickPlaylistFile(), isNull);
    await PlatformBridge.performHaptic(AndroidHapticType.confirm);
  });
}
