import 'package:material_ui/material_ui.dart';

/// Obsidian Broadcast Cinema design system — tuned for OLED/LED TV rooms,
/// desktop monitors, and crisp 10-foot D-Pad focus contrast.
class AppTheme {
  AppTheme._();

  // Base surfaces (Obsidian layered depth)
  static const Color bg = Color(0xFF070A0F);
  static const Color surface = Color(0xFF0D1119);
  static const Color surfaceElevated = Color(0xFF141B26);
  static const Color surfaceFocus = Color(0xFF1B2433);
  static const Color overlayBackdrop = Color(0xEB0A0E16);

  // Hairline borders
  static const Color border = Color(0x1FFFFFFF);
  static const Color borderSubtle = Color(0x14FFFFFF);
  static const Color borderStrong = Color(0x33FFFFFF);

  // Primary & semantic accents
  static const Color accent = Color(0xFF38BDF8);
  static const Color accentSoft = Color(0x2438BDF8);
  static const Color accentGlow = Color(0x5538BDF8);

  static const Color uhdGold = Color(0xFFF59E0B);
  static const Color uhdGoldSoft = Color(0x24F59E0B);
  static const Color hdCyan = Color(0xFF22D3EE);
  static const Color hdCyanSoft = Color(0x2022D3EE);
  static const Color sdSlate = Color(0xFF94A3B8);

  static const Color liveRed = Color(0xFFF43F5E);
  static const Color liveRedSoft = Color(0x26F43F5E);
  static const Color catchupGreen = Color(0xFF10B981);
  static const Color catchupGreenSoft = Color(0x2410B981);
  static const Color onlineGreen = Color(0xFF22C55E);
  static const Color onlineGreenSoft = Color(0x2422C55E);
  static const Color warnAmber = Color(0xFFFBBF24);

  // Typography colors
  static const Color textPrimary = Color(0xFFF4F7FB);
  static const Color textSecondary = Color(0xFF9FB0C7);
  static const Color textMuted = Color(0xFF64748B);

  static ThemeData dark() {
    final scheme = ColorScheme.dark(
      primary: accent,
      onPrimary: const Color(0xFF04121E),
      secondary: catchupGreen,
      onSecondary: const Color(0xFF042016),
      tertiary: uhdGold,
      error: liveRed,
      surface: surface,
      onSurface: textPrimary,
      outline: border,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: bg,
      canvasColor: surface,
      cardTheme: CardThemeData(
        color: surfaceElevated,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: borderSubtle),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: surface,
        foregroundColor: textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      dividerTheme: const DividerThemeData(
        color: borderSubtle,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: accent, width: 1.6),
        ),
        labelStyle: const TextStyle(color: textSecondary, fontSize: 13),
        hintStyle: const TextStyle(color: textMuted, fontSize: 13),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: const Color(0xFF04121E),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(11),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: textPrimary,
          side: const BorderSide(color: borderStrong),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(11),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: surfaceFocus,
        contentTextStyle: const TextStyle(color: textPrimary, fontSize: 13),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: border),
        ),
      ),
      tabBarTheme: const TabBarThemeData(
        labelColor: accent,
        unselectedLabelColor: textSecondary,
        indicatorColor: accent,
        dividerColor: borderSubtle,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surfaceElevated,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: border),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const Color(0xFF04121E);
          }
          return textSecondary;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return accent;
          return surface;
        }),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: surface,
        selectedColor: accentSoft,
        side: const BorderSide(color: border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        labelStyle: const TextStyle(fontSize: 12, color: textSecondary),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStateProperty.all(borderStrong),
        radius: const Radius.circular(6),
        thickness: WidgetStateProperty.all(5),
      ),
    );
  }
}
