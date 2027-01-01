import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lan_iptv_player/app.dart';
import 'package:lan_iptv_player/core/models/app_settings.dart';
import 'package:lan_iptv_player/core/models/channel.dart';
import 'package:lan_iptv_player/core/models/epg_program.dart';
import 'package:lan_iptv_player/core/models/playback_state.dart';
import 'package:lan_iptv_player/core/models/relay_config.dart';
import 'package:lan_iptv_player/core/models/subscription.dart';
import 'package:lan_iptv_player/core/platform/platform_bridge.dart';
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
  EngineState _state = const EngineState();

  void emitState(EngineState next) {
    _state = next;
    _ctrl.add(next);
  }

  @override
  EngineState get currentState => _state;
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
      'phone shell merges live tab and portrait player with 2 M3 tabs, inline quality picker, collapsible search, and Me mini bar',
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

    // Unified Live tab shows 2 bottom tabs and immediately displays video player
    expect(find.text('直播'), findsOneWidget);
    expect(find.text('我的'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('收藏'),
      ),
      findsNothing,
    );
    expect(find.byKey(const Key('portrait_player_tap_area')), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back_rounded), findsNothing);

    // Switch channel in-place without navigating away from Live tab
    final multiCh = appController.allChannels.firstWhere(
      (c) => c.sources.length >= 2,
    );
    await tester.tap(find.text(multiCh.name).first);
    await tester.pumpAndSettle();
    expect(appController.playback.currentChannel?.id, multiCh.id);
    expect(find.byKey(const Key('portrait_player_tap_area')), findsOneWidget);

    // Inline quality pill opens QualitySwitcherOverlay and switches source
    await tester.tap(find.byKey(const Key('portrait_quality_pill')));
    await tester.pumpAndSettle();
    expect(find.text('切换画质与线路'), findsOneWidget);
    final targetSrc = multiCh.sources.last;
    final targetLabel = targetSrc.label.isNotEmpty
        ? targetSrc.label
        : '线路 ${multiCh.sources.length}';
    await tester.tap(find.text(targetLabel).last);
    await tester.pumpAndSettle();
    expect(
      appController.playback.activeSourceIndex,
      multiCh.sources.length - 1,
    );
    expect(find.text('切换画质与线路'), findsNothing);

    // Collapsible search expands, filters channels, and cancel restores groups
    await tester.tap(find.byKey(const Key('live_search_toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('live_search_field')), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('live_search_field')),
      'BRTV 北京卫视 4K',
    );
    await tester.pumpAndSettle();
    expect(appController.searchQuery, 'BRTV 北京卫视 4K');
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('live_search_field')), findsNothing);
    expect(appController.searchQuery, isEmpty);

    // Switch to Me tab -> shows mini player bar with play/pause and returns to Live
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('me_mini_player_bar')), findsOneWidget);
    expect(find.byKey(const Key('mini_player_play_pause')), findsOneWidget);
    expect(find.textContaining(multiCh.name), findsWidgets);

    await tester.tap(find.byKey(const Key('me_mini_player_bar')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('portrait_player_tap_area')), findsOneWidget);
    expect(find.text('订阅与局域网网关'), findsNothing);
  });

  testWidgets(
      'portrait live idle state shows compact banner when channels exist without active playback',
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
        name: 'Idle Test Sub',
        url: 'http://192.168.1.1:5000/playlist.m3u',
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
          name: 'CCTV-1 综合',
          groupTitle: '央视',
          sources: const [
            ChannelSource(
              url: 'http://192.168.1.1:5000/live/1.ts',
              qualityTag: '1080P',
            ),
          ],
          sortOrder: 0,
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

    expect(find.byKey(const Key('portrait_idle_banner')), findsOneWidget);
    expect(find.text('选择一个频道开始观看'), findsOneWidget);
    expect(find.byKey(const Key('portrait_player_tap_area')), findsNothing);

    await tester.tap(
      find.descendant(
        of: find.byType(ListView),
        matching: find.text('CCTV-1 综合'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('portrait_idle_banner')), findsNothing);
    expect(find.byKey(const Key('portrait_player_tap_area')), findsOneWidget);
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

    // Controls start visible (no back button on unified Live tab)
    expect(find.byIcon(Icons.arrow_back_rounded), findsNothing);
    expect(
      find.byKey(const Key('portrait_play_pause_button')),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.fullscreen_rounded), findsOneWidget);

    // Controls auto-hide after 3.5s
    await tester.pump(const Duration(milliseconds: 3600));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('portrait_play_pause_button')), findsNothing);
    expect(find.byIcon(Icons.fullscreen_rounded), findsNothing);

    // Tap video area to show controls again
    await tester.tap(find.byKey(const Key('portrait_player_tap_area')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('portrait_play_pause_button')),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.fullscreen_rounded), findsOneWidget);

    // Controls auto-hide again after delay
    await tester.pump(const Duration(milliseconds: 3600));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('portrait_play_pause_button')), findsNothing);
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

  testWidgets(
      'phone landscape fullscreen quality button lists all resolutions directly',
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

    final multiCh = appController.allChannels.firstWhere(
      (c) => c.sources.length >= 2,
    );
    await appController.playChannel(multiCh);
    await tester.pumpAndSettle();

    // Enter landscape fullscreen directly from unified Live tab
    await tester.tap(find.byIcon(Icons.fullscreen_rounded));
    await tester.pump();
    tester.view.physicalSize = const Size(840, 420);
    await tester.pumpAndSettle();

    // Tap resolution button -> opens direct QualitySwitcherOverlay
    final firstTag = multiCh.sources.first.displayTag;
    final targetSrc = multiCh.sources.last;
    await tester.tap(find.text('$firstTag ▾'));
    await tester.pumpAndSettle();

    expect(find.text('切换画质与线路'), findsOneWidget);
    final targetLabel = targetSrc.label.isNotEmpty
        ? targetSrc.label
        : '线路 ${multiCh.sources.length}';
    await tester.tap(find.text(targetLabel).last);
    await tester.pumpAndSettle();

    expect(
      appController.playback.activeSourceIndex,
      multiCh.sources.length - 1,
    );
    expect(find.text('切换画质与线路'), findsNothing);
    // Still in landscape fullscreen
    expect(find.text('选台'), findsOneWidget);
  });

  testWidgets(
      'desktop fullscreen floating quality pill opens picker without exiting fullscreen',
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

    await tester.tap(find.text('载入北京联通演示源'));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();

    final multiCh = appController.allChannels.firstWhere(
      (c) => c.sources.length >= 2,
    );
    await appController.playChannel(multiCh);
    await tester.pumpAndSettle();

    // Enter fullscreen
    await tester.tap(find.byIcon(Icons.fullscreen_rounded));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.fullscreen_exit_rounded), findsOneWidget);

    // Click quality badge inside floating pill bar (the last match; first is inside demo video placeholder)
    await tester.tap(find.text(multiCh.sources.first.displayTag).last);
    await tester.pumpAndSettle();
    expect(find.text('切换画质与线路'), findsOneWidget);

    // Select last source directly
    final targetSrc = multiCh.sources.last;
    await tester.tap(find.text(targetSrc.label).last);
    await tester.pumpAndSettle();

    expect(
      appController.playback.activeSourceIndex,
      multiCh.sources.length - 1,
    );
    expect(find.text('切换画质与线路'), findsNothing);
    // Double-tap did not exit fullscreen
    expect(find.byIcon(Icons.fullscreen_exit_rounded), findsOneWidget);
  });

  testWidgets(
      'phone landscape quick drawer scrolls to active channel and recovers filter group',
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
        name: 'Test Sub',
        url: 'http://192.168.1.1:5000/playlist.m3u',
        isActive: true,
        isDemo: true,
      ),
    );
    final manyChannels = [
      for (var i = 1; i <= 40; i++)
        Channel(
          subscriptionId: subId,
          channelNumber: i,
          name: '频道-$i',
          groupTitle: i <= 20 ? '央视' : '卫视',
          sources: [
            ChannelSource(
              url: 'http://192.168.1.1:5000/live/$i.ts',
              qualityTag: '1080P',
            ),
          ],
          sortOrder: i - 1,
        ),
    ];
    await appController.db.replaceChannels(
      subscriptionId: subId,
      channels: manyChannels,
    );
    await appController.reloadSubscriptions();

    await tester.pumpWidget(
      LanTvApp(
        appController: appController,
        playbackController: appController.playback,
      ),
    );
    await tester.pumpAndSettle();

    final ch35 = appController.allChannels.firstWhere((c) => c.name == '频道-35');
    await appController.playChannel(ch35);
    // Select a different group so active channel is hidden by current filter
    appController.selectGroup('央视');
    await tester.pumpAndSettle();

    // Enter landscape fullscreen directly from unified Live tab
    await tester.tap(find.byIcon(Icons.fullscreen_rounded));
    await tester.pump();
    tester.view.physicalSize = const Size(840, 420);
    await tester.pumpAndSettle();

    // Open quick channel drawer -> recovers group and scrolls to 频道-35
    await tester.tap(find.text('选台'));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(ListView),
        matching: find.text('频道-35'),
      ),
      findsOneWidget,
    );
  });

  testWidgets(
      'TV leanback drawer automatically scrolls to active channel in a long list',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final appController = await _createAppController(tvModeOverride: true);
    addTearDown(() async {
      await appController.db.close();
      appController.playback.dispose();
    });

    final subId = await appController.subscriptionRepo.save(
      const Subscription(
        name: 'TV Sub',
        url: 'http://192.168.1.1:5000/playlist.m3u',
        isActive: true,
        isDemo: true,
      ),
    );
    final manyChannels = [
      for (var i = 1; i <= 40; i++)
        Channel(
          subscriptionId: subId,
          channelNumber: i,
          name: 'TV频道-$i',
          groupTitle: '全部直播',
          sources: [
            ChannelSource(
              url: 'http://192.168.1.1:5000/live/$i.ts',
              qualityTag: '1080P',
            ),
          ],
          sortOrder: i - 1,
        ),
    ];
    await appController.db.replaceChannels(
      subscriptionId: subId,
      channels: manyChannels,
    );
    await appController.reloadSubscriptions();

    final ch35 =
        appController.allChannels.firstWhere((c) => c.name == 'TV频道-35');
    await appController.playChannel(ch35);

    await tester.pumpWidget(
      LanTvApp(
        appController: appController,
        playbackController: appController.playback,
      ),
    );
    await tester.pumpAndSettle();

    // Open dual-pane drawer via 'L'
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.pumpAndSettle();

    expect(find.text('35 TV频道-35'), findsOneWidget);
  });

  test('saving or activating a subscription does not auto-play', () async {
    final appController = await _createAppController();
    addTearDown(() async {
      await appController.db.close();
      appController.playback.dispose();
    });

    final sub = const Subscription(
      name: 'Imported IPTV',
      url: 'http://192.168.2.1:5000/playlist.m3u',
      regionId: 'beijing_unicom',
      relayConfig: RelayConfig(
        relayType: RelayType.iptvManager,
        baseUrl: 'http://192.168.2.1:5000',
      ),
      isActive: true,
      isDemo: true,
    );
    await appController.saveAndSyncSubscription(
      sub,
      activate: true,
      syncNow: false,
    );
    final subId = appController.activeSubscription!.id!;
    await appController.db.replaceChannels(
      subscriptionId: subId,
      channels: [
        Channel(
          subscriptionId: subId,
          channelNumber: 1,
          name: 'CCTV-1',
          sources: const [
            ChannelSource(
              url: 'http://192.168.2.1:5000/live/1.ts',
              qualityTag: '1080P',
            ),
          ],
        ),
      ],
    );
    await appController.reloadSubscriptions();
    expect(appController.playback.currentChannel, isNull);

    await appController.activateSubscription(subId);
    expect(appController.playback.currentChannel, isNull);
  });

  testWidgets(
      'landscape persistent top-right clock stays visible after controls auto-hide and hides with drawer',
      (tester) async {
    tester.view.physicalSize = const Size(420, 840);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final appController = await _createAppController();
    addTearDown(() async {
      appController.dispose();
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

    // Enter landscape fullscreen
    await tester.tap(find.byIcon(Icons.fullscreen_rounded));
    await tester.pump();
    tester.view.physicalSize = const Size(840, 420);
    await tester.pumpAndSettle();

    expect(find.text('选台'), findsOneWidget);
    expect(find.byKey(const Key('landscape_persistent_clock')), findsOneWidget);

    // Wait for controls to auto-hide; clock must remain visible
    await tester.pump(const Duration(milliseconds: 3600));
    await tester.pumpAndSettle();
    expect(find.text('选台'), findsNothing);
    expect(find.byKey(const Key('landscape_persistent_clock')), findsOneWidget);

    // Tap to show controls and open quick drawer -> clock hides so drawer stays clean
    await tester.tap(find.byKey(const Key('landscape_player_tap_area')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('选台'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('landscape_persistent_clock')), findsNothing);
  });

  testWidgets(
      'PiP mode renders pure video without overlays and restores player cleanly on exit',
      (tester) async {
    PlatformBridge.resetCache();
    addTearDown(PlatformBridge.resetCache);
    tester.view.physicalSize = const Size(420, 840);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final appController = await _createAppController();
    addTearDown(() async {
      appController.dispose();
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

    // Enter landscape fullscreen
    await tester.tap(find.byIcon(Icons.fullscreen_rounded));
    await tester.pump();
    tester.view.physicalSize = const Size(840, 420);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('landscape_persistent_clock')), findsOneWidget);

    // Simulate entering Android PiP (landscape small window)
    PlatformBridge.isInPipMode.value = true;
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('landscape_persistent_clock')), findsNothing);
    expect(find.text('选台'), findsNothing);

    // Simulate exiting Android PiP back to fullscreen
    PlatformBridge.isInPipMode.value = false;
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('landscape_persistent_clock')), findsOneWidget);
    expect(find.text('选台'), findsOneWidget);
  });

  testWidgets(
      'tapping notification on phone Me tab switches back to Live tab with video player',
      (tester) async {
    PlatformBridge.resetCache();
    addTearDown(PlatformBridge.resetCache);
    tester.view.physicalSize = const Size(420, 840);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final appController = await _createAppController();
    addTearDown(() async {
      appController.dispose();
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

    // Switch to Me tab so player is not visible
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    expect(find.text('订阅与局域网网关'), findsOneWidget);
    expect(find.byKey(const Key('portrait_player_tap_area')), findsNothing);

    PlatformBridge.requestOpenPlayer();
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('portrait_player_tap_area')), findsOneWidget);
    expect(find.text('订阅与局域网网关'), findsNothing);
    expect(PlatformBridge.hasPendingOpenPlayer, isFalse);
  });

  testWidgets(
      'tapping notification while on SettingsScreen pops route and enters portrait playback',
      (tester) async {
    PlatformBridge.resetCache();
    addTearDown(PlatformBridge.resetCache);
    tester.view.physicalSize = const Size(420, 840);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final appController = await _createAppController();
    addTearDown(() async {
      appController.dispose();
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

    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('系统设置'));
    await tester.pumpAndSettle();
    expect(find.text('系统设置'), findsWidgets);
    expect(find.byKey(const Key('portrait_player_tap_area')), findsNothing);

    PlatformBridge.requestOpenPlayer();
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('portrait_player_tap_area')), findsOneWidget);
    expect(find.text('订阅与局域网网关'), findsNothing);
    expect(PlatformBridge.hasPendingOpenPlayer, isFalse);
  });

  testWidgets(
      'tapping notification while in landscape fullscreen preserves landscape fullscreen',
      (tester) async {
    PlatformBridge.resetCache();
    addTearDown(PlatformBridge.resetCache);
    tester.view.physicalSize = const Size(420, 840);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final appController = await _createAppController();
    addTearDown(() async {
      appController.dispose();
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

    await tester.tap(find.byIcon(Icons.fullscreen_rounded));
    await tester.pump();
    tester.view.physicalSize = const Size(840, 420);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('landscape_player_tap_area')), findsOneWidget);
    expect(find.text('选台'), findsOneWidget);

    PlatformBridge.requestOpenPlayer();
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('landscape_player_tap_area')), findsOneWidget);
    expect(find.text('选台'), findsOneWidget);
    expect(PlatformBridge.hasPendingOpenPlayer, isFalse);
  });

  testWidgets(
      'pending notification open-player request queued before mount opens player directly',
      (tester) async {
    PlatformBridge.resetCache();
    addTearDown(PlatformBridge.resetCache);
    tester.view.physicalSize = const Size(420, 840);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final appController = await _createAppController();
    addTearDown(() async {
      appController.dispose();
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

    // Queue cold-start notification tap before channels exist / PhoneLiveShell mounts.
    PlatformBridge.requestOpenPlayer();
    expect(PlatformBridge.hasPendingOpenPlayer, isTrue);

    await tester.tap(find.text('载入北京联通演示源'));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('portrait_player_tap_area')), findsOneWidget);
    expect(find.text('订阅与局域网网关'), findsNothing);
    expect(PlatformBridge.hasPendingOpenPlayer, isFalse);
  });

  testWidgets(
      'favorite toggle syncs playback currentChannel and supports double toggle on desktop and phone',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final appController = await _createAppController();
    addTearDown(() async {
      appController.dispose();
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

    // Toggle favorite on -> both allChannels and playback.currentChannel update
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pumpAndSettle();
    expect(appController.playback.currentChannel?.isFavorite, isTrue);
    expect(
      appController.allChannels
          .firstWhere((c) => c.id == appController.playback.currentChannel?.id)
          .isFavorite,
      isTrue,
    );

    // Toggle favorite off via keyF again (stale currentChannel bug regression)
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pumpAndSettle();
    expect(appController.playback.currentChannel?.isFavorite, isFalse);
    expect(
      appController.allChannels
          .firstWhere((c) => c.id == appController.playback.currentChannel?.id)
          .isFavorite,
      isFalse,
    );

    // Repeat on phone layout via portrait star button
    tester.view.physicalSize = const Size(420, 840);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('收藏频道').first);
    await tester.pumpAndSettle();
    expect(appController.playback.currentChannel?.isFavorite, isTrue);
    await tester.tap(find.byTooltip('取消收藏').first);
    await tester.pumpAndSettle();
    expect(appController.playback.currentChannel?.isFavorite, isFalse);
  });

  testWidgets(
      'desktop E shortcut and sidebar tab open EPG drawer with programs',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final appController = await _createAppController();
    addTearDown(() async {
      appController.dispose();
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

    expect(find.byKey(const Key('desktop_sidebar_epg_tab')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('epg_refresh_button')), findsOneWidget);
    expect(appController.selectedChannelPrograms, isNotEmpty);
    expect(find.text('今天'), findsOneWidget);

    // Toggle back to channels list with E
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('epg_refresh_button')), findsNothing);
    expect(find.text('BRTV 北京卫视 4K'), findsOneWidget);

    // Also works via tab tap
    await tester.tap(find.byKey(const Key('desktop_sidebar_epg_tab')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('epg_refresh_button')), findsOneWidget);
  });

  testWidgets(
      'phone portrait EPG button opens bottom sheet with programs',
      (tester) async {
    tester.view.physicalSize = const Size(420, 840);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final appController = await _createAppController();
    addTearDown(() async {
      appController.dispose();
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

    expect(find.byKey(const Key('portrait_epg_button')), findsOneWidget);
    await tester.tap(find.byKey(const Key('portrait_epg_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('epg_refresh_button')), findsOneWidget);
    expect(find.text('今天'), findsOneWidget);
    expect(appController.selectedChannelPrograms, isNotEmpty);
  });

  testWidgets(
      'TV leanback E shortcut opens and closes EPG overlay',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final appController = await _createAppController(tvModeOverride: true);
    addTearDown(() async {
      appController.dispose();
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

    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('epg_refresh_button')), findsOneWidget);
    expect(find.text('今天'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('epg_refresh_button')), findsNothing);
  });

  test('currentProgramFor never returns an expired program', () async {
    final appController = await _createAppController();
    addTearDown(() async {
      appController.dispose();
      await appController.db.close();
      appController.playback.dispose();
    });

    final subId = await appController.subscriptionRepo.save(
      const Subscription(
        name: 'EPG Expiry Test',
        url: 'http://192.168.1.1:5000/playlist.m3u',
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
          name: 'CCTV-1',
          groupTitle: '央视',
          tvgId: 'CCTV1',
          sources: const [
            ChannelSource(url: 'http://192.168.1.1:5000/live/1.ts'),
          ],
        ),
      ],
    );
    final ch = (await appController.db.getChannels(subId)).single;
    await appController.db.updateChannelEpgMatches(subId, {ch.id!: 'CCTV1'});
    final now = DateTime.now().toUtc();
    await appController.db.insertEpgProgramsBatch([
      EpgProgram(
        subscriptionId: subId,
        epgChannelId: 'CCTV1',
        title: '即将结束的节目',
        startUtc: now.subtract(const Duration(minutes: 30)),
        endUtc: now.add(const Duration(milliseconds: 120)),
      ),
    ]);
    await appController.reloadSubscriptions();
    expect(appController.currentProgramFor(ch)?.title, '即将结束的节目');

    await Future<void>.delayed(const Duration(milliseconds: 220));
    expect(appController.currentProgramFor(ch), isNull);
  });

  testWidgets(
      'desktop buffering pill hides immediately when fatal error arrives even if isBuffering stays true',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = await AppDatabase.openInMemory();
    final stubEngine = _StubEngine();
    final playback = IptvPlaybackController(
      engine: stubEngine,
      enableWakelock: false,
    );
    final appController = AppController(
      db: db,
      subscriptionRepo: SubscriptionRepository(db: db),
      settingsRepo: SettingsRepository(prefs),
      playback: playback,
      autoDetectPlatformTv: false,
    );
    addTearDown(() async {
      appController.dispose();
      await db.close();
      playback.dispose();
      await stubEngine.dispose();
    });

    final subId = await appController.subscriptionRepo.save(
      const Subscription(
        name: 'LAN Sub',
        url: 'http://192.168.2.1:5002/playlist.m3u',
        isActive: true,
        isDemo: false,
      ),
    );
    await appController.db.replaceChannels(
      subscriptionId: subId,
      channels: [
        Channel(
          subscriptionId: subId,
          channelNumber: 1,
          name: 'CCTV-6电影',
          groupTitle: '央视',
          sources: const [
            ChannelSource(url: 'http://192.168.2.1:5000/live/1.ts'),
          ],
        ),
      ],
    );
    await appController.reloadSubscriptions();
    await appController.playChannel(appController.allChannels.first);

    await tester.pumpWidget(
      LanTvApp(
        appController: appController,
        playbackController: appController.playback,
      ),
    );
    await tester.pump();

    // Emit buffering state and wait past the 350ms anti-flicker delay.
    // Use bounded pump() because CircularProgressIndicator animates continuously.
    stubEngine.emitState(const EngineState(isBuffering: true));
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('正在缓冲直播流…'), findsOneWidget);

    // Emit fatal error while keeping isBuffering: true.
    stubEngine.emitState(
      const EngineState(
        isBuffering: true,
        errorMessage:
            'tcp: Connection to tcp://192.168.2.1:5000 failed: Connection refused',
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('正在缓冲直播流…'), findsNothing);
    expect(
      find.text('连接被拒绝，请确认 IPTV Manager / rtp2httpd 服务正在运行'),
      findsOneWidget,
    );
  });
}
