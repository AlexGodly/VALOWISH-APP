// VALOWISH 46.0: backgammon, ludo, dominoes, the hex map, corner blocks, the
// minefield, dice party, bingo and the property game on the screen.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../engine/engine.dart' show fmt;
import '../games/board_match.dart';
import '../games/races.dart';
import 'board_page.dart';
import 'boards_grid.dart';
import 'theme.dart';

/// A die's face with its dots.
class DieFace extends StatelessWidget {
  const DieFace(this.n, {super.key, this.size = 44, this.color = const Color(0xFFF6F1E7), this.dot = const Color(0xFF1A1D22), this.faded = false, this.kept = false, this.onTap, this.roll});
  final int n;
  final double size;
  final Color color, dot;
  final bool faded, kept;
  final VoidCallback? onTap;

  /// Changes with every roll: then it tumbles.
  final Object? roll;
  @override
  Widget build(BuildContext context) {
    final face = CustomPaint(size: Size.square(size), painter: _DiePaint(n, color, dot, kept));
    return GestureDetector(
      onTap: onTap,
      child: Opacity(
        opacity: faded ? 0.35 : 1,
        child: roll == null
            ? face
            : TweenAnimationBuilder<double>(
                key: ValueKey(roll),
                tween: Tween(begin: 1, end: 0),
                duration: const Duration(milliseconds: 520),
                curve: Curves.easeOutCubic,
                builder: (_, v, __) => Transform.rotate(angle: v * 5, child: Transform.scale(scale: 1 + v * 0.35, child: v > 0.25 ? CustomPaint(size: Size.square(size), painter: _DiePaint(1 + (v * 37).floor() % 6, color, dot, kept)) : face)),
              ),
      ),
    );
  }
}

class _DiePaint extends CustomPainter {
  _DiePaint(this.n, this.color, this.dot, this.kept);
  final int n;
  final Color color, dot;
  final bool kept;
  static const _at = {
    1: [(0.5, 0.5)],
    2: [(0.27, 0.27), (0.73, 0.73)],
    3: [(0.25, 0.25), (0.5, 0.5), (0.75, 0.75)],
    4: [(0.27, 0.27), (0.73, 0.27), (0.27, 0.73), (0.73, 0.73)],
    5: [(0.25, 0.25), (0.75, 0.25), (0.5, 0.5), (0.25, 0.75), (0.75, 0.75)],
    6: [(0.28, 0.23), (0.72, 0.23), (0.28, 0.5), (0.72, 0.5), (0.28, 0.77), (0.72, 0.77)],
  };
  @override
  void paint(Canvas c, Size s) {
    final q = s.width, r = RRect.fromRectAndRadius(Rect.fromLTWH(q * 0.04, q * 0.02, q * 0.92, q * 0.92), Radius.circular(q * 0.2));
    c.drawRRect(r.shift(Offset(0, q * 0.06)), Paint()..color = const Color(0x77000000));
    c.drawRRect(r, Paint()..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.lerp(color, Colors.white, 0.5)!, color, Color.lerp(color, Colors.black, 0.16)!]).createShader(r.outerRect));
    if (kept) {
      c.drawRRect(r, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(2.5, q * 0.07)
        ..color = VColors.gold);
    }
    for (final (x, y) in _at[n] ?? const <(double, double)>[]) {
      c.drawCircle(Offset(x * q, y * q * 0.96), q * 0.085, Paint()..color = dot);
    }
  }

  @override
  bool shouldRepaint(_DiePaint o) => o.n != n || o.kept != kept || o.color != color;
}

// ---------------------------------------------------------------- backgammon

class BackgammonView extends StatefulWidget {
  const BackgammonView(this.t, {super.key});
  final BoardTable t;
  @override
  State<BackgammonView> createState() => _BackgammonViewState();
}

class _BackgammonViewState extends State<BackgammonView> {
  /// The point a checker is taken from: -1 the bar, null none.
  int? from;

  @override
  Widget build(BuildContext context) {
    final t = widget.t, g = t.g! as Backgammon, me = t.me < 0 ? 0 : t.me, mine = t.myTurn;
    // Where each checker can go: from, to (-1 off), and the move.
    final can = <(int, int, String)>[];
    if (mine) {
      for (final m in g.moves(me)) {
        if (m == 'pass') continue;
        final x = m.split('/'), a = x[0] == 'bar' ? -1 : int.parse(x[0]), d = int.parse(x[1]), to = me == 0 ? (a < 0 ? 24 : a) - d : (a < 0 ? -1 : a) + d;
        can.add((a, to < 0 || to > 23 ? -1 : to, m));
      }
    }
    if (from != null && !can.any((x) => x.$1 == from)) from = null;
    final f = from ?? (can.any((x) => x.$1 == -1) ? -1 : null), goes = [for (final x in can) if (x.$1 == f) x];
    void tap(int p) {
      final go = goes.where((x) => x.$2 == p).firstOrNull;
      if (go != null) {
        setState(() => from = null);
        t.play(go.$3);
        return;
      }
      setState(() => from = p >= 0 && can.any((x) => x.$1 == p) && from != p ? p : null);
    }

    return Column(children: [
      TableNote(t, mine: can.isEmpty && mine ? 'No move with this roll' : f == -1 ? 'Bring your checker back in' : f == null ? 'Your turn: pick a checker' : 'Where to?'),
      SizedBox(
        height: 56,
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (final (i, d) in (g.rolled.isNotEmpty && g.rolled[0] == g.rolled[1] ? List.filled(4, g.rolled[0]) : g.rolled).indexed)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: DieFace(d, size: 44, roll: '${g.turn} ${g.rolled} ${g.pips(1 - g.turn)}', color: g.turn == 0 ? const Color(0xFFF6F1E7) : const Color(0xFFB53A34), dot: g.turn == 0 ? const Color(0xFF1A1D22) : Colors.white, faded: g.rolled[0] == g.rolled[1] ? i >= g.dice.length : !g.dice.contains(d)),
            ),
        ]),
      ),
      Expanded(
        child: Fitted(
          ratio: 1.24,
          most: 900,
          build_: (s) => GestureDetector(
            onTapUp: (d) {
              if (!mine) return;
              final p = _BgPaint.hit(s, d.localPosition, me);
              if (p != null) tap(p);
            },
            child: Container(decoration: boardFrame(const Color(0xFF3A2417), radius: 12), child: CustomPaint(size: s, painter: _BgPaint(g, me, f, {for (final x in goes) x.$2}, f == null ? {for (final x in can) x.$1} : const {}))),
          ),
        ),
      ),
      TableActions([
        if (mine && can.isEmpty) tableButton('Go on', () => t.play('pass'), icon: Icons.skip_next),
        if (goes.any((x) => x.$2 == -1)) tableButton('Take it off', () => tap(-1), icon: Icons.logout),
        Text('To go: ${g.pips(me)} for you, ${g.pips(1 - me)} for them', style: VText.b(13.5, color: VColors.white70)),
      ]),
    ]);
  }
}

class _BgPaint extends CustomPainter {
  _BgPaint(this.g, this.me, this.from, this.to, this.can);
  final Backgammon g;
  final int me;
  final int? from;
  final Set<int> to, can;

  /// The middle of a point's base, and whether it's on top.
  static (double, bool) place(Size s, int p, int me) {
    final k = me == 0 ? p : 23 - p, pad = s.width * 0.02, off = s.width * 0.075, bar = s.width * 0.06, q = (s.width - pad * 2 - off - bar) / 12;
    final col = k < 12 ? 11 - k : k - 12;
    return (pad + (col + 0.5) * q + (col > 5 ? bar : 0), k >= 12);
  }

  static int? hit(Size s, Offset o, int me) {
    if (o.dx > s.width * 0.905) return -1;
    int? best;
    var top = s.width * 0.05;
    for (var p = 0; p < 24; p++) {
      final (x, up) = place(s, p, me);
      if (up == o.dy < s.height / 2 && (x - o.dx).abs() < top) {
        top = (x - o.dx).abs();
        best = p;
      }
    }
    return best;
  }

  @override
  void paint(Canvas c, Size s) {
    final pad = s.width * 0.02, off = s.width * 0.075, bar = s.width * 0.06, q = (s.width - pad * 2 - off - bar) / 12, h = s.height;
    for (final x in [pad, pad + 6 * q + bar]) {
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, pad, 6 * q, h - pad * 2), const Radius.circular(4)), Paint()..color = const Color(0xFF1E5A46));
    }
    final rack = Rect.fromLTWH(s.width - off, pad, off - pad, h - pad * 2);
    c.drawRRect(RRect.fromRectAndRadius(rack, const Radius.circular(4)), Paint()..color = const Color(0xFF24150C));
    if (to.contains(-1)) {
      c.drawRRect(RRect.fromRectAndRadius(rack, const Radius.circular(4)), Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = VColors.gold);
    }
    final r = math.min(q * 0.47, h * 0.046);
    void disc(Offset o, int who, {bool lit = false}) {
      final col = who == 0 ? const Color(0xFFF2EADB) : const Color(0xFFB53A34);
      c.drawCircle(o + Offset(0, r * 0.14), r, Paint()..color = const Color(0x77000000));
      c.drawCircle(o, r, Paint()..shader = RadialGradient(center: const Alignment(-0.4, -0.5), colors: [Color.lerp(col, Colors.white, 0.5)!, col, Color.lerp(col, Colors.black, 0.35)!]).createShader(Rect.fromCircle(center: o, radius: r)));
      c.drawCircle(o, r * 0.64, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = Color.lerp(col, Colors.black, 0.3)!);
      if (lit) {
        c.drawCircle(o, r, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = VColors.gold);
      }
    }

    void text(String x, Offset o, double size, Color col) {
      final p = TextPainter(text: TextSpan(text: x, style: VText.d(size, weight: FontWeight.w900, color: col)), textDirection: TextDirection.ltr)..layout();
      p.paint(c, o - Offset(p.width / 2, p.height / 2));
    }

    for (var p = 0; p < 24; p++) {
      final (x, up) = place(s, p, me);
      final base = up ? pad : h - pad, tip = up ? h * 0.42 : h * 0.58;
      c.drawPath(
          Path()
            ..moveTo(x - q * 0.47, base)
            ..lineTo(x + q * 0.47, base)
            ..lineTo(x, tip)
            ..close(),
          Paint()..color = to.contains(p) ? const Color(0xFFE2BE5A) : p.isEven ? const Color(0xFFC9A36B) : const Color(0xFF7D2F2B));
      final n = g.at[p].abs(), who = g.at[p] > 0 ? 0 : 1, step = math.min(r * 2, (h * 0.42 - r) / math.max(1, n));
      for (var i = 0; i < n; i++) {
        disc(Offset(x, up ? base + r + i * step : base - r - i * step), who, lit: i == n - 1 && (from == p || can.contains(p)));
      }
      if (n > 5) text('$n', Offset(x, up ? base + r + (n - 1) * step : base - r - (n - 1) * step), r * 1.1, who == 0 ? const Color(0xFF1A1D22) : Colors.white);
    }
    for (var w = 0; w < 2; w++) {
      final x = pad + 6 * q + bar / 2, up = w == me;
      for (var i = 0; i < g.bar[w]; i++) {
        disc(Offset(x, up ? h * 0.44 - i * r * 1.9 : h * 0.56 + i * r * 1.9), w, lit: w == me && i == g.bar[w] - 1 && from == -1);
      }
      // What is off the board.
      final bottom = w == me;
      for (var i = 0; i < g.off[w]; i++) {
        final y = bottom ? h - pad - 4 - (i + 1) * (h * 0.027) : pad + 4 + i * (h * 0.027);
        c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(rack.left + 4, y, rack.width - 8, h * 0.022), const Radius.circular(2)), Paint()..color = w == 0 ? const Color(0xFFF2EADB) : const Color(0xFFB53A34));
      }
    }
  }

  @override
  bool shouldRepaint(_BgPaint o) => true;
}

// ---------------------------------------------------------------- ludo

class LudoView extends StatelessWidget {
  const LudoView(this.t, {super.key});
  final BoardTable t;

  static const _way = [(1, 6), (2, 6), (3, 6), (4, 6), (5, 6), (6, 5), (6, 4), (6, 3), (6, 2), (6, 1), (6, 0), (7, 0), (8, 0)];
  static (double, double) _turn((double, double) p, int k) {
    var (x, y) = p;
    for (var i = 0; i < k; i++) {
      (x, y) = (14 - y, x);
    }
    return (x, y);
  }

  static (double, double) ring(int i) {
    final (x, y) = _way[i % 13];
    return _turn((x.toDouble(), y.toDouble()), i ~/ 13);
  }

  /// Where a piece stands, in squares.
  static (double, double) at(Ludo g, int s, int k) {
    final p = g.at[s][k], c = g.corner(s);
    if (p < 0) return _turn((1.5 + k % 2 * 2, 1.5 + k ~/ 2 * 2), c);
    if (p > 50) return _turn((p == Ludo.end ? 6.3 - (k.isOdd ? 0.0 : 0.25) : p - 50.0, p == Ludo.end ? 6.55 + k * 0.3 : 7.0), c);
    return ring(g.ring(s, p));
  }

  @override
  Widget build(BuildContext context) {
    final t = this.t, g = t.g! as Ludo, can = t.myTurn ? g.moves(t.me) : const <String>[];
    return Column(children: [
      TableNote(t, mine: can.contains('pass') ? 'No move with this roll' : 'Your turn: pick a piece'),
      SizedBox(
        height: 58,
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          DieFace(g.die, size: 50, roll: '${t.log.length}', color: seatColor(g.turn), dot: Colors.white),
          if (can.contains('pass')) Padding(padding: const EdgeInsets.only(left: 14), child: tableButton('Go on', () => t.play('pass'), icon: Icons.skip_next)),
        ]),
      ),
      Expanded(
        child: Fitted(
          most: 700,
          build_: (s) {
            final q = s.width / 15, where = <(double, double), int>{};
            return Container(
              decoration: boardFrame(const Color(0xFFF3EEE4), radius: 14),
              clipBehavior: Clip.antiAlias,
              child: Stack(children: [
                Positioned.fill(child: CustomPaint(painter: _LudoPaint(g))),
                for (var p = 0; p < t.names.length; p++)
                  for (var k = 0; k < 4; k++)
                    () {
                      final spot = at(g, p, k), n = where[spot] = (where[spot] ?? -1) + 1, me = p == t.me && can.contains('$k');
                      final shift = g.at[p][k] >= 0 && g.at[p][k] < Ludo.end ? n * q * 0.16 : 0.0;
                      return AnimatedPositioned(
                        key: ValueKey('$p $k'),
                        duration: const Duration(milliseconds: 420),
                        curve: Curves.easeInOutCubic,
                        left: spot.$1 * q + shift,
                        top: spot.$2 * q - shift,
                        width: q,
                        height: q,
                        child: GestureDetector(onTap: me ? () => t.play('$k') : null, child: Stone(seatColor(p), ring: true, part: 0.88, glow: me)),
                      );
                    }(),
              ]),
            );
          },
        ),
      ),
      const SizedBox(height: 8),
    ]);
  }
}

class _LudoPaint extends CustomPainter {
  _LudoPaint(this.g);
  final Ludo g;
  @override
  void paint(Canvas c, Size s) {
    final q = s.width / 15, line = Paint()
      ..style = PaintingStyle.stroke
      ..color = const Color(0x55483A2A);
    final who = {for (var i = 0; i < g.seats; i++) g.corner(i): i};
    Color col(int k) => who.containsKey(k) ? seatColor(who[k]!) : const Color(0xFFB9B2A6);
    Rect sq((double, double) p) => Rect.fromLTWH(p.$1 * q, p.$2 * q, q, q);
    for (var k = 0; k < 4; k++) {
      final (x, y) = LudoView._turn((2.5, 2.5), k);
      final m = Offset((x + 0.5) * q, (y + 0.5) * q);
      final yard = RRect.fromRectAndRadius(Rect.fromCenter(center: m, width: q * 5.7, height: q * 5.7), Radius.circular(q * 0.6));
      c.drawRRect(yard, Paint()..color = col(k));
      c.drawRRect(yard.deflate(q * 0.75), Paint()..color = const Color(0xFFFFFCF5));
      for (var i = 0; i < 4; i++) {
        c.drawCircle(sq(LudoView._turn((1.5 + i % 2 * 2, 1.5 + i ~/ 2 * 2), k)).center, q * 0.52, Paint()..color = col(k).withValues(alpha: 0.3));
      }
    }
    for (var i = 0; i < 52; i++) {
      final r = sq(LudoView.ring(i)), start = i % 13 == 0;
      c.drawRect(r, Paint()..color = start ? col(i ~/ 13) : const Color(0xFFFFFCF5));
      c.drawRect(r, line);
      if (Ludo.safe.contains(i)) _star(c, r.center, q * 0.34, start ? Colors.white : const Color(0xFFB0A48F));
    }
    for (var k = 0; k < 4; k++) {
      for (var i = 1; i < 6; i++) {
        final r = sq(LudoView._turn((i.toDouble(), 7), k));
        c.drawRect(r, Paint()..color = col(k));
        c.drawRect(r, line);
      }
      final m = Offset(7.5 * q, 7.5 * q);
      final (ax, ay) = LudoView._turn((5.5, 5.5), k);
      final (bx, by) = LudoView._turn((5.5, 8.5), k);
      c.drawPath(
          Path()
            ..moveTo(m.dx, m.dy)
            ..lineTo((ax + 0.5) * q, (ay + 0.5) * q)
            ..lineTo((bx + 0.5) * q, (by + 0.5) * q)
            ..close(),
          Paint()..color = col(k));
    }
  }

  static void _star(Canvas c, Offset o, double r, Color col) {
    final p = Path();
    for (var i = 0; i < 10; i++) {
      final a = -math.pi / 2 + i * math.pi / 5, d = i.isEven ? r : r * 0.45, x = o + Offset(math.cos(a), math.sin(a)) * d;
      i == 0 ? p.moveTo(x.dx, x.dy) : p.lineTo(x.dx, x.dy);
    }
    c.drawPath(p..close(), Paint()..color = col);
  }

  @override
  bool shouldRepaint(_LudoPaint o) => false;
}

// ---------------------------------------------------------------- dominoes

class DominoFace extends StatelessWidget {
  const DominoFace(this.a, this.b, {super.key, required this.u, this.upright = false, this.lit = false, this.back = false});
  final int a, b;

  /// The size of one half.
  final double u;
  final bool upright, lit, back;
  @override
  Widget build(BuildContext context) => CustomPaint(size: upright ? Size(u, u * 2) : Size(u * 2, u), painter: _DominoPaint(a, b, upright, lit, back));
}

class _DominoPaint extends CustomPainter {
  _DominoPaint(this.a, this.b, this.upright, this.lit, this.back);
  final int a, b;
  final bool upright, lit, back;
  @override
  void paint(Canvas c, Size s) {
    final u = upright ? s.width : s.height, r = RRect.fromRectAndRadius((Offset.zero & s).deflate(u * 0.035), Radius.circular(u * 0.16));
    c.drawRRect(r.shift(Offset(0, u * 0.05)), Paint()..color = const Color(0x88000000));
    final base = back ? const Color(0xFF2B3442) : const Color(0xFFF7F2E8);
    c.drawRRect(r, Paint()..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.lerp(base, Colors.white, back ? 0.12 : 0.6)!, base]).createShader(Offset.zero & s));
    c.drawRRect(r, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = lit ? 2.6 : 1
      ..color = lit ? VColors.gold : const Color(0x55000000));
    if (back) return;
    final p = Paint()
      ..color = const Color(0xFFB9AE9A)
      ..strokeWidth = math.max(1, u * 0.04);
    upright ? c.drawLine(Offset(u * 0.15, u), Offset(u * 0.85, u), p) : c.drawLine(Offset(u, u * 0.15), Offset(u, u * 0.85), p);
    for (final (k, n) in [a, b].indexed) {
      final o = upright ? Offset(0, k * u) : Offset(k * u, 0);
      for (final (x, y) in _DiePaint._at[n] ?? const <(double, double)>[]) {
        final (px, py) = upright || n != 6 ? (x, y) : (y, x);
        c.drawCircle(o + Offset((px * 0.84 + 0.08) * u, (py * 0.84 + 0.08) * u), u * 0.085, Paint()..color = const Color(0xFF1A1D22));
      }
    }
  }

  @override
  bool shouldRepaint(_DominoPaint o) => o.a != a || o.b != b || o.lit != lit || o.upright != upright;
}

class DominoesView extends StatefulWidget {
  const DominoesView(this.t, {super.key});
  final BoardTable t;
  @override
  State<DominoesView> createState() => _DominoesViewState();
}

class _DominoesViewState extends State<DominoesView> {
  int picked = -1;

  /// The line folded to fit: each tile's place, and how it lies. Null when it
  /// doesn't fit at this size.
  static List<(Rect, bool, bool)>? lay(List<(int, int)> line, double u, Size s) {
    final out = <(Rect, bool, bool)>[];
    var x = 0.0, y = u, dir = 1, tall = false;
    for (final (a, b) in line) {
      final twin = a == b, w = twin ? u : u * 2;
      final end = dir > 0 ? x + w : x - w;
      if (end > s.width || end < 0) {
        // Down at the edge, and back the other way.
        final left = dir > 0 ? x - u : x, top = y + (tall ? u : u / 2);
        out.add((Rect.fromLTWH(left, top, u, u * 2), true, false));
        y = top + u * 2.5;
        x = dir > 0 ? left + u : left;
        dir = -dir;
        tall = false;
        if (y + u > s.height) return null;
        continue;
      }
      out.add((Rect.fromLTWH(dir > 0 ? x : end, twin ? y - u : y - u / 2, w, twin ? u * 2 : u), twin, dir < 0));
      x = end;
      tall = twin;
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t, g = t.g! as Dominoes, me = t.me, mine = t.myTurn, can = mine ? g.moves(me) : const <String>[];
    final hand = g.hands[me], room = MediaQuery.sizeOf(context).width;
    if (picked >= hand.length || !mine) picked = -1;
    void tap(int i) {
      final l = can.where((m) => (m[0] == 'L' || m[0] == 'R') && m.substring(1) == '$i').toList();
      if (l.isEmpty) return;
      final same = g.line.isNotEmpty && g.line.first.$1 == g.line.last.$2;
      if (l.length == 1 || same) {
        t.play(l.first);
        setState(() => picked = -1);
      } else {
        setState(() => picked = i);
      }
    }

    final hu = math.min(46.0, (room - 30) / math.max(7, hand.length) - 6);
    return Column(children: [
      TableNote(t, mine: can.contains('draw') ? 'Nothing fits: draw a tile' : can.contains('pass') ? 'Nothing fits' : picked >= 0 ? 'Which end?' : 'Your turn: tap a tile'),
      SizedBox(
        height: 30,
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var s = 0; s < t.names.length; s++)
            if (s != me)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(children: [
                  const DominoFace(0, 0, u: 13, upright: true, back: true),
                  Text(' ${g.hands[s].length}', style: VText.d(18, weight: FontWeight.w900, color: seatColor(s))),
                ]),
              ),
          Text('   ${g.pile.length} left to draw', style: VText.b(13, color: VColors.white70)),
        ]),
      ),
      Expanded(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: LayoutBuilder(builder: (context, b) {
            var u = 36.0;
            List<(Rect, bool, bool)>? at;
            while (u > 8 && (at = lay(g.line, u, b.biggest)) == null) {
              u -= 1;
            }
            at ??= const [];
            final all = at.isEmpty ? Rect.zero : at.map((x) => x.$1).reduce((a, b) => a.expandToInclude(b)), shift = Offset((b.maxWidth - all.width) / 2 - all.left, (b.maxHeight - all.height) / 2 - all.top);
            return Stack(children: [
              if (g.line.isEmpty) Center(child: Text('The line starts here', style: VText.b(15, color: VColors.muted))),
              for (final (i, (r, up, back)) in at.indexed)
                Positioned.fromRect(
                  rect: r.shift(shift),
                  child: DominoFace(back ? g.line[i].$2 : g.line[i].$1, back ? g.line[i].$1 : g.line[i].$2, u: u, upright: up, lit: picked >= 0 && (i == 0 || i == g.line.length - 1)),
                ),
            ]);
          }),
        ),
      ),
      if (can.contains('draw') || can.contains('pass') || picked >= 0)
        TableActions([
          if (can.contains('draw')) tableButton('Draw a tile', () => t.play('draw'), icon: Icons.add),
          if (can.contains('pass')) tableButton('Pass', () => t.play('pass'), icon: Icons.skip_next),
          if (picked >= 0) ...[
            tableButton('At the ${g.line.first.$1} end', () => t.play('L$picked'), icon: Icons.first_page),
            tableButton('At the ${g.line.last.$2} end', () => t.play('R$picked'), icon: Icons.last_page),
          ],
        ]),
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 14),
        child: Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 8, children: [
          for (final (i, d) in hand.indexed)
            GestureDetector(
              onTap: mine ? () => tap(i) : null,
              child: Opacity(
                opacity: !mine || can.any((m) => m.substring(1) == '$i') ? 1 : 0.45,
                child: Transform.translate(offset: Offset(0, picked == i ? -8 : 0), child: DominoFace(d.$1, d.$2, u: math.max(26, hu), upright: true, lit: mine && can.any((m) => m.substring(1) == '$i'))),
              ),
            ),
        ]),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- the hex map

class ConquestView extends StatefulWidget {
  const ConquestView(this.t, {super.key});
  final BoardTable t;
  @override
  State<ConquestView> createState() => _ConquestViewState();
}

class _ConquestViewState extends State<ConquestView> {
  int from = -1;
  @override
  Widget build(BuildContext context) {
    final t = widget.t, g = t.g! as Conquest, mine = t.myTurn, me = t.me;
    if (!mine || from >= 0 && (g.own[from] != me || g.dice[from] < 2)) from = -1;
    final can = mine ? {for (final m in g.moves(me)) if (m != 'end') int.parse(m.split('-')[0])} : const <int>{};
    final to = from < 0 ? const <int>{} : {for (final n in g.near(from)) if (g.own[n] >= 0 && g.own[n] != me) n};
    final f = g.fight;
    Widget roll(List<int> l, Color c, bool won) => Row(mainAxisSize: MainAxisSize.min, children: [
          for (final d in l) Padding(padding: const EdgeInsets.only(right: 2), child: DieFace(d, size: 22, color: c, dot: Colors.white)),
          Text(' ${l.fold(0, (a, b) => a + b)}', style: VText.d(22, weight: FontWeight.w900, color: won ? VColors.gold : VColors.muted)),
        ]);
    return Column(children: [
      TableNote(t, mine: from >= 0 ? 'Which neighbour?' : can.isEmpty ? 'No attack left: end your turn' : 'Your turn: pick a land to attack from'),
      SizedBox(
        height: 34,
        child: f == null
            ? Center(child: Text('Round ${math.min(25, g.round)} of 25', style: VText.b(14, color: VColors.white70)))
            : FittedBox(
                child: Row(children: [
                  roll(f.$3, const Color(0xFFD64545), f.$3.fold(0, (a, b) => a + b) > f.$4.fold(0, (a, b) => a + b)),
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text('against', style: VText.b(14, color: VColors.muted))),
                  roll(f.$4, const Color(0xFF3D6FD6), f.$3.fold(0, (a, b) => a + b) <= f.$4.fold(0, (a, b) => a + b)),
                ]),
              ),
      ),
      Expanded(
        child: Fitted(
          ratio: (Conquest.w + 0.5) * 1.732 / (Conquest.h * 1.5 + 0.5),
          most: 900,
          build_: (s) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) {
              if (!mine) return;
              var best = -1, top = double.infinity;
              for (var i = 0; i < g.own.length; i++) {
                final e = (_HexPaint.mid(i, s) - d.localPosition).distance;
                if (e < top && g.own[i] >= 0) (best, top) = (i, e);
              }
              if (top > _HexPaint.r(s)) return;
              if (to.contains(best)) {
                t.play('$from-$best');
                setState(() => from = -1);
              } else {
                setState(() => from = can.contains(best) && best != from ? best : -1);
              }
            },
            child: CustomPaint(size: s, painter: _HexPaint(g, from, to, from < 0 ? can : const {})),
          ),
        ),
      ),
      TableActions([tableButton('End my turn', mine ? () => t.play('end') : null, icon: Icons.check)]),
    ]);
  }
}

class _HexPaint extends CustomPainter {
  _HexPaint(this.g, this.from, this.to, this.can);
  final Conquest g;
  final int from;
  final Set<int> to, can;
  static double r(Size s) => s.width / ((Conquest.w + 0.5) * 1.732);
  static Offset mid(int i, Size s) {
    final q = r(s), x = i % Conquest.w, y = i ~/ Conquest.w;
    return Offset((x + 0.5 + (y.isOdd ? 0.5 : 0)) * q * 1.732, (y * 1.5 + 1) * q);
  }

  static Path hex(Offset m, double q) {
    final p = Path();
    for (var i = 0; i < 6; i++) {
      final a = math.pi / 6 + i * math.pi / 3, o = m + Offset(math.cos(a), math.sin(a)) * q;
      i == 0 ? p.moveTo(o.dx, o.dy) : p.lineTo(o.dx, o.dy);
    }
    return p..close();
  }

  @override
  void paint(Canvas c, Size s) {
    final q = r(s);
    for (var i = 0; i < g.own.length; i++) {
      if (g.own[i] < 0) continue;
      c.drawPath(hex(mid(i, s) + Offset(0, q * 0.12), q * 0.98), Paint()..color = const Color(0xFF05070A));
    }
    for (var i = 0; i < g.own.length; i++) {
      if (g.own[i] < 0) continue;
      final m = mid(i, s), col = seatColor(g.own[i]), up = i == from, p = hex(m, q * 0.95);
      c.drawPath(p, Paint()..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.lerp(col, Colors.white, up ? 0.45 : 0.1)!, Color.lerp(col, Colors.black, up ? 0.0 : 0.38)!]).createShader(Rect.fromCircle(center: m, radius: q)));
      final hot = to.contains(i) || up;
      c.drawPath(p, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = hot ? 3.5 : 1.6
        ..color = to.contains(i) ? Colors.white : up ? VColors.gold : can.contains(i) ? VColors.gold.withValues(alpha: 0.75) : const Color(0x55000000));
      // A stack of dice.
      final n = g.dice[i], d = q * 0.28;
      for (var k = 0; k < n; k++) {
        final col2 = k >= 4, o = m + Offset((col2 ? 0.16 : -0.34) * q + (n <= 4 ? 0.08 * q : 0), q * 0.34 - (k % 4) * d * 0.72);
        final box = RRect.fromRectAndRadius(Rect.fromLTWH(o.dx - d / 2, o.dy - d / 2, d * 1.1, d * 0.9), Radius.circular(d * 0.2));
        c.drawRRect(box, Paint()..color = const Color(0xFFF7F2E8));
        c.drawRRect(box, Paint()
          ..style = PaintingStyle.stroke
          ..color = const Color(0xAA2A2118));
      }
      final tp = TextPainter(text: TextSpan(text: '$n', style: VText.d(q * 0.62, weight: FontWeight.w900, color: Colors.white).copyWith(shadows: const [Shadow(blurRadius: 4, color: Colors.black)])), textDirection: TextDirection.ltr)..layout();
      tp.paint(c, m + Offset(n <= 4 ? q * 0.1 : q * 0.38, -tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(_HexPaint o) => true;
}

// ---------------------------------------------------------------- corner blocks

class CornerView extends StatefulWidget {
  const CornerView(this.t, {super.key});
  final BoardTable t;
  @override
  State<CornerView> createState() => _CornerViewState();
}

class _CornerViewState extends State<CornerView> {
  int piece = -1, form = 0, at = -1;

  /// The place closest to where you tapped where it fits.
  void _put(CornerBlocks g, int c) {
    if (piece < 0) return;
    final l = CornerBlocks.shapes[piece][form], n = g.n, mx = l.fold(0, (a, p) => a + p.$1) / l.length, my = l.fold(0, (a, p) => a + p.$2) / l.length;
    var best = -1, top = 3.2;
    for (var i = 0; i < n * n; i++) {
      final d = ((i % n + mx) - c % n).abs() + ((i ~/ n + my) - c ~/ n).abs();
      if (d < top && g.fits(widget.t.me, piece, form, i)) (best, top) = (i, d);
    }
    if (best < 0) {
      // Show it anyway, so it's clear why not.
      final x = (c % n - mx).round().clamp(0, n - 1 - l.map((p) => p.$1).reduce(math.max)), y = (c ~/ n - my).round().clamp(0, n - 1 - l.map((p) => p.$2).reduce(math.max));
      best = y * n + x;
    }
    setState(() => at = best);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t, g = t.g! as CornerBlocks, me = t.me, mine = t.myTurn, n = g.n, left = g.left[me].toList()..sort((a, b) => b.compareTo(a));
    if (!g.left[me].contains(piece)) piece = -1;
    final cells = piece < 0 || at < 0 ? const <int>{} : {for (final (x, y) in CornerBlocks.shapes[piece][form]) at + y * n + x};
    final ok = cells.isNotEmpty && g.fits(me, piece, form, at), spots = mine ? g.corners(me) : const <int>{}, stuck = mine && g.moves(me).first == 'stop';
    Widget shape(int p, int k, double q, Color c) {
      final l = CornerBlocks.shapes[p][k], w = l.map((x) => x.$1).reduce(math.max) + 1, h = l.map((x) => x.$2).reduce(math.max) + 1;
      return SizedBox(
        width: w * q,
        height: h * q,
        child: Stack(children: [for (final (x, y) in l) Positioned(left: x * q, top: y * q, width: q - 1, height: q - 1, child: DecoratedBox(decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(q * 0.16))))]),
      );
    }

    final wide = MediaQuery.sizeOf(context).width > 900;
    final board = Fitted(
      most: 780,
      build_: (s) => Container(
        padding: const EdgeInsets.all(6),
        decoration: boardFrame(const Color(0xFF1A2028)),
        child: LayoutBuilder(
          builder: (_, b) => GridTable(
            w: n,
            h: n,
            gap: 1,
            radius: 2.5,
            size: b.biggest,
            onTap: (i) => cells.contains(i) && ok ? _go(t) : _put(g, i),
            color: (i) {
              if (cells.contains(i)) return ok ? seatColor(me).withValues(alpha: 0.72) : const Color(0xFF6B7480);
              if (g.at[i] >= 0) return g.last.contains(i) ? Color.lerp(seatColor(g.at[i]), Colors.white, 0.35)! : seatColor(g.at[i]);
              return spots.contains(i) ? Color.alphaBlend(seatColor(me).withValues(alpha: 0.35), const Color(0xFF2A333E)) : const Color(0xFF2A333E);
            },
          ),
        ),
      ),
    );
    final tray = Wrap(
      spacing: 6,
      runSpacing: 6,
      alignment: WrapAlignment.center,
      children: [
        for (final p in left)
          GestureDetector(
            onTap: () => setState(() {
              piece = p;
              form = 0;
              at = -1;
            }),
            child: Container(
              width: 64,
              height: 64,
              alignment: Alignment.center,
              decoration: ShapeDecoration(color: piece == p ? seatColor(me).withValues(alpha: 0.25) : VColors.raised, shape: cutShape(cut: 7, side: BorderSide(color: piece == p ? seatColor(me) : VColors.line, width: piece == p ? 2 : 1))),
              child: FittedBox(child: Padding(padding: const EdgeInsets.all(5), child: shape(p, 0, 13, seatColor(me)))),
            ),
          ),
      ],
    );
    final actions = TableActions([
      if (stuck) tableButton('Nothing fits: stop', () => t.play('stop'), icon: Icons.stop),
      if (piece >= 0) ...[
        tableButton('Turn', () => setState(() {
              form = (form + 1) % CornerBlocks.shapes[piece].length;
              if (at >= 0) _put(g, at);
            }), main: false, icon: Icons.rotate_right),
        SizedBox(width: 66, height: 46, child: FittedBox(child: shape(piece, form, 14, seatColor(me)))),
      ],
      tableButton('Put it here', mine && ok ? () => _go(t) : null, icon: Icons.check),
    ]);
    return Column(children: [
      TableNote(t, mine: stuck ? 'Nothing fits any more' : piece < 0 ? 'Your turn: pick a piece' : at < 0 ? 'Tap the board' : ok ? 'Tap it again to put it there' : 'It doesn\'t fit there'),
      Expanded(
        child: wide
            ? Row(children: [
                Expanded(child: board),
                SizedBox(width: 330, child: Column(children: [Expanded(child: SingleChildScrollView(padding: const EdgeInsets.all(10), child: tray)), actions])),
              ])
            : Column(children: [
                Expanded(child: board),
                SizedBox(height: 76, child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6), children: [for (final x in tray.children) Padding(padding: const EdgeInsets.only(right: 6), child: x)])),
                actions,
              ]),
      ),
    ]);
  }

  void _go(BoardTable t) {
    if (t.play('$piece:$form:$at')) {
      setState(() {
        piece = at = -1;
        form = 0;
      });
    }
  }
}

// ---------------------------------------------------------------- the minefield

class MinesView extends StatelessWidget {
  const MinesView(this.t, {super.key});
  final BoardTable t;
  static const _ink = [Colors.transparent, Color(0xFF4FA3FF), Color(0xFF49C27A), Color(0xFFFF6B5E), Color(0xFFB98CFF), Color(0xFFFFB03A), Color(0xFF35D6D0), Color(0xFFECE8E1), Color(0xFFFF7AC6)];
  @override
  Widget build(BuildContext context) {
    final g = t.g! as Minefield;
    return Column(children: [
      TableNote(t, mine: 'Your turn: find a mine'),
      Text('${g.left} mines left', style: VText.b(14, color: VColors.white70)),
      Expanded(
        child: Fitted(
          most: 700,
          build_: (s) => Container(
            padding: const EdgeInsets.all(7),
            decoration: boardFrame(const Color(0xFF171D26)),
            child: LayoutBuilder(
              builder: (_, b) => GridTable(
                w: Minefield.w,
                h: Minefield.h,
                gap: 2,
                radius: 4,
                size: b.biggest,
                onTap: (i) => t.myTurn && g.closed(i) ? t.play('$i') : null,
                color: (i) => g.found[i] >= 0
                    ? Color.alphaBlend(seatColor(g.found[i]).withValues(alpha: 0.5), const Color(0xFF12161D))
                    : g.open.contains(i)
                        ? (i == g.last ? const Color(0xFF2B3340) : const Color(0xFF1B212A))
                        : g.over && g.mines.contains(i)
                            ? const Color(0xFF6A3A3A)
                            : const Color(0xFF53627A),
                on: (i, q) => g.found[i] >= 0
                    ? PopIn(key: ValueKey('f$i'), child: Icon(Icons.flag, size: q * 0.72, color: seatColor(g.found[i])))
                    : g.open.contains(i) && g.number(i) > 0
                        ? Center(child: Text('${g.number(i)}', style: VText.d(q * 0.66, weight: FontWeight.w900, color: _ink[g.number(i)])))
                        : null,
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 10),
    ]);
  }
}

// ---------------------------------------------------------------- dice party

class DiceView extends StatefulWidget {
  const DiceView(this.t, {super.key});
  final BoardTable t;
  @override
  State<DiceView> createState() => _DiceViewState();
}

class _DiceViewState extends State<DiceView> {
  final keep = <int>{};
  int _turn = -1, _rolls = 0;
  @override
  Widget build(BuildContext context) {
    final t = widget.t, g = t.g! as DiceParty, mine = t.myTurn, me = t.me, n = t.names.length;
    if (_turn != g.turn || g.rolls < _rolls) keep.clear();
    _turn = g.turn;
    _rolls = g.rolls;
    final now = g.turn.clamp(0, n - 1);
    final phone = MediaQuery.sizeOf(context).width < 620;
    TableRow line(int i) {
      final open = mine && g.card[me][i] < 0;
      return TableRow(
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: i == 5 ? VColors.lineHi : VColors.line)), color: open ? VColors.gold.withValues(alpha: 0.07) : null),
        children: [
          InkWell(onTap: open ? () => t.play('s$i') : null, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6.5), child: Text(DiceParty.lines[i], maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w700, color: open ? VColors.text : VColors.white70)))),
          for (var s = 0; s < n; s++)
            InkWell(
              onTap: open && s == me ? () => t.play('s$i') : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6.5),
                child: Text(g.card[s][i] >= 0 ? '${g.card[s][i]}' : s == now && !g.over ? '${DiceParty.worth(g.dice, i)}' : ' ', textAlign: TextAlign.center, style: VText.d(18, weight: FontWeight.w900, color: g.card[s][i] >= 0 ? VColors.text : open && s == me ? VColors.gold : VColors.dim)),
              ),
            ),
        ],
      );
    }

    final card = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 620),
      child: Container(
        decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 10, side: const BorderSide(color: VColors.lineHi))),
        clipBehavior: Clip.antiAlias,
        child: Table(
          columnWidths: {0: FixedColumnWidth(phone ? 124 : 180)},
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          children: [
            TableRow(decoration: const BoxDecoration(color: VColors.raised), children: [
              const SizedBox(height: 28),
              for (var s = 0; s < n; s++) Center(child: Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Text(seatName(t, s), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w800, color: seatColor(s))))),
            ]),
            for (var i = 0; i < 13; i++) line(i),
            TableRow(decoration: const BoxDecoration(color: VColors.raised), children: [
              Padding(padding: const EdgeInsets.all(8), child: Text('Total', style: VText.b(14.5, weight: FontWeight.w800))),
              for (var s = 0; s < n; s++) Text('${g.total(s)}', textAlign: TextAlign.center, style: VText.d(20, weight: FontWeight.w900, color: VColors.gold)),
            ]),
          ],
        ),
      ),
    );
    return Column(children: [
      TableNote(t, mine: g.rolls < 3 ? 'Tap the dice to keep, or write a line' : 'Write a line'),
      const SizedBox(height: 4),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (final (i, d) in g.dice.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            child: DieFace(d, size: phone ? 52 : 64, kept: keep.contains(i), roll: keep.contains(i) ? null : '${g.turn} ${g.rolls}', onTap: mine && g.rolls < 3 ? () => setState(() => keep.contains(i) ? keep.remove(i) : keep.add(i)) : null),
          ),
      ]),
      TableActions([
        tableButton(g.rolls < 3 ? 'Roll again, ${3 - g.rolls} left' : 'No rolls left', mine && g.rolls < 3 && keep.length < 5 ? () => t.play('r${[for (var i = 0; i < 5; i++) keep.contains(i) ? '1' : '0'].join()}') : null, icon: Icons.casino),
      ]),
      Expanded(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(10, 0, 10, 14), child: Center(child: card))),
    ]);
  }
}

// ---------------------------------------------------------------- bingo

class BingoView extends StatelessWidget {
  const BingoView(this.t, {super.key});
  final BoardTable t;
  static const _cols = [Color(0xFF3FA9F5), Color(0xFFFF4655), Color(0xFFECE8E1), Color(0xFF3FD18B), Color(0xFFF2B33D)];
  Widget _ball(int n, double q) {
    final c = _cols[(n - 1) ~/ 15];
    return Container(
      width: q,
      height: q,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(center: const Alignment(-0.4, -0.5), colors: [Color.lerp(c, Colors.white, 0.6)!, c, Color.lerp(c, Colors.black, 0.45)!]), boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 8, offset: Offset(0, 4))]),
      alignment: Alignment.center,
      child: Container(width: q * 0.62, height: q * 0.62, decoration: const BoxDecoration(color: Color(0xFFFDFBF6), shape: BoxShape.circle), alignment: Alignment.center, child: Text('$n', style: VText.d(q * 0.36, weight: FontWeight.w900, color: const Color(0xFF1A1D22)))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final g = t.g! as Bingo, me = t.me, card = g.cards[me], ready = !g.over && g.has(me), last = g.balls.take(math.min(75, g.drawn)).toList().reversed.take(6).toList();
    return Column(children: [
      TableNote(t, text: g.over ? 'The game is over' : 'First to ${Bingo.goals[g.stage].toLowerCase()}'),
      SizedBox(
        height: 84,
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (last.isNotEmpty) PopIn(key: ValueKey('b${last.first}'), child: _ball(last.first, 76)),
          const SizedBox(width: 6),
          for (final b in last.skip(1).take(MediaQuery.sizeOf(context).width < 420 ? 4 : 5)) Opacity(opacity: 0.75, child: _ball(b, 40)),
        ]),
      ),
      Expanded(
        child: Fitted(
          most: 520,
          build_: (s) => Container(
            padding: const EdgeInsets.all(10),
            decoration: boardFrame(const Color(0xFF232A35), radius: 14),
            child: LayoutBuilder(
              builder: (_, b) => GridTable(
                w: 5,
                h: 5,
                gap: 6,
                radius: 8,
                size: b.biggest,
                color: (i) => g.called(card[i]) ? Color.alphaBlend(_cols[i % 5].withValues(alpha: 0.8), const Color(0xFF12161D)) : const Color(0xFFF4EFE4),
                on: (i, q) => Center(
                  child: card[i] == 0
                      ? Icon(Icons.star, size: q * 0.6, color: VColors.gold)
                      : Text('${card[i]}', style: VText.d(q * 0.5, weight: FontWeight.w900, color: g.called(card[i]) ? (i % 5 == 2 ? const Color(0xFF1A1D22) : Colors.white) : const Color(0xFF1A1D22))),
                ),
              ),
            ),
          ),
        ),
      ),
      TableActions([
        SizedBox(
          width: 260,
          height: 54,
          child: FilledButton(style: FilledButton.styleFrom(backgroundColor: ready ? VColors.red : VColors.raised), onPressed: g.over ? null : () => ready ? t.play('b') : null, child: Text('Bingo!', style: VText.d(28, weight: FontWeight.w900, color: ready ? Colors.white : VColors.muted))),
        ),
      ], height: 70),
    ]);
  }
}

// ---------------------------------------------------------------- the property game

const _groups = [Color(0xFFB07A4A), Color(0xFF6EC6FF), Color(0xFFFF7AC6), Color(0xFFFF8A3D), Color(0xFFFF4655), Color(0xFFF2D33D), Color(0xFF3FD18B), Color(0xFF6C7BFF)];

class TycoonView extends StatefulWidget {
  const TycoonView(this.t, {super.key});
  final BoardTable t;
  @override
  State<TycoonView> createState() => _TycoonViewState();
}

class _TycoonViewState extends State<TycoonView> {
  int look = -1;

  /// Where a plot is on the 8 by 8 edge.
  static (int, int) spot(int i) => switch (i ~/ 7) { 0 => (7 - i % 7, 7), 1 => (0, 7 - i % 7), 2 => (i % 7, 0), _ => (7, i % 7) };
  static IconData icon(Plot p) => switch (p.kind) { 'go' => Icons.flag, 'station' => Icons.train, 'chance' => Icons.question_mark, 'tax' => Icons.account_balance, 'rest' => Icons.weekend, 'jail' => Icons.lock_outline, 'police' => Icons.local_police, _ => Icons.home };

  @override
  Widget build(BuildContext context) {
    final t = widget.t, g = t.g! as Tycoon, me = t.me, mine = t.myTurn, can = mine ? g.moves(me) : const <String>[], now = g.turn.clamp(0, t.names.length - 1);
    final at = look >= 0 ? look : g.at[now], p = Tycoon.plots[at];
    Widget plotCard(double w) => Container(
          width: w,
          padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
          decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 9, side: BorderSide(color: p.group >= 0 ? _groups[p.group] : VColors.lineHi, width: 1.6))),
          child: Row(children: [
            Icon(icon(p), size: 26, color: p.group >= 0 ? _groups[p.group] : VColors.white70),
            const SizedBox(width: 10),
            Expanded(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(20, weight: FontWeight.w900)),
                if (p.price > 0) Text(g.own[at] < 0 ? 'Costs ${p.price}, rent ${p.rent}' : '${seatName(t, g.own[at])}, rent ${g.rent(at)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, color: g.own[at] < 0 ? VColors.white70 : seatColor(g.own[at]))),
              ]),
            ),
            if (g.houses[at] > 0) Row(children: [for (var i = 0; i < g.houses[at]; i++) const Icon(Icons.home, size: 16, color: VColors.green)]),
          ]),
        );
    final buttons = <Widget>[
      if (g.offer != null && mine) ...[
        Text('${seatName(t, g.offer!.$1)} offers ${g.offer!.$4} for ${Tycoon.plots[g.offer!.$3].name}', textAlign: TextAlign.center, style: VText.b(14.5, weight: FontWeight.w700)),
        tableButton('Sell it', () => t.play('yes')),
        tableButton('No', () => t.play('no'), main: false),
      ] else ...[
        if (can.contains('roll')) tableButton('Roll', () => t.play('roll'), icon: Icons.casino),
        if (can.contains('buy')) tableButton('Buy for ${Tycoon.plots[g.at[me]].price}', () => t.play('buy'), icon: Icons.add_home),
        if (can.contains('skip')) tableButton('Don\'t buy', () => t.play('skip'), main: false),
        for (final m in can.where((m) => m[0] == 'h' && RegExp(r'^h\d').hasMatch(m)).take(4)) tableButton('Build at ${Tycoon.plots[int.parse(m.substring(1))].name}, ${Tycoon.plots[int.parse(m.substring(1))].price ~/ 2}', () => t.play(m), main: false, icon: Icons.home_work_outlined),
        for (final m in can.where((m) => RegExp(r'^o\d').hasMatch(m)).take(3)) tableButton('Offer ${m.split(':')[1]} for ${Tycoon.plots[int.parse(m.substring(1).split(':')[0])].name}', () => t.play(m), main: false, icon: Icons.handshake_outlined),
        if (can.contains('end')) tableButton('End my turn', () => t.play('end'), icon: Icons.check),
      ],
    ];
    Widget money(int s) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 11, height: 11, decoration: BoxDecoration(color: seatColor(s), shape: BoxShape.circle)),
            Text('  ${g.broke(s) ? 'Out' : fmt(g.cash[s])}', style: VText.d(19, weight: FontWeight.w900, color: s == now ? VColors.gold : VColors.text)),
          ]),
        );
    return Column(children: [
      TableNote(t, mine: switch (g.offer != null ? 'offer' : g.step) { 'offer' => 'Someone wants to buy', 'roll' => 'Your turn: roll', 'buy' => 'Do you want it?', _ => 'Anything else?' }),
      Expanded(
        child: Fitted(
          most: 760,
          pad: 8,
          build_: (s) {
            final q = s.width / 8, tiny = q < 62;
            return Container(
              decoration: boardFrame(const Color(0xFF141A22), radius: 10),
              child: Stack(clipBehavior: Clip.none, children: [
                for (final (i, x) in Tycoon.plots.indexed)
                  () {
                    final (cx, cy) = spot(i);
                    final c = x.group >= 0 ? _groups[x.group] : VColors.lineHi, o = g.own[i];
                    return Positioned(
                      left: cx * q + 1,
                      top: cy * q + 1,
                      width: q - 2,
                      height: q - 2,
                      child: GestureDetector(
                        onTap: () => setState(() => look = look == i ? -1 : i),
                        child: Container(
                          decoration: BoxDecoration(color: o >= 0 ? Color.alphaBlend(seatColor(o).withValues(alpha: 0.3), const Color(0xFF1C2430)) : const Color(0xFF1C2430), border: Border.all(color: look == i ? VColors.gold : o >= 0 ? seatColor(o) : const Color(0xFF2B3542), width: look == i || o >= 0 ? 2 : 1)),
                          child: Column(children: [
                            Container(height: q * 0.17, color: x.group >= 0 ? c : Colors.transparent, alignment: Alignment.center, child: g.houses[i] > 0 ? FittedBox(child: Row(children: [for (var k = 0; k < g.houses[i]; k++) const Icon(Icons.home, color: Colors.white)])) : null),
                            Expanded(
                              child: Center(
                                child: tiny || x.group < 0
                                    ? Icon(icon(x), size: q * 0.38, color: x.group >= 0 ? c : VColors.white70)
                                    : Padding(padding: const EdgeInsets.all(3), child: Text(x.name, textAlign: TextAlign.center, maxLines: 3, overflow: TextOverflow.ellipsis, style: VText.b(12, weight: FontWeight.w700, height: 1.1))),
                              ),
                            ),
                          ]),
                        ),
                      ),
                    );
                  }(),
                Positioned(
                  left: q * 1.15,
                  top: q * 1.15,
                  width: q * 5.7,
                  height: q * 5.7,
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [for (final d in g.dice) Padding(padding: const EdgeInsets.all(4), child: DieFace(d, size: math.min(50, q * 0.8), roll: '${g.turn} ${g.at} ${g.dice}'))]),
                    const SizedBox(height: 8),
                    plotCard(math.min(300, q * 5.6)),
                    const SizedBox(height: 8),
                    Wrap(alignment: WrapAlignment.center, spacing: 16, children: [for (var s = 0; s < t.names.length; s++) money(s)]),
                    const SizedBox(height: 3),
                    Text('Round ${math.min(30, g.round)} of 30', style: VText.b(12.5, color: VColors.muted)),
                  ]),
                ),
                for (var s = 0; s < t.names.length; s++)
                  if (!g.broke(s))
                    () {
                      final (cx, cy) = spot(g.at[s]);
                      return AnimatedPositioned(
                        key: ValueKey('p$s'),
                        duration: const Duration(milliseconds: 480),
                        curve: Curves.easeInOutCubic,
                        left: cx * q + q * (s.isEven ? 0.1 : 0.5),
                        top: cy * q + q * (s < 2 ? 0.2 : 0.55),
                        width: q * 0.42,
                        height: q * 0.42,
                        child: IgnorePointer(child: Stone(seatColor(s), ring: true, part: 0.95, glow: s == now)),
                      );
                    }(),
              ]),
            );
          },
        ),
      ),
      TableActions(buttons, height: 62),
    ]);
  }
}
