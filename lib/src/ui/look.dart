// VALOWISH 33.0: themes. Every colour in the app is a [VColor]: a constant that
// answers with the open theme's version of itself, so one switch recolours the
// whole app, drawings included, at no cost while the normal theme is on.
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// (id, name, what it looks like). 'auto' follows the device.
const kLooks = [
  ('valowish', 'VALOWISH', 'Near-black with the red accent'),
  ('valorant', 'VALORANT', 'The game\'s deep navy'),
  ('dark', 'Dark', 'Neutral black, no blue'),
  ('light', 'Light', 'Bright, for daylight'),
  ('auto', 'Match my device', 'Light or VALOWISH, like your device'),
];

class Look {
  Look._();

  /// The theme in use: never 'auto', that is worked out first.
  static String _now = 'valowish';
  static String get now => _now;
  static bool get light => _now == 'light';

  /// Goes up each time the colours change: the app draws itself again.
  static final ValueNotifier<int> changed = ValueNotifier(0);

  /// The theme was just picked in Settings: come back there after redrawing.
  static bool backToSettings = false;

  static String resolve(String pref) => pref == 'auto'
      ? (WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.light ? 'light' : 'valowish')
      : kLooks.any((l) => l.$1 == pref)
          ? pref
          : 'valowish';

  /// Uses the theme saved as [pref]. True when that changed something.
  static bool use(String pref) {
    final next = resolve(pref);
    if (next == _now) return false;
    _now = next;
    _cache.clear();
    changed.value++;
    return true;
  }

  static final Map<int, Color> _cache = {};
  static Color _of(int hex) => _cache[hex] ??= shade(_now, hex);

  /// The main colours, tuned by hand; everything else follows the rules below.
  static const _set = {
    'light': {
      0xFF080B10: 0xFFF3F4F6, 0xFF0C1117: 0xFFECEEF1, 0xFF10161D: 0xFFFFFFFF, 0xFF0B1015: 0xFFF8F9FA, 0xFF161E27: 0xFFE3E6EB, //
      0xFF222B35: 0xFFD5DAE0, 0xFF36414D: 0xFFB4BCC6, 0xFFFF4655: 0xFFE02E3E, 0xFFBD3944: 0xFFB3202E, 0xFFE6C599: 0xFF8A6220, //
      0xFFECE8E1: 0xFF14181D, 0xFF84909A: 0xFF56616C, 0xFF56616B: 0xFF7C8690, 0xFF3FD18B: 0xFF12804C, 0xFFF2B33D: 0xFF9A6200, 0xFFB98CFF: 0xFF6D3FC0, //
      0xFFFFFFFF: 0xFF14181D, 0xFF000000: 0xFFFFFFFF, 0xF20D1218: 0xF7FFFFFF, 0xF0101720: 0xF7FFFFFF,
    },
    'valorant': {
      0xFF080B10: 0xFF0F1923, 0xFF0C1117: 0xFF13202C, 0xFF10161D: 0xFF182633, 0xFF0B1015: 0xFF121E29, 0xFF161E27: 0xFF213343, //
      0xFF222B35: 0xFF2C3F50, 0xFF36414D: 0xFF43596D, 0xFF84909A: 0xFF92A3B1, 0xFF56616B: 0xFF667988, 0xF20D1218: 0xF2142230, 0xF0101720: 0xF0182633,
    },
    'dark': {
      0xFF080B10: 0xFF000000, 0xFF0C1117: 0xFF0A0A0A, 0xFF10161D: 0xFF121212, 0xFF0B1015: 0xFF0A0A0A, 0xFF161E27: 0xFF1E1E1E, //
      0xFF222B35: 0xFF2A2A2A, 0xFF36414D: 0xFF424242, 0xFFECE8E1: 0xFFF2F2F2, 0xFF84909A: 0xFF9A9A9A, 0xFF56616B: 0xFF6A6A6A, 0xF20D1218: 0xF2101010, 0xF0101720: 0xF0141414,
    },
  };

  /// [hex] as the theme [look] shows it.
  static Color shade(String look, int hex) {
    if (look == 'valowish') return Color(hex);
    final fixed = _set[look]?[hex];
    if (fixed != null) return Color(fixed);
    final alpha = (hex >> 24 & 0xFF) / 255;
    final solid = _set[look]?[0xFF000000 | hex];
    if (solid != null) return Color(solid).withValues(alpha: alpha);
    final c = HSLColor.fromColor(Color(0xFF000000 | hex));
    final l = c.lightness, grey = c.saturation * (1 - (2 * l - 1).abs()) < 0.14;
    final HSLColor out;
    if (look == 'light') {
      // Dark becomes light and the other way round, so whatever could be read
      // on the dark theme still can. Bright accents turn deep.
      out = grey
          ? c.withLightness((1.02 - l).clamp(0.06, 1.0))
          : l < 0.36
              ? c.withLightness(0.96 - l * 0.8).withSaturation(math.min(c.saturation, 0.55))
              : c.withLightness((0.98 - l).clamp(0.26, 0.44));
    } else if (l > 0.32) {
      return Color(hex);
    } else if (look == 'valorant') {
      out = grey ? HSLColor.fromAHSL(1, 209, 0.38, (l + 0.05).clamp(0.0, 1.0)) : c.withLightness(l + 0.03);
    } else {
      out = grey ? HSLColor.fromAHSL(1, 0, 0, (l - 0.025).clamp(0.0, 1.0)) : c;
    }
    return out.toColor().withValues(alpha: alpha);
  }
}

/// A constant colour that follows the theme. [hex] is how VALOWISH's own theme
/// shows it.
class VColor extends Color {
  const VColor(this.hex) : super(hex);
  final int hex;

  @override
  double get a => Look._now == 'valowish' ? super.a : Look._of(hex).a;
  @override
  double get r => Look._now == 'valowish' ? super.r : Look._of(hex).r;
  @override
  double get g => Look._now == 'valowish' ? super.g : Look._of(hex).g;
  @override
  double get b => Look._now == 'valowish' ? super.b : Look._of(hex).b;

  @override
  bool operator ==(Object other) => identical(this, other) || (other is Color && other.a == a && other.r == r && other.g == g && other.b == b);
  @override
  int get hashCode => Object.hash(a, r, g, b);
}

/// A drop shadow: soft on the light theme.
class VShadow extends Color {
  const VShadow(super.value);
  @override
  double get a => super.a * (Look.light ? 0.22 : 1);
}

/// [c] as it is on the dark theme, for art that stays dark (the leather book).
Color vivid(Color c) => c is VColor ? Color(c.hex) : c;
