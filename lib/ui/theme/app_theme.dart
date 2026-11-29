import 'package:flutter/material.dart';
import '../../theme.dart';
import 'app_colors.dart';

const _darkScheme = ColorScheme(
  brightness: Brightness.dark,
  primary: Color(0xFF7AA2FF),
  onPrimary: Color(0xFF0A1A3A),
  primaryContainer: Color(0xFF2A3A6B),
  onPrimaryContainer: Color(0xFFD6E2FF),
  secondary: Color(0xFFC79BFF),
  onSecondary: Color(0xFF2A1A4A),
  secondaryContainer: Color(0xFF3A2A66),
  onSecondaryContainer: Color(0xFFEAD6FF),
  tertiary: Color(0xFF2FD6C3),
  onTertiary: Color(0xFF003A34),
  tertiaryContainer: Color(0xFF1A4A44),
  onTertiaryContainer: Color(0xFFCFFBF4),
  error: Color(0xFFFF6B81),
  onError: Color(0xFF4A0E18),
  errorContainer: Color(0xFF5A1A28),
  onErrorContainer: Color(0xFFFFD6DE),
  surface: Color(0xFF0B1020),
  onSurface: Color(0xFFEEF1FF),
  onSurfaceVariant: Color(0xFF9AA3C7),
  outline: Color(0xFF5A6490),
  outlineVariant: Color(0xFF2E3660),
  surfaceContainerLowest: Color(0xFF070A16),
  surfaceContainerLow: Color(0xFF11162B),
  surfaceContainer: Color(0xFF161C33),
  surfaceContainerHigh: Color(0xFF1E2645),
  surfaceContainerHighest: Color(0xFF283258),
);

const _lightScheme = ColorScheme(
  brightness: Brightness.light,
  primary: Color(0xFF5B6BFF),
  onPrimary: Color(0xFFFFFFFF),
  primaryContainer: Color(0xFFDDE4FF),
  onPrimaryContainer: Color(0xFF1A2560),
  secondary: Color(0xFF9B5BFF),
  onSecondary: Color(0xFFFFFFFF),
  secondaryContainer: Color(0xFFE7D6FF),
  onSecondaryContainer: Color(0xFF2A1A4A),
  tertiary: Color(0xFF0E9F8E),
  onTertiary: Color(0xFFFFFFFF),
  tertiaryContainer: Color(0xFFCFFBF4),
  onTertiaryContainer: Color(0xFF003A34),
  error: Color(0xFFE23D57),
  onError: Color(0xFFFFFFFF),
  errorContainer: Color(0xFFFFD6DE),
  onErrorContainer: Color(0xFF4A0E18),
  surface: Color(0xFFEEF2FF),
  onSurface: Color(0xFF1B1633),
  onSurfaceVariant: Color(0xFF6B6890),
  outline: Color(0xFF8A8AB0),
  outlineVariant: Color(0xFFC8CCE8),
  surfaceContainerLowest: Color(0xFFFFFFFF),
  surfaceContainerLow: Color(0xFFF5F7FF),
  surfaceContainer: Color(0xFFEAEEFF),
  surfaceContainerHigh: Color(0xFFE0E6FF),
  surfaceContainerHighest: Color(0xFFD6DEFF),
);

ThemeData _build(ColorScheme cs, AppColors ext) {
  return ThemeData(
    useMaterial3: true,
    colorScheme: cs,
    fontFamily: jFont, // theme sheet + default M3 widgets bhi app font istemal karein
    scaffoldBackgroundColor: cs.surface,
    extensions: [ext],
    appBarTheme: AppBarTheme(
      backgroundColor: cs.surfaceContainer,
      foregroundColor: cs.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    cardTheme: CardThemeData(
      color: cs.surfaceContainer,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: cs.surfaceContainerHighest,
      side: BorderSide.none,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      labelStyle: TextStyle(color: cs.onSurface, fontWeight: FontWeight.w600, fontSize: 13),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: cs.surfaceContainerHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: cs.surfaceContainerHigh,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: cs.surfaceContainerHigh,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(26),
        borderSide: BorderSide.none,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
    ),
  );
}

final ThemeData appDarkTheme = _build(_darkScheme, AppColors.dark);
final ThemeData appLightTheme = _build(_lightScheme, AppColors.light);
