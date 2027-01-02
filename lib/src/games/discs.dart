// VALOWISH 46.0: things that slide and bump: pool, carrom, sliding discs, table
// soccer and mini golf. Only sums, products and roots, which every device rounds
// the same way, so a shot ends the same everywhere.
import 'dart:math' as math;

import 'table_game.dart';

class Disc {
  Disc(this.x, this.y, this.r, this.kind, {this.owner = -1, this.mass = 1});
  double x, y, vx = 0, vy = 0;
  final double r, mass;
  final int kind, owner;
  bool on = true;
  Disc copy() => Disc(x, y, r, kind, owner: owner, mass: mass)
    ..on = on
    ..vx = vx
    ..vy = vy;
}

/// A straight wall.
class Rail {
  const Rail(this.ax, this.ay, this.bx, this.by);
  final double ax, ay, bx, by;
}

/// Where everything was, a picture every few steps, to show a shot.
typedef Film = List<List<(double, double, bool)>>;

class DiscWorld {
  DiscWorld({required this.w, required this.h, this.slow = 0.0055, this.bounce = 0.82, this.rails = const [], this.holes = const [], this.hole = 0, this.open = false, this.top = 0, this.bottom = 0, this.rough});
  final double w, h, slow, bounce, hole;
  final List<Rail> rails;
  final List<(double, double)> holes;

  /// No walls: what goes over the edge is gone.
  final bool open;

  /// Gaps in the short sides (left and right), from [top] to [bottom]: goals.
  final double top, bottom;

  /// How much more a place slows down (sand), 1 is usual.
  final double Function(double x, double y)? rough;

  /// Runs until everything stops. [onHole]: something fell in. [onHit]: two met.
  Film run(List<Disc> l, {void Function(Disc d, int hole)? onHole, void Function(Disc a, Disc b)? onHit, void Function(Disc d)? onRail, int every = 4, int most = 2400, bool keep = false}) {
    final film = <List<(double, double, bool)>>[];
    for (var t = 0; t < most; t++) {
      if (t % every == 0) film.add([for (final d in l) (d.x, d.y, d.on)]);
      var moving = false;
      for (final d in l) {
        if (!d.on || (d.vx == 0 && d.vy == 0)) continue;
        moving = true;
        d.x += d.vx;
        d.y += d.vy;
        final v = math.sqrt(d.vx * d.vx + d.vy * d.vy), lose = slow * (rough?.call(d.x, d.y) ?? 1);
        if (v <= lose) {
          d.vx = d.vy = 0;
        } else {
          final k = (v - lose) / v * 0.9985;
          d.vx *= k;
          d.vy *= k;
        }
        if (open) {
          if (d.x < 0 || d.y < 0 || d.x > w || d.y > h) {
            d.on = false;
            d.vx = d.vy = 0;
            onHole?.call(d, -1);
            continue;
          }
        } else {
          final gap = bottom > top && d.y > top + d.r * 0.6 && d.y < bottom - d.r * 0.6;
          if (!gap) {
            if (d.x < d.r && d.vx < 0 && d.x > -d.r) {
              d.x = d.r;
              d.vx = -d.vx * bounce;
              onRail?.call(d);
            } else if (d.x > w - d.r && d.vx > 0 && d.x < w + d.r) {
              d.x = w - d.r;
              d.vx = -d.vx * bounce;
              onRail?.call(d);
            }
          } else if (d.x < -d.r || d.x > w + d.r) {
            d.on = false;
            d.vx = d.vy = 0;
            onHole?.call(d, d.x < 0 ? 0 : 1);
            continue;
          }
          if (d.y < d.r && d.vy < 0) {
            d.y = d.r;
            d.vy = -d.vy * bounce;
            onRail?.call(d);
          } else if (d.y > h - d.r && d.vy > 0) {
            d.y = h - d.r;
            d.vy = -d.vy * bounce;
            onRail?.call(d);
          }
        }
        for (final s in rails) {
          final ex = s.bx - s.ax, ey = s.by - s.ay, n = ex * ex + ey * ey;
          var k = ((d.x - s.ax) * ex + (d.y - s.ay) * ey) / n;
          k = k < 0 ? 0 : k > 1 ? 1 : k;
          final dx = d.x - (s.ax + ex * k), dy = d.y - (s.ay + ey * k), q = dx * dx + dy * dy;
          if (q >= d.r * d.r || q == 0) continue;
          final m = math.sqrt(q), nx = dx / m, ny = dy / m, into = d.vx * nx + d.vy * ny;
          d.x += nx * (d.r - m);
          d.y += ny * (d.r - m);
          if (into < 0) {
            d.vx -= (1 + bounce) * into * nx;
            d.vy -= (1 + bounce) * into * ny;
            onRail?.call(d);
          }
        }
        for (final (i, (hx, hy)) in holes.indexed) {
          final dx = d.x - hx, dy = d.y - hy;
          if (dx * dx + dy * dy < hole * hole) {
            d.on = false;
            d.vx = d.vy = 0;
            onHole?.call(d, i);
            break;
          }
        }
      }
      if (!moving) break;
      for (var i = 0; i < l.length; i++) {
        final a = l[i];
        if (!a.on) continue;
        for (var j = i + 1; j < l.length; j++) {
          final b = l[j];
          if (!b.on) continue;
          final dx = b.x - a.x, dy = b.y - a.y, sum = a.r + b.r, q = dx * dx + dy * dy;
          if (q >= sum * sum || q == 0) continue;
          final m = math.sqrt(q), nx = dx / m, ny = dy / m, push = (sum - m) / (a.mass + b.mass);
          a.x -= nx * push * b.mass;
          a.y -= ny * push * b.mass;
          b.x += nx * push * a.mass;
          b.y += ny * push * a.mass;
          final into = (b.vx - a.vx) * nx + (b.vy - a.vy) * ny;
          if (into < 0) {
            final p = 1.94 * into / (a.mass + b.mass);
            a.vx += p * b.mass * nx;
            a.vy += p * b.mass * ny;
            b.vx -= p * a.mass * nx;
            b.vy -= p * a.mass * ny;
            onHit?.call(a, b);
          }
        }
      }
    }
    for (final d in l) {
      if (!keep) d.vx = d.vy = 0;
    }
    film.add([for (final d in l) (d.x, d.y, d.on)]);
    return film;
  }

  /// Whether the way from a to b is free for something of size [r].
  static bool clear(List<Disc> l, double ax, double ay, double bx, double by, double r, Set<Disc> not) {
    final ex = bx - ax, ey = by - ay, n = ex * ex + ey * ey;
    if (n == 0) return true;
    for (final d in l) {
      if (!d.on || not.contains(d)) continue;
      var k = ((d.x - ax) * ex + (d.y - ay) * ey) / n;
      k = k < 0 ? 0 : k > 1 ? 1 : k;
      final dx = d.x - ax - ex * k, dy = d.y - ay - ey * k, s = r + d.r - 0.1;
      if (dx * dx + dy * dy < s * s) return false;
    }
    return true;
  }
}

/// A game of shots. "<disc>:<vx>:<vy>" with whole numbers, in thousandths.
abstract class ShotGame extends TableGame {
  ShotGame(super.seats, super.seed);
  late List<Disc> discs;
  DiscWorld get world;
  int turn = 0;
  bool ended = false;

  /// The last shot, to show it. [filmId] changes with each one.
  Film film = [];
  int filmId = 0;

  /// How fast the hardest shot is.
  double get most;
  @override
  bool get over => ended;
  @override
  List<int> get turns => ended ? const [] : [turn];
  static (int, double, double)? read(String m) {
    final x = m.split(':').map(int.tryParse).toList();
    return x.length != 3 || x.contains(null) ? null : (x[0]!, x[1]! / 1000, x[2]! / 1000);
  }

  static String shot(int i, double vx, double vy) => '$i:${(vx * 1000).round()}:${(vy * 1000).round()}';
  bool tooHard(double vx, double vy) => vx * vx + vy * vy > most * most * 1.02 || (vx == 0 && vy == 0);

  /// A direction a little off, like a person's.
  static (double, double) off(double x, double y, double by, math.Random r) {
    final k = (r.nextDouble() + r.nextDouble() - 1) * by;
    return (x - y * k, y + x * k);
  }
}

// ---------------------------------------------------------------- pool

/// Eight-ball: 1 to 7 are full, 9 to 15 striped, 0 the white one. After a foul
/// the white goes anywhere: "p:x:y".
class Pool extends ShotGame {
  Pool(int seed) : super(2, seed) {
    discs = [Disc(50, 50, rad, 0)];
    final rack = [1, 9, 2, 10, 8, 3, 11, 4, 12, 5, 13, 6, 14, 7, 15], rest = [for (final b in rack) if (b != 8) b]..shuffle(r);
    final at = [for (var row = 0; row < 5; row++) for (var i = 0; i <= row; i++) (145 + row * rad * 1.75, 50 + (i * 2 - row) * rad * 1.01)];
    final order = [...rest]..insert(4, 8);
    for (final (i, b) in order.indexed) {
      discs.add(Disc(at[i].$1, at[i].$2, rad, b));
    }
  }
  static const rad = 2.9;
  static const pockets = [(0.6, 0.6), (100.0, -0.9), (199.4, 0.6), (0.6, 99.4), (100.0, 100.9), (199.4, 99.4)];
  @override
  final DiscWorld world = DiscWorld(w: 200, h: 100, slow: 0.0058, bounce: 0.78, holes: pockets, hole: 5.6);
  @override
  double get most => 3.6;

  /// 1 full, 2 striped, 0 not decided, for the first player.
  int side = 0;
  bool free = false, broke = false;
  int won = -1;
  Disc get white => discs.first;
  int kindOf(int seat) => side == 0 ? 0 : seat == 0 ? side : 3 - side;
  static int groupOf(int b) => b == 0 || b == 8 ? 0 : b < 8 ? 1 : 2;
  List<Disc> mine(int seat) => [for (final d in discs) if (d.on && d.kind != 0 && d.kind != 8 && (kindOf(seat) == 0 || groupOf(d.kind) == kindOf(seat))) d];
  bool onBlack(int seat) => side != 0 && mine(seat).isEmpty;
  bool canPut(double x, double y) => x >= rad && y >= rad && x <= 200 - rad && y <= 100 - rad && discs.skip(1).every((d) => !d.on || (d.x - x) * (d.x - x) + (d.y - y) * (d.y - y) > 4 * rad * rad) && pockets.every((p) => (p.$1 - x) * (p.$1 - x) + (p.$2 - y) * (p.$2 - y) > 50);

  @override
  List<String> moves(int seat) => [ShotGame.shot(0, 2, 0.1)];
  @override
  bool play(int seat, String m) {
    if (ended || seat != turn) return false;
    if (m.startsWith('p:')) {
      final x = m.split(':').skip(1).map(int.tryParse).toList();
      if (!free || x.length != 2 || x.contains(null) || !canPut(x[0]! / 10, x[1]! / 10)) return false;
      white
        ..x = x[0]! / 10
        ..y = x[1]! / 10;
      return true;
    }
    final s = ShotGame.read(m);
    if (s == null || s.$1 != 0 || tooHard(s.$2, s.$3)) return false;
    free = false;
    white
      ..vx = s.$2
      ..vy = s.$3;
    final need = onBlack(seat), fell = <Disc>[];
    Disc? first;
    var rail = false;
    film = world.run(discs, onHole: (d, _) => fell.add(d), onHit: (a, b) {
      if (first == null && (a == white || b == white)) first = a == white ? b : a;
    }, onRail: (_) => rail = first != null || rail);
    filmId++;
    final black = fell.any((d) => d.kind == 8), lost = fell.contains(white), got = fell.where((d) => d.kind != 0 && d.kind != 8).toList();
    var foul = '';
    if (lost) {
      foul = 'The white ball fell';
    } else if (first == null) {
      foul = 'Nothing was hit';
    } else if (need ? first!.kind != 8 : first!.kind == 8 && broke || (kindOf(seat) != 0 && groupOf(first!.kind) != kindOf(seat))) {
      foul = 'The wrong ball was hit first';
    } else if (fell.isEmpty && !rail) {
      foul = 'Nothing reached a cushion';
    }
    if (black) {
      ended = true;
      won = need && foul.isEmpty ? seat : 1 - seat;
      note = won == seat ? 'The black one is down!' : 'The black ball fell too early';
      return true;
    }
    var again = false;
    if (got.isNotEmpty) {
      if (side == 0 && broke && foul.isEmpty) {
        final g = groupOf(got.first.kind);
        side = seat == 0 ? g : 3 - g;
        again = true;
      } else {
        again = foul.isEmpty && (!broke || got.any((d) => groupOf(d.kind) == kindOf(seat)));
      }
    }
    broke = true;
    if (lost) {
      white
        ..on = true
        ..x = 50
        ..y = 50;
      for (var k = 0; k < 60 && !canPut(white.x, white.y); k++) {
        white.x = 20 + k * 1.3;
      }
    }
    note = foul;
    if (foul.isNotEmpty) {
      free = true;
      turn = 1 - seat;
    } else if (!again) {
      turn = 1 - seat;
    } else {
      note = 'One more shot';
    }
    return true;
  }

  @override
  String bot(int seat, int level, math.Random r) {
    if (!broke) {
      final (x, y) = ShotGame.off(1, 0, 0.02, r);
      return ShotGame.shot(0, x * 3.5, y * 3.5);
    }
    final l = onBlack(seat) ? discs.where((d) => d.kind == 8).toList() : mine(seat);
    var best = (0.0, 0.0), top = -1e9;
    for (final b in l) {
      for (final (px, py) in pockets) {
        final dx = px - b.x, dy = py - b.y, d = math.sqrt(dx * dx + dy * dy), gx = b.x - dx / d * rad * 2, gy = b.y - dy / d * rad * 2;
        final ax = gx - white.x, ay = gy - white.y, a = math.sqrt(ax * ax + ay * ay);
        if (a == 0) continue;
        final cut = (ax * dx + ay * dy) / (a * d);
        if (cut < 0.25) continue;
        var v = cut * 60 - d * 0.25 - a * 0.1;
        if (!DiscWorld.clear(discs, white.x, white.y, gx, gy, rad, {white, b})) v -= 90;
        if (!DiscWorld.clear(discs, b.x, b.y, px, py, rad, {white, b})) v -= 70;
        if (v > top) {
          top = v;
          final p = math.min(3.3, 0.9 + (a + d / cut) * 0.0105);
          best = (ax / a * p, ay / a * p);
        }
      }
    }
    if (top < -60 && l.isNotEmpty) {
      // Nothing to pocket: at least hit one of its own.
      final b = l.firstWhere((b) => DiscWorld.clear(discs, white.x, white.y, b.x, b.y, rad, {white, b}), orElse: () => l[r.nextInt(l.length)]), dx = b.x - white.x, dy = b.y - white.y, d = math.sqrt(dx * dx + dy * dy);
      best = (dx / d * 2.2, dy / d * 2.2);
    }
    final (x, y) = ShotGame.off(best.$1, best.$2, const [0.07, 0.022, 0.006][level], r);
    return ShotGame.shot(0, x == 0 && y == 0 ? 1 : x, y);
  }

  @override
  List<int> get scores => ended ? [for (var s = 0; s < 2; s++) s == won ? 10 : 0] : [for (var s = 0; s < 2; s++) kindOf(s) == 0 ? 0 : 7 - mine(s).length];
  @override
  int get turnSeconds => 45;
}

// ---------------------------------------------------------------- carrom

/// Flick the striker from your line: whites are 20 points, blacks 10, the queen
/// 50. First to 160 or the best when the board is empty. "x:vx:vy" with x from
/// 0 to 1000 on your line.
class Carrom extends ShotGame {
  Carrom(super.seats, super.seed) : score = List.filled(seats, 0) {
    discs = [Disc(50, 50, 2.1, 3)];
    for (var i = 0; i < 6; i++) {
      final (x, y) = _hex(i, 4.3);
      discs.add(Disc(50 + x, 50 + y, 2.1, i.isEven ? 1 : 2));
    }
    for (var i = 0; i < 12; i++) {
      final (x1, y1) = _hex(i ~/ 2, 8.6);
      final (x2, y2) = _hex((i ~/ 2 + 1) % 6, 8.6);
      discs.add(i.isEven ? Disc(50 + x1, 50 + y1, 2.1, 1 + (i ~/ 2) % 2) : Disc(50 + (x1 + x2) / 2, 50 + (y1 + y2) / 2, 2.1, 2 - (i ~/ 2) % 2));
    }
    discs.add(striker = Disc(50, 84, 2.9, 0, mass: 1.7)..on = false);
  }
  static (double, double) _hex(int i, double d) => const [(1.0, 0.0), (0.5, 0.8660254), (-0.5, 0.8660254), (-1.0, 0.0), (-0.5, -0.8660254), (0.5, -0.8660254)][i] * d;
  late final Disc striker;
  final List<int> score;
  static const _holes = [(3.2, 3.2), (96.8, 3.2), (3.2, 96.8), (96.8, 96.8)];
  @override
  final DiscWorld world = DiscWorld(w: 100, h: 100, slow: 0.0075, bounce: 0.7, holes: _holes, hole: 3.6);
  @override
  double get most => 2.6;

  /// Where a place on a seat's line is on the board.
  (double, double) line(int seat, double k) {
    final a = 20 + k * 60;
    return switch (seats == 2 ? seat * 2 : seat) { 0 => (a, 84), 1 => (84, 100 - a), 2 => (100 - a, 16), _ => (16, a) };
  }

  bool fits(int seat, double k) {
    final (x, y) = line(seat, k);
    return discs.every((d) => d == striker || !d.on || (d.x - x) * (d.x - x) + (d.y - y) * (d.y - y) > 25.1);
  }

  @override
  List<String> moves(int seat) => ['500:100:${seat == 0 ? -1500 : 1500}'];
  @override
  bool play(int seat, String m) {
    final s = ShotGame.read(m);
    if (ended || seat != turn || s == null || s.$1 < 0 || s.$1 > 1000 || tooHard(s.$2, s.$3)) return false;
    var k = s.$1 / 1000;
    for (var i = 1; i < 60 && !fits(seat, k); i++) {
      k = (s.$1 / 1000 + (i.isEven ? 1 : -1) * i * 0.02).clamp(0.0, 1.0);
    }
    final (x, y) = line(seat, k);
    striker
      ..on = true
      ..x = x
      ..y = y
      ..vx = s.$2
      ..vy = s.$3;
    final fell = <Disc>[];
    film = world.run(discs, onHole: (d, _) => fell.add(d));
    filmId++;
    final lost = fell.contains(striker);
    striker.on = false;
    final got = fell.where((d) => d != striker).fold(0, (a, d) => a + const [0, 20, 10, 50][d.kind]);
    if (lost) {
      score[seat] = math.max(0, score[seat] - 10);
      note = 'The striker fell: -10';
      // What fell with it comes back to the middle.
      for (final (i, d) in fell.where((d) => d != striker).indexed) {
        d
          ..on = true
          ..x = 50 + i * 4.4
          ..y = 50;
        for (var k = 0; k < 40 && discs.any((o) => o != d && o.on && (o.x - d.x) * (o.x - d.x) + (o.y - d.y) * (o.y - d.y) < 17.7); k++) {
          d
            ..x = 30 + k % 10 * 4.4
            ..y = 42 + k ~/ 10 * 4.4;
        }
      }
    } else {
      score[seat] += got;
      note = got > 0 ? '+$got' : '';
    }
    count++;
    if (score[seat] >= 160 || discs.every((d) => d == striker || !d.on) || count > 160) {
      ended = true;
    } else if (got == 0 || lost) {
      turn = (turn + 1) % seats;
    }
    return true;
  }

  int count = 0;
  @override
  String bot(int seat, int level, math.Random r) {
    var best = '500:0:${seat == 0 ? -1800 : 1800}', top = -1e9;
    for (var i = 0; i < 11; i++) {
      final k = i / 10;
      if (!fits(seat, k)) continue;
      final (x, y) = line(seat, k);
      for (final b in discs) {
        if (!b.on || b == striker) continue;
        for (final (px, py) in _holes) {
          final dx = px - b.x, dy = py - b.y, d = math.sqrt(dx * dx + dy * dy), gx = b.x - dx / d * 5, gy = b.y - dy / d * 5, ax = gx - x, ay = gy - y, a = math.sqrt(ax * ax + ay * ay);
          if (a == 0) continue;
          final cut = (ax * dx + ay * dy) / (a * d);
          if (cut < 0.3) continue;
          var v = cut * 50 - d * 0.4 - a * 0.1 + const [0, 8, 2, 20][b.kind];
          if (!DiscWorld.clear(discs, x, y, gx, gy, 2.9, {striker, b})) v -= 60;
          if (!DiscWorld.clear(discs, b.x, b.y, px, py, 2.1, {striker, b})) v -= 50;
          if (v > top) {
            top = v;
            final p = math.min(2.5, 0.7 + (a + d / cut) * 0.0135);
            final (ox, oy) = ShotGame.off(ax / a * p, ay / a * p, const [0.09, 0.03, 0.01][level], r);
            best = ShotGame.shot((k * 1000).round(), ox, oy);
          }
        }
      }
    }
    return best;
  }

  @override
  List<int> get scores => [...score];
  @override
  int get turnSeconds => 35;
}

extension on (double, double) {
  (double, double) operator *(double k) => (this.$1 * k, this.$2 * k);
}

// ---------------------------------------------------------------- sliding discs

/// Everyone slides four discs, one after the other, at the rings on the far side.
/// Knocking others away counts as much as landing well. Four rounds.
class SlideDiscs extends ShotGame {
  SlideDiscs(super.seats, super.seed) : score = List.filled(seats, 0) {
    discs = [];
  }
  static const rounds = 4, each = 3, rad = 3.1;
  static const center = (160.0, 40.0), rings = [(5.0, 10), (12.0, 5), (20.0, 3), (28.0, 1)];
  final List<int> score;
  int thrown = 0, round = 0;
  @override
  final DiscWorld world = DiscWorld(w: 200, h: 80, slow: 0.0085, open: true);
  @override
  double get most => 2.5;
  static int worth(Disc d) {
    final dx = d.x - center.$1, dy = d.y - center.$2, m = math.sqrt(dx * dx + dy * dy);
    for (final (r, n) in rings) {
      if (m < r + d.r * 0.4) return n;
    }
    return 0;
  }

  int now(int s) => discs.where((d) => d.on && d.owner == s).fold(0, (a, d) => a + worth(d));
  @override
  List<String> moves(int seat) => ['400:1700:0'];

  /// The first number is where it starts, 0 to 1000 across the board.
  @override
  bool play(int seat, String m) {
    final s = ShotGame.read(m);
    if (ended || seat != turn || s == null || s.$1 < 0 || s.$1 > 1000 || s.$2 <= 0 || tooHard(s.$2, s.$3)) return false;
    discs.add(Disc(10, 10 + s.$1 * 0.06, rad, seat, owner: seat)
      ..vx = s.$2
      ..vy = s.$3);
    film = world.run(discs);
    filmId++;
    // Too short doesn't count and doesn't stand in the way.
    for (final d in discs) {
      if (d.x < 90) d.on = false;
    }
    thrown++;
    note = worth(discs.last) > 0 && discs.last.on ? '+${worth(discs.last)}' : '';
    if (thrown == seats * each) {
      for (var i = 0; i < seats; i++) {
        score[i] += now(i);
      }
      round++;
      before = [...discs];
      discs = [];
      thrown = 0;
      note = 'Round $round is over';
      if (round == rounds) ended = true;
    }
    turn = (round + thrown) % seats;
    return true;
  }

  List<Disc> before = [];
  @override
  String bot(int seat, int level, math.Random r) {
    final foe = discs.where((d) => d.on && d.owner != seat && worth(d) >= 3).firstOrNull;
    final y0 = 400 + r.nextInt(200), hit = foe != null && r.nextInt(3) > 0, tx = hit ? foe.x : center.$1, ty = hit ? foe.y : center.$2, dx = tx - 10, dy = ty - (10 + y0 * 0.06), d = math.sqrt(dx * dx + dy * dy);
    // Found by trying: how hard it has to be to stop there.
    var lo = 0.5, hi = most * 0.99;
    for (var i = 0; i < 9; i++) {
      final v = (lo + hi) / 2, t = Disc(0, 40, rad, 0)..vx = v;
      DiscWorld(w: 9999, h: 80, slow: world.slow).run([t], every: 9999);
      t.x < d + (hit ? 14 : 0) ? lo = v : hi = v;
    }
    final k = const [0.16, 0.06, 0.02][level], p = lo * (1 + (r.nextDouble() - 0.5) * k);
    final (x, y) = ShotGame.off(dx / d * p, dy / d * p, k * 0.5, r);
    return ShotGame.shot(y0, x, y);
  }

  @override
  List<int> get scores => [...score];
  @override
  int get turnSeconds => 25;
}

// ---------------------------------------------------------------- table soccer

/// Five caps each and a ball: flick one cap a turn. First to three goals.
/// Discs: 0 the ball, 1 to 5 the first team, 6 to 10 the second.
class TableSoccer extends ShotGame {
  TableSoccer(int seed) : super(2, seed) {
    _line();
  }
  static const goal = 3, cap = 4.6;
  final List<int> score = [0, 0];
  @override
  final DiscWorld world = DiscWorld(w: 180, h: 100, slow: 0.0095, bounce: 0.75, top: 33, bottom: 67);
  @override
  double get most => 3.0;
  int count = 0;
  void _line() {
    discs = [Disc(90, 50, 2.9, 0, mass: 0.45)];
    for (var s = 0; s < 2; s++) {
      for (final (x, y) in const [(12.0, 50.0), (38.0, 24.0), (38.0, 76.0), (66.0, 38.0), (66.0, 62.0)]) {
        discs.add(Disc(s == 0 ? x : 180 - x, y, cap, 1, owner: s));
      }
    }
  }

  @override
  List<String> moves(int seat) => ['${seat * 5 + 1}:${seat == 0 ? 1500 : -1500}:100'];
  @override
  bool play(int seat, String m) {
    final s = ShotGame.read(m);
    if (ended || seat != turn || s == null || s.$1 < 1 || s.$1 > 10 || discs[s.$1].owner != seat || tooHard(s.$2, s.$3)) return false;
    discs[s.$1]
      ..vx = s.$2
      ..vy = s.$3;
    var side = -1;
    film = world.run(discs, onHole: (d, g) {
      if (d.kind == 0) side = g;
    });
    filmId++;
    count++;
    turn = 1 - seat;
    note = '';
    if (side >= 0) {
      final by = 1 - side;
      score[by]++;
      note = 'Goal!';
      turn = side;
      if (score[by] == goal) {
        ended = true;
      } else {
        _line();
      }
      return true;
    }
    // Caps in a goal come out again.
    for (final d in discs) {
      d.on = true;
      d.x = d.x.clamp(d.r, 180 - d.r);
      d.y = d.y.clamp(d.r, 100 - d.r);
    }
    if (count > 120) ended = true;
    return true;
  }

  @override
  String bot(int seat, int level, math.Random r) {
    final ball = discs[0], gx = seat == 0 ? 184.0 : -4.0;
    var best = moves(seat).first, top = -1e9;
    for (var i = seat * 5 + 1; i < seat * 5 + 6; i++) {
      final c = discs[i];
      for (var t = 0; t < const [2, 6, 14][level]; t++) {
        final gy = 38 + r.nextDouble() * 24, dx = gx - ball.x, dy = gy - ball.y, d = math.sqrt(dx * dx + dy * dy), hx = ball.x - dx / d * (cap + 2.7), hy = ball.y - dy / d * (cap + 2.7);
        final ax = hx - c.x, ay = hy - c.y, a = math.sqrt(ax * ax + ay * ay);
        if (a < 0.5) continue;
        final p = 1.6 + r.nextDouble() * 1.35;
        final (x, y) = ShotGame.off(ax / a * p, ay / a * p, const [0.12, 0.04, 0.015][level], r);
        // Try it out on a copy of the table.
        final l = [for (final d in discs) d.copy()];
        l[i]
          ..vx = x
          ..vy = y;
        var g = -1;
        world.run(l, every: 9999, most: 700, onHole: (d, s) {
          if (d.kind == 0) g = s;
        });
        final ahead = seat == 0 ? l[0].x : 180 - l[0].x, v = g >= 0 ? (g == 1 - seat ? 500.0 : -500.0) : ahead - (c == discs[seat * 5 + 1] ? 15.0 : 0.0);
        if (v > top) {
          top = v;
          best = ShotGame.shot(i, x, y);
        }
      }
    }
    return best;
  }

  @override
  List<int> get scores => [...score];
  @override
  int get turnSeconds => 25;
}

// ---------------------------------------------------------------- mini golf

class GolfHole {
  const GolfHole(this.par, this.start, this.cup, this.rails, {this.sand = const [], this.water = const []});
  final int par;
  final (double, double) start, cup;
  final List<Rail> rails;

  /// Places: left, top, right, bottom.
  final List<(double, double, double, double)> sand, water;
}

const kGolfHoles = <GolfHole>[
  GolfHole(2, (15, 50), (145, 50), []),
  GolfHole(2, (15, 25), (145, 75), [Rail(80, 0, 80, 62)]),
  GolfHole(3, (15, 80), (145, 80), [Rail(55, 100, 55, 35), Rail(105, 100, 105, 35)]),
  GolfHole(3, (15, 50), (145, 50), [Rail(70, 30, 70, 70), Rail(100, 0, 100, 36), Rail(100, 64, 100, 100)], sand: [(108, 36, 130, 64)]),
  GolfHole(3, (15, 15), (15, 85), [Rail(0, 50, 118, 50)], sand: [(128, 38, 160, 62)]),
  GolfHole(3, (15, 50), (145, 50), [Rail(60, 20, 90, 50), Rail(90, 50, 60, 80)], water: [(104, 0, 122, 30), (104, 70, 122, 100)]),
  GolfHole(4, (12, 12), (80, 50), [Rail(30, 28, 130, 28), Rail(130, 28, 130, 74), Rail(130, 74, 44, 74), Rail(44, 74, 44, 50)]),
  GolfHole(3, (15, 85), (145, 15), [Rail(50, 100, 90, 60), Rail(70, 0, 110, 40)], water: [(66, 78, 100, 100)], sand: [(60, 0, 68, 22)]),
  GolfHole(4, (12, 50), (148, 50), [Rail(40, 0, 40, 42), Rail(40, 58, 40, 100), Rail(75, 22, 75, 78), Rail(110, 0, 110, 42), Rail(110, 58, 110, 100)], sand: [(82, 40, 102, 60)]),
];
const kGolfBall = 2.0, kGolfCup = 3.1, kGolfMost = 2.9;

/// Rolls a ball on a hole. Answers the film, whether it is in, and whether it
/// ended in the water.
(Film, bool, bool) golfRoll(GolfHole h, Disc ball, double vx, double vy) {
  bool inside((double, double, double, double) p, double x, double y) => x > p.$1 && x < p.$3 && y > p.$2 && y < p.$4;
  final w = DiscWorld(w: 160, h: 100, slow: 0.0068, bounce: 0.8, rails: h.rails, rough: (x, y) => h.sand.any((p) => inside(p, x, y)) ? 5 : 1);
  ball
    ..vx = vx
    ..vy = vy;
  final film = <List<(double, double, bool)>>[];
  for (var t = 0; t < 2400; t++) {
    if (t % 4 == 0) film.add([(ball.x, ball.y, true)]);
    w.run([ball], every: 9999, most: 1, keep: true);
    final dx = ball.x - h.cup.$1, dy = ball.y - h.cup.$2, v = math.sqrt(ball.vx * ball.vx + ball.vy * ball.vy), d = math.sqrt(dx * dx + dy * dy);
    if (d < kGolfCup && v < 1.5) {
      film.add([(h.cup.$1, h.cup.$2, false)]);
      return (film, true, false);
    }
    // Close and slow: it leans in.
    if (d < kGolfCup * 1.5 && v < 0.5 && d > 0) {
      ball.vx -= dx / d * 0.02;
      ball.vy -= dy / d * 0.02;
    }
    if (h.water.any((p) => inside(p, ball.x, ball.y))) {
      film.add([(ball.x, ball.y, false)]);
      return (film, false, true);
    }
    if (ball.vx == 0 && ball.vy == 0) break;
  }
  film.add([(ball.x, ball.y, true)]);
  return (film, false, false);
}
