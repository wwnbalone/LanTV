import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/player/iptv_playback_controller.dart';
import 'core/player/media_kit_player_engine.dart';
import 'data/db/app_database.dart';
import 'data/repositories/settings_repository.dart';
import 'data/repositories/subscription_repository.dart';
import 'ui/state/app_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (!kIsWeb && Platform.isAndroid) {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  // Strict memory budget for logo decoding / caching (keeps RAM low on TV boxes).
  PaintingBinding.instance.imageCache.maximumSizeBytes = 30 << 20;
  PaintingBinding.instance.imageCache.maximumSize = 150;

  MediaKit.ensureInitialized();

  final prefs = await SharedPreferences.getInstance();
  final db = await AppDatabase.open();
  final settingsRepo = SettingsRepository(prefs);
  final subscriptionRepo = SubscriptionRepository(db: db);
  final engine = MediaKitPlayerEngine();
  final playback = IptvPlaybackController(engine: engine);
  final appController = AppController(
    db: db,
    subscriptionRepo: subscriptionRepo,
    settingsRepo: settingsRepo,
    playback: playback,
  );

  runApp(
    LanTvApp(
      appController: appController,
      playbackController: playback,
    ),
  );

  // Initialize DB & resume last channel after first frame renders.
  await appController.initialize();
}
