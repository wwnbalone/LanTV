import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lan_iptv_player/app.dart';
import 'package:lan_iptv_player/core/models/app_settings.dart';
import 'package:lan_iptv_player/core/models/playback_state.dart';
import 'package:lan_iptv_player/core/player/iptv_playback_controller.dart';
import 'package:lan_iptv_player/core/player/player_engine.dart';
import 'package:lan_iptv_player/data/db/app_database.dart';
import 'package:lan_iptv_player/data/repositories/settings_repository.dart';
import 'package:lan_iptv_player/data/repositories/subscription_repository.dart';
import 'package:lan_iptv_player/ui/screens/settings_screen.dart';
import 'package:lan_iptv_player/ui/state/app_controller.dart';
import 'package:lan_iptv_player/ui/theme/app_theme.dart';
import 'package:lan_iptv_player/ui/widgets/frosted_surface.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoopEngine implements PlayerEngine {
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

void main() {
  test('AppSettings serializes surfaceMaterial and defaults legacy maps to frosted', () {
    const def = AppSettings();
    expect(def.surfaceMaterial, AppSurfaceMaterial.frosted);

    final solid = def.copyWith(surfaceMaterial: AppSurfaceMaterial.solid);
    final decoded = AppSettings.fromJson(solid.toJson());
    expect(decoded.surfaceMaterial, AppSurfaceMaterial.solid);

    final legacy = AppSettings.fromMap(const {'themeModePref': 'light'});
    expect(legacy.surfaceMaterial, AppSurfaceMaterial.frosted);
    expect(legacy.themeModePref, AppThemeModePref.light);
  });

  testWidgets('FrostedSurface renders BackdropFilter only when frosted and motion enabled', (tester) async {
    Future<void> pumpSurface({
      required AppSurfaceMaterial material,
      bool disableAnimations = false,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(
            AppColorSeed.m3Baseline,
            null,
            material,
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: disableAnimations,
            ),
            child: child ?? const SizedBox.shrink(),
          ),
          home: const Scaffold(
            body: FrostedSurface(
              child: Text('LanTV'),
            ),
          ),
        ),
      );
    }

    await pumpSurface(material: AppSurfaceMaterial.frosted);
    expect(find.byType(BackdropFilter), findsOneWidget);

    await pumpSurface(material: AppSurfaceMaterial.solid);
    await tester.pumpAndSettle();
    expect(find.byType(BackdropFilter), findsNothing);

    await pumpSurface(
      material: AppSurfaceMaterial.frosted,
      disableAnimations: true,
    );
    await tester.pumpAndSettle();
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('SettingsScreen switches surfaceMaterial and persists on AppController', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = await AppDatabase.openInMemory();
    final playback = IptvPlaybackController(
      engine: _NoopEngine(),
      enableWakelock: false,
    );
    final app = AppController(
      db: db,
      subscriptionRepo: SubscriptionRepository(db: db),
      settingsRepo: SettingsRepository(prefs),
      playback: playback,
      autoDetectPlatformTv: false,
    );
    addTearDown(() async {
      await db.close();
      playback.dispose();
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AppController>.value(value: app),
          ChangeNotifierProvider<IptvPlaybackController>.value(value: playback),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(AppColorSeed.m3Baseline, null, app.settings.surfaceMaterial),
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('界面材质'), findsOneWidget);
    expect(app.settings.surfaceMaterial, AppSurfaceMaterial.frosted);

    await tester.tap(find.text('纯净实底'));
    await tester.pumpAndSettle();
    expect(app.settings.surfaceMaterial, AppSurfaceMaterial.solid);

    await tester.tap(find.text('柔和毛玻璃'));
    await tester.pumpAndSettle();
    expect(app.settings.surfaceMaterial, AppSurfaceMaterial.frosted);
  });

  testWidgets('LanTvApp updates ThemeExtension material and desktop SlidingPillSegment toggles EPG', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = await AppDatabase.openInMemory();
    final playback = IptvPlaybackController(
      engine: _NoopEngine(),
      enableWakelock: false,
    );
    final app = AppController(
      db: db,
      subscriptionRepo: SubscriptionRepository(db: db),
      settingsRepo: SettingsRepository(prefs),
      playback: playback,
      autoDetectPlatformTv: false,
    );
    addTearDown(() async {
      await db.close();
      playback.dispose();
    });

    await tester.pumpWidget(
      LanTvApp(appController: app, playbackController: playback),
    );
    await tester.pump();
    await tester.tap(find.text('载入北京联通演示源'));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();

    expect(find.byType(SlidingPillSegment<bool>), findsOneWidget);
    await tester.tap(find.byKey(const Key('desktop_sidebar_epg_tab')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('epg_refresh_button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('desktop_sidebar_channels_tab')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('epg_refresh_button')), findsNothing);
  });
}
