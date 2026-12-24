import 'package:material_ui/material_ui.dart';

/// Restrained Material 3 Tonal palette tokens inspired by Simple Live,
/// IPTVnator, my-tv-0, open-tv, mytv-android, and M3UAndroid.
class AppColors {
  const AppColors({
    required this.isDark,
    required this.surface,
    required this.surfaceLow,
    required this.surfaceContainer,
    required this.surfaceHigh,
    required this.surfaceHighest,
    required this.onSurface,
    required this.onSurfaceVar,
    required this.outlineVariant,
    required this.primary,
    required this.onPrimary,
    required this.primaryContainer,
    required this.onPrimaryContainer,
    required this.live,
    required this.online,
    required this.uhdGold,
    required this.overlay,
  });

  final bool isDark;
  final Color surface;
  final Color surfaceLow;
  final Color surfaceContainer;
  final Color surfaceHigh;
  final Color surfaceHighest;
  final Color onSurface;
  final Color onSurfaceVar;
  final Color outlineVariant;
  final Color primary;
  final Color onPrimary;
  final Color primaryContainer;
  final Color onPrimaryContainer;
  final Color live;
  final Color online;
  final Color uhdGold;
  final Color overlay;
}

/// Unified Material 3 Tonal design system supporting Dark and Light themes.
/// Video canvases always stay pure black (`Colors.black`) regardless of theme.
class AppTheme {
  AppTheme._();

  static const AppColors darkColors = AppColors(
    isDark: true,
    surface: Color(0xFF111317),
    surfaceLow: Color(0xFF16191F),
    surfaceContainer: Color(0xFF1C2027),
    surfaceHigh: Color(0xFF242933),
    surfaceHighest: Color(0xFF2C323E),
    onSurface: Color(0xFFE5E7EC),
    onSurfaceVar: Color(0xFF9AA2B1),
    outlineVariant: Color(0x14FFFFFF),
    primary: Color(0xFF9EC0E6),
    onPrimary: Color(0xFF0E243B),
    primaryContainer: Color(0xFF263B54),
    onPrimaryContainer: Color(0xFFD6E5F7),
    live: Color(0xFFE55C57),
    online: Color(0xFF3CC484),
    uhdGold: Color(0xFFDEB54E),
    overlay: Color(0xCC101114),
  );

  static const AppColors lightColors = AppColors(
    isDark: false,
    surface: Color(0xFFF7F8FA),
    surfaceLow: Color(0xFFFFFFFF),
    surfaceContainer: Color(0xFFEFF1F5),
    surfaceHigh: Color(0xFFE6E9EF),
    surfaceHighest: Color(0xFFDCE0E8),
    onSurface: Color(0xFF181B20),
    onSurfaceVar: Color(0xFF5A616D),
    outlineVariant: Color(0x1A181B20),
    primary: Color(0xFF355A82),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFFD7E4F3),
    onPrimaryContainer: Color(0xFF122E4B),
    live: Color(0xFFD9433E),
    online: Color(0xFF1F9D63),
    uhdGold: Color(0xFFB8862B),
    overlay: Color(0xCC101114),
  );

  static AppColors colorsOf(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark
        ? darkColors
        : lightColors;
  }

  // Backward-compatible static constants mapped to the restrained dark palette
  // so legacy secondary widgets keep compiling cleanly without visual neon bloat.
  static const Color bg = Color(0xFF111317);
  static const Color surface = Color(0xFF16191F);
  static const Color surfaceElevated = Color(0xFF1C2027);
  static const Color surfaceFocus = Color(0xFF242933);
  static const Color overlayBackdrop = Color(0xCC101114);

  static const Color border = Color(0x14FFFFFF);
  static const Color borderSubtle = Color(0x0FFFFFFF);
  static const Color borderStrong = Color(0x26FFFFFF);

  static const Color accent = Color(0xFF9EC0E6);
  static const Color accentSoft = Color(0xFF263B54);
  static const Color accentGlow = Color(0x339EC0E6);

  static const Color uhdGold = Color(0xFFDEB54E);
  static const Color uhdGoldSoft = Color(0x22DEB54E);
  static const Color hdCyan = Color(0xFF75B8DE);
  static const Color hdCyanSoft = Color(0x2075B8DE);
  static const Color sdSlate = Color(0xFF9AA2B1);

  static const Color liveRed = Color(0xFFE55C57);
  static const Color liveRedSoft = Color(0x22E55C57);
  static const Color catchupGreen = Color(0xFF3CC484);
  static const Color catchupGreenSoft = Color(0x223CC484);
  static const Color onlineGreen = Color(0xFF3CC484);
  static const Color onlineGreenSoft = Color(0x223CC484);
  static const Color warnAmber = Color(0xFFDEB54E);

  static const Color textPrimary = Color(0xFFE5E7EC);
  static const Color textSecondary = Color(0xFF9AA2B1);
  static const Color textMuted = Color(0xFF737C8C);

  static ThemeData dark() => _build(darkColors);
  static ThemeData light() => _build(lightColors);

  static ThemeData _build(AppColors c) {
    final scheme = ColorScheme(
      brightness: c.isDark ? Brightness.dark : Brightness.light,
      primary: c.primary,
      onPrimary: c.onPrimary,
      primaryContainer: c.primaryContainer,
      onPrimaryContainer: c.onPrimaryContainer,
      secondary: c.online,
      onSecondary: c.isDark ? const Color(0xFF062115) : Colors.white,
      secondaryContainer: c.surfaceHigh,
      onSecondaryContainer: c.onSurface,
      tertiary: c.uhdGold,
      onTertiary: c.isDark ? const Color(0xFF281E04) : Colors.white,
      error: c.live,
      onError: Colors.white,
      surface: c.surface,
      onSurface: c.onSurface,
      onSurfaceVariant: c.onSurfaceVar,
      outline: c.outlineVariant,
      outlineVariant: c.outlineVariant,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: scheme.brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: c.surface,
      canvasColor: c.surfaceLow,
      cardTheme: CardThemeData(
        color: c.surfaceLow,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: c.surfaceLow,
        foregroundColor: c.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      dividerTheme: DividerThemeData(
        color: c.outlineVariant,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surfaceContainer,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: c.primary, width: 1.4),
        ),
        labelStyle: TextStyle(color: c.onSurfaceVar, fontSize: 13),
        hintStyle: TextStyle(color: c.onSurfaceVar, fontSize: 13),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: c.primary,
          foregroundColor: c.onPrimary,
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.onSurface,
          side: BorderSide(color: c.outlineVariant),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: c.surfaceHighest,
        contentTextStyle: TextStyle(color: c.onSurface, fontSize: 13),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: c.primary,
        unselectedLabelColor: c.onSurfaceVar,
        indicatorColor: c.primary,
        dividerColor: c.outlineVariant,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.surfaceLow,
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: c.outlineVariant),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: c.surfaceLow,
        indicatorColor: c.primaryContainer,
        elevation: 0,
        height: 64,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? c.onSurface : c.onSurfaceVar,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 22,
            color: selected ? c.onPrimaryContainer : c.onSurfaceVar,
          );
        }),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return c.onPrimary;
          return c.onSurfaceVar;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return c.primary;
          return c.surfaceHigh;
        }),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: c.primary,
        inactiveTrackColor: c.surfaceHighest,
        thumbColor: c.primary,
        overlayColor: c.primaryContainer.withValues(alpha: 0.35),
        trackHeight: 3.5,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: c.surfaceContainer,
        selectedColor: c.primaryContainer,
        labelStyle: TextStyle(color: c.onSurface, fontSize: 12),
        side: BorderSide.none,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      ),
    );
  }
}
