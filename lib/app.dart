import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'core/models/app_settings.dart';
import 'core/player/iptv_playback_controller.dart';
import 'ui/screens/home_player_screen.dart';
import 'ui/state/app_controller.dart';
import 'ui/theme/app_theme.dart';

/// Root widget configuring Providers, official Material 3 `ColorScheme.fromSeed`
/// themes (with Android 12+ wallpaper dynamic color), and edge-to-edge overlays.
class LanTvApp extends StatelessWidget {
  const LanTvApp({
    super.key,
    required this.appController,
    required this.playbackController,
  });

  final AppController appController;
  final IptvPlaybackController playbackController;

  ThemeMode _toThemeMode(AppThemeModePref pref) => switch (pref) {
        AppThemeModePref.dark => ThemeMode.dark,
        AppThemeModePref.light => ThemeMode.light,
        AppThemeModePref.system => ThemeMode.system,
      };

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AppController>.value(value: appController),
        ChangeNotifierProvider<IptvPlaybackController>.value(
          value: playbackController,
        ),
      ],
      child: Selector<AppController,
          (AppThemeModePref, AppColorSeed, Color?, AppSurfaceMaterial)>(
        selector: (_, c) => (
          c.settings.themeModePref,
          c.settings.colorSeed,
          c.dynamicSeedColor,
          c.settings.surfaceMaterial,
        ),
        builder: (_, themePref, _) {
          final (modePref, seed, dynamicSeedColor, surfaceMaterial) = themePref;
          return MaterialApp(
            title: 'LanTV',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(seed, dynamicSeedColor, surfaceMaterial),
            darkTheme: AppTheme.dark(seed, dynamicSeedColor, surfaceMaterial),
            themeMode: _toThemeMode(modePref),
            builder: (context, child) {
              final isDark = Theme.of(context).brightness == Brightness.dark;
              final iconBrightness =
                  isDark ? Brightness.light : Brightness.dark;
              final overlayStyle = SystemUiOverlayStyle(
                statusBarColor: Colors.transparent,
                systemNavigationBarColor: Colors.transparent,
                systemNavigationBarDividerColor: Colors.transparent,
                systemNavigationBarContrastEnforced: false,
                systemStatusBarContrastEnforced: false,
                statusBarIconBrightness: iconBrightness,
                systemNavigationBarIconBrightness: iconBrightness,
                statusBarBrightness:
                    isDark ? Brightness.dark : Brightness.light,
              );
              return AnnotatedRegion<SystemUiOverlayStyle>(
                value: overlayStyle,
                child: child ?? const SizedBox.shrink(),
              );
            },
            home: const HomePlayerScreen(),
          );
        },
      ),
    );
  }
}
