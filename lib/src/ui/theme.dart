import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;

import 'look.dart';
export 'look.dart' show VColor, VShadow, vivid;

/// VALORANT-style palette, matching the website.
class VColors {
  static const Color bg = VColor(0xFF080B10);
  static const Color bg2 = VColor(0xFF0C1117);
  static const Color panel = VColor(0xFF10161D);
  static const Color panel2 = VColor(0xFF0B1015);
  static const Color raised = VColor(0xFF161E27);
  static const Color line = VColor(0xFF222B35);
  static const Color lineHi = VColor(0xFF36414D);
  static const Color red = VColor(0xFFFF4655);
  static const Color redDeep = VColor(0xFFBD3944);
  static const Color gold = VColor(0xFFE6C599);
  static const Color text = VColor(0xFFECE8E1);
  static const Color muted = VColor(0xFF84909A);
  static const Color dim = VColor(0xFF56616B);
  static const Color green = VColor(0xFF3FD18B);
  static const Color amber = VColor(0xFFF2B33D);
  static const Color violet = VColor(0xFFB98CFF);

  /// White and black as the theme shows them: they swap on the light theme.
  static const Color white = VColor(0xFFFFFFFF);
  static const Color black = VColor(0xFF000000);
  static const Color white70 = VColor(0xB3FFFFFF);
  static const Color white60 = VColor(0x99FFFFFF);
  static const Color white54 = VColor(0x8AFFFFFF);
  static const Color white38 = VColor(0x62FFFFFF);
  static const Color white30 = VColor(0x4DFFFFFF);
  static const Color white24 = VColor(0x3DFFFFFF);
  static const Color white12 = VColor(0x1FFFFFFF);
  static const Color white10 = VColor(0x1AFFFFFF);
  static const Color black87 = VColor(0xDD000000);
  static const Color black54 = VColor(0x8A000000);
  static const Color black45 = VColor(0x73000000);
  static const Color black38 = VColor(0x61000000);
  static const Color black26 = VColor(0x42000000);
  static const Color black12 = VColor(0x1F000000);
}

/// Edition colors (the in-game tier colors).
const Map<String, Color> kEditionColors = {
  'Select': VColor(0xFF5A9FE2),
  'Deluxe': VColor(0xFF009587),
  'Premium': VColor(0xFFD1548D),
  'Exclusive': VColor(0xFFF5955B),
  'Ultra': VColor(0xFFFAD663),
};
Color editionColor(String edition) => kEditionColors[edition] ?? const VColor(0xFF6B7682);

/// Type: Barlow Condensed for display, DM Sans for text, Share Tech Mono for labels.
class VText {
  static const display = 'Barlow Condensed';
  static const body = 'DM Sans';
  static const mono = 'Share Tech Mono';

  static TextStyle d(double size, {Color color = VColors.text, FontWeight weight = FontWeight.w800, double spacing = 0.6, double height = 1.0}) =>
      TextStyle(fontFamily: display, fontSize: size, fontWeight: weight, color: color, letterSpacing: spacing, height: height);
  static TextStyle m(double size, {Color color = VColors.muted, double spacing = 1.6}) =>
      // 43.0: small labels are read, not decoded: the text font, 12 and up.
      TextStyle(fontFamily: body, fontSize: size < 12 ? 12 : size, color: color, fontWeight: FontWeight.w600, letterSpacing: spacing > 1 ? 0.1 : spacing, height: 1.3);
  static TextStyle b(double size, {Color color = VColors.text, FontWeight weight = FontWeight.w500, double height = 1.4}) =>
      TextStyle(fontFamily: body, fontSize: size >= 12 || size < 9.5 ? size : size < 10.5 ? 11.5 : 12, color: color, fontWeight: weight, height: height);
}

/// The cut-corner shape used across VALORANT's UI.
ShapeBorder cutShape({double cut = 10, BorderSide side = BorderSide.none}) => BeveledRectangleBorder(
      side: side,
      borderRadius: BorderRadius.only(topRight: Radius.circular(cut), bottomLeft: Radius.circular(cut)),
    );

ThemeData buildTheme() {
  // 25.0: tonal buttons (sound, skip, fast) and selected chips were plain gold;
  // they use VALORANT's deep red now.
  const dark = ColorScheme.dark(
    primary: VColors.red,
    onPrimary: Colors.white,
    secondary: VColors.gold,
    secondaryContainer: VColor(0xFF3A1A22),
    onSecondaryContainer: VColor(0xFFFFE3E5),
    surface: VColors.panel,
    onSurface: VColors.text,
    error: VColor(0xFFFF7B84),
  );
  const light = ColorScheme.light(
    primary: VColors.red,
    onPrimary: Colors.white,
    secondary: VColors.gold,
    secondaryContainer: VColor(0xFF3A1A22),
    onSecondaryContainer: VColor(0xFFFFE3E5),
    surface: VColors.panel,
    onSurface: VColors.text,
    error: VColor(0xFFFF7B84),
  );
  final scheme = Look.light ? light : dark;
  const btnShape = BeveledRectangleBorder(borderRadius: BorderRadius.only(bottomRight: Radius.circular(9)));
  final btnText = VText.d(15, weight: FontWeight.w700, spacing: 1.2);
  final base = ThemeData(useMaterial3: true, colorScheme: scheme, brightness: Look.light ? Brightness.light : Brightness.dark, fontFamily: VText.body);
  return base.copyWith(
    scaffoldBackgroundColor: VColors.bg,
    splashFactory: InkSparkle.splashFactory,
    textTheme: base.textTheme.apply(fontFamily: VText.body, bodyColor: VColors.text, displayColor: VColors.text),
    appBarTheme: AppBarTheme(
      systemOverlayStyle: Look.light ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light,
      backgroundColor: VColors.bg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: VText.d(24, weight: FontWeight.w900, spacing: 1.4),
      iconTheme: const IconThemeData(color: VColors.text),
    ),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
      backgroundColor: VColors.red,
      foregroundColor: Colors.white,
      disabledBackgroundColor: VColors.raised,
      shape: btnShape,
      minimumSize: const Size(0, 44),
      padding: const EdgeInsets.symmetric(horizontal: 18),
      textStyle: btnText,
    )),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(
      foregroundColor: VColors.text,
      side: const BorderSide(color: VColors.lineHi),
      shape: btnShape,
      minimumSize: const Size(0, 44),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      textStyle: btnText,
    )),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(
      foregroundColor: VColors.red,
      textStyle: VText.d(14, weight: FontWeight.w700, spacing: 1.2),
    )),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: VColors.text)),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: VColors.panel2,
      labelStyle: VText.m(12),
      hintStyle: VText.b(13, color: VColors.dim),
      border: const OutlineInputBorder(borderSide: BorderSide(color: VColors.line), borderRadius: BorderRadius.zero),
      enabledBorder: const OutlineInputBorder(borderSide: BorderSide(color: VColors.line), borderRadius: BorderRadius.zero),
      focusedBorder: const OutlineInputBorder(borderSide: BorderSide(color: VColors.red), borderRadius: BorderRadius.zero),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: VColors.panel2,
      selectedColor: VColors.red.withValues(alpha: 0.22),
      side: const BorderSide(color: VColors.line),
      shape: const BeveledRectangleBorder(borderRadius: BorderRadius.only(bottomRight: Radius.circular(6))),
      labelStyle: VText.d(13, weight: FontWeight.w700, spacing: 1),
      checkmarkColor: VColors.red,
    ),
    // View switches (grid / list, look pickers): angular like the game, red when on.
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: WidgetStateProperty.all(const BeveledRectangleBorder(borderRadius: BorderRadius.only(topRight: Radius.circular(6), bottomLeft: Radius.circular(6)))),
        // Selected: solid red with a white icon and text, so it's obvious which one is on.
        side: WidgetStateProperty.resolveWith((s) => BorderSide(color: s.contains(WidgetState.selected) ? VColors.red : VColors.lineHi)),
        backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? VColors.red : VColors.bg),
        foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : VColors.muted),
        iconColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : VColors.muted),
        overlayColor: WidgetStateProperty.all(VColors.red.withValues(alpha: 0.10)),
        textStyle: WidgetStateProperty.all(VText.d(13, weight: FontWeight.w700, spacing: 1)),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : VColors.muted),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? VColors.red : VColors.raised),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: VColors.panel,
      shape: cutShape(cut: 16, side: const BorderSide(color: VColors.line)),
      titleTextStyle: VText.d(22, weight: FontWeight.w900, spacing: 1.2),
      contentTextStyle: VText.b(14, color: const VColor(0xFFC4CCD2)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(backgroundColor: VColors.bg2, surfaceTintColor: Colors.transparent, showDragHandle: false),
    popupMenuTheme: PopupMenuThemeData(color: VColors.raised, shape: cutShape(cut: 8), textStyle: VText.b(14)),
    tabBarTheme: TabBarThemeData(
      labelColor: VColors.text,
      unselectedLabelColor: VColors.muted,
      indicatorColor: VColors.red,
      dividerColor: VColors.line,
      labelStyle: VText.d(15, weight: FontWeight.w800, spacing: 1.2),
      unselectedLabelStyle: VText.d(15, weight: FontWeight.w700, spacing: 1.2),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: VColors.red, linearTrackColor: VColors.raised),
    dividerColor: VColors.line,
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: VColors.raised,
      shape: cutShape(cut: 8, side: const BorderSide(color: VColors.line)),
      contentTextStyle: VText.b(14),
    ),
    listTileTheme: ListTileThemeData(titleTextStyle: VText.b(14, weight: FontWeight.w600), subtitleTextStyle: VText.b(12, color: VColors.muted)),
  );
}
