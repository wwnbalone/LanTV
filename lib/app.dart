import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'core/player/iptv_playback_controller.dart';
import 'ui/screens/home_player_screen.dart';
import 'ui/state/app_controller.dart';
import 'ui/theme/app_theme.dart';

/// Root widget configuring Providers and dark broadcast theme.
class LanTvApp extends StatelessWidget {
  const LanTvApp({
    super.key,
    required this.appController,
    required this.playbackController,
  });

  final AppController appController;
  final IptvPlaybackController playbackController;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AppController>.value(value: appController),
        ChangeNotifierProvider<IptvPlaybackController>.value(
          value: playbackController,
        ),
      ],
      child: MaterialApp(
        title: 'LanTV',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark(),
        home: const HomePlayerScreen(),
      ),
    );
  }
}
