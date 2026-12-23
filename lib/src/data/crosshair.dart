// 12.0: VALORANT crosshairs. Reads and writes the game's share codes
// ("0;P;c;5;h;0;0l;4;0o;2;0a;1;0f;0;1b;0"), and turns a crosshair into the
// profile VALORANT keeps in the account's settings (and back).
//
// A code only lists what differs from the default crosshair. Keys VALOWISH
// doesn't know are kept as they are, so a code always comes back unchanged.

import 'dart:ui' show Color;

/// The game's eight colors, by index (8 = custom color).
const kCrosshairColors = <(String, int)>[
  ('White', 0xFFFFFFFF),
  ('Green', 0xFF00FF00),
  ('Yellow green', 0xFF7FFF00),
  ('Green yellow', 0xFFDFFF00),
  ('Yellow', 0xFFFFFF00),
  ('Cyan', 0xFF00FFFF),
  ('Pink', 0xFFFF00FF),
  ('Red', 0xFFFF0000),
];

/// Inner or outer lines.
class CrossLines {
  CrossLines({
    required this.show,
    required this.thickness,
    required this.length,
    required this.vertical,
    required this.separateVertical,
    required this.offset,
    required this.opacity,
    required this.movementError,
    required this.movementMultiplier,
    required this.firingError,
    required this.firingMultiplier,
  });
  bool show, separateVertical, movementError, firingError;
  double thickness, length, vertical, offset, opacity, movementMultiplier, firingMultiplier;

  static CrossLines inner() => CrossLines(show: true, thickness: 2, length: 6, vertical: 6, separateVertical: false, offset: 3, opacity: 0.8,
      movementError: false, movementMultiplier: 1, firingError: true, firingMultiplier: 1);
  static CrossLines outer() => CrossLines(show: true, thickness: 2, length: 2, vertical: 2, separateVertical: false, offset: 10, opacity: 0.35,
      movementError: true, movementMultiplier: 1, firingError: true, firingMultiplier: 1);

  CrossLines copy() => CrossLines(show: show, thickness: thickness, length: length, vertical: vertical, separateVertical: separateVertical, offset: offset,
      opacity: opacity, movementError: movementError, movementMultiplier: movementMultiplier, firingError: firingError, firingMultiplier: firingMultiplier);

  double get verticalLength => separateVertical ? vertical : length;
}

/// The Primary or ADS crosshair.
class CrossStyle {
  CrossStyle({
    required this.color,
    required this.customColor,
    required this.outlines,
    required this.outlineThickness,
    required this.outlineOpacity,
    required this.dot,
    required this.dotThickness,
    required this.dotOpacity,
    required this.overrideFiringOffset,
    required this.inner,
    required this.outer,
  });
  int color;
  /// RRGGBBAA, used when [color] is 8.
  String customColor;
  bool outlines, dot, overrideFiringOffset;
  double outlineThickness, outlineOpacity, dotThickness, dotOpacity;
  CrossLines inner, outer;

  static CrossStyle standard() => CrossStyle(color: 0, customColor: 'FFFFFFFF', outlines: true, outlineThickness: 1, outlineOpacity: 0.5, dot: false,
      dotThickness: 2, dotOpacity: 1, overrideFiringOffset: false, inner: CrossLines.inner(), outer: CrossLines.outer());

  CrossStyle copy() => CrossStyle(color: color, customColor: customColor, outlines: outlines, outlineThickness: outlineThickness, outlineOpacity: outlineOpacity,
      dot: dot, dotThickness: dotThickness, dotOpacity: dotOpacity, overrideFiringOffset: overrideFiringOffset, inner: inner.copy(), outer: outer.copy());

  Color get rgb => Color(color >= 0 && color < 8 ? kCrosshairColors[color].$2 : _hex(customColor));
}

/// The sniper scope's center dot.
class SniperDot {
  SniperDot({required this.color, required this.customColor, required this.show, required this.thickness, required this.opacity});
  int color;
  String customColor;
  bool show;
  double thickness, opacity;
  static SniperDot standard() => SniperDot(color: 7, customColor: 'FF0000FF', show: true, thickness: 1, opacity: 0.75);
  SniperDot copy() => SniperDot(color: color, customColor: customColor, show: show, thickness: thickness, opacity: opacity);
  Color get rgb => Color(color >= 0 && color < 8 ? kCrosshairColors[color].$2 : _hex(customColor));
}

int _hex(String rrggbbaa) {
  final h = rrggbbaa.replaceAll('#', '').padRight(8, 'F');
  final v = int.tryParse(h.substring(0, 8), radix: 16) ?? 0xFFFFFFFF;
  // RRGGBBAA → AARRGGBB
  return ((v & 0xFF) << 24) | (v >> 8);
}

String hexOf(Color c) {
  String two(double x) => (x * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0').toUpperCase();
  return '${two(c.r)}${two(c.g)}${two(c.b)}${two(c.a)}';
}

/// A whole crosshair profile, as the game shares it.
class Crosshair {
  Crosshair({
    required this.primary,
    required this.ads,
    required this.sniper,
    this.advanced = false,
    this.adsUsesPrimary = true,
    this.showSpectated = true,
    this.fadeWithFiring = true,
    this.overrideAllPrimary = false,
    Map<String, Map<String, String>>? extra,
  }) : extra = extra ?? {};

  CrossStyle primary, ads;
  SniperDot sniper;
  bool advanced, adsUsesPrimary, showSpectated, fadeWithFiring, overrideAllPrimary;

  /// Keys VALOWISH doesn't know, by section ('' general, P, A, S), kept as they came.
  final Map<String, Map<String, String>> extra;

  static Crosshair standard() => Crosshair(primary: CrossStyle.standard(), ads: CrossStyle.standard(), sniper: SniperDot.standard());

  Crosshair copy() => Crosshair(
        primary: primary.copy(),
        ads: ads.copy(),
        sniper: sniper.copy(),
        advanced: advanced,
        adsUsesPrimary: adsUsesPrimary,
        showSpectated: showSpectated,
        fadeWithFiring: fadeWithFiring,
        overrideAllPrimary: overrideAllPrimary,
        extra: {for (final e in extra.entries) e.key: {...e.value}},
      );

  /// The style used when aiming down sights.
  CrossStyle get adsStyle => adsUsesPrimary ? primary : ads;

  // ------------------------------------------------------------------ codes

  /// Reads a crosshair code. Returns null when it isn't one.
  static Crosshair? tryParse(String code) {
    var t = code.trim();
    if (t.isEmpty) return null;
    // People paste codes with spaces or line breaks in them.
    t = t.replaceAll(RegExp(r'\s+'), '');
    final parts = t.split(';');
    if (parts.isEmpty || parts.first != '0') return null;
    final x = Crosshair.standard();
    var section = '';
    var i = 1;
    try {
      while (i < parts.length) {
        final k = parts[i];
        if (k.isEmpty) {
          i++;
          continue;
        }
        if (k == 'P' || k == 'A' || k == 'S') {
          section = k;
          // A code with an ADS section uses it unless it says otherwise.
          if (k == 'A') x.adsUsesPrimary = false;
          i++;
          continue;
        }
        if (i + 1 >= parts.length) break;
        final v = parts[i + 1];
        i += 2;
        var known = false;
        try {
          known = x._set(section, k, v);
        } catch (_) {}
        if (!known) x.extra.putIfAbsent(section, () => {})[k] = v;
      }
    } catch (_) {
      return null;
    }
    return x;
  }

  static bool isCode(String s) => tryParse(s) != null;

  bool _set(String sec, String k, String v) {
    double d() => double.parse(v);
    bool b() => v != '0';
    switch (sec) {
      case '':
        switch (k) {
          case 's':
            advanced = b();
          case 'p':
            adsUsesPrimary = b();
          default:
            return false;
        }
        return true;
      case 'P':
      case 'A':
        final st = sec == 'P' ? primary : ads;
        if (k.length == 2 && (k[0] == '0' || k[0] == '1')) {
          final l = k[0] == '0' ? st.inner : st.outer;
          switch (k[1]) {
            case 'b':
              l.show = b();
            case 't':
              l.thickness = d();
            case 'l':
              l.length = d();
            case 'v':
              l.vertical = d();
            case 'g':
              l.separateVertical = b();
            case 'o':
              l.offset = d();
            case 'a':
              l.opacity = d();
            case 'm':
              l.movementError = b();
            case 's':
              l.movementMultiplier = d();
            case 'f':
              l.firingError = b();
            case 'e':
              l.firingMultiplier = d();
            default:
              return false;
          }
          return true;
        }
        switch (k) {
          case 'c':
            st.color = int.parse(v);
          case 'u':
            st.customColor = v;
          case 'h':
            st.outlines = b();
          case 't':
            st.outlineThickness = d();
          case 'o':
            st.outlineOpacity = d();
          case 'd':
            st.dot = b();
          case 'z':
            st.dotThickness = d();
          case 'a':
            st.dotOpacity = d();
          case 'b':
            st.overrideFiringOffset = b();
          case 'f' when sec == 'P':
            fadeWithFiring = b();
          case 's' when sec == 'P':
            showSpectated = b();
          case 'm' when sec == 'P':
            overrideAllPrimary = b();
          default:
            return false;
        }
        return true;
      case 'S':
        switch (k) {
          case 'c':
            sniper.color = int.parse(v);
          case 't':
            sniper.customColor = v;
          case 'd':
            sniper.show = b();
          case 's':
            sniper.thickness = d();
          case 'o':
            sniper.opacity = d();
          default:
            return false;
        }
        return true;
    }
    return false;
  }

  /// The game's code for this crosshair: only what differs from the default.
  String get code {
    final out = <String>['0'];
    String n(double v) {
      if (v == v.roundToDouble()) return v.toInt().toString();
      var s = v.toStringAsFixed(3);
      while (s.endsWith('0')) {
        s = s.substring(0, s.length - 1);
      }
      return s;
    }

    void put(List<String> o, String k, Object v) => o.addAll([k, v is double ? n(v) : v is bool ? (v ? '1' : '0') : '$v']);
    void extras(List<String> o, String sec) {
      for (final e in (extra[sec] ?? const {}).entries) {
        o.addAll([e.key, e.value]);
      }
    }

    final g = <String>[];
    if (!adsUsesPrimary) put(g, 'p', false);
    if (advanced) put(g, 's', true);
    extras(g, '');
    out.addAll(g);

    List<String> style(CrossStyle st, CrossStyle d, bool primarySec) {
      final o = <String>[];
      if (st.color != d.color) put(o, 'c', st.color);
      if (st.color == 8 || st.customColor.toUpperCase() != d.customColor) {
        if (st.customColor.toUpperCase() != 'FFFFFFFF') put(o, 'u', st.customColor.toUpperCase());
      }
      if (st.outlines != d.outlines) put(o, 'h', st.outlines);
      if (st.outlineThickness != d.outlineThickness) put(o, 't', st.outlineThickness);
      if (st.outlineOpacity != d.outlineOpacity) put(o, 'o', st.outlineOpacity);
      if (st.dot != d.dot) put(o, 'd', st.dot);
      if (st.dotThickness != d.dotThickness) put(o, 'z', st.dotThickness);
      if (st.dotOpacity != d.dotOpacity) put(o, 'a', st.dotOpacity);
      if (st.overrideFiringOffset != d.overrideFiringOffset) put(o, 'b', st.overrideFiringOffset);
      if (primarySec) {
        if (!fadeWithFiring) put(o, 'f', false);
        if (!showSpectated) put(o, 's', false);
        if (overrideAllPrimary) put(o, 'm', true);
      }
      for (final (p, l, dl) in [('0', st.inner, d.inner), ('1', st.outer, d.outer)]) {
        if (l.show != dl.show) put(o, '${p}b', l.show);
        if (!l.show) continue;
        if (l.thickness != dl.thickness) put(o, '${p}t', l.thickness);
        if (l.length != dl.length) put(o, '${p}l', l.length);
        if (l.separateVertical && l.vertical != dl.vertical) put(o, '${p}v', l.vertical);
        if (l.separateVertical != dl.separateVertical) put(o, '${p}g', l.separateVertical);
        if (l.offset != dl.offset) put(o, '${p}o', l.offset);
        if (l.opacity != dl.opacity) put(o, '${p}a', l.opacity);
        if (l.movementError != dl.movementError) put(o, '${p}m', l.movementError);
        if (l.movementMultiplier != dl.movementMultiplier) put(o, '${p}s', l.movementMultiplier);
        if (l.firingError != dl.firingError) put(o, '${p}f', l.firingError);
        if (l.firingMultiplier != dl.firingMultiplier) put(o, '${p}e', l.firingMultiplier);
      }
      return o;
    }

    final p = style(primary, CrossStyle.standard(), true)..addAll([for (final e in (extra['P'] ?? const {}).entries) ...[e.key, e.value]]);
    if (p.isNotEmpty) out.addAll(['P', ...p]);
    if (!adsUsesPrimary) {
      final a = style(ads, CrossStyle.standard(), false)..addAll([for (final e in (extra['A'] ?? const {}).entries) ...[e.key, e.value]]);
      out.addAll(['A', ...a]);
    }
    final sd = SniperDot.standard(), s = <String>[];
    if (sniper.color != sd.color) put(s, 'c', sniper.color);
    if (sniper.customColor.toUpperCase() != sd.customColor) put(s, 't', sniper.customColor.toUpperCase());
    if (sniper.show != sd.show) put(s, 'd', sniper.show);
    if (sniper.thickness != sd.thickness) put(s, 's', sniper.thickness);
    if (sniper.opacity != sd.opacity) put(s, 'o', sniper.opacity);
    extras(s, 'S');
    if (s.isNotEmpty) out.addAll(['S', ...s]);
    return out.join(';');
  }

  // ------------------------------------------------------------------ game profiles

  /// From a profile in the account's settings (Ares.PlayerSettings → SavedCrosshairProfileData).
  static Crosshair fromProfile(Map p) {
    final x = Crosshair.standard();
    x.advanced = p['bUseAdvancedOptions'] == true;
    x.adsUsesPrimary = p['bUsePrimaryCrosshairForADS'] != false;
    x.overrideAllPrimary = p['bUseCustomCrosshairOnAllPrimary'] == true;
    if (p['primary'] is Map) x.primary = _styleFrom(p['primary'] as Map, x, true);
    if (p['aDS'] is Map) x.ads = _styleFrom(p['aDS'] as Map, x, false);
    if (p['sniper'] is Map) {
      final s = p['sniper'] as Map;
      final custom = s['bUseCustomCenterDotColor'] == true;
      x.sniper = SniperDot(
        color: custom ? 8 : _indexOf(s['centerDotColor']),
        customColor: _hexOfMap(s['centerDotColorCustom'] ?? s['centerDotColor']),
        show: s['bDisplayCenterDot'] != false,
        thickness: _num(s['centerDotSize'], 1),
        opacity: _num(s['centerDotOpacity'], 0.75),
      );
    }
    return x;
  }

  static CrossStyle _styleFrom(Map m, Crosshair x, bool primary) {
    final custom = m['bUseCustomColor'] == true;
    CrossLines lines(Map? l, CrossLines d) => l == null
        ? d
        : CrossLines(
            show: l['bShowLines'] != false,
            thickness: _num(l['lineThickness'], d.thickness),
            length: _num(l['lineLength'], d.length),
            vertical: _num(l['lineLengthVertical'], d.vertical),
            separateVertical: l['bAllowVertScaling'] == true,
            offset: _num(l['lineOffset'], d.offset),
            opacity: _num(l['opacity'], d.opacity),
            movementError: l['bShowMovementError'] == true,
            movementMultiplier: _num(l['movementErrorMultiplier'], 1),
            firingError: l['bShowShootingError'] != false,
            firingMultiplier: _num(l['firingErrorMultiplier'], 1),
          );
    if (primary) {
      if (m['bFadeCrosshairWithFiringError'] is bool) x.fadeWithFiring = m['bFadeCrosshairWithFiringError'] as bool;
      if (m['bShowSpectatedPlayerCrosshair'] is bool) x.showSpectated = m['bShowSpectatedPlayerCrosshair'] as bool;
    }
    return CrossStyle(
      color: custom ? 8 : _indexOf(m['color']),
      customColor: _hexOfMap(m['colorCustom'] ?? m['color']),
      outlines: m['bHasOutline'] != false,
      outlineThickness: _num(m['outlineThickness'], 1),
      outlineOpacity: _num(m['outlineOpacity'], 0.5),
      dot: m['bDisplayCenterDot'] == true,
      dotThickness: _num(m['centerDotSize'], 2),
      dotOpacity: _num(m['centerDotOpacity'], 1),
      overrideFiringOffset: m['bFixMinErrorAcrossWeapons'] == true,
      inner: lines(m['innerLines'] as Map?, CrossLines.inner()),
      outer: lines(m['outerLines'] as Map?, CrossLines.outer()),
    );
  }

  /// Writes this crosshair into a profile, starting from one the game made, so
  /// every field the game expects is there.
  Map<String, dynamic> toProfile(Map template, String name) {
    final p = _deepCopy(template);
    p['profileName'] = name;
    p['bUseAdvancedOptions'] = advanced;
    p['bUsePrimaryCrosshairForADS'] = adsUsesPrimary;
    p['bUseCustomCrosshairOnAllPrimary'] = overrideAllPrimary;
    p['primary'] = _styleTo(p['primary'] is Map ? p['primary'] as Map : {}, primary, true);
    p['aDS'] = _styleTo(p['aDS'] is Map ? p['aDS'] as Map : {}, adsUsesPrimary ? primary : ads, false);
    final s = p['sniper'] is Map ? Map<String, dynamic>.from(p['sniper'] as Map) : <String, dynamic>{};
    s['bUseCustomCenterDotColor'] = sniper.color == 8;
    s['centerDotColor'] = _mapOf(sniper.color < 8 ? Color(kCrosshairColors[sniper.color].$2) : sniper.rgb);
    s['centerDotColorCustom'] = _mapOf(Color(_hex(sniper.customColor)));
    s['bDisplayCenterDot'] = sniper.show;
    s['centerDotSize'] = sniper.thickness;
    s['centerDotOpacity'] = sniper.opacity;
    p['sniper'] = s;
    return p;
  }

  Map<String, dynamic> _styleTo(Map base, CrossStyle st, bool primarySec) {
    final m = Map<String, dynamic>.from(base);
    m['bUseCustomColor'] = st.color == 8;
    m['color'] = _mapOf(st.color < 8 ? Color(kCrosshairColors[st.color].$2) : st.rgb);
    m['colorCustom'] = _mapOf(Color(_hex(st.customColor)));
    m['bHasOutline'] = st.outlines;
    m['outlineThickness'] = st.outlineThickness;
    m['outlineOpacity'] = st.outlineOpacity;
    m['bDisplayCenterDot'] = st.dot;
    m['centerDotSize'] = st.dotThickness;
    m['centerDotOpacity'] = st.dotOpacity;
    m['bFixMinErrorAcrossWeapons'] = st.overrideFiringOffset;
    if (primarySec && m.containsKey('bFadeCrosshairWithFiringError')) m['bFadeCrosshairWithFiringError'] = fadeWithFiring;
    if (primarySec && m.containsKey('bShowSpectatedPlayerCrosshair')) m['bShowSpectatedPlayerCrosshair'] = showSpectated;
    Map<String, dynamic> lines(Object? b, CrossLines l) {
      final o = b is Map ? Map<String, dynamic>.from(b) : <String, dynamic>{};
      o['bShowLines'] = l.show;
      o['lineThickness'] = l.thickness;
      o['lineLength'] = l.length;
      o['lineLengthVertical'] = l.verticalLength;
      o['bAllowVertScaling'] = l.separateVertical;
      o['lineOffset'] = l.offset;
      o['opacity'] = l.opacity;
      o['bShowMovementError'] = l.movementError;
      o['movementErrorMultiplier'] = l.movementMultiplier;
      o['bShowShootingError'] = l.firingError;
      o['firingErrorMultiplier'] = l.firingMultiplier;
      return o;
    }

    m['innerLines'] = lines(m['innerLines'], st.inner);
    m['outerLines'] = lines(m['outerLines'], st.outer);
    return m;
  }
}

double _num(Object? v, double d) => v is num ? v.toDouble() : double.tryParse('$v') ?? d;

int _indexOf(Object? c) {
  if (c is! Map) return 0;
  final r = _num(c['r'], 255).round(), g = _num(c['g'], 255).round(), b = _num(c['b'], 255).round();
  final v = 0xFF000000 | (r << 16) | (g << 8) | b;
  final i = kCrosshairColors.indexWhere((e) => e.$2 == v);
  return i < 0 ? 8 : i;
}

String _hexOfMap(Object? c) {
  if (c is! Map) return 'FFFFFFFF';
  String two(Object? x, int d) => _num(x, d.toDouble()).round().clamp(0, 255).toRadixString(16).padLeft(2, '0').toUpperCase();
  return '${two(c['r'], 255)}${two(c['g'], 255)}${two(c['b'], 255)}${two(c['a'], 255)}';
}

Map<String, int> _mapOf(Color c) => {
      'r': (c.r * 255).round(),
      'g': (c.g * 255).round(),
      'b': (c.b * 255).round(),
      'a': (c.a * 255).round(),
    };

Map<String, dynamic> _deepCopy(Map m) => {
      for (final e in m.entries)
        '${e.key}': e.value is Map
            ? _deepCopy(e.value as Map)
            : e.value is List
                ? [for (final x in e.value as List) x is Map ? _deepCopy(x) : x]
                : e.value,
    };
