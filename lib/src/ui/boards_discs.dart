// VALOWISH 46.0: pool, carrom, sliding discs and table soccer on the screen:
// drag back from your disc to aim, and let go.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../games/board_match.dart';
import '../games/discs.dart';
import 'board_page.dart';
import 'boards_grid.dart';
import 'pack_rip.dart' show sfxPlay;
import 'theme.dart';

/// Where things on a table are on the screen, turned by quarters.
class DiscMap {
  DiscMap(this.w, this.h, this.turn, Size s) : k = s.width / (turn.isOdd ? h : w);
  final double w, h, k;
  final int turn;
  Offset at(double x, double y) =>
      switch (turn) { 1 => Offset(h - y, x), 2 => Offset(w - x, h - y), 3 => Offset(y, w - x), _ => Offset(x, y) } * k;
  (double, double) back(Offset o) {
    final a = o.dx / k, b = o.dy / k;
    return switch (turn) { 1 => (b, h - a), 2 => (w - a, h - b), 3 => (w - b, a), _ => (a, b) };
  }
}

/// A table of discs you shoot by dragging back.
class ShotTable extends StatefulWidget {
  const ShotTable(this.t, {super.key, required this.turn, required this.cloth, required this.disc, required this.grab, required this.shoot, this.frame = const Color(0xFF4A2D1A), this.rim = 0.05, this.ready, this.onTap, this.list, this.guide = true, this.most = 1000});
  final BoardTable t;
  final int turn;

  /// Draws the table, and one disc on it.
  final void Function(Canvas c, DiscMap m) cloth;
  final void Function(Canvas c, Offset o, double r, Disc d, int i) disc;

  /// The disc a drag from here moves: its number, and where it is.
  final (int, double, double, double)? Function(double x, double y) grab;
  final void Function(int i, double vx, double vy) shoot;
  final Color frame;
  final double rim, most;

  /// A disc that isn't on the table yet.
  final Disc? ready;
  final void Function(double x, double y)? onTap;

  /// The discs of the last shot, when they aren't those on the table now.
  final List<Disc>? list;
  final bool guide;
  @override
  State<ShotTable> createState() => _ShotTableState();
}

class _ShotTableState extends State<ShotTable> with SingleTickerProviderStateMixin {
  late final AnimationController play = AnimationController(vsync: this)..addListener(() => setState(() {}));
  int _film = -1;
  (int, double, double, double)? held;
  (double, double) pull = (0, 0);
  ShotGame get g => widget.t.g! as ShotGame;

  @override
  void initState() {
    super.initState();
    _film = g.filmId;
    play.value = 1;
  }

  @override
  void didUpdateWidget(ShotTable old) {
    super.didUpdateWidget(old);
    if (g.filmId == _film) return;
    _film = g.filmId;
    held = null;
    sfxPlay('hit_3', volume: 0.4);
    play
      ..duration = Duration(milliseconds: (g.film.length * 17).clamp(300, 2500))
      ..forward(from: 0);
  }

  @override
  void dispose() {
    play.dispose();
    super.dispose();
  }

  /// How fast a pull shoots.
  (double, double) _speed() {
    final l = math.sqrt(pull.$1 * pull.$1 + pull.$2 * pull.$2);
    if (l < 3) return (0, 0);
    final p = math.min(1.0, (l - 3) / 42) * g.most;
    return (pull.$1 / l * p, pull.$2 / l * p);
  }

  @override
  Widget build(BuildContext context) {
    final w = g.world, odd = widget.turn.isOdd, moving = play.value < 1, mine = widget.t.myTurn && !moving;
    // The rim is as wide on every side.
    final flat = w.w / w.h * (1 - 2 * widget.rim) + 2 * widget.rim;
    return Fitted(
      ratio: odd ? 1 / flat : flat,
      most: widget.most,
      build_: (s) {
        final pad = s.shortestSide * widget.rim;
        return Container(
          decoration: boardFrame(widget.frame, radius: pad * 0.9 + 3),
          padding: EdgeInsets.all(pad),
          child: LayoutBuilder(builder: (_, b) {
            final m = DiscMap(w.w, w.h, widget.turn, b.biggest);
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: mine && widget.onTap != null
                  ? (d) {
                      final (x, y) = m.back(d.localPosition);
                      widget.onTap!(x, y);
                    }
                  : null,
              onPanStart: mine
                  ? (d) {
                      final (x, y) = m.back(d.localPosition);
                      setState(() {
                        held = widget.grab(x, y);
                        pull = (0, 0);
                      });
                    }
                  : null,
              onPanUpdate: mine && held != null
                  ? (d) {
                      final (x, y) = m.back(d.localPosition);
                      setState(() => pull = (held!.$2 - x, held!.$3 - y));
                    }
                  : null,
              onPanEnd: mine && held != null
                  ? (_) {
                      final v = _speed(), i = held!.$1;
                      setState(() => held = null);
                      if (v != (0, 0)) widget.shoot(i, v.$1, v.$2);
                    }
                  : null,
              child: CustomPaint(size: b.biggest, painter: _ShotPaint(this, m, held == null ? (0.0, 0.0) : _speed())),
            );
          }),
        );
      },
    );
  }
}

class _ShotPaint extends CustomPainter {
  _ShotPaint(this.s, this.m, this.v);
  final _ShotTableState s;
  final DiscMap m;
  final (double, double) v;
  @override
  void paint(Canvas c, Size z) {
    final t = s.widget, g = s.g;
    t.cloth(c, m);
    final film = s.play.value < 1 && g.film.isNotEmpty ? g.film : null;
    final l = film != null && t.list != null ? t.list! : g.discs;
    final at = film == null ? 0.0 : s.play.value * (film.length - 1), i0 = at.floor(), f = at - i0;
    final spots = <(Offset, double, Disc, int)>[];
    for (final (i, d) in l.indexed) {
      if (film != null) {
        if (i >= film[i0].length) continue;
        final a = film[i0][i], b = film[math.min(film.length - 1, i0 + 1)][i];
        if (!a.$3) continue;
        spots.add((m.at(a.$1 + (b.$1 - a.$1) * f, a.$2 + (b.$2 - a.$2) * f), d.r * m.k, d, i));
      } else if (d.on) {
        spots.add((m.at(d.x, d.y), d.r * m.k, d, i));
      }
    }
    if (t.ready != null && film == null) spots.add((m.at(t.ready!.x, t.ready!.y), t.ready!.r * m.k, t.ready!, -1));
    for (final (o, r, _, _) in spots) {
      c.drawCircle(o + Offset(r * 0.12, r * 0.3), r, Paint()
        ..color = const Color(0x70000000)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.22));
    }
    for (final (o, r, d, i) in spots) {
      t.disc(c, o, r, d, i);
    }
    final h = s.held;
    if (h == null) return;
    final (_, x, y, r) = h;
    final sp = math.sqrt(v.$1 * v.$1 + v.$2 * v.$2), o = m.at(x, y);
    c.drawCircle(o, r * m.k * 1.25, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = Colors.white);
    if (sp == 0) return;
    final dx = v.$1 / sp, dy = v.$2 / sp, hard = sp / g.most;
    // To the first thing in the way.
    var far = 400.0;
    Disc? hit;
    for (final d in g.discs) {
      if (!d.on || (d.x == x && d.y == y)) continue;
      final ex = d.x - x, ey = d.y - y, along = ex * dx + ey * dy, off = (ex * dy - ey * dx).abs(), sum = r + d.r;
      if (along <= 0 || off >= sum) continue;
      final q = along - math.sqrt(sum * sum - off * off);
      if (q < far && q > 0) {
        far = q;
        hit = d;
      }
    }
    for (final q in [dx > 0 ? (g.world.w - r - x) / dx : dx < 0 ? (r - x) / dx : 999.0, dy > 0 ? (g.world.h - r - y) / dy : dy < 0 ? (r - y) / dy : 999.0]) {
      if (q < far) {
        far = q;
        hit = null;
      }
    }
    final e = m.at(x + dx * far, y + dy * far), line = Paint()
      ..strokeWidth = 2
      ..color = Colors.white.withValues(alpha: 0.85);
    if (t.guide) {
      final n = (e - o).distance, u = (e - o) / n;
      for (var q = r * m.k * 1.3; q < n; q += 12) {
        c.drawLine(o + u * q, o + u * math.min(n, q + 7), line);
      }
      c.drawCircle(e, r * m.k, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = Colors.white70);
      if (hit != null) {
        final a = m.at(hit.x, hit.y), b = a + (a - e) / (a - e).distance * 34;
        c.drawLine(a, b, line..color = VColors.gold);
      }
    }
    // How hard.
    final back = o - (m.at(x + dx * 10, y + dy * 10) - o) / (10 * m.k) * (r * m.k * 1.5 + 90 * hard);
    c.drawLine(o - (m.at(x + dx * 10, y + dy * 10) - o) / (10 * m.k) * r * m.k * 1.4, back, Paint()
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round
      ..color = Color.lerp(VColors.green, VColors.red, hard)!);
  }

  @override
  bool shouldRepaint(_ShotPaint o) => true;
}

void _round(Canvas c, Offset o, double r, Color col, {double shine = 0.55}) {
  c.drawCircle(o, r, Paint()..shader = RadialGradient(center: const Alignment(-0.4, -0.5), radius: 1.05, colors: [Color.lerp(col, Colors.white, shine)!, col, Color.lerp(col, Colors.black, 0.45)!], stops: const [0, 0.45, 1]).createShader(Rect.fromCircle(center: o, radius: r)));
}

void _label(Canvas c, String t, Offset o, double z, Color col) {
  final p = TextPainter(text: TextSpan(text: t, style: VText.d(z, weight: FontWeight.w900, color: col)), textDirection: TextDirection.ltr)..layout();
  p.paint(c, o - Offset(p.width / 2, p.height / 2));
}

bool _tall(BuildContext context) {
  final s = MediaQuery.sizeOf(context);
  return s.height > s.width * 1.1;
}

// ---------------------------------------------------------------- pool

const _balls = [Color(0xFFF7F4EC), Color(0xFFF2B705), Color(0xFF2459C4), Color(0xFFD93025), Color(0xFF6B3FA0), Color(0xFFEF7F1A), Color(0xFF1E8A4C), Color(0xFF8C2331), Color(0xFF17191E)];

void _ball(Canvas c, Offset o, double r, int n) {
  final col = _balls[n > 8 ? n - 8 : n];
  if (n < 9) {
    _round(c, o, r, col);
  } else {
    _round(c, o, r, const Color(0xFFF7F4EC));
    c.save();
    c.clipPath(Path()..addOval(Rect.fromCircle(center: o, radius: r)));
    c.drawRect(Rect.fromCenter(center: o, width: r * 2, height: r * 1.15), Paint()..color = col);
    c.restore();
    c.drawCircle(o, r, Paint()..shader = const RadialGradient(center: Alignment(-0.4, -0.5), radius: 1.05, colors: [Color(0x66FFFFFF), Color(0x00FFFFFF), Color(0x66000000)], stops: [0, 0.45, 1]).createShader(Rect.fromCircle(center: o, radius: r)));
  }
  if (n > 0 && r > 6) {
    c.drawCircle(o, r * 0.5, Paint()..color = const Color(0xFFF7F4EC));
    _label(c, '$n', o, r * 0.82, const Color(0xFF17191E));
  }
}

class PoolView extends StatelessWidget {
  const PoolView(this.t, {super.key});
  final BoardTable t;
  @override
  Widget build(BuildContext context) {
    final g = t.g! as Pool, me = t.me, tall = _tall(context);
    Widget rack(int s) {
      final k = g.kindOf(s);
      return Row(mainAxisSize: MainAxisSize.min, children: [
        Text('${seatName(t, s)}  ', style: VText.b(13, weight: FontWeight.w800, color: seatColor(s))),
        if (k == 0)
          Text('open table', style: VText.b(13, color: VColors.white70))
        else
          for (var n = k == 1 ? 1 : 9; n < (k == 1 ? 8 : 16); n++) Opacity(opacity: g.discs.any((d) => d.kind == n && d.on) ? 1 : 0.15, child: SizedBox(width: 20, height: 20, child: CustomPaint(painter: _OneBall(n)))),
      ]);
    }

    return Column(children: [
      TableNote(t, mine: g.free ? 'Tap the table to move the white ball, or just shoot' : g.onBlack(me) ? 'Now the black one' : 'Your turn: drag back and let go'),
      Wrap(alignment: WrapAlignment.center, spacing: 22, runSpacing: 4, children: [rack(me), rack(1 - me)]),
      Expanded(
        child: ShotTable(
          t,
          turn: tall ? 3 : 0,
          rim: 0.075,
          most: 1120,
          cloth: (c, m) {
            final r = Rect.fromPoints(m.at(0, 0), m.at(200, 100));
            c.drawRect(r, Paint()..shader = const RadialGradient(radius: 0.9, colors: [Color(0xFF1F8A63), Color(0xFF0E5239)]).createShader(r));
            c.drawLine(m.at(50, 0), m.at(50, 100), Paint()..color = const Color(0x44FFFFFF));
            for (final (x, y) in Pool.pockets) {
              c.drawCircle(m.at(x, y), 5.4 * m.k, Paint()..color = const Color(0xFF07090B));
              c.drawCircle(m.at(x, y), 5.4 * m.k, Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 2
                ..color = const Color(0xFF9A7B46));
            }
          },
          disc: (c, o, r, d, i) => _ball(c, o, r, d.kind),
          grab: (x, y) => (0, g.white.x, g.white.y, g.white.r),
          shoot: (i, vx, vy) => t.play(ShotGame.shot(0, vx, vy)),
          onTap: g.free ? (x, y) => t.play('p:${(x * 10).round()}:${(y * 10).round()}') : null,
        ),
      ),
      const SizedBox(height: 10),
    ]);
  }
}

class _OneBall extends CustomPainter {
  _OneBall(this.n);
  final int n;
  @override
  void paint(Canvas c, Size s) => _ball(c, s.center(Offset.zero), s.width * 0.45, n);
  @override
  bool shouldRepaint(_OneBall o) => o.n != n;
}

// ---------------------------------------------------------------- carrom

class CarromView extends StatefulWidget {
  const CarromView(this.t, {super.key});
  final BoardTable t;
  @override
  State<CarromView> createState() => _CarromViewState();
}

class _CarromViewState extends State<CarromView> {
  double at = 0.5;
  @override
  Widget build(BuildContext context) {
    final t = widget.t, g = t.g! as Carrom, me = t.me, mine = t.myTurn, side = t.names.length == 2 ? me * 2 : me;
    final (x, y) = g.line(me, at);
    final ok = g.fits(me, at);
    return Column(children: [
      TableNote(t, mine: ok ? 'Your turn: slide the striker, then drag back' : 'A disc is in the way there'),
      Expanded(
        child: ShotTable(
          t,
          turn: side,
          rim: 0.06,
          most: 760,
          ready: mine ? Disc(x, y, 2.9, 0) : null,
          cloth: (c, m) {
            final r = Rect.fromPoints(m.at(0, 0), m.at(100, 100)), line = Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.6
              ..color = const Color(0xFF7A3B1E);
            c.drawRect(r, Paint()..shader = const RadialGradient(radius: 0.95, colors: [Color(0xFFF0D5A4), Color(0xFFD6AC6C)]).createShader(r));
            for (var s = 0; s < 4; s++) {
              final a = switch (s) { 0 => [m.at(20, 81.5), m.at(80, 81.5), m.at(20, 86.5), m.at(80, 86.5)], 1 => [m.at(81.5, 20), m.at(81.5, 80), m.at(86.5, 20), m.at(86.5, 80)], 2 => [m.at(20, 18.5), m.at(80, 18.5), m.at(20, 13.5), m.at(80, 13.5)], _ => [m.at(18.5, 20), m.at(18.5, 80), m.at(13.5, 20), m.at(13.5, 80)] };
              c.drawLine(a[0], a[1], line);
              c.drawLine(a[2], a[3], line);
              for (final e in [(a[0] + a[2]) / 2, (a[1] + a[3]) / 2]) {
                c.drawCircle(e, 2.5 * m.k, Paint()..color = const Color(0xFFC0392B));
              }
            }
            c.drawCircle(m.at(50, 50), 13 * m.k, line);
            c.drawCircle(m.at(50, 50), 2.4 * m.k, Paint()..color = const Color(0xFFC0392B));
            for (final (hx, hy) in g.world.holes) {
              c.drawCircle(m.at(hx, hy), 3.9 * m.k, Paint()..color = const Color(0xFF14100C));
            }
          },
          disc: (c, o, r, d, i) {
            _round(c, o, r, switch (d.kind) { 0 => const Color(0xFF3FA9F5), 1 => const Color(0xFFF3E7CC), 2 => const Color(0xFF2B2622), _ => const Color(0xFFD8263A) }, shine: 0.35);
            c.drawCircle(o, r * 0.6, Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = math.max(1, r * 0.12)
              ..color = d.kind == 2 ? const Color(0x66FFFFFF) : const Color(0x55000000));
          },
          grab: (_, __) => ok ? ((at * 1000).round(), x, y, 2.9) : null,
          shoot: (i, vx, vy) => t.play(ShotGame.shot(i, vx, vy)),
        ),
      ),
      SizedBox(height: 46, width: 420, child: Slider(value: at, onChanged: mine ? (v) => setState(() => at = v) : null)),
      const SizedBox(height: 8),
    ]);
  }
}

// ---------------------------------------------------------------- slide discs

class SlideView extends StatefulWidget {
  const SlideView(this.t, {super.key});
  final BoardTable t;
  @override
  State<SlideView> createState() => _SlideViewState();
}

class _SlideViewState extends State<SlideView> {
  double at = 0.5;
  @override
  Widget build(BuildContext context) {
    final t = widget.t, g = t.g! as SlideDiscs, me = t.me, mine = t.myTurn, tall = _tall(context), y = 10 + at * 60;
    return Column(children: [
      TableNote(t, mine: 'Your turn: drag back and let go'),
      Text('Round ${math.min(SlideDiscs.rounds, g.round + 1)} of ${SlideDiscs.rounds}. On the board: ${[for (var s = 0; s < t.names.length; s++) '${seatName(t, s)} ${g.now(s)}'].join(', ')}', textAlign: TextAlign.center, style: VText.b(13.5, color: VColors.white70)),
      Expanded(
        child: ShotTable(
          t,
          turn: tall ? 3 : 0,
          rim: 0.04,
          most: 1120,
          frame: const Color(0xFF2E3A4A),
          ready: mine ? Disc(10, y, SlideDiscs.rad, me, owner: me) : null,
          list: g.thrown == 0 ? g.before : null,
          cloth: (c, m) {
            final r = Rect.fromPoints(m.at(0, 0), m.at(200, 80));
            c.drawRect(r, Paint()..shader = LinearGradient(begin: tall ? Alignment.bottomCenter : Alignment.centerLeft, end: tall ? Alignment.topCenter : Alignment.centerRight, colors: const [Color(0xFFE9D7B2), Color(0xFFCDB183)]).createShader(r));
            for (var i = 1; i < 8; i++) {
              c.drawLine(m.at(0, i * 10), m.at(200, i * 10), Paint()..color = const Color(0x33694A20));
            }
            final o = m.at(SlideDiscs.center.$1, SlideDiscs.center.$2);
            for (final (i, (rad, n)) in SlideDiscs.rings.reversed.indexed) {
              c.drawCircle(o, rad * m.k, Paint()..color = const [Color(0xFF3B6EA8), Color(0xFFF1EBDD), Color(0xFFC0392B), Color(0xFFF2C94C)][i]);
              c.drawCircle(o, rad * m.k, Paint()
                ..style = PaintingStyle.stroke
                ..color = const Color(0x66000000));
              if (i < 3) _label(c, '$n', m.at(SlideDiscs.center.$1, SlideDiscs.center.$2 - rad + 3.6), 5 * m.k, i == 1 ? const Color(0xFF3B3226) : Colors.white);
            }
            c.drawLine(m.at(20, 0), m.at(20, 80), Paint()
              ..strokeWidth = 2
              ..color = const Color(0xFFC0392B));
            c.drawLine(m.at(90, 0), m.at(90, 80), Paint()
              ..strokeWidth = 1.5
              ..color = const Color(0x88694A20));
          },
          disc: (c, o, r, d, i) {
            _round(c, o, r, const Color(0xFFB9C0C8), shine: 0.7);
            _round(c, o, r * 0.68, seatColor(d.owner));
          },
          grab: (_, __) => ((at * 1000).round(), 10, y, SlideDiscs.rad),
          shoot: (i, vx, vy) => vx > 0 ? t.play(ShotGame.shot(i, vx, vy)) : null,
        ),
      ),
      SizedBox(height: 46, width: 420, child: Slider(value: at, onChanged: mine ? (v) => setState(() => at = v) : null)),
      const SizedBox(height: 8),
    ]);
  }
}

// ---------------------------------------------------------------- table soccer

class SoccerView extends StatelessWidget {
  const SoccerView(this.t, {super.key});
  final BoardTable t;
  @override
  Widget build(BuildContext context) {
    final g = t.g! as TableSoccer, me = t.me, tall = _tall(context);
    return Column(children: [
      TableNote(t, mine: 'Your turn: drag back from a cap'),
      Expanded(
        child: ShotTable(
          t,
          turn: tall ? (me == 1 ? 1 : 3) : (me == 1 ? 2 : 0),
          rim: 0.07,
          most: 1060,
          frame: const Color(0xFF23303A),
          cloth: (c, m) {
            final line = Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2
              ..color = const Color(0xBBFFFFFF);
            for (var i = 0; i < 9; i++) {
              c.drawRect(Rect.fromPoints(m.at(i * 20, 0), m.at(i * 20 + 20, 100)), Paint()..color = i.isEven ? const Color(0xFF2F8F4A) : const Color(0xFF2A8343));
            }
            c.drawRect(Rect.fromPoints(m.at(0.6, 0.6), m.at(179.4, 99.4)), line);
            c.drawLine(m.at(90, 0), m.at(90, 100), line);
            c.drawCircle(m.at(90, 50), 15 * m.k, line);
            c.drawCircle(m.at(90, 50), 1.2 * m.k, Paint()..color = Colors.white);
            for (final s in const [0, 1]) {
              double x(double v) => s == 0 ? v : 180 - v;
              c.drawRect(Rect.fromPoints(m.at(x(0.6), 22), m.at(x(27), 78)), line);
              c.drawRect(Rect.fromPoints(m.at(x(-4.6), g.world.top), m.at(x(0), g.world.bottom)), Paint()..color = seatColor(s));
              c.drawRect(Rect.fromPoints(m.at(x(-4.6), g.world.top), m.at(x(0), g.world.bottom)), line);
            }
          },
          disc: (c, o, r, d, i) {
            if (d.kind == 0) {
              _round(c, o, r, const Color(0xFFF5F5F0));
              for (var a = 0; a < 5; a++) {
                c.drawCircle(o + Offset(math.cos(a * 1.2566), math.sin(a * 1.2566)) * r * 0.7, r * 0.2, Paint()..color = const Color(0xFF20242B));
              }
              c.drawCircle(o, r * 0.3, Paint()..color = const Color(0xFF20242B));
              return;
            }
            _round(c, o, r, seatColor(d.owner), shine: 0.4);
            c.drawCircle(o, r * 0.72, Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = r * 0.12
              ..color = const Color(0xAAFFFFFF));
            _label(c, '${(i - 1) % 5 + 1}', o, r * 0.95, Colors.white);
          },
          grab: (x, y) {
            var best = -1, top = 12.0;
            for (var i = me * 5 + 1; i < me * 5 + 6; i++) {
              final d = g.discs[i], e = math.sqrt((d.x - x) * (d.x - x) + (d.y - y) * (d.y - y));
              if (e < top) (best, top) = (i, e);
            }
            return best < 0 ? null : (best, g.discs[best].x, g.discs[best].y, g.discs[best].r);
          },
          shoot: (i, vx, vy) => t.play(ShotGame.shot(i, vx, vy)),
        ),
      ),
      const SizedBox(height: 10),
    ]);
  }
}
