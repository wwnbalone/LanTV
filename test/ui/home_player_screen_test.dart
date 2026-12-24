import 'dart:async';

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

Future<AppController> _createAppController({bool? tvModeOverride}) async {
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
  );
  if (tvModeOverride != null) {
    await app.updateSettings(
      app.settings.copyWith(tvModeOverride: tvModeOverride),
    );
  }
  return app;
}

void main() {
  testWidgets(
      'desktop workbench loads demo, switches channel, opens Ctrl+K palette, recalls previous, favorites, toggles quality/sidebar/theme',
      (tester) async {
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
    expect(appController.allChannels, isNotEmpty);
    expect(find.textContaining('离线演示 · 纯直播模式'), findsOneWidget);
    expect(find.text('Ctrl+K'), findsOneWidget);

    final firstChannelName = appController.playback.currentChannel?.name;

    // Right sidebar is visible by default; switch channel directly
    expect(find.text('BRTV 北京卫视 4K'), findsOneWidget);
    await tester.tap(find.text('BRTV 北京卫视 4K'));
    await tester.pumpAndSettle();
    expect(appController.playback.currentChannel?.name, 'BRTV 北京卫视 4K');

    // Recall previous channel via Backspace
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pumpAndSettle();
    expect(appController.playback.currentChannel?.name, firstChannelName);

    // Toggle favorite via 'F'
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pumpAndSettle();
    expect(appController.allChannels.first.isFavorite, isTrue);

    // Open Command Palette via '/'
    await tester.sendKeyEvent(LogicalKeyboardKey.slash);
    await tester.pumpAndSettle();
    expect(find.text('ESC'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    // Open quality switcher via 'Q'
    await tester.sendKeyEvent(LogicalKeyboardKey.keyQ);
    await tester.pumpAndSettle();
    expect(find.text('切换画质与线路'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    // Collapse and re-expand sidebar via 'L'
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.pumpAndSettle();
    expect(find.text('BRTV 北京卫视 4K'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.pumpAndSettle();

    // Toggle light/dark theme via top bar button
    await tester.tap(find.byIcon(Icons.light_mode_rounded));
    await tester.pumpAndSettle();
    expect(appController.settings.themeModePref, AppThemeModePref.light);

    // Verify default official M3 baseline seed and switching to Google Blue
    expect(appController.settings.colorSeed, AppColorSeed.m3Baseline);
    await appController.updateSettings(
      appController.settings.copyWith(colorSeed: AppColorSeed.googleBlue),
    );
    await tester.pumpAndSettle();
    expect(appController.settings.colorSeed, AppColorSeed.googleBlue);
  });

  testWidgets(
      'phone shell shows browse home with 3 M3 tabs, navigates to portrait player and back to mini player',
      (tester) async {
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

    expect(find.text('直播'), findsOneWidget);
    expect(find.text('收藏'), findsWidgets);
    expect(find.text('我的'), findsOneWidget);
    expect(find.textContaining('继续观看'), findsOneWidget);

    // Tap a channel to enter portrait player
    await tester.tap(find.text('BRTV 北京卫视 4K').first);
    await tester.pumpAndSettle();
    expect(appController.playback.currentChannel?.name, 'BRTV 北京卫视 4K');
    expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);

    // Return to browse home
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pumpAndSettle();
    expect(find.textContaining('继续观看 · BRTV 北京卫视 4K'), findsOneWidget);
  });

  testWidgets(
      'portrait player controls auto-hide after delay and toggle back on tap',
      (tester) async {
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

    await tester.tap(find.text('载入北京联通演示源'));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();

    await tester.tap(find.text('BRTV 北京卫视 4K').first);
    await tester.pumpAndSettle();

    // Controls start visible
    expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);
    expect(find.byIcon(Icons.fullscreen_rounded), findsOneWidget);

    // Controls auto-hide after 3.5s
    await tester.pump(const Duration(milliseconds: 3600));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.arrow_back_rounded), findsNothing);
    expect(find.byIcon(Icons.fullscreen_rounded), findsNothing);

    // Tap video area to show controls again
    await tester.tap(find.byKey(const Key('portrait_player_tap_area')));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);
    expect(find.byIcon(Icons.fullscreen_rounded), findsOneWidget);

    // Controls auto-hide again after delay
    await tester.pump(const Duration(milliseconds: 3600));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.arrow_back_rounded), findsNothing);
    expect(find.byIcon(Icons.fullscreen_rounded), findsNothing);
  });

  testWidgets(
      'manual landscape fullscreen survives rotation without switching to desktop shell',
      (tester) async {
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

    await tester.tap(find.text('载入北京联通演示源'));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();

    await tester.tap(find.text('BRTV 北京卫视 4K').first);
    await tester.pumpAndSettle();

    // Enter landscape fullscreen manually and rotate viewport to landscape
    await tester.tap(find.byIcon(Icons.fullscreen_rounded));
    await tester.pump();
    tester.view.physicalSize = const Size(840, 420);
    await tester.pumpAndSettle();

    expect(find.text('选台'), findsOneWidget);
    expect(find.text('Ctrl+K'), findsNothing);

    // Landscape controls auto-hide and reappear on tap
    await tester.pump(const Duration(milliseconds: 3600));
    await tester.pumpAndSettle();
    expect(find.text('选台'), findsNothing);

    await tester.tap(find.byKey(const Key('landscape_player_tap_area')));
    await tester.pumpAndSettle();
    expect(find.text('选台'), findsOneWidget);

    // Exit fullscreen and return to portrait viewport
    await tester.tap(find.byIcon(Icons.fullscreen_exit_rounded));
    await tester.pump();
    tester.view.physicalSize = const Size(420, 840);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.fullscreen_rounded), findsOneWidget);
    expect(find.text('选台'), findsNothing);
  });

  testWidgets(
      'sensor rotation enters landscape fullscreen and returns to portrait player',
      (tester) async {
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

    await tester.tap(find.text('载入北京联通演示源'));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();

    await tester.tap(find.text('BRTV 北京卫视 4K').first);
    await tester.pumpAndSettle();

    // Rotate device to landscape
    tester.view.physicalSize = const Size(840, 420);
    await tester.pumpAndSettle();
    expect(find.text('选台'), findsOneWidget);
    expect(find.text('Ctrl+K'), findsNothing);

    // Rotate device back to portrait
    tester.view.physicalSize = const Size(420, 840);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.fullscreen_rounded), findsOneWidget);
    expect(find.text('选台'), findsNothing);
  });

  testWidgets(
      'TV leanback shell opens dual-pane drawer with OK/Enter and switches channel',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final appController = await _createAppController(tvModeOverride: true);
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

    await tester.tap(find.text('载入北京联通演示源'));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();

    // TV opens full-bleed playback; press 'L' to open dual-pane drawer
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.pumpAndSettle();
    expect(find.text('↑↓ 换台 · ←→ 切画质'), findsOneWidget);
    expect(find.text('长按 OK 收藏 · 0-9 直达'), findsOneWidget);

    // Switch channel from drawer
    await tester.tap(find.textContaining('BRTV 北京卫视 4K'));
    await tester.pumpAndSettle();
    expect(appController.playback.currentChannel?.name, 'BRTV 北京卫视 4K');
  });
}
