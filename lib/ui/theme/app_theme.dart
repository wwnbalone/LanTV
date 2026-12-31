import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../../core/models/app_settings.dart';

/// Semantic frosted-glass and optical highlight tokens derived from the active
/// Material 3 [ColorScheme] and user-selected [AppSurfaceMaterial].
class AppGlassTokens extends ThemeExtension<AppGlassTokens> {
  const AppGlassTokens({
    required this.material,
    required this.surfaceGlass,
    required this.frostedDock,
    required this.frostedOverlay,
    required this.darkVideoGlass,
    required this.topHighlight,
    required this.darkVideoTopHighlight,
    required this.hairline,
    required this.darkVideoHairline,
    required this.overlayScrim,
    required this.dockBlurSigma,
    required this.overlayBlurSigma,
  });

  final AppSurfaceMaterial material;
  final Color surfaceGlass;
  final Color frostedDock;
  final Color frostedOverlay;
  final Color darkVideoGlass;
  final Color topHighlight;
  final Color darkVideoTopHighlight;
  final Color hairline;
  final Color darkVideoHairline;
  final Color overlayScrim;
  final double dockBlurSigma;
  final double overlayBlurSigma;

  factory AppGlassTokens.fromScheme(
    ColorScheme scheme,
    AppSurfaceMaterial material,
  ) {
    final isDark = scheme.brightness == Brightness.dark;
    final isFrosted = material == AppSurfaceMaterial.frosted;
    return AppGlassTokens(
      material: material,
      surfaceGlass: isFrosted
          ? scheme.surfaceContainerLow.withValues(alpha: isDark ? 0.88 : 0.94)
          : scheme.surfaceContainerLow,
      frostedDock: isFrosted
          ? scheme.surfaceContainer.withValues(alpha: isDark ? 0.70 : 0.80)
          : scheme.surfaceContainer,
      frostedOverlay: isFrosted
          ? scheme.surfaceContainerLow.withValues(alpha: isDark ? 0.78 : 0.88)
          : scheme.surfaceContainerLow,
      darkVideoGlass: isFrosted
          ? const Color(0xB3141218)
          : const Color(0xDE141218),
      topHighlight: isDark
          ? scheme.onSurface.withValues(alpha: 0.16)
          : Colors.white.withValues(alpha: 0.85),
      darkVideoTopHighlight: Colors.white.withValues(alpha: 0.22),
      hairline: isDark
          ? scheme.onSurface.withValues(alpha: 0.10)
          : scheme.outlineVariant.withValues(alpha: 0.60),
      darkVideoHairline: Colors.white.withValues(alpha: 0.14),
      overlayScrim: Colors.black.withValues(alpha: isDark ? 0.54 : 0.34),
      dockBlurSigma: 16.0,
      overlayBlurSigma: 22.0,
    );
  }

  @override
  AppGlassTokens copyWith({
    AppSurfaceMaterial? material,
    Color? surfaceGlass,
    Color? frostedDock,
    Color? frostedOverlay,
    Color? darkVideoGlass,
    Color? topHighlight,
    Color? darkVideoTopHighlight,
    Color? hairline,
    Color? darkVideoHairline,
    Color? overlayScrim,
    double? dockBlurSigma,
    double? overlayBlurSigma,
  }) {
    return AppGlassTokens(
      material: material ?? this.material,
      surfaceGlass: surfaceGlass ?? this.surfaceGlass,
      frostedDock: frostedDock ?? this.frostedDock,
      frostedOverlay: frostedOverlay ?? this.frostedOverlay,
      darkVideoGlass: darkVideoGlass ?? this.darkVideoGlass,
      topHighlight: topHighlight ?? this.topHighlight,
      darkVideoTopHighlight:
          darkVideoTopHighlight ?? this.darkVideoTopHighlight,
      hairline: hairline ?? this.hairline,
      darkVideoHairline: darkVideoHairline ?? this.darkVideoHairline,
      overlayScrim: overlayScrim ?? this.overlayScrim,
      dockBlurSigma: dockBlurSigma ?? this.dockBlurSigma,
      overlayBlurSigma: overlayBlurSigma ?? this.overlayBlurSigma,
    );
  }

  @override
  AppGlassTokens lerp(covariant ThemeExtension<AppGlassTokens>? other, double t) {
    if (other is! AppGlassTokens) return this;
    return AppGlassTokens(
      material: t < 0.5 ? material : other.material,
      surfaceGlass: Color.lerp(surfaceGlass, other.surfaceGlass, t) ?? surfaceGlass,
      frostedDock: Color.lerp(frostedDock, other.frostedDock, t) ?? frostedDock,
      frostedOverlay:
          Color.lerp(frostedOverlay, other.frostedOverlay, t) ?? frostedOverlay,
      darkVideoGlass:
          Color.lerp(darkVideoGlass, other.darkVideoGlass, t) ?? darkVideoGlass,
      topHighlight: Color.lerp(topHighlight, other.topHighlight, t) ?? topHighlight,
      darkVideoTopHighlight: Color.lerp(
            darkVideoTopHighlight,
            other.darkVideoTopHighlight,
            t,
          ) ??
          darkVideoTopHighlight,
      hairline: Color.lerp(hairline, other.hairline, t) ?? hairline,
      darkVideoHairline:
          Color.lerp(darkVideoHairline, other.darkVideoHairline, t) ??
              darkVideoHairline,
      overlayScrim: Color.lerp(overlayScrim, other.overlayScrim, t) ?? overlayScrim,
      dockBlurSigma: lerpDouble(dockBlurSigma, other.dockBlurSigma, t) ?? dockBlurSigma,
      overlayBlurSigma:
          lerpDouble(overlayBlurSigma, other.overlayBlurSigma, t) ??
              overlayBlurSigma,
    );
  }
}

/// Semantic wrapper over the official Material Design 3 `ColorScheme`
/// generated via `ColorScheme.fromSeed`. Keeps tonal surface hierarchy,
/// primary / secondary / tertiary harmony, and error roles strictly aligned
/// with the official M3 HCT algorithm.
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
    required this.secondary,
    required this.secondaryContainer,
    required this.onSecondaryContainer,
    required this.tertiary,
    required this.tertiaryContainer,
    required this.onTertiaryContainer,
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
  final Color secondary;
  final Color secondaryContainer;
  final Color onSecondaryContainer;
  final Color tertiary;
  final Color tertiaryContainer;
  final Color onTertiaryContainer;
  final Color live;
  final Color online;
  final Color uhdGold;
  final Color overlay;

  factory AppColors.fromScheme(ColorScheme scheme) {
    final isDark = scheme.brightness == Brightness.dark;
    return AppColors(
      isDark: isDark,
      surface: scheme.surface,
      surfaceLow: scheme.surfaceContainerLow,
      surfaceContainer: scheme.surfaceContainer,
      surfaceHigh: scheme.surfaceContainerHigh,
      surfaceHighest: scheme.surfaceContainerHighest,
      onSurface: scheme.onSurface,
      onSurfaceVar: scheme.onSurfaceVariant,
      outlineVariant: scheme.outlineVariant,
      primary: scheme.primary,
      onPrimary: scheme.onPrimary,
      primaryContainer: scheme.primaryContainer,
      onPrimaryContainer: scheme.onPrimaryContainer,
      secondary: scheme.secondary,
      secondaryContainer: scheme.secondaryContainer,
      onSecondaryContainer: scheme.onSecondaryContainer,
      tertiary: scheme.tertiary,
      tertiaryContainer: scheme.tertiaryContainer,
      onTertiaryContainer: scheme.onTertiaryContainer,
      live: scheme.error,
      online: isDark ? const Color(0xFF81C995) : const Color(0xFF1E8E3E),
      uhdGold: scheme.tertiary,
      overlay: const Color(0xCC141218),
    );
  }
}

/// Official Material Design 3 theme factory using `ColorScheme.fromSeed`.
/// Defaults to the official M3 Baseline seed (`#6750A4`) and supports switching
/// between 5 curated official M3 seed presets in Settings.
/// Video canvases always remain pure black (`Colors.black`).
class AppTheme {
  AppTheme._();

  // Official M3 baseline dark tokens retained for dark-video overlays and
  // backward-compatible references in legacy secondary widgets.
  static const AppColors darkColors = AppColors(
    isDark: true,
    surface: Color(0xFF141218),
    surfaceLow: Color(0xFF1D1B20),
    surfaceContainer: Color(0xFF211F26),
    surfaceHigh: Color(0xFF2B2930),
    surfaceHighest: Color(0xFF36343B),
    onSurface: Color(0xFFE6E0E9),
    onSurfaceVar: Color(0xFFCAC4D0),
    outlineVariant: Color(0xFF49454F),
    primary: Color(0xFFD0BCFF),
    onPrimary: Color(0xFF381E72),
    primaryContainer: Color(0xFF4F378B),
    onPrimaryContainer: Color(0xFFEADDFF),
    secondary: Color(0xFFCCC2DC),
    secondaryContainer: Color(0xFF4A4458),
    onSecondaryContainer: Color(0xFFE8DEF8),
    tertiary: Color(0xFFEFB8C8),
    tertiaryContainer: Color(0xFF633B48),
    onTertiaryContainer: Color(0xFFFFD8E4),
    live: Color(0xFFF2B8B5),
    online: Color(0xFF81C995),
    uhdGold: Color(0xFFEFB8C8),
    overlay: Color(0xCC141218),
  );

  static const AppColors lightColors = AppColors(
    isDark: false,
    surface: Color(0xFFFEF7FF),
    surfaceLow: Color(0xFFF7F2FA),
    surfaceContainer: Color(0xFFF3EDF7),
    surfaceHigh: Color(0xFFECE6F0),
    surfaceHighest: Color(0xFFE6E0E9),
    onSurface: Color(0xFF1D1B20),
    onSurfaceVar: Color(0xFF49454F),
    outlineVariant: Color(0xFFCAC4D0),
    primary: Color(0xFF6750A4),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFFEADDFF),
    onPrimaryContainer: Color(0xFF21005D),
    secondary: Color(0xFF625B71),
    secondaryContainer: Color(0xFFE8DEF8),
    onSecondaryContainer: Color(0xFF1D192B),
    tertiary: Color(0xFF7D5260),
    tertiaryContainer: Color(0xFFFFD8E4),
    onTertiaryContainer: Color(0xFF31111D),
    live: Color(0xFFB3261E),
    online: Color(0xFF1E8E3E),
    uhdGold: Color(0xFF7D5260),
    overlay: Color(0xCC141218),
  );

  static AppColors colorsOf(BuildContext context) {
    return AppColors.fromScheme(Theme.of(context).colorScheme);
  }

  static AppGlassTokens glassOf(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<AppGlassTokens>() ??
        AppGlassTokens.fromScheme(
          theme.colorScheme,
          AppSurfaceMaterial.frosted,
        );
  }

  // Backward-compatible static constants mapped to the official M3 baseline dark scheme.
  static const Color bg = Color(0xFF141218);
  static const Color surface = Color(0xFF1D1B20);
  static const Color surfaceElevated = Color(0xFF211F26);
  static const Color surfaceFocus = Color(0xFF2B2930);
  static const Color overlayBackdrop = Color(0xCC141218);

  static const Color border = Color(0xFF49454F);
  static const Color borderSubtle = Color(0x1FFFFFFF);
  static const Color borderStrong = Color(0xFF938F99);

  static const Color accent = Color(0xFFD0BCFF);
  static const Color accentSoft = Color(0xFF4F378B);
  static const Color accentGlow = Color(0x33D0BCFF);

  static const Color uhdGold = Color(0xFFEFB8C8);
  static const Color uhdGoldSoft = Color(0xFF633B48);
  static const Color hdCyan = Color(0xFFCCC2DC);
  static const Color hdCyanSoft = Color(0xFF4A4458);
  static const Color sdSlate = Color(0xFFCAC4D0);

  static const Color liveRed = Color(0xFFF2B8B5);
  static const Color liveRedSoft = Color(0xFF8C1D18);
  static const Color catchupGreen = Color(0xFF81C995);
  static const Color catchupGreenSoft = Color(0x2281C995);
  static const Color onlineGreen = Color(0xFF81C995);
  static const Color onlineGreenSoft = Color(0x2281C995);
  static const Color warnAmber = Color(0xFFEFB8C8);

  static const Color textPrimary = Color(0xFFE6E0E9);
  static const Color textSecondary = Color(0xFFCAC4D0);
  static const Color textMuted = Color(0xFF938F99);

  static ThemeData dark([
    AppColorSeed seed = AppColorSeed.m3Baseline,
    Color? dynamicSeedColor,
    AppSurfaceMaterial material = AppSurfaceMaterial.frosted,
  ]) =>
      _build(
        seed,
        Brightness.dark,
        dynamicSeedColor: dynamicSeedColor,
        material: material,
      );

  static ThemeData light([
    AppColorSeed seed = AppColorSeed.m3Baseline,
    Color? dynamicSeedColor,
    AppSurfaceMaterial material = AppSurfaceMaterial.frosted,
  ]) =>
      _build(
        seed,
        Brightness.light,
        dynamicSeedColor: dynamicSeedColor,
        material: material,
      );

  static ThemeData _build(
    AppColorSeed seed,
    Brightness brightness, {
    Color? dynamicSeedColor,
    AppSurfaceMaterial material = AppSurfaceMaterial.frosted,
  }) {
    final effectiveSeedColor =
        (seed == AppColorSeed.dynamicWallpaper && dynamicSeedColor != null)
            ? dynamicSeedColor
            : Color(seed.seedValue);
    final scheme = ColorScheme.fromSeed(
      seedColor: effectiveSeedColor,
      brightness: brightness,
    );
    final glass = AppGlassTokens.fromScheme(scheme, material);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      extensions: <ThemeExtension<dynamic>>[glass],
      scaffoldBackgroundColor: scheme.surface,
      canvasColor: scheme.surfaceContainerLow,
      cardTheme: CardThemeData(
        color: scheme.surfaceContainerLow,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surfaceContainerLow,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainer,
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
          borderSide: BorderSide(color: scheme.primary, width: 1.6),
        ),
        labelStyle: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
        hintStyle: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          side: BorderSide(color: scheme.outlineVariant),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: scheme.inverseSurface,
        contentTextStyle:
            TextStyle(color: scheme.onInverseSurface, fontSize: 13),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: scheme.primary,
        unselectedLabelColor: scheme.onSurfaceVariant,
        indicatorColor: scheme.primary,
        dividerColor: scheme.outlineVariant,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerHigh,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        dragHandleColor: scheme.onSurfaceVariant.withValues(alpha: 0.42),
        dragHandleSize: const Size(36, 4),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
          TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.fuchsia: FadeForwardsPageTransitionsBuilder(),
        },
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surfaceContainer,
        indicatorColor: scheme.secondaryContainer,
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        elevation: 0,
        height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 22,
            color: selected
                ? scheme.onSecondaryContainer
                : scheme.onSurfaceVariant,
          );
        }),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return scheme.onPrimary;
          return scheme.outline;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return scheme.primary;
          return scheme.surfaceContainerHighest;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return Colors.transparent;
          return scheme.outline;
        }),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: scheme.primary,
        inactiveTrackColor: scheme.surfaceContainerHighest,
        thumbColor: scheme.primary,
        overlayColor: scheme.primary.withValues(alpha: 0.14),
        trackHeight: 4.5,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        selectedColor: scheme.secondaryContainer,
        labelStyle: TextStyle(color: scheme.onSurface, fontSize: 12),
        side: BorderSide(color: scheme.outlineVariant),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }
}
