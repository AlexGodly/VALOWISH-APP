// VALOWISH 27.3: the last-card effects, drawn live instead of played from
// videos. They're sharp at any size and screen, round (no square edges),
// and the charge is drawn on the card itself, so it moves, tilts and flips
// with it.
//
//   CardCharge  energy around the face-down last card: a soft bloom, a
//               glowing edge, lightning crawling along it and arcing off,
//               plasma moving across the back and sparks flying out.
//   StormBurst  behind the card once it's flipped: a flash, a shock ring,
//               a spinning storm of glowing arms, light rays and particles.

import 'theme.dart';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';

import '../data/perf.dart' show liteEffects, nasaMode;

const kGlowPink = VColor(0xFFFF4FD8);
const kGlowPurple = VColor(0xFF9B4DFF);
const kGlowWhite = VColor(0xFFFFF0FB);

/// 27.9: phones (and Potato mode) get light effects: blurs are capped small
/// or left out, and fewer particles, so low-end phones don't run out of
/// graphics memory (blurs on big shapes were closing the app).
bool get _phone => !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);
MaskFilter? _blur(double sigma) {
  if (liteEffects) return null;
  final cap = nasaMode ? 24.0 : (_phone ? 5.0 : 12.0);
  final v = sigma < cap ? sigma : cap;
  return v < 0.5 ? null : MaskFilter.blur(BlurStyle.normal, v);
}

int _count(int n) => liteEffects ? n ~/ 4 : (_phone && !nasaMode ? n ~/ 2 : n);

double _hash(int a, int b) {
  var h = a * 374761393 + b * 668265263;
  h = (h ^ (h >> 13)) * 1274126177;
  return ((h ^ (h >> 16)) & 0x7fffffff) / 0x7fffffff;
}

/// Energy around a face-down card of [width] (its height is width × 1.4).
/// Put it in a Stack over the card, inside the card's own transform.
class CardCharge extends StatefulWidget {
  const CardCharge({super.key, required this.width, this.strength = 1});
  final double width;

  /// 0 to 1: fades the whole effect (e.g. while the card flips).
  final double strength;

  @override
  State<CardCharge> createState() => _CardChargeState();
}

class _CardChargeState extends State<CardCharge> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 30))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.width, h = w * 1.4, pad = w * 0.45;
    return IgnorePointer(
      child: OverflowBox(
        maxWidth: w + pad * 2,
        maxHeight: h + pad * 2,
        child: SizedBox(
          width: w + pad * 2,
          height: h + pad * 2,
          child: RepaintBoundary(child: CustomPaint(painter: _ChargePainter(_c, w, pad, widget.strength.clamp(0.0, 1.0)))),
        ),
      ),
    );
  }
}

class _ChargePainter extends CustomPainter {
  _ChargePainter(this.anim, this.w, this.pad, this.strength) : super(repaint: anim);
  final Animation<double> anim;
  final double w, pad, strength;

  static final Map<double, (Path, ui.PathMetric)> _paths = {};

  @override
  void paint(Canvas canvas, Size size) {
    if (strength <= 0) return;
    final t = anim.value * 30;
    final h = w * 1.4;
    final rect = Rect.fromLTWH(pad, pad, w, h);
    final rr = RRect.fromRectAndRadius(rect, Radius.circular(w * 0.06));
    final center = rect.center;
    final pulse = 0.78 + 0.22 * math.sin(t * 5.2);
    final mix = (math.sin(t * 1.7) + 1) / 2;
    final tint = Color.lerp(kGlowPink, kGlowPurple, mix * 0.6)!;

    // 1. Bloom: soft wide glow, then a tighter one, then the hot edge.
    for (final (sigma, width, alpha, color) in [
      (w * 0.16, w * 0.12, 0.75, kGlowPurple),
      (w * 0.07, w * 0.06, 0.95, tint),
      (w * 0.025, w * 0.025, 1.0, Color.lerp(tint, kGlowWhite, 0.45)!),
      (w * 0.006, w * 0.01, 1.0, kGlowWhite),
    ]) {
      canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..color = color.withValues(alpha: alpha * pulse * strength)
          ..maskFilter = _blur(sigma),
      );
    }

    // 2. Plasma moving across the back, and a glow rim inside the edge.
    canvas.save();
    canvas.clipRRect(rr);
    for (var i = 0; i < 4; i++) {
      final p = center + Offset(math.sin(t * (0.7 + i * 0.23) + i * 1.9) * w * 0.38, math.cos(t * (0.55 + i * 0.17) + i * 2.4) * h * 0.36);
      final r = w * (0.55 + 0.12 * math.sin(t * 1.3 + i));
      final c = i.isEven ? kGlowPurple : kGlowPink;
      canvas.drawCircle(
        p,
        r,
        Paint()
          ..shader = ui.Gradient.radial(p, r, [c.withValues(alpha: 0.34 * strength), c.withValues(alpha: 0.12 * strength), c.withValues(alpha: 0)], const [0, 0.5, 1]),
      );
    }
    canvas.drawRRect(
      rr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.16
        ..color = tint.withValues(alpha: 0.42 * pulse * strength)
        ..maskFilter = _blur(w * 0.07),
    );
    canvas.restore();

    // The card's edge as a path we can walk along.
    final key = w;
    final (_, metric) = _paths.putIfAbsent(key, () {
      final path = Path()..addRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, h), Radius.circular(w * 0.06)));
      return (path, path.computeMetrics().first);
    });
    final len = metric.length;
    Offset at(double u, [double out = 0]) {
      final tg = metric.getTangentForOffset(((u % 1) + 1) % 1 * len)!;
      var n = Offset(-tg.vector.dy, tg.vector.dx);
      final local = tg.position;
      if ((local - Offset(w / 2, h / 2)).dx * n.dx + (local - Offset(w / 2, h / 2)).dy * n.dy < 0) n = -n;
      return local + Offset(pad, pad) + n * out;
    }

    Offset normal(double u) {
      final p0 = at(u), p1 = at(u, 1);
      return p1 - p0;
    }

    // 3. Lightning: new bolts about 16 times a second.
    final frame = (t * 16).floor();
    final glowP = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = w * 0.022
      ..color = tint.withValues(alpha: 0.9 * strength)
      ..maskFilter = _blur(w * 0.018);
    final coreP = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = math.max(1.2, w * 0.0065)
      ..color = kGlowWhite.withValues(alpha: strength);
    for (var b = 0; b < 6; b++) {
      if (_hash(frame, b * 7 + 1) < 0.25) continue;
      final u0 = _hash(frame, b * 7 + 2);
      final span = 0.05 + _hash(frame, b * 7 + 3) * 0.12;
      final path = Path();
      const steps = 14;
      for (var k = 0; k <= steps; k++) {
        final u = u0 + span * k / steps;
        final jitter = (k == 0 || k == steps) ? 0.0 : (_hash(frame * 31 + b, k) - 0.35) * w * 0.07;
        final p = at(u, jitter);
        k == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(path, glowP);
      canvas.drawPath(path, coreP);
      // Some bolts arc off the card.
      if (_hash(frame, b * 7 + 4) > 0.5) {
        final u = u0 + span * _hash(frame, b * 7 + 5);
        final n = normal(u);
        final start = at(u);
        final reach = w * (0.12 + _hash(frame, b * 7 + 6) * 0.26);
        final side = Offset(-n.dy, n.dx);
        final arc = Path()..moveTo(start.dx, start.dy);
        for (var k = 1; k <= 7; k++) {
          final s = k / 7;
          final p = start + n * reach * s + side * (_hash(frame * 17 + b, k) - 0.5) * w * 0.09 * (1 - s * 0.3);
          arc.lineTo(p.dx, p.dy);
        }
        canvas.drawPath(arc, glowP);
        canvas.drawPath(arc, coreP..strokeWidth = math.max(1.0, w * 0.005));
        coreP.strokeWidth = math.max(1.2, w * 0.0065);
      }
    }

    // 4. Sparks flying off the edge.
    final dot = Paint();
    final dotGlow = Paint()..maskFilter = _blur(w * 0.012);
    for (var i = 0; i < _count(46); i++) {
      const life = 1.1;
      final tt = t + i * 0.173;
      final cycle = (tt / life).floor();
      final age = (tt % life) / life;
      final u = _hash(i, cycle);
      final n = normal(u);
      final speed = w * (0.25 + _hash(i + 99, cycle) * 0.45);
      final p = at(u) + n * speed * age + Offset(0, -w * 0.12 * age * age);
      final fade = (1 - age) * strength;
      final r = w * 0.008 * (1.4 - age);
      dotGlow.color = tint.withValues(alpha: 0.8 * fade);
      canvas.drawCircle(p, r * 2.6, dotGlow);
      dot.color = kGlowWhite.withValues(alpha: fade);
      canvas.drawCircle(p, r, dot);
    }
  }

  @override
  bool shouldRepaint(_ChargePainter old) => old.w != w || old.strength != strength;
}

/// The storm behind the flipped last card. Plays once over [duration];
/// [size] is the width and height of the square it fills.
class StormBurst extends StatefulWidget {
  const StormBurst({super.key, required this.size, this.color = kGlowPink, this.duration = const Duration(milliseconds: 3200)});
  final double size;
  final Color color;
  final Duration duration;
  @override
  State<StormBurst> createState() => _StormBurstState();
}

class _StormBurstState extends State<StormBurst> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.duration)..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: OverflowBox(
          maxWidth: widget.size,
          maxHeight: widget.size,
          child: SizedBox.square(
            dimension: widget.size,
            child: RepaintBoundary(child: CustomPaint(painter: _StormPainter(_c, widget.color, widget.duration.inMilliseconds / 1000))),
          ),
        ),
      );
}

class _StormPainter extends CustomPainter {
  _StormPainter(this.anim, this.color, this.total) : super(repaint: anim);
  final Animation<double> anim;
  final Color color;
  final double total;

  @override
  void paint(Canvas canvas, Size size) {
    final t = anim.value * total;
    if (anim.value >= 1) return;
    final s = size.width;
    final c = size.center(Offset.zero);
    final env = (t / 0.16).clamp(0.0, 1.0) * ((total - t) / 0.9).clamp(0.0, 1.0);
    final tint = Color.lerp(color, kGlowPink, 0.35)!;

    // Light rays, slowly turning.
    final rays = Paint()
      ..shader = ui.Gradient.radial(c, s * 0.5, [kGlowWhite.withValues(alpha: 0.16 * env), tint.withValues(alpha: 0.07 * env), tint.withValues(alpha: 0)], const [0, 0.45, 1]);
    for (var i = 0; i < 14; i++) {
      final a = i * math.pi * 2 / 14 + t * 0.35;
      final wdt = 0.05 + 0.04 * _hash(i, 3);
      final path = Path()
        ..moveTo(c.dx, c.dy)
        ..lineTo(c.dx + math.cos(a - wdt) * s * 0.5, c.dy + math.sin(a - wdt) * s * 0.5)
        ..lineTo(c.dx + math.cos(a + wdt) * s * 0.5, c.dy + math.sin(a + wdt) * s * 0.5)
        ..close();
      canvas.drawPath(path, rays);
    }

    // The core glow.
    final pulse = 0.85 + 0.15 * math.sin(t * 7);
    canvas.drawCircle(
      c,
      s * 0.36,
      Paint()
        ..shader = ui.Gradient.radial(c, s * 0.36, [
          Color.lerp(tint, kGlowWhite, 0.4)!.withValues(alpha: 0.6 * env * pulse),
          kGlowPurple.withValues(alpha: 0.35 * env),
          kGlowPurple.withValues(alpha: 0),
        ], const [0, 0.45, 1]),
    );

    // The storm: glowing arms spinning fast, then slowing down.
    final rot = 3.4 * t - 0.42 * t * t;
    final fadeShader = ui.Gradient.radial(c, s * 0.48, [
      tint.withValues(alpha: 0),
      tint.withValues(alpha: 1),
      kGlowPurple.withValues(alpha: 0.9),
      kGlowPurple.withValues(alpha: 0),
    ], const [0.06, 0.3, 0.72, 1]);
    final whiteShader = ui.Gradient.radial(c, s * 0.48, [
      kGlowWhite.withValues(alpha: 0),
      kGlowWhite.withValues(alpha: 0.95),
      kGlowWhite.withValues(alpha: 0.5),
      kGlowWhite.withValues(alpha: 0),
    ], const [0.08, 0.32, 0.62, 0.9]);
    final grow = Curves.easeOutCubic.transform((t / 0.7).clamp(0.0, 1.0));
    for (var k = 0; k < 9; k++) {
      final base = k * math.pi * 2 / 9 + rot + _hash(k, 1) * 0.4;
      final curl = 2.1 + _hash(k, 2) * 0.9;
      final r0 = s * 0.06, r1 = s * (0.3 + 0.16 * _hash(k, 4)) * (0.35 + 0.65 * grow);
      final path = Path();
      for (var j = 0; j <= 28; j++) {
        final u = j / 28;
        final r = r0 + (r1 - r0) * u;
        final a = base + u * curl + math.sin(t * 3 + k + u * 4) * 0.06;
        final p = c + Offset(math.cos(a) * r, math.sin(a) * r);
        j == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
      }
      final thick = 0.6 + 0.8 * _hash(k, 5);
      // Storm clouds (not on phones), then the glow, then the bright core.
      if (!_phone || nasaMode) canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = s * 0.17 * thick
          ..shader = fadeShader
          ..color = VColors.white.withValues(alpha: 0.24 * env)
          ..maskFilter = _blur(s * 0.06),
      );
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = s * 0.07 * thick
          ..shader = fadeShader
          ..color = VColors.white.withValues(alpha: 0.32 * env)
          ..maskFilter = _blur(s * 0.035),
      );
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = s * 0.022 * thick
          ..shader = fadeShader
          ..color = VColors.white.withValues(alpha: 0.7 * env)
          ..maskFilter = _blur(s * 0.01),
      );
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = math.max(1.2, s * 0.0045)
          ..shader = whiteShader
          ..color = VColors.white.withValues(alpha: env),
      );
    }

    // Particles pulled into the storm.
    final dot = Paint();
    final dotGlow = Paint()..maskFilter = _blur(s * 0.006);
    for (var i = 0; i < _count(70); i++) {
      const life = 1.4;
      final tt = t + i * 0.091;
      final cycle = (tt / life).floor();
      final age = (tt % life) / life;
      final a0 = _hash(i, cycle) * math.pi * 2;
      final r = s * (0.5 - 0.42 * Curves.easeIn.transform(age));
      final a = a0 + rot * 0.8 + age * 2.2;
      final p = c + Offset(math.cos(a) * r, math.sin(a) * r);
      final f = math.sin(age * math.pi) * env;
      dotGlow.color = tint.withValues(alpha: 0.8 * f);
      canvas.drawCircle(p, s * 0.009, dotGlow);
      dot.color = kGlowWhite.withValues(alpha: f);
      canvas.drawCircle(p, s * 0.0032, dot);
    }

    // The shock ring.
    if (t < 0.9) {
      final p = Curves.easeOutCubic.transform(t / 0.9);
      canvas.drawCircle(
        c,
        s * 0.5 * p,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = s * 0.03 * (1 - p) + 1
          ..color = Color.lerp(kGlowWhite, tint, p)!.withValues(alpha: (1 - p) * 0.9)
          ..maskFilter = _blur(s * 0.012),
      );
    }

    // The flash.
    if (t < 0.55) {
      final p = t / 0.55;
      final r = s * (0.18 + 0.42 * Curves.easeOut.transform(p));
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = ui.Gradient.radial(c, r, [
            kGlowWhite.withValues(alpha: 0.95 * (1 - p)),
            tint.withValues(alpha: 0.6 * (1 - p)),
            tint.withValues(alpha: 0),
          ], const [0, 0.35, 1]),
      );
    }
  }

  @override
  bool shouldRepaint(_StormPainter old) => old.color != color;
}
