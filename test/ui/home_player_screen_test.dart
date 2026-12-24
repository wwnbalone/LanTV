import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lan_iptv_player/app.dart';
import 'package:lan_iptv_player/core/models/app_settings.dart';
import 'package:lan_iptv_player/core/models/playback_state.dart';
import 'package:lan_iptv_player/core/player/iptv_playback_controller.dart';
import 'package:lan_iptv_player/core/player/player_engine.dart';
import 'package:lan_iptv_player/data/db/app_database.dart';
import 'package:lan_iptv_player/data/repositories/settings_repository.dart';
import 'package:lan_iptv_player/data/repositories/subscription_repository.dart';
import 'package:lan_iptv_player/ui/state/app_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubEngine implements PlayerEngine {
  final _ctrl = StreamController<EngineState>.broadcast();
  @override
  EngineState get currentState => const EngineState();
  @override
  Stream<EngineState> get stateStream => _ctrl.stream;
  @override
  Future<void> applySettings(AppSettings settings, {PlaybackMode mode = PlaybackMode.live}) async {}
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
  testWidgets('wide desktop/TV layout loads Beijing Unicom demo, opens drawers, switches channel, and triggers catchup', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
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
    await tester.pump();

    expect(find.text('载入北京联通演示源'), findsOneWidget);

    await tester.tap(find.text('载入北京联通演示源'));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();

    expect(appController.errorBanner, isEmpty);
    expect(appController.allChannels, isNotEmpty,
        reason: 'syncStatus=${appController.syncStatus}, subs=${appController.subscriptions.length}, active=${appController.activeSubscription?.id}, isSyncing=${appController.isSyncing}');
    expect(find.textContaining('离线演示 · 纯直播模式'), findsOneWidget);

    final firstChannelName = appController.playback.currentChannel?.name;

    // Open dual-pane channel drawer via keyboard 'L'
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.pumpAndSettle();
    expect(find.text('BRTV 北京卫视 4K'), findsOneWidget);

    // Switch channel
    await tester.tap(find.text('BRTV 北京卫视 4K'));
    await tester.pumpAndSettle();
    expect(appController.playback.currentChannel?.name, 'BRTV 北京卫视 4K');

    // Close drawer and recall previous channel via Backspace
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pumpAndSettle();
    expect(appController.playback.currentChannel?.name, firstChannelName);

    // Toggle favorite via 'F'
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pumpAndSettle();
    expect(appController.allChannels.first.isFavorite, isTrue);

    // Open quality switcher via 'Q'
    await tester.sendKeyEvent(LogicalKeyboardKey.keyQ);
    await tester.pumpAndSettle();
    expect(find.text('切换画质与线路'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    // Enter Cinema Hub via 'H'
    await tester.sendKeyEvent(LogicalKeyboardKey.keyH);
    await tester.pumpAndSettle();
    expect(find.text('频道墙'), findsWidgets);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyH);
    await tester.pumpAndSettle();
  });

  testWidgets('compact phone layout shows full-screen welcome when empty and 3 bottom tabs with channels', (tester) async {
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
    await tester.pump();

    expect(find.text('载入北京联通演示源'), findsOneWidget);

    await tester.tap(find.text('载入北京联通演示源'));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();

    expect(find.text('直播'), findsWidgets);
    expect(find.text('频道'), findsOneWidget);
    expect(find.text('更多'), findsOneWidget);
  });
}
