import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'core/models/app_settings.dart';
import 'core/player/iptv_playback_controller.dart';
import 'ui/screens/home_player_screen.dart';
import 'ui/state/app_controller.dart';
import 'ui/theme/app_theme.dart';

/// Root widget configuring Providers and dual Material 3 Tonal themes.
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
      child: Selector<AppController, AppThemeModePref>(
        selector: (_, c) => c.settings.themeModePref,
        builder: (_, pref, _) => MaterialApp(
          title: 'LanTV',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: _toThemeMode(pref),
          home: const HomePlayerScreen(),
        ),
      ),
    );
  }
}
