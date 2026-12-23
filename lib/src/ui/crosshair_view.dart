// 12.0: draws a crosshair exactly from its settings (pixels as at 1080p), on an
// in-game background, while still, moving or firing. Used by the library, the
// editor and the in-game settings page.

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/crosshair.dart';
import '../data/discover_data.dart';
import 'net_image.dart';
import 'theme.dart';

enum CrossMode { primary, ads, sniper }

enum CrossState { still, moving, firing }

/// The backgrounds you can pick: maps from the game, plus plain ones.
class CrossBackgrounds {
  CrossBackgrounds._();
  static final ValueNotifier<String> current = ValueNotifier('');
  static bool _loaded = false;

  static const plain = ['color:FF0F1923', 'color:FF8A8F94', 'color:FFECE8E1', 'color:FF2E7D32'];

  static List<String> all() {
    final maps = [
      for (final m in DiscoverData.instance.maps)
        if (m.splash.isNotEmpty && m.sites.isNotEmpty) m.splash,
    ];
    return [...plain.take(1), ...maps, ...plain.skip(1)];
  }

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    DiscoverData.instance.ensureMaps();
    final p = await SharedPreferences.getInstance();
    current.value = p.getString('crosshair.bg') ?? '';
  }

  static Future<void> set(String bg) async {
    current.value = bg;
    (await SharedPreferences.getInstance()).setString('crosshair.bg', bg);
  }

  /// The background to show: the chosen one, or the first map.
  static String get shown {
    final v = current.value;
    if (v.isNotEmpty) return v;
    final a = all();
    return a.length > 1 ? a[1] : a.first;
  }
}

Widget crossBackground(String bg) {
  if (bg.startsWith('color:')) return ColoredBox(color: Color(int.parse(bg.substring(6), radix: 16)));
  return webImage(bg, fit: BoxFit.cover);
}

/// A crosshair on its background.
class CrosshairView extends StatelessWidget {
  const CrosshairView({
    super.key,
    required this.crosshair,
    this.mode = CrossMode.primary,
    this.state = CrossState.still,
    this.zoom = 2,
    this.background,
    this.radius = 10,
  });
  final Crosshair? crosshair;
  final CrossMode mode;
  final CrossState state;
  /// Screen pixels per game pixel.
  final double zoom;
  /// null = the chosen background; '' = none.
  final String? background;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: CrossBackgrounds.current,
      builder: (context, _, __) {
        final bg = background ?? CrossBackgrounds.shown;
        return ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: Stack(fit: StackFit.expand, children: [
            if (bg.isNotEmpty) crossBackground(bg) else const ColoredBox(color: VColors.panel2),
            if (crosshair != null)
              CustomPaint(painter: CrosshairPainter(crosshair!, mode: mode, state: state, zoom: zoom))
            else
              const Center(child: Icon(Icons.help_outline, color: VColors.muted)),
          ]),
        );
      },
    );
  }
}

class CrosshairPainter extends CustomPainter {
  CrosshairPainter(this.x, {this.mode = CrossMode.primary, this.state = CrossState.still, this.zoom = 2});
  final Crosshair x;
  final CrossMode mode;
  final CrossState state;
  final double zoom;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset((size.width / 2).roundToDouble(), (size.height / 2).roundToDouble());
    if (mode == CrossMode.sniper) {
      final s = x.sniper;
      if (!s.show) return;
      final r = (s.thickness * 2).clamp(0.5, 12) * zoom;
      canvas.drawCircle(c, r, Paint()..color = s.rgb.withValues(alpha: s.opacity.clamp(0, 1)));
      return;
    }
    final st = mode == CrossMode.ads ? x.adsStyle : x.primary;
    final color = st.rgb;
    final fade = state == CrossState.firing && x.fadeWithFiring ? 0.55 : 1.0;
    final outline = st.outlines ? st.outlineThickness * zoom : 0.0;
    final outlinePaint = Paint()..color = Colors.black.withValues(alpha: (st.outlineOpacity * fade).clamp(0, 1));

    void box(Rect r, double opacity) {
      if (r.width <= 0 || r.height <= 0) return;
      if (outline > 0) canvas.drawRect(r.inflate(outline), outlinePaint);
      canvas.drawRect(r, Paint()..color = color.withValues(alpha: (opacity * fade).clamp(0, 1)));
    }

    for (final l in [st.outer, st.inner]) {
      if (!l.show || l.thickness <= 0) continue;
      var spread = 0.0;
      if (state == CrossState.moving && l.movementError) spread += 6 * l.movementMultiplier;
      if (state == CrossState.firing && l.firingError) spread += 9 * l.firingMultiplier;
      final off = (l.offset + spread) * zoom;
      final t = l.thickness * zoom;
      final h = l.length * zoom, v = l.verticalLength * zoom;
      // Odd thicknesses sit on the center pixel, like the game.
      final half = t / 2;
      if (h > 0) {
        box(Rect.fromLTWH(c.dx + off, c.dy - half, h, t), l.opacity);
        box(Rect.fromLTWH(c.dx - off - h, c.dy - half, h, t), l.opacity);
      }
      if (v > 0) {
        box(Rect.fromLTWH(c.dx - half, c.dy - off - v, t, v), l.opacity);
        box(Rect.fromLTWH(c.dx - half, c.dy + off, t, v), l.opacity);
      }
    }
    if (st.dot && st.dotThickness > 0) {
      final d = st.dotThickness * zoom;
      box(Rect.fromCenter(center: c, width: d, height: d), st.dotOpacity);
    }
  }

  @override
  bool shouldRepaint(covariant CrosshairPainter o) => o.x != x || o.mode != mode || o.state != state || o.zoom != zoom || o.x.code != x.code;
}

/// The strip of backgrounds to pick from.
class CrossBackgroundStrip extends StatelessWidget {
  const CrossBackgroundStrip({super.key, this.height = 64});
  final double height;
  @override
  Widget build(BuildContext context) {
    CrossBackgrounds.load();
    return ListenableBuilder(
      listenable: Listenable.merge([DiscoverData.instance, CrossBackgrounds.current]),
      builder: (context, _) {
        final all = CrossBackgrounds.all(), shown = CrossBackgrounds.shown;
        return SizedBox(
          height: height,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: all.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final on = all[i] == shown;
              return GestureDetector(
                onTap: () => CrossBackgrounds.set(all[i]),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: height * 1.3,
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: on ? VColors.red : Colors.transparent, width: 2)),
                  child: ClipRRect(borderRadius: BorderRadius.circular(9), child: crossBackground(all[i])),
                ),
              );
            },
          ),
        );
      },
    );
  }
}
