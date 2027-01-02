// VALOWISH 28.0: premium table games: a 3D coin flip, 3D dice that tumble and
// bounce, a real roulette wheel with a ball and a betting board, and slots
// with drawn premium symbols on spinning reels. Real animations and sounds.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../engine/engine.dart' show fmt;
import 'gambling.dart';
import 'pack_rip.dart' show sfxPlay;
import 'pack_sfx.dart';
import 'theme.dart';
import 'premium_tabs.dart';

final _rng = math.Random();

/// The last results, as small pills.
class _History extends StatelessWidget {
  const _History({required this.items});
  final List<Widget> items;
  @override
  Widget build(BuildContext context) => items.isEmpty
      ? const SizedBox(height: 28)
      : SizedBox(
          height: 28,
          child: ListView(scrollDirection: Axis.horizontal, shrinkWrap: true, children: [
            Center(child: Text('Last  ', style: VText.m(8))),
            for (final w in items) Padding(padding: const EdgeInsets.only(right: 5), child: w),
          ]),
        );
}

Widget _pill(String t, Color c, {Color text = VColors.white}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(12), border: Border.all(color: VColors.white24)),
      child: Text(t, style: VText.b(11, weight: FontWeight.w900, color: text)),
    );

// ---------------------------------------------------------------- 1. coin flip

class CoinFlipGame extends StatefulWidget {
  const CoinFlipGame({super.key});
  @override
  State<CoinFlipGame> createState() => _CoinFlipGameState();
}

class _CoinFlipGameState extends State<CoinFlipGame> with SingleTickerProviderStateMixin {
  int bet = 500;
  bool heads = true, busy = false, landedHeads = true;
  bool? win;
  String msg = '';
  final List<bool> last = [];
  late final AnimationController spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 1900));

  @override
  void dispose() {
    spin.dispose();
    super.dispose();
  }

  Future<void> _flip() async {
    if (busy || !takeBet(context, bet, 'Coin Flip')) return;
    setState(() {
      busy = true;
      win = null;
    });
    landedHeads = _rng.nextBool();
    sfxPlay('card_whoosh', volume: 0.55);
    HapticFeedback.lightImpact();
    await spin.forward(from: 0);
    if (!mounted) return;
    sfxPlay('coin', volume: 0.8);
    HapticFeedback.mediumImpact();
    final w = landedHeads == heads;
    settle(context, bet, w ? bet * 2 : 0, 'Coin Flip');
    setState(() {
      busy = false;
      win = w;
      msg = w ? '+${fmt(bet)}' : 'Lost ${fmt(bet)}';
      last.insert(0, landedHeads);
      if (last.length > 12) last.removeLast();
    });
  }

  @override
  Widget build(BuildContext context) {
    final size = math.min(190.0, MediaQuery.sizeOf(context).width * 0.45);
    return GambleTable(
      title: 'Coin Flip',
      color: VColors.gold,
      bottom: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          for (final h in [true, false])
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Material(
                  color: heads == h ? VColors.gold.withValues(alpha: 0.18) : VColors.black26,
                  shape: cutShape(cut: 10, side: BorderSide(color: heads == h ? VColors.gold : VColors.white12, width: heads == h ? 1.6 : 1)),
                  child: InkWell(
                    onTap: busy
                        ? null
                        : () {
                            sfxPlay('chip', volume: 0.4);
                            setState(() => heads = h);
                          },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        SizedBox(width: 30, height: 30, child: FittedBox(child: _CoinFace(heads: h, size: 60))),
                        const SizedBox(width: 8),
                        Text(h ? 'Heads' : 'Tails', style: VText.d(16, weight: FontWeight.w900)),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 8),
        BetPicker(bet: bet, enabled: !busy, onChanged: (v) => setState(() => bet = v)),
        const SizedBox(height: 10),
        SizedBox(width: double.infinity, child: FilledButton(style: playStyle(VColors.gold), onPressed: busy ? null : _flip, child: const Text('Flip · win 2×'))),
      ]),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        _History(items: [for (final h in last) _pill(h ? 'H' : 'T', h ? const VColor(0xFFB8860B) : const VColor(0xFF5A6270))]),
        const SizedBox(height: 10),
        SizedBox(
          height: size + 170,
          child: AnimatedBuilder(
            animation: spin,
            builder: (context, _) {
              return CoinToss(v: spin.value, heads: landedHeads, size: size);
            },
          ),
        ),
        ResultLine(text: msg, win: win),
        if (win != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(landedHeads ? 'Heads' : 'Tails', style: VText.m(12))),
      ]),
    );
  }
}

/// The coin in the air at [v] (0 to 1), landing on [heads].
class CoinToss extends StatelessWidget {
  const CoinToss({super.key, required this.v, required this.heads, required this.size});
  final double v, size;
  final bool heads;
  @override
  Widget build(BuildContext context) {
    final t = Curves.easeOutCubic.transform(v);
    // An even number of half turns lands on the chosen side.
    final turns = 7 + (heads ? 0 : 0.5);
    final a = t * turns * 2 * math.pi;
    final lift = math.sin(v * math.pi) * 150;
    final bounce = v > 0.92 ? math.sin((v - 0.92) / 0.08 * math.pi) * 10 : 0.0;
    final showHeads = math.cos(a) >= 0;
    final squash = math.cos(a).abs().clamp(0.06, 1.0);
    return Stack(alignment: Alignment.bottomCenter, children: [
      // Shadow on the table.
      Positioned(
        bottom: 18,
        child: Container(
          width: size * (0.9 - lift / 400),
          height: 18 * (0.9 - lift / 400),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(100), color: VColors.black.withValues(alpha: 0.45 - lift / 600)),
        ),
      ),
      Positioned(
        bottom: 26 + lift + bounce,
        child: SizedBox(
          width: size,
          height: size,
          child: Stack(alignment: Alignment.center, children: [
            // The edge (thickness) shows while the coin is side-on.
            for (var k = 5; k >= 1; k--)
              Transform.translate(
                offset: Offset(0, k * 1.6 * (1 - squash)),
                child: Transform(alignment: Alignment.center, transform: Matrix4.diagonal3Values(1, squash, 1), child: _CoinEdge(size: size)),
              ),
            Transform(alignment: Alignment.center, transform: Matrix4.diagonal3Values(1, squash, 1), child: _CoinFace(heads: showHeads, size: size)),
          ]),
        ),
      ),
    ]);
  }
}

/// A side of the coin, still.
class CoinSide extends StatelessWidget {
  const CoinSide({super.key, required this.heads, required this.size});
  final bool heads;
  final double size;
  @override
  Widget build(BuildContext context) => _CoinFace(heads: heads, size: size);
}

class _CoinEdge extends StatelessWidget {
  const _CoinEdge({required this.size});
  final double size;
  @override
  Widget build(BuildContext context) => Container(width: size, height: size, decoration: const BoxDecoration(shape: BoxShape.circle, color: VColor(0xFF8C5A0A)));
}

/// A gold coin: heads is the VALOWISH mark, tails a crest.
class _CoinFace extends StatelessWidget {
  const _CoinFace({required this.heads, required this.size});
  final bool heads;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const SweepGradient(colors: [VColor(0xFFFFE9A3), VColor(0xFFE0A526), VColor(0xFFFFF4C2), VColor(0xFFB8860B), VColor(0xFFFFE9A3)]),
          boxShadow: [BoxShadow(color: VColors.gold.withValues(alpha: 0.45), blurRadius: size * 0.16)],
        ),
        padding: EdgeInsets.all(size * 0.06),
        child: Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const RadialGradient(center: Alignment(-0.3, -0.4), colors: [VColor(0xFFFFF0B8), VColor(0xFFE6B13A), VColor(0xFF9C6B12)], stops: [0, 0.6, 1]),
            border: Border.all(color: const VColor(0xFF8C5A0A), width: size * 0.02),
          ),
          child: Center(
            child: heads
                ? Image.asset('assets/branding/valowish-mark-256.png', width: size * 0.5, color: const VColor(0xFF6B4300), colorBlendMode: BlendMode.srcIn)
                : Icon(Icons.shield, size: size * 0.52, color: const VColor(0xFF6B4300)),
          ),
        ),
      );
}

// ---------------------------------------------------------------- 2. dice

/// A die drawn in 3D: its 8 corners are turned and projected, the 3 faces
/// facing you drawn back to front with light on them.
class Die3D extends StatelessWidget {
  const Die3D({super.key, required this.rx, required this.ry, required this.rz, this.size = 120});
  final double rx, ry, rz, size;
  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size * 1.5), painter: _DiePainter(rx, ry, rz, size));
}

/// Rotations (x, y) that put [face] towards you.
(double, double) dieFaceAngles(int face) => switch (face) {
      1 => (0.0, 0.0),
      6 => (0.0, math.pi),
      2 => (0.0, -math.pi / 2),
      5 => (0.0, math.pi / 2),
      3 => (-math.pi / 2, 0.0),
      _ => (math.pi / 2, 0.0),
    };

class _DiePainter extends CustomPainter {
  _DiePainter(this.rx, this.ry, this.rz, this.s);
  final double rx, ry, rz, s;

  // Faces: value, normal, and two axes on the face.
  static const _faces = [
    (1, [0.0, 0.0, 1.0], [1.0, 0.0, 0.0], [0.0, 1.0, 0.0]),
    (6, [0.0, 0.0, -1.0], [-1.0, 0.0, 0.0], [0.0, 1.0, 0.0]),
    (2, [1.0, 0.0, 0.0], [0.0, 0.0, -1.0], [0.0, 1.0, 0.0]),
    (5, [-1.0, 0.0, 0.0], [0.0, 0.0, 1.0], [0.0, 1.0, 0.0]),
    (3, [0.0, -1.0, 0.0], [1.0, 0.0, 0.0], [0.0, 0.0, 1.0]),
    (4, [0.0, 1.0, 0.0], [1.0, 0.0, 0.0], [0.0, 0.0, -1.0]),
  ];
  static const _pips = {
    1: [(0.0, 0.0)],
    2: [(-0.48, -0.48), (0.48, 0.48)],
    3: [(-0.48, -0.48), (0.0, 0.0), (0.48, 0.48)],
    4: [(-0.48, -0.48), (0.48, -0.48), (-0.48, 0.48), (0.48, 0.48)],
    5: [(-0.48, -0.48), (0.48, -0.48), (0.0, 0.0), (-0.48, 0.48), (0.48, 0.48)],
    6: [(-0.48, -0.52), (0.48, -0.52), (-0.48, 0.0), (0.48, 0.0), (-0.48, 0.52), (0.48, 0.52)],
  };

  List<double> _rot(List<double> v) {
    var x = v[0], y = v[1], z = v[2];
    var c = math.cos(rx), sn = math.sin(rx);
    final y1 = y * c - z * sn, z1 = y * sn + z * c;
    y = y1;
    z = z1;
    c = math.cos(ry);
    sn = math.sin(ry);
    final x2 = x * c + z * sn, z2 = -x * sn + z * c;
    x = x2;
    z = z2;
    c = math.cos(rz);
    sn = math.sin(rz);
    final x3 = x * c - y * sn, y3 = x * sn + y * c;
    return [x3, y3, z];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final h = s / 2;
    Offset proj(List<double> p) {
      final k = 1 / (1 - p[2] / (s * 6));
      return c + Offset(p[0] * k, p[1] * k);
    }

    // A rounded square on a face (a, b in -1..1), pushed out by [lift].
    Path rounded(List<double> n, List<double> u, List<double> v, double inset, double r, double lift) {
      final path = Path();
      final e = 1 - inset;
      var first = true;
      for (final (cx, cy, a0) in [(e - r, e - r, 0.0), (-(e - r), e - r, math.pi / 2), (-(e - r), -(e - r), math.pi), (e - r, -(e - r), 1.5 * math.pi)]) {
        for (var k = 0; k <= 5; k++) {
          final a = a0 + k / 5 * math.pi / 2;
          final fa = cx + math.cos(a) * r, fb = cy + math.sin(a) * r;
          final q = proj([n[0] * h * lift + (u[0] * fa + v[0] * fb) * h, n[1] * h * lift + (u[1] * fa + v[1] * fb) * h, n[2] * h * lift + (u[2] * fa + v[2] * fb) * h]);
          if (first) {
            path.moveTo(q.dx, q.dy);
            first = false;
          } else {
            path.lineTo(q.dx, q.dy);
          }
        }
      }
      return path..close();
    }

    final faces = <(double, int, List<double>, List<double>, List<double>)>[];
    for (final f in _faces) {
      final n = _rot(f.$2);
      if (n[2] <= -0.05) continue;
      faces.add((n[2], f.$1, n, _rot(f.$3), _rot(f.$4)));
    }
    faces.sort((a, b) => a.$1.compareTo(b.$1));
    // The body: each visible face's rounded outline, slightly in, in the edge
    // colour, so the corners look rounded and the edges catch the light.
    for (final f in faces) {
      canvas.drawPath(rounded(f.$3, f.$4, f.$5, 0.0, 0.32, 0.86), Paint()..color = Color.lerp(const VColor(0xFF6E7682), const VColor(0xFFD9DEE5), f.$1.clamp(0.0, 1.0))!);
    }
    for (final f in faces) {
      if (f.$1 < 0.08) continue;
      final light = f.$1.clamp(0.0, 1.0);
      final face = rounded(f.$3, f.$4, f.$5, 0.07, 0.26, 1.0);
      final b = face.getBounds();
      canvas.drawPath(
        face,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color.lerp(const VColor(0xFFB9C0CA), VColors.white, light)!, Color.lerp(const VColor(0xFF9AA2AD), const VColor(0xFFEDEFF3), light)!],
          ).createShader(b),
      );
      final n = f.$3, u = f.$4, v = f.$5;
      for (final p in _pips[f.$2]!) {
        final big = f.$2 == 1;
        final rad = big ? 0.27 : 0.17;
        Path ring(double r, double dx, double dy) {
          final path = Path();
          for (var k = 0; k <= 20; k++) {
            final a = k / 20 * 2 * math.pi;
            final ca = p.$1 + dx + math.cos(a) * r, cb = p.$2 + dy + math.sin(a) * r;
            final q = proj([n[0] * h * 1.002 + u[0] * h * ca + v[0] * h * cb, n[1] * h * 1.002 + u[1] * h * ca + v[1] * h * cb, n[2] * h * 1.002 + u[2] * h * ca + v[2] * h * cb]);
            k == 0 ? path.moveTo(q.dx, q.dy) : path.lineTo(q.dx, q.dy);
          }
          return path..close();
        }

        // A pip is cut into the die: a dark hole with a light lower edge.
        canvas.drawPath(ring(rad * 1.08, 0.015, 0.02), Paint()..color = VColors.white.withValues(alpha: 0.55 * light));
        canvas.drawPath(ring(rad, 0, 0), Paint()..color = big ? const VColor(0xFFC8102E) : const VColor(0xFF15181E));
        canvas.drawPath(ring(rad * 0.55, -0.04, -0.05), Paint()..color = (big ? const VColor(0xFF7E0A1D) : VColors.black).withValues(alpha: 0.5));
      }
    }
  }

  @override
  bool shouldRepaint(_DiePainter o) => o.rx != rx || o.ry != ry || o.rz != rz;
}

class DiceGame extends StatefulWidget {
  const DiceGame({super.key});
  @override
  State<DiceGame> createState() => _DiceGameState();
}

class _DiceGameState extends State<DiceGame> with SingleTickerProviderStateMixin {
  int bet = 500, face = 1, pick = 6;
  String mode = 'number', side = 'odd';
  bool busy = false;
  bool? win;
  String msg = '';
  final List<int> last = [];
  late final AnimationController roll = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));
  double sx = 0.5, sy = 0.7, sz = 0, ex = 0, ey = 0, ez = 0;
  int _bounces = 0;

  double get mult => mode == 'number' ? 5.7 : 1.95;

  @override
  void initState() {
    super.initState();
    // 28.5: the die rests flat, its number facing you.
    final a = dieFaceAngles(1);
    ex = sx = a.$1;
    ey = sy = a.$2;
    roll.addListener(_bounceSounds);
  }

  @override
  void dispose() {
    roll.dispose();
    super.dispose();
  }

  // 28.5: phases of a roll: shaken in the hand, thrown, bouncing, settling.
  static const _shakeEnd = 0.2, _throwEnd = 0.86;
  static const _hits = [0.47, 0.64, 0.75, 0.82];
  bool _thrown = false, _settled = false;

  // A clack each time the die hits the table.
  void _bounceSounds() {
    final v = roll.value;
    if (!_thrown && v >= _shakeEnd) {
      _thrown = true;
      sfxPlay('card_whoosh', volume: 0.4);
    }
    while (_bounces < _hits.length && v >= _hits[_bounces]) {
      sfxPlay('dice_hit_${_bounces.clamp(0, 2)}', volume: 0.75 - _bounces * 0.14);
      if (_bounces == 0) HapticFeedback.mediumImpact();
      if (_bounces == 1) HapticFeedback.lightImpact();
      _bounces++;
    }
    if (!_settled && v >= _throwEnd) {
      _settled = true;
      sfxPlay('dice_settle', volume: 0.5);
    }
  }

  Future<void> _roll() async {
    if (busy || !takeBet(context, bet, 'Dice Roll')) return;
    final result = _rng.nextInt(6) + 1;
    final a = dieFaceAngles(result);
    setState(() {
      busy = true;
      win = null;
      sx = ex;
      sy = ey;
      sz = ez;
      // Several full turns, ending flat with the result facing you.
      ex = a.$1 + 2 * math.pi * (3 + _rng.nextInt(2));
      ey = a.$2 + 2 * math.pi * (2 + _rng.nextInt(2));
      ez = 2 * math.pi * (_rng.nextBool() ? 1 : -1);
    });
    _bounces = 0;
    _thrown = _settled = false;
    sfxPlay('dice_shake', volume: 0.55);
    await roll.forward(from: 0);
    if (!mounted) return;
    sfxPlay('spin_land', volume: 0.6);
    final w = switch (mode) {
      'number' => result == pick,
      'oddeven' => side == 'odd' ? result.isOdd : result.isEven,
      _ => side == 'high' ? result >= 4 : result <= 3,
    };
    final paid = w ? (bet * mult).round() : 0;
    settle(context, bet, paid, 'Dice Roll');
    setState(() {
      face = result;
      busy = false;
      win = w;
      msg = w ? '+${fmt(paid - bet)}' : 'Lost ${fmt(bet)}';
      last.insert(0, result);
      if (last.length > 12) last.removeLast();
      // Keep the angles small for the next roll.
      ex = ex % (2 * math.pi);
      ey = ey % (2 * math.pi);
      ez = ez % (2 * math.pi);
      sx = ex;
      sy = ey;
      sz = ez;
    });
  }

  @override
  Widget build(BuildContext context) {
    final size = math.min(150.0, MediaQuery.sizeOf(context).width * 0.34);
    return GambleTable(
      title: 'Dice Roll',
      color: VColors.red,
      bottom: Column(mainAxisSize: MainAxisSize.min, children: [
        PremiumSwitch<String>(
          segments: const [ButtonSegment(value: 'number', label: Text('Number')), ButtonSegment(value: 'oddeven', label: Text('Odd/even')), ButtonSegment(value: 'highlow', label: Text('High/low'))],
          selected: {mode},
          onSelectionChanged: busy
              ? null
              : (v) => setState(() {
                    mode = v.first;
                    side = mode == 'oddeven' ? 'odd' : 'high';
                  }),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, alignment: WrapAlignment.center, children: [
          if (mode == 'number')
            for (var n = 1; n <= 6; n++)
              GestureDetector(
                onTap: busy
                    ? null
                    : () {
                        sfxPlay('chip', volume: 0.4);
                        setState(() => pick = n);
                      },
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: pick == n ? VColors.red : Colors.transparent, width: 2), boxShadow: pick == n ? [BoxShadow(color: VColors.red.withValues(alpha: 0.5), blurRadius: 10)] : null),
                  child: SizedBox(width: 40, height: 40, child: FittedBox(child: Die3D(rx: dieFaceAngles(n).$1, ry: dieFaceAngles(n).$2, rz: 0, size: 60))),
                ),
              )
          else
            for (final o in mode == 'oddeven' ? const ['odd', 'even'] : const ['high', 'low'])
              PremiumChip(label: Text(o == 'high' ? 'High (4-6)' : o == 'low' ? 'Low (1-3)' : o.toUpperCase()), selected: side == o, onSelected: busy ? null : (_) => setState(() => side = o)),
        ]),
        const SizedBox(height: 8),
        BetPicker(bet: bet, enabled: !busy, color: VColors.red, onChanged: (v) => setState(() => bet = v)),
        const SizedBox(height: 10),
        SizedBox(width: double.infinity, child: FilledButton(style: playStyle(VColors.red), onPressed: busy ? null : _roll, child: Text('Roll · win $mult×'))),
      ]),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        _History(items: [for (final n in last) _pill('$n', n == 1 ? VColors.red : const VColor(0xFF3A414D))]),
        SizedBox(
          height: size * 1.5 + 140,
          child: AnimatedBuilder(
            animation: roll,
            builder: (context, _) {
              final v = roll.value;
              final busyRoll = roll.isAnimating;
              double rx, ry, rz, x = 0, lift = 0, shakeX = 0, shakeY = 0;
              if (!busyRoll || v >= 1) {
                rx = ex;
                ry = ey;
                rz = ez;
              } else if (v < _shakeEnd) {
                // Shaken in the hand: quick small wobbles where it rests.
                final t = v / _shakeEnd;
                shakeX = math.sin(t * 38) * 10 * (1 - t * 0.3);
                shakeY = -12 - (math.cos(t * 31) * 7).abs();
                rx = sx + math.sin(t * 27) * 0.35;
                ry = sy + math.cos(t * 23) * 0.35;
                rz = sz + math.sin(t * 19) * 0.25;
              } else {
                final t = ((v - _shakeEnd) / (_throwEnd - _shakeEnd)).clamp(0.0, 1.0);
                final e = Curves.easeOutCubic.transform(t);
                // Tumbling to the result, then a small damped rock as it lands.
                final after = v > _throwEnd ? (v - _throwEnd) / (1 - _throwEnd) : 0.0;
                final rock = v > _throwEnd ? math.exp(-after * 6) * math.sin(after * 18) * 0.16 : 0.0;
                rx = sx + (ex - sx) * e + rock;
                ry = sy + (ey - sy) * e - rock * 0.6;
                rz = sz + (ez - sz) * e;
                // Thrown from the left, bouncing lower each time.
                x = (1 - Curves.easeOutQuart.transform(t)) * -150;
                final bounds = [_shakeEnd, ..._hits];
                const heights = [140.0, 60.0, 24.0, 8.0];
                for (var k = 0; k < 4; k++) {
                  if (v >= bounds[k] && v < bounds[k + 1]) lift = math.sin((v - bounds[k]) / (bounds[k + 1] - bounds[k]) * math.pi) * heights[k];
                }
              }
              final shadow = (1 - lift / 220).clamp(0.3, 1.0);
              return Stack(alignment: Alignment.bottomCenter, children: [
                // The felt.
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: Container(
                    height: 70,
                    decoration: BoxDecoration(gradient: RadialGradient(center: Alignment.topCenter, radius: 1.2, colors: [VColors.red.withValues(alpha: 0.16), Colors.transparent])),
                  ),
                ),
                Positioned(
                  bottom: 10,
                  child: Transform.translate(
                    offset: Offset(x + shakeX, 0),
                    child: Container(
                      width: size * 0.95 * shadow,
                      height: 18 * shadow,
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(100), boxShadow: [BoxShadow(color: const VShadow(0xFF000000).withValues(alpha: 0.55 * shadow), blurRadius: 14, spreadRadius: 1)]),
                    ),
                  ),
                ),
                Positioned(
                  bottom: 2 + lift - shakeY,
                  child: Transform.translate(
                    offset: Offset(x + shakeX, 0),
                    child: RepaintBoundary(child: Die3D(rx: rx, ry: ry, rz: rz, size: size)),
                  ),
                ),
                if (!busyRoll && win != null)
                  Positioned(
                    top: 0,
                    child: TweenAnimationBuilder<double>(
                      key: ValueKey(last.length),
                      tween: Tween(begin: 0, end: 1),
                      duration: const Duration(milliseconds: 420),
                      curve: Curves.easeOutBack,
                      builder: (context, k, _) => Transform.scale(
                        scale: k,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                          decoration: BoxDecoration(color: (win! ? VColors.green : VColors.red).withValues(alpha: 0.18), borderRadius: BorderRadius.circular(40), border: Border.all(color: win! ? VColors.green : VColors.red)),
                          child: Text('Rolled $face', style: VText.d(18, weight: FontWeight.w900, color: win! ? VColors.green : VColors.white)),
                        ),
                      ),
                    ),
                  ),
              ]);
            },
          ),
        ),
        ResultLine(text: msg, win: win),
      ]),
    );
  }
}

// ---------------------------------------------------------------- 3. roulette

const kReds = {1, 3, 5, 7, 9, 12, 14, 16, 18, 19, 21, 23, 25, 27, 30, 32, 34, 36};
const kWheelOrder = [0, 32, 15, 19, 4, 21, 2, 25, 17, 34, 6, 27, 13, 36, 11, 30, 8, 23, 10, 5, 24, 16, 33, 1, 20, 14, 31, 9, 22, 18, 29, 7, 28, 12, 35, 3, 26];

Color rouletteColor(int n) => n == 0 ? const VColor(0xFF1E9E55) : kReds.contains(n) ? const VColor(0xFFD7263D) : const VColor(0xFF15181D);

class RouletteGame extends StatefulWidget {
  const RouletteGame({super.key});
  @override
  State<RouletteGame> createState() => _RouletteGameState();
}

class _RouletteGameState extends State<RouletteGame> with SingleTickerProviderStateMixin {
  int bet = 500, result = -1, slot = 0;
  String kind = 'red';
  int number = 17;
  bool busy = false;
  bool? win;
  String msg = '';
  final List<int> last = [];
  double wheel0 = 0, wheel1 = 0, ball0 = 0;
  late final AnimationController ctl = AnimationController(vsync: this, duration: const Duration(milliseconds: 6200));
  int _lastFret = -1;

  @override
  void initState() {
    super.initState();
    ctl.addListener(_ticks);
  }

  @override
  void dispose() {
    ctl.dispose();
    super.dispose();
  }

  int get mult => switch (kind) { 'number' => 36, 'dozen1' || 'dozen2' || 'dozen3' || 'col1' || 'col2' || 'col3' => 3, _ => 2 };

  bool _wins(int n) => switch (kind) {
        'number' => n == number,
        'red' => kReds.contains(n),
        'black' => n != 0 && !kReds.contains(n),
        'odd' => n != 0 && n.isOdd,
        'even' => n != 0 && n.isEven,
        'low' => n >= 1 && n <= 18,
        'high' => n >= 19,
        'dozen1' => n >= 1 && n <= 12,
        'dozen2' => n >= 13 && n <= 24,
        'dozen3' => n >= 25,
        'col1' => n != 0 && n % 3 == 1,
        'col2' => n != 0 && n % 3 == 2,
        _ => n != 0 && n % 3 == 0,
      };

  String get betLabel => switch (kind) {
        'number' => 'Number $number',
        'dozen1' => '1st 12',
        'dozen2' => '2nd 12',
        'dozen3' => '3rd 12',
        'col1' || 'col2' || 'col3' => 'Column ${kind.substring(3)}',
        'low' => '1-18',
        'high' => '19-36',
        _ => kind.toUpperCase(),
      };

  // Wheel and ball positions at time v (turns; the wheel turns clockwise, the
  // ball anticlockwise, then the ball drops into its pocket and rides along).
  double wheelAt(double v) => wheel0 + (wheel1 - wheel0) * Curves.easeOutCubic.transform(v);
  double pocketAt(double v) => wheelAt(v) + slot / 37;
  double ballAt(double v) {
    const drop = 0.78;
    if (v >= drop) return pocketAt(v);
    final end = pocketAt(drop);
    final e = Curves.easeOutCubic.transform(v / drop);
    return ball0 + (end - ball0) * e;
  }

  double ballRadius(double v) {
    if (v < 0.62) return 0.9;
    if (v < 0.78) return 0.9 - (v - 0.62) / 0.16 * 0.2 + math.sin((v - 0.62) / 0.16 * math.pi * 3).abs() * 0.04;
    final k = ((v - 0.78) / 0.12).clamp(0.0, 1.0);
    return 0.7 - 0.06 * k + math.sin(k * math.pi * 2).abs() * 0.03 * (1 - k);
  }

  void _ticks() {
    final v = ctl.value;
    if (v > 0.62 && v < 0.9) {
      final rel = (ballAt(v) - wheelAt(v)) * 37;
      final f = rel.floor();
      if (f != _lastFret) {
        _lastFret = f;
        PackSfx.instance.tick(volume: 0.3);
      }
    }
  }

  Future<void> _spin() async {
    if (busy || !takeBet(context, bet, 'Roulette')) return;
    final n = _rng.nextInt(37);
    slot = kWheelOrder.indexOf(n);
    wheel0 = wheel0 + (wheel1 - wheel0);
    wheel0 %= 1;
    wheel1 = wheel0 + 2 + _rng.nextDouble();
    // The ball starts at the top and goes the other way, several laps.
    ball0 = (pocketAt(0.78) - 0.25) + 7 + _rng.nextDouble();
    _lastFret = -1;
    setState(() {
      busy = true;
      win = null;
      result = -1;
    });
    PackSfx.instance.preloadTicks();
    sfxPlay('card_whoosh', volume: 0.5);
    await ctl.forward(from: 0);
    if (!mounted) return;
    sfxPlay('spin_land', volume: 0.7);
    final w = _wins(n);
    settle(context, bet, w ? bet * mult : 0, 'Roulette');
    setState(() {
      busy = false;
      result = n;
      win = w;
      msg = w ? '+${fmt(bet * mult - bet)}' : 'Lost ${fmt(bet)}';
      last.insert(0, n);
      if (last.length > 14) last.removeLast();
      wheel0 = wheel1 % 1;
      wheel1 = wheel0;
    });
  }

  void _pick(String k, [int? n]) {
    if (busy) return;
    sfxPlay('chip', volume: 0.45);
    setState(() {
      kind = k;
      if (n != null) number = n;
    });
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final size = math.min(300.0, w * 0.7);
    return GambleTable(
      title: 'Roulette',
      color: VColors.green,
      bottom: Column(mainAxisSize: MainAxisSize.min, children: [
        RouletteBoard(kind: kind, number: number, result: result, onPick: _pick),
        const SizedBox(height: 8),
        BetPicker(bet: bet, enabled: !busy, color: VColors.green, onChanged: (v) => setState(() => bet = v)),
        const SizedBox(height: 10),
        SizedBox(width: double.infinity, child: FilledButton(style: playStyle(VColors.green), onPressed: busy ? null : _spin, child: Text('Spin · $betLabel · win $mult×'))),
      ]),
      child: SingleChildScrollView(
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          _History(items: [for (final n in last) _pill('$n', rouletteColor(n))]),
          const SizedBox(height: 6),
          AnimatedBuilder(
            animation: ctl,
            builder: (context, _) {
              final v = busy ? ctl.value : 1.0;
              final wa = (busy ? wheelAt(v) : wheel0) * 2 * math.pi;
              final ba = (busy ? ballAt(v) : wheel0 + slot / 37) * 2 * math.pi;
              final br = busy ? ballRadius(v) : 0.64;
              return SizedBox(
                width: size,
                height: size,
                child: Stack(children: [
                  Transform.rotate(angle: wa, child: CustomPaint(size: Size.square(size), painter: _WheelPainter(highlight: busy ? -1 : (result >= 0 ? slot : -1)))),
                  // The ball.
                  if (busy || result >= 0)
                    Positioned(
                      left: size / 2 + math.sin(ba) * size / 2 * br - 7,
                      top: size / 2 - math.cos(ba) * size / 2 * br - 7,
                      child: Container(
                        width: 14,
                        height: 14,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(center: Alignment(-0.4, -0.4), colors: [VColors.white, VColor(0xFFCFD5DC), VColor(0xFF7A828C)]),
                          boxShadow: [BoxShadow(color: VShadow(0x8A000000), blurRadius: 4, offset: Offset(1, 2))],
                        ),
                      ),
                    ),
                ]),
              );
            },
          ),
          const SizedBox(height: 10),
          if (result >= 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
              decoration: BoxDecoration(color: rouletteColor(result), borderRadius: BorderRadius.circular(20), border: Border.all(color: VColors.white38), boxShadow: [BoxShadow(color: rouletteColor(result).withValues(alpha: 0.6), blurRadius: 16)]),
              child: Text('$result', style: VText.d(28, color: VColors.white, weight: FontWeight.w900)),
            ),
          const SizedBox(height: 6),
          ResultLine(text: msg, win: win),
        ]),
      ),
    );
  }
}

/// 45.0: the wheel and its ball at [v] (0 to 1), landing on [number]. The same
/// turn on every device. [turn]: where the wheel starts.
class RouletteWheel extends StatelessWidget {
  const RouletteWheel({super.key, required this.v, required this.number, required this.size, this.turn = 0});
  final double v, size, turn;
  final int number;
  @override
  Widget build(BuildContext context) {
    final slot = kWheelOrder.indexOf(number);
    double wheel(double v) => turn + 2.4 * Curves.easeOutCubic.transform(v);
    const drop = 0.78;
    final end = wheel(drop) + slot / 37, from = end + 6.75;
    final ball = v >= drop ? wheel(v) + slot / 37 : from + (end - from) * Curves.easeOutCubic.transform(v / drop);
    final k = ((v - drop) / 0.12).clamp(0.0, 1.0);
    final far = v < 0.62 ? 0.9 : v < drop ? 0.9 - (v - 0.62) / 0.16 * 0.2 + math.sin((v - 0.62) / 0.16 * math.pi * 3).abs() * 0.04 : 0.7 - 0.06 * k + math.sin(k * math.pi * 2).abs() * 0.03 * (1 - k);
    final a = ball * 2 * math.pi;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(children: [
        Transform.rotate(angle: wheel(v) * 2 * math.pi, child: CustomPaint(size: Size.square(size), painter: _WheelPainter(highlight: v >= 1 ? slot : -1))),
        Positioned(
          left: size / 2 + math.sin(a) * size / 2 * far - 7,
          top: size / 2 - math.cos(a) * size / 2 * far - 7,
          child: Container(
            width: 14,
            height: 14,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(center: Alignment(-0.4, -0.4), colors: [VColors.white, VColor(0xFFCFD5DC), VColor(0xFF7A828C)]),
              boxShadow: [BoxShadow(color: VShadow(0x8A000000), blurRadius: 4, offset: Offset(1, 2))],
            ),
          ),
        ),
      ]),
    );
  }
}

/// The wheel: a wooden rim, the ball track, numbered pockets with metal
/// frets, and a turned brass turret in the middle. Pocket 0 is at the top.
class _WheelPainter extends CustomPainter {
  _WheelPainter({this.highlight = -1});
  final int highlight;
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    // Wood rim and the ball track.
    canvas.drawCircle(c, r, Paint()..shader = const RadialGradient(colors: [VColor(0xFF6B3E14), VColor(0xFF3A1F08)], stops: [0.85, 1]).createShader(Rect.fromCircle(center: c, radius: r)));
    canvas.drawCircle(c, r * 0.94, Paint()..shader = const RadialGradient(colors: [VColor(0xFF2A2F36), VColor(0xFF111418)], stops: [0.8, 1]).createShader(Rect.fromCircle(center: c, radius: r * 0.94)));
    canvas.drawCircle(c, r * 0.94, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = const VColor(0xFFFFD25A).withValues(alpha: 0.6));
    final seg = 2 * math.pi / 37;
    final ring = Rect.fromCircle(center: c, radius: r * 0.8);
    for (var i = 0; i < 37; i++) {
      final n = kWheelOrder[i];
      final start = -math.pi / 2 - seg / 2 + i * seg;
      canvas.drawArc(ring, start, seg, true, Paint()..color = rouletteColor(n));
      if (i == highlight) canvas.drawArc(ring, start, seg, true, Paint()..color = VColors.white.withValues(alpha: 0.3));
      final tp = TextPainter(text: TextSpan(text: '$n', style: TextStyle(color: VColors.white, fontSize: r * 0.07, fontWeight: FontWeight.w800)), textDirection: TextDirection.ltr)..layout();
      final a = start + seg / 2;
      canvas.save();
      canvas.translate(c.dx + math.cos(a) * r * 0.73, c.dy + math.sin(a) * r * 0.73);
      canvas.rotate(a + math.pi / 2);
      tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
      canvas.restore();
      // Metal fret between pockets.
      final fa = start;
      canvas.drawLine(c + Offset(math.cos(fa), math.sin(fa)) * r * 0.56, c + Offset(math.cos(fa), math.sin(fa)) * r * 0.8, Paint()..color = const VColor(0xFFD9C27A)..strokeWidth = 1.4);
    }
    // Inner cone.
    canvas.drawCircle(c, r * 0.56, Paint()..shader = const SweepGradient(colors: [VColor(0xFF5A3A12), VColor(0xFF8A5E22), VColor(0xFF5A3A12), VColor(0xFF8A5E22), VColor(0xFF5A3A12)]).createShader(Rect.fromCircle(center: c, radius: r * 0.56)));
    canvas.drawCircle(c, r * 0.56, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = const VColor(0xFFD9C27A));
    // Turret.
    canvas.drawCircle(c, r * 0.2, Paint()..shader = const RadialGradient(center: Alignment(-0.3, -0.3), colors: [VColor(0xFFFFF0B8), VColor(0xFFE0B14A), VColor(0xFF7A5418)]).createShader(Rect.fromCircle(center: c, radius: r * 0.2)));
    for (var k = 0; k < 4; k++) {
      final a = k * math.pi / 2;
      canvas.drawLine(c, c + Offset(math.cos(a), math.sin(a)) * r * 0.34, Paint()..color = const VColor(0xFFE0B14A)..strokeWidth = r * 0.035..strokeCap = StrokeCap.round);
      canvas.drawCircle(c + Offset(math.cos(a), math.sin(a)) * r * 0.34, r * 0.03, Paint()..color = const VColor(0xFFFFE08A));
    }
    canvas.drawCircle(c, r * 0.07, Paint()..color = const VColor(0xFFFFE08A));
  }

  @override
  bool shouldRepaint(_WheelPainter old) => old.highlight != highlight;
}

/// The betting board: 0, the numbers in 3 rows of 12, columns, dozens and
/// the even-money bets. Tap where you bet.
class RouletteBoard extends StatelessWidget {
  const RouletteBoard({super.key, required this.kind, required this.number, required this.result, required this.onPick});
  final String kind;
  final int number, result;
  final void Function(String kind, [int? n]) onPick;
  @override
  Widget build(BuildContext context) {
    const felt = VColor(0xFF0D4A2C);
    Widget cell(String label, Color color, bool on, VoidCallback f, {int flex = 1, bool hit = false}) => Expanded(
          flex: flex,
          child: GestureDetector(
            onTap: f,
            child: Container(
              height: 30,
              margin: const EdgeInsets.all(1),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(3),
                border: Border.all(color: on ? const VColor(0xFFFFD25A) : (hit ? VColors.white : VColors.white24), width: on || hit ? 2 : 1),
                boxShadow: on ? [const BoxShadow(color: VColor(0xFFFFD25A), blurRadius: 8)] : null,
              ),
              child: FittedBox(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 2), child: Text(label, style: VText.b(11, weight: FontWeight.w900, color: VColors.white)))),
            ),
          ),
        );
    final rows = [
      for (var row = 2; row >= 0; row--) [for (var col = 0; col < 12; col++) col * 3 + row + 1],
    ];
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: ShapeDecoration(
        gradient: const LinearGradient(colors: [VColor(0xFF0F5A35), felt]),
        shape: cutShape(cut: 10, side: const BorderSide(color: VColor(0xFFD9C27A), width: 1.2)),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 30,
            child: GestureDetector(
              onTap: () => onPick('number', 0),
              child: Container(
                height: 94,
                margin: const EdgeInsets.all(1),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: rouletteColor(0), borderRadius: BorderRadius.circular(3), border: Border.all(color: kind == 'number' && number == 0 ? const VColor(0xFFFFD25A) : VColors.white24, width: kind == 'number' && number == 0 ? 2 : 1)),
                child: Text('0', style: VText.b(12, weight: FontWeight.w900, color: VColors.white)),
              ),
            ),
          ),
          Expanded(
            child: Column(children: [
              for (final (ri, r) in rows.indexed)
                Row(children: [
                  for (final n in r) cell('$n', rouletteColor(n), kind == 'number' && number == n, () => onPick('number', n), hit: result == n),
                  cell('2:1', felt, kind == 'col${3 - ri}', () => onPick('col${3 - ri}')),
                ]),
            ]),
          ),
        ]),
        Padding(
          padding: const EdgeInsets.only(left: 30),
          child: Column(children: [
            Row(children: [
              cell('1st 12', felt, kind == 'dozen1', () => onPick('dozen1'), flex: 4),
              cell('2nd 12', felt, kind == 'dozen2', () => onPick('dozen2'), flex: 4),
              cell('3rd 12', felt, kind == 'dozen3', () => onPick('dozen3'), flex: 4),
              const Expanded(child: SizedBox()),
            ]),
            Row(children: [
              cell('1-18', felt, kind == 'low', () => onPick('low'), flex: 2),
              cell('EVEN', felt, kind == 'even', () => onPick('even'), flex: 2),
              cell('', const VColor(0xFFD7263D), kind == 'red', () => onPick('red'), flex: 2),
              cell('', const VColor(0xFF15181D), kind == 'black', () => onPick('black'), flex: 2),
              cell('ODD', felt, kind == 'odd', () => onPick('odd'), flex: 2),
              cell('19-36', felt, kind == 'high', () => onPick('high'), flex: 2),
              const Expanded(child: SizedBox()),
            ]),
          ]),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- 4. slots

/// A slot symbol, drawn (no emojis): a coloured gem plate with an icon or
/// lettering. Rarer symbols pay more.
class SlotSymbol {
  const SlotSymbol(this.id, this.name, this.pay, this.weight, this.colors, {this.icon, this.text});
  final String id, name;
  final int pay, weight;
  final List<Color> colors;
  final IconData? icon;
  final String? text;
}

const kSlotSymbols = [
  SlotSymbol('cherry', 'Cherry', 5, 30, [VColor(0xFFFF5A6E), VColor(0xFF8E0E24)], icon: Icons.spa),
  SlotSymbol('bar', 'Bar', 8, 25, [VColor(0xFF8F9BAA), VColor(0xFF2A3038)], text: 'BAR'),
  SlotSymbol('bell', 'Bell', 12, 18, [VColor(0xFFFFD25A), VColor(0xFF9C6B12)], icon: Icons.notifications_active),
  SlotSymbol('star', 'Star', 15, 12, [VColor(0xFF7FD4FF), VColor(0xFF1E5E9E)], icon: Icons.star),
  SlotSymbol('diamond', 'Diamond', 25, 10, [VColor(0xFFB57BFF), VColor(0xFF4A1E8E)], icon: Icons.diamond),
  SlotSymbol('seven', 'Seven', 60, 5, [VColor(0xFFFF4655), VColor(0xFF7A0E1A)], text: '7'),
  SlotSymbol('valowish', 'VALOWISH', 100, 3, [VColor(0xFFFFE08A), VColor(0xFFB8860B)]),
];

class SlotIcon extends StatelessWidget {
  const SlotIcon({super.key, required this.sym, required this.size, this.glow = false});
  final SlotSymbol sym;
  final double size;
  final bool glow;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * 0.22),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: sym.colors),
          border: Border.all(color: VColors.white.withValues(alpha: 0.55), width: size * 0.03),
          boxShadow: [BoxShadow(color: sym.colors.first.withValues(alpha: glow ? 0.9 : 0.35), blurRadius: glow ? size * 0.35 : size * 0.12)],
        ),
        child: Stack(alignment: Alignment.center, children: [
          // Gloss.
          Positioned(top: size * 0.06, left: size * 0.1, right: size * 0.1, height: size * 0.32, child: DecoratedBox(decoration: BoxDecoration(borderRadius: BorderRadius.circular(size * 0.18), gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [VColors.white.withValues(alpha: 0.45), VColors.white.withValues(alpha: 0)])))),
          if (sym.id == 'valowish')
            Image.asset('assets/branding/valowish-mark-256.png', width: size * 0.62, color: const VColor(0xFF5A3A00), colorBlendMode: BlendMode.srcIn)
          else if (sym.icon != null)
            Icon(sym.icon, size: size * 0.58, color: VColors.white, shadows: const [Shadow(color: VColors.black54, blurRadius: 6)])
          else
            Text(sym.text!, style: VText.d(sym.text == '7' ? size * 0.7 : size * 0.32, weight: FontWeight.w900, color: VColors.white).copyWith(shadows: const [Shadow(color: VColors.black54, blurRadius: 6)])),
        ]),
      );
}

class SlotsGame extends StatefulWidget {
  const SlotsGame({super.key});
  @override
  State<SlotsGame> createState() => _SlotsGameState();
}

class _SlotsGameState extends State<SlotsGame> with TickerProviderStateMixin {
  int bet = 500;
  bool busy = false;
  bool? win;
  String msg = '';
  List<int> result = [5, 6, 5];
  // Each reel: a strip of symbols and how far it has scrolled.
  late List<List<int>> strips = [for (var k = 0; k < 3; k++) _strip(result[k])];
  late final List<AnimationController> reels = [for (var k = 0; k < 3; k++) AnimationController(vsync: this, duration: Duration(milliseconds: 1600 + k * 550), value: 1)];
  late final AnimationController lights = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();
  final List<int> _lastRow = [0, 0, 0];
  Set<int> winners = {};

  static const _len = 32;

  int _pick() {
    var x = _rng.nextInt(kSlotSymbols.fold(0, (a, s) => a + s.weight));
    for (var i = 0; i < kSlotSymbols.length; i++) {
      x -= kSlotSymbols[i].weight;
      if (x < 0) return i;
    }
    return 0;
  }

  // A strip that ends (at the bottom index) on [end].
  List<int> _strip(int end) => [for (var i = 0; i < _len - 2; i++) _rng.nextInt(kSlotSymbols.length), end, _rng.nextInt(kSlotSymbols.length)];

  @override
  void initState() {
    super.initState();
    for (var k = 0; k < 3; k++) {
      final kk = k;
      reels[k].addListener(() => _tickReel(kk));
    }
  }

  @override
  void dispose() {
    for (final r in reels) {
      r.dispose();
    }
    lights.dispose();
    super.dispose();
  }

  // How far a reel has rolled, in rows (0 to _len - 3), with a small bounce
  // past the stop at the end.
  double _pos(int k) {
    final v = reels[k].value;
    return (_len - 3) * Curves.easeOutCubic.transform(v) + (v > 0.88 && v < 1 ? math.sin((v - 0.88) / 0.12 * math.pi) * 0.22 : 0);
  }

  void _tickReel(int k) {
    final row = _pos(k).floor();
    if (row != _lastRow[k] && reels[k].isAnimating) {
      _lastRow[k] = row;
      if (k == 2 || reels[2].value < 0.02 || !reels[2].isAnimating) PackSfx.instance.tick(volume: 0.28);
    }
  }

  Future<void> _spin() async {
    if (busy || !takeBet(context, bet, 'Slots')) return;
    result = [_pick(), _pick(), _pick()];
    setState(() {
      busy = true;
      win = null;
      winners = {};
      // The new strip starts where the last one stopped (rows 29 to 31).
      strips = [
        for (var k = 0; k < 3; k++) [strips[k][_len - 3], strips[k][_len - 2], strips[k][_len - 1], for (var i = 0; i < _len - 6; i++) _rng.nextInt(kSlotSymbols.length), _rng.nextInt(kSlotSymbols.length), result[k], _rng.nextInt(kSlotSymbols.length)],
      ];
    });
    PackSfx.instance.preloadTicks();
    sfxPlay('card_whoosh', volume: 0.4);
    for (var k = 0; k < 3; k++) {
      _lastRow[k] = 0;
      final kk = k;
      reels[k].forward(from: 0).then((_) {
        if (!mounted) return;
        sfxPlay('spin_land', volume: 0.55);
        HapticFeedback.selectionClick();
        if (kk == 2) _done();
      });
    }
  }

  void _done() {
    final r = result;
    var paid = 0;
    if (r[0] == r[1] && r[1] == r[2]) {
      paid = bet * kSlotSymbols[r[0]].pay;
      winners = {0, 1, 2};
    } else if (r[0] == r[1] || r[1] == r[2] || r[0] == r[2]) {
      paid = (bet * 1.5).round();
      winners = {for (var k = 0; k < 3; k++) if (r.where((x) => x == r[k]).length > 1) k};
    } else if (r.where((x) => kSlotSymbols[x].id == 'cherry').length == 1) {
      paid = (bet * 0.5).round();
      winners = {r.indexWhere((x) => kSlotSymbols[x].id == 'cherry')};
    }
    settle(context, bet, paid, 'Slots');
    setState(() {
      busy = false;
      if (paid > bet) {
        win = true;
        msg = '+${fmt(paid - bet)}';
      } else if (paid > 0) {
        win = true;
        msg = 'Back ${fmt(paid)}';
      } else {
        win = false;
        msg = 'Lost ${fmt(bet)}';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final cell = math.min(104.0, (w - 110) / 3);
    final reelH = cell * 3;
    return GambleTable(
      title: 'Slots',
      color: VColors.violet,
      bottom: Column(mainAxisSize: MainAxisSize.min, children: [
        BetPicker(bet: bet, enabled: !busy, color: VColors.violet, onChanged: (v) => setState(() => bet = v)),
        const SizedBox(height: 10),
        SizedBox(width: double.infinity, child: FilledButton(style: playStyle(VColors.violet), onPressed: busy ? null : _spin, child: const Text('Spin'))),
      ]),
      child: SingleChildScrollView(
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          // The cabinet, with running lights around it.
          AnimatedBuilder(
            animation: lights,
            builder: (context, child) => CustomPaint(painter: _BulbsPainter(lights.value, busy || win == true), child: child),
            child: Container(
              margin: const EdgeInsets.all(10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(22),
                gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [VColor(0xFF3A1F6E), VColor(0xFF1A0E33)]),
                border: Border.all(color: const VColor(0xFFFFD25A), width: 3),
                boxShadow: [BoxShadow(color: VColors.violet.withValues(alpha: 0.5), blurRadius: 30)],
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('VALOWISH slots', style: VText.d(18, weight: FontWeight.w900, color: const VColor(0xFFFFE08A), spacing: 3)),
                const SizedBox(height: 8),
                Stack(alignment: Alignment.center, children: [
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    for (var k = 0; k < 3; k++)
                      Container(
                        width: cell,
                        height: reelH,
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [VColor(0xFF9AA3AE), VColors.white, VColors.white, VColor(0xFF9AA3AE)], stops: [0, 0.2, 0.8, 1]),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: AnimatedBuilder(
                          animation: reels[k],
                          builder: (context, _) {
                            final p = _pos(k);
                            final moving = reels[k].isAnimating && reels[k].value < 0.85;
                            // Symbols scroll down; the middle row is the payline.
                            return Stack(children: [
                              // Row i sits at (p + 2 - i) rows from the top, so the
                              // symbols roll downwards; the middle row is the payline.
                              for (var i = 0; i < strips[k].length; i++)
                                if (p + 2 - i > -1 && p + 2 - i < 3)
                                  Positioned(
                                    left: cell * 0.12,
                                    top: (p + 2 - i) * cell + cell * 0.12,
                                    child: Opacity(
                                      opacity: moving ? 0.75 : 1,
                                      child: Transform(
                                        alignment: Alignment.center,
                                        transform: Matrix4.diagonal3Values(1, moving ? 1.18 : 1, 1),
                                        child: SlotIcon(sym: kSlotSymbols[strips[k][i]], size: cell * 0.76, glow: !busy && winners.contains(k) && i == _len - 2),
                                      ),
                                    ),
                                  ),
                              // Depth shading at the top and bottom.
                              Positioned.fill(
                                child: IgnorePointer(
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [VColors.black.withValues(alpha: 0.5), Colors.transparent, Colors.transparent, VColors.black.withValues(alpha: 0.5)], stops: const [0, 0.28, 0.72, 1]),
                                    ),
                                  ),
                                ),
                              ),
                            ]);
                          },
                        ),
                      ),
                  ]),
                  // The payline.
                  IgnorePointer(
                    child: Container(
                      height: cell,
                      width: cell * 3 + 18,
                      decoration: BoxDecoration(border: Border.symmetric(horizontal: BorderSide(color: (win == true && !busy) ? const VColor(0xFFFFD25A) : const VColor(0xFFFF4655).withValues(alpha: 0.7), width: 2))),
                    ),
                  ),
                ]),
              ]),
            ),
          ),
          const SizedBox(height: 12),
          ResultLine(text: msg, win: win),
          const SizedBox(height: 12),
          // Paytable.
          Wrap(spacing: 10, runSpacing: 8, alignment: WrapAlignment.center, children: [
            for (final sym in kSlotSymbols.reversed)
              Container(
                padding: const EdgeInsets.fromLTRB(6, 4, 10, 4),
                decoration: BoxDecoration(color: VColors.black38, borderRadius: BorderRadius.circular(10), border: Border.all(color: VColors.white12)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  for (var i = 0; i < 3; i++) Padding(padding: const EdgeInsets.only(right: 2), child: SlotIcon(sym: sym, size: 18)),
                  const SizedBox(width: 6),
                  Text('${sym.pay}×', style: VText.d(14, weight: FontWeight.w900, color: const VColor(0xFFFFE08A))),
                ]),
              ),
            Text('Any pair 1.5× · one cherry 0.5×', style: VText.b(11, color: VColors.white70)),
          ]),
        ]),
      ),
    );
  }
}

class _BulbsPainter extends CustomPainter {
  _BulbsPainter(this.t, this.on);
  final double t;
  final bool on;
  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(Rect.fromLTWH(4, 4, size.width - 8, size.height - 8), const Radius.circular(26));
    final m = (Path()..addRRect(r)).computeMetrics().first;
    const n = 36;
    for (var i = 0; i < n; i++) {
      final tg = m.getTangentForOffset(m.length * i / n)!;
      final lit = on ? ((i + (t * n).floor()) % 3 == 0) : i.isEven;
      canvas.drawCircle(tg.position, 4, Paint()..color = lit ? const VColor(0xFFFFE08A) : const VColor(0xFF6B5A2A));
      if (lit) canvas.drawCircle(tg.position, 7, Paint()..color = const VColor(0xFFFFE08A).withValues(alpha: 0.25));
    }
  }

  @override
  bool shouldRepaint(_BulbsPainter old) => old.t != t || old.on != on;
}
