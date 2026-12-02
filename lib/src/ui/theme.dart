import 'package:flutter/material.dart';

/// VALORANT-style colors, matching the website.
class VColors {
  static const bg = Color(0xFF0B1016);
  static const panel = Color(0xFF111820);
  static const panel2 = Color(0xFF0D1319);
  static const line = Color(0xFF232D37);
  static const red = Color(0xFFFF4655);
  static const gold = Color(0xFFE6C599);
  static const text = Color(0xFFECE8E1);
  static const muted = Color(0xFF8B97A3);
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: VColors.red, brightness: Brightness.dark).copyWith(
    primary: VColors.red,
    onPrimary: Colors.white,
    surface: VColors.panel,
    onSurface: VColors.text,
    secondary: VColors.gold,
  );
  final base = ThemeData(useMaterial3: true, colorScheme: scheme, brightness: Brightness.dark);
  return base.copyWith(
    scaffoldBackgroundColor: VColors.bg,
    appBarTheme: const AppBarTheme(backgroundColor: VColors.bg, surfaceTintColor: Colors.transparent, elevation: 0,
        titleTextStyle: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: 1.6, color: VColors.text)),
    cardTheme: const CardThemeData(color: VColors.panel, surfaceTintColor: Colors.transparent, margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(side: BorderSide(color: VColors.line), borderRadius: BorderRadius.all(Radius.circular(4)))),
    navigationBarTheme: NavigationBarThemeData(backgroundColor: VColors.panel2, indicatorColor: VColors.red.withValues(alpha: 0.18),
        labelTextStyle: WidgetStateProperty.all(const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.8))),
    navigationRailTheme: NavigationRailThemeData(backgroundColor: VColors.panel2, indicatorColor: VColors.red.withValues(alpha: 0.18)),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(backgroundColor: VColors.red, foregroundColor: Colors.white,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(3))),
        textStyle: const TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1))),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(foregroundColor: VColors.text,
        side: const BorderSide(color: Color(0xFF3A4552)),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(3))),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, letterSpacing: 0.8))),
    inputDecorationTheme: const InputDecorationTheme(filled: true, fillColor: VColors.panel2, border: OutlineInputBorder(
        borderSide: BorderSide(color: Color(0xFF374451)), borderRadius: BorderRadius.all(Radius.circular(3)))),
    chipTheme: const ChipThemeData(backgroundColor: VColors.panel2, side: BorderSide(color: VColors.line),
        labelStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
    dividerColor: VColors.line,
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating, backgroundColor: VColors.panel,
        contentTextStyle: TextStyle(color: VColors.text)),
  );
}
