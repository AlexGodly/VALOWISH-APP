// VALOWISH 46.0: backgammon, ludo, dominoes, a world to conquer, corner blocks,
// a shared minefield, dice party, bingo and the property game.
import 'dart:math' as math;

import 'table_game.dart';

// ---------------------------------------------------------------- backgammon

/// Points 0 to 23. The first player (positive) goes down to 0 and off, the
/// second (negative) up. Moves: "from/die", from "bar" or a point; "roll" is
/// done for you.
class Backgammon extends TableGame {
  Backgammon(int seed) : super(2, seed) {
    for (final (p, n) in const [(23, 2), (12, 5), (7, 3), (5, 5)]) {
      at[p] += n;
      at[23 - p] -= n;
    }
    _roll();
  }
  final List<int> at = List.filled(24, 0), bar = [0, 0], off = [0, 0];
  List<int> dice = [], rolled = [];
  int turn = 0;
  (int, int) last = (-1, -1);
  @override
  bool get over => off.contains(15);
  @override
  List<int> get turns => over ? const [] : [turn];

  void _roll() {
    final a = 1 + r.nextInt(6), b = 1 + r.nextInt(6);
    rolled = [a, b];
    dice = a == b ? [a, a, a, a] : [a, b];
  }

  int _mine(int p, int s) => s == 0 ? math.max(0, at[p]) : math.max(0, -at[p]);
  bool home(int s) => bar[s] == 0 && [for (var p = s == 0 ? 6 : 0; p < (s == 0 ? 24 : 18); p++) _mine(p, s)].every((x) => x == 0);

  /// Where a checker lands: -1 off the board, null when it can't go.
  int? _to(int s, int from, int d) {
    final to = s == 0 ? (from < 0 ? 24 : from) - d : (from < 0 ? -1 : from) + d;
    if (to >= 0 && to < 24) return _mine(to, 1 - s) > 1 ? null : to;
    if (from < 0 || !home(s)) return null;
    if (to == -1 && s == 0 || to == 24 && s == 1) return -1;
    // A bigger number takes off the furthest one.
    final behind = s == 0 ? [for (var p = from + 1; p < 6; p++) p] : [for (var p = 18; p < from; p++) p];
    return behind.every((p) => _mine(p, s) == 0) ? -1 : null;
  }

  List<String> _can(int s) {
    final out = <String>[];
    for (final d in dice.toSet()) {
      if (bar[s] > 0) {
        if (_to(s, -1, d) != null) out.add('bar/$d');
      } else {
        for (var p = 0; p < 24; p++) {
          if (_mine(p, s) > 0 && _to(s, p, d) != null) out.add('$p/$d');
        }
      }
    }
    return out;
  }

  @override
  List<String> moves(int seat) {
    final l = _can(seat);
    return l.isEmpty ? ['pass'] : l;
  }

  @override
  bool play(int seat, String m) {
    if (over || seat != turn || !moves(seat).contains(m)) return false;
    note = '';
    if (m == 'pass') {
      note = 'No move with ${dice.join(' and ')}';
      dice = [];
    } else {
      final x = m.split('/'), from = x[0] == 'bar' ? -1 : int.parse(x[0]), d = int.parse(x[1]), to = _to(seat, from, d)!, me = seat == 0 ? 1 : -1;
      from < 0 ? bar[seat]-- : at[from] -= me;
      if (to < 0) {
        off[seat]++;
      } else {
        if (_mine(to, 1 - seat) == 1) {
          at[to] = 0;
          bar[1 - seat]++;
          note = 'Hit!';
        }
        at[to] += me;
      }
      last = (from, to);
      dice.remove(d);
    }
    if (dice.isEmpty && !over) {
      turn = 1 - seat;
      _roll();
    }
    return true;
  }

  int pips(int s) => [for (var p = 0; p < 24; p++) _mine(p, s) * (s == 0 ? p + 1 : 24 - p)].fold(bar[s] * 25, (a, b) => a + b);

  @override
  String bot(int seat, int level, math.Random r) {
    final l = moves(seat);
    if (l.length == 1 || (level == 0 && r.nextBool())) return l[r.nextInt(l.length)];
    double rate(String m) {
      final x = m.split('/'), from = x[0] == 'bar' ? -1 : int.parse(x[0]), to = _to(seat, from, int.parse(x[1]))!;
      if (to < 0) return 50;
      var v = 0.0;
      final there = _mine(to, seat), foe = _mine(to, 1 - seat);
      if (foe == 1) v += 30;
      if (there == 1) v += 18;
      if (there == 0) v -= 12;
      if (from >= 0 && _mine(from, seat) == 2) v -= 9;
      if (from >= 0 && _mine(from, seat) == 1) v += 10;
      // Points near home are worth having.
      final near = seat == 0 ? 23 - to : to;
      if (there >= 1 && near >= 15) v += 5;
      return v + near * 0.1 + r.nextDouble() * (level == 2 ? 1 : 8);
    }

    return l.reduce((a, b) => rate(a) >= rate(b) ? a : b);
  }

  @override
  List<int> get scores => over ? [for (var s = 0; s < 2; s++) off[s] == 15 ? 15 : 0] : [...off];
}

// ---------------------------------------------------------------- ludo

/// Pieces at -1 wait at home; 0 to 50 is the way round from each player's own
/// start; 51 to 55 the last stretch, 56 the end.
class Ludo extends TableGame {
  Ludo(super.seats, super.seed) : at = List.generate(seats, (_) => [-1, -1, -1, -1]) {
    _roll();
  }
  final List<List<int>> at;
  int turn = 0, die = 1, sixes = 0;
  static const end = 56, safe = {0, 8, 13, 21, 26, 34, 39, 47};

  /// Which of the four corners a seat plays from: two players sit across.
  int corner(int s) => seats == 2 ? s * 2 : s;
  int ring(int s, int p) => (p + corner(s) * 13) % 52;
  void _roll() => die = 1 + r.nextInt(6);
  @override
  bool get over => at.any((l) => l.every((p) => p == end));
  @override
  List<int> get turns => over ? const [] : [turn];
  @override
  List<String> moves(int seat) {
    final out = [for (var i = 0; i < 4; i++) if (at[seat][i] < 0 ? die == 6 : at[seat][i] + die <= end) '$i'];
    return out.isEmpty ? ['pass'] : out;
  }

  /// Who would be sent home by going to [p].
  List<(int, int)> _hit(int seat, int p) => p > 50 || safe.contains(ring(seat, p))
      ? const []
      : [for (var s = 0; s < seats; s++) if (s != seat) for (var i = 0; i < 4; i++) if (at[s][i] >= 0 && at[s][i] <= 50 && ring(s, at[s][i]) == ring(seat, p)) (s, i)];

  @override
  bool play(int seat, String m) {
    if (over || seat != turn || !moves(seat).contains(m)) return false;
    var again = false;
    note = '';
    if (m != 'pass') {
      final i = int.parse(m), to = at[seat][i] < 0 ? 0 : at[seat][i] + die, hit = _hit(seat, to);
      at[seat][i] = to;
      for (final (s, k) in hit) {
        at[s][k] = -1;
      }
      if (hit.isNotEmpty) note = 'Sent home!';
      again = hit.isNotEmpty || to == end;
    }
    sixes = die == 6 ? sixes + 1 : 0;
    if ((die == 6 && sixes < 3) || again) {
      note = note.isEmpty ? 'One more roll' : note;
    } else {
      turn = (turn + 1) % seats;
      sixes = 0;
    }
    if (!over) _roll();
    return true;
  }

  @override
  String bot(int seat, int level, math.Random r) {
    final l = moves(seat);
    if (l.length == 1 || (level == 0 && r.nextBool())) return l[r.nextInt(l.length)];
    double rate(String m) {
      final p = at[seat][int.parse(m)], to = p < 0 ? 0 : p + die;
      int risk(int p) => p < 0 || p > 50 || safe.contains(ring(seat, p)) ? 0 : [for (var s = 0; s < seats; s++) if (s != seat) for (final q in at[s]) if (q >= 0 && q <= 50 && (ring(seat, p) - ring(s, q)) % 52 > 0 && (ring(seat, p) - ring(s, q)) % 52 < 7) 1].length;
      return _hit(seat, to).length * 60 + (to == end ? 45 : 0) + (p < 0 ? 30 : 0) + (risk(p) - risk(to)) * 22 + (to > 50 && p <= 50 ? 18 : 0) + to * 0.3 + r.nextDouble() * (level == 2 ? 1 : 15);
    }

    return l.reduce((a, b) => rate(a) >= rate(b) ? a : b);
  }

  @override
  List<int> get scores => [for (final l in at) l.fold(0, (a, p) => a + p + 1) + (l.every((p) => p == end) ? 1000 : 0)];
  @override
  int get turnSeconds => 20;
}

// ---------------------------------------------------------------- dominoes

/// Draw dominoes with a double-six set, to 100 points. "L3" puts tile 3 of your
/// hand on the left.
class Dominoes extends TableGame {
  Dominoes(super.seats, super.seed, {this.goal = 100}) : total = List.filled(seats, 0) {
    _deal();
  }
  final int goal;
  final List<int> total;
  late List<List<(int, int)>> hands;
  late List<(int, int)> pile;

  /// The line, each tile the way it lies.
  List<(int, int)> line = [];
  int turn = 0, passed = 0, round = 0;
  void _deal() {
    final all = [for (var a = 0; a < 7; a++) for (var b = a; b < 7; b++) (a, b)]..shuffle(r), n = seats == 2 ? 7 : seats <= 4 ? 5 : 4;
    hands = [for (var s = 0; s < seats; s++) all.sublist(s * n, s * n + n)];
    pile = all.sublist(seats * n);
    line = [];
    passed = 0;
    round++;
    // The highest double starts, or the highest tile.
    int w((int, int) t) => (t.$1 == t.$2 ? 100 : 0) + t.$1 + t.$2;
    var best = -1;
    for (var s = 0; s < seats; s++) {
      for (final t in hands[s]) {
        if (w(t) > best) {
          best = w(t);
          turn = s;
        }
      }
    }
  }

  @override
  bool get over => total.any((t) => t >= goal);
  @override
  List<int> get turns => over ? const [] : [turn];
  @override
  List<String> moves(int seat) {
    final out = <String>[];
    for (final (i, t) in hands[seat].indexed) {
      if (line.isEmpty) {
        out.add('L$i');
        continue;
      }
      if (t.$1 == line.first.$1 || t.$2 == line.first.$1) out.add('L$i');
      if (t.$1 == line.last.$2 || t.$2 == line.last.$2) out.add('R$i');
    }
    return out.isNotEmpty ? out : [pile.isNotEmpty ? 'draw' : 'pass'];
  }

  int pips(int s) => hands[s].fold(0, (a, t) => a + t.$1 + t.$2);
  @override
  bool play(int seat, String m) {
    if (over || seat != turn || !moves(seat).contains(m)) return false;
    note = '';
    if (m == 'draw') {
      hands[seat].add(pile.removeLast());
      return true;
    }
    if (m == 'pass') {
      passed++;
    } else {
      passed = 0;
      final t = hands[seat].removeAt(int.parse(m.substring(1)));
      if (line.isEmpty) {
        line = [t];
      } else if (m[0] == 'L') {
        line.insert(0, t.$2 == line.first.$1 ? t : (t.$2, t.$1));
      } else {
        line.add(t.$1 == line.last.$2 ? t : (t.$2, t.$1));
      }
    }
    if (hands[seat].isEmpty || passed >= seats) {
      // Out, or blocked: the lowest hand gets what the others hold.
      final low = [for (var s = 0; s < seats; s++) pips(s)], w = hands[seat].isEmpty ? seat : low.indexOf(low.reduce(math.min)), got = low.fold(0, (a, b) => a + b) - low[w];
      total[w] += math.max(1, got);
      note = '${passed >= seats ? 'Blocked. ' : ''}+$got points';
      lastWin = w;
      if (!over) _deal();
      return true;
    }
    turn = (turn + 1) % seats;
    return true;
  }

  int lastWin = -1;
  @override
  String bot(int seat, int level, math.Random r) {
    final l = moves(seat);
    if (l.length == 1 || level == 0) return l[r.nextInt(l.length)];
    double rate(String m) {
      final t = hands[seat][int.parse(m.substring(1))], keep = hands[seat].where((x) => x != t);
      final open = line.isEmpty ? t.$1 : m[0] == 'L' ? (t.$2 == line.first.$1 ? t.$1 : t.$2) : (t.$1 == line.last.$2 ? t.$2 : t.$1);
      return t.$1 + t.$2 + (t.$1 == t.$2 ? 4.0 : 0) + keep.where((x) => x.$1 == open || x.$2 == open).length * (level == 2 ? 3.0 : 1) + r.nextDouble();
    }

    return l.reduce((a, b) => rate(a) >= rate(b) ? a : b);
  }

  @override
  List<int> get scores => [...total];
  @override
  int get turnSeconds => 30;
}

// ---------------------------------------------------------------- conquest

/// A hex map. On your turn attack a neighbour with your dice ("a-b"), then
/// "end": new dice come for your biggest connected land.
class Conquest extends TableGame {
  Conquest(super.seats, super.seed) : own = List.filled(w * h, -1), dice = List.filled(w * h, 0) {
    final land = List.generate(w * h, (i) => i)..shuffle(r);
    // Holes, so there are borders to hold, but never an island.
    var left = {...land};
    for (final i in land) {
      if (left.length <= 30) break;
      final t = {...left}..remove(i);
      if (_part(t.first, t.contains).length == t.length) left = t;
    }
    final l = [...land.where(left.contains)];
    for (final (k, i) in l.indexed) {
      own[i] = k % seats;
      dice[i] = 1;
    }
    for (var s = 0; s < seats; s++) {
      final mine = [for (final i in l) if (own[i] == s) i];
      for (var k = 0; k < mine.length * 3 ~/ 2; k++) {
        final c = mine[r.nextInt(mine.length)];
        if (dice[c] < 8) dice[c]++;
      }
    }
  }
  static const w = 7, h = 6;
  final List<int> own, dice;
  int turn = 0, round = 1;

  /// The last fight: from, to, and both rolls.
  (int, int, List<int>, List<int>)? fight;

  Iterable<int> near(int i) sync* {
    final x = i % w, y = i ~/ w, o = y.isOdd ? 0 : -1;
    for (final (dx, dy) in [(-1, 0), (1, 0), (o, -1), (o + 1, -1), (o, 1), (o + 1, 1)]) {
      final a = x + dx, b = y + dy;
      if (a >= 0 && b >= 0 && a < w && b < h) yield b * w + a;
    }
  }

  Set<int> _part(int i, bool Function(int) ok) {
    final g = {i}, q = [i];
    while (q.isNotEmpty) {
      for (final n in near(q.removeLast())) {
        if (ok(n) && g.add(n)) q.add(n);
      }
    }
    return g;
  }

  int lands(int s) => own.where((o) => o == s).length;
  int biggest(int s) {
    var best = 0;
    final seen = <int>{};
    for (var i = 0; i < own.length; i++) {
      if (own[i] != s || seen.contains(i)) continue;
      final g = _part(i, (x) => own[x] == s);
      seen.addAll(g);
      best = math.max(best, g.length);
    }
    return best;
  }

  List<int> get alive => [for (var s = 0; s < seats; s++) if (lands(s) > 0) s];
  @override
  bool get over => alive.length < 2 || round > 25;
  @override
  List<int> get turns => over ? const [] : [turn];
  @override
  List<String> moves(int seat) => ['end', for (var i = 0; i < own.length; i++) if (own[i] == seat && dice[i] > 1) for (final n in near(i)) if (own[n] >= 0 && own[n] != seat) '$i-$n'];
  @override
  bool play(int seat, String m) {
    if (over || seat != turn || !moves(seat).contains(m)) return false;
    if (m == 'end') {
      final mine = [for (var i = 0; i < own.length; i++) if (own[i] == seat) i], n = biggest(seat);
      for (var k = 0; k < n; k++) {
        final l = mine.where((i) => dice[i] < 8).toList();
        if (l.isEmpty) break;
        dice[l[r.nextInt(l.length)]]++;
      }
      note = '+$n dice';
      fight = null;
      do {
        turn = (turn + 1) % seats;
        if (turn == 0) round++;
      } while (lands(turn) == 0);
      return true;
    }
    final x = m.split('-'), a = int.parse(x[0]), b = int.parse(x[1]);
    final ra = [for (var k = 0; k < dice[a]; k++) 1 + r.nextInt(6)], rb = [for (var k = 0; k < dice[b]; k++) 1 + r.nextInt(6)];
    final sa = ra.fold(0, (p, q) => p + q), sb = rb.fold(0, (p, q) => p + q);
    fight = (a, b, ra, rb);
    note = '$sa against $sb';
    if (sa > sb) {
      own[b] = seat;
      dice[b] = dice[a] - 1;
    }
    dice[a] = 1;
    return true;
  }

  @override
  String bot(int seat, int level, math.Random r) {
    var best = 'end', top = level == 0 ? 0.0 : 0.6;
    for (final m in moves(seat).skip(1)) {
      final x = m.split('-'), a = int.parse(x[0]), b = int.parse(x[1]), d = dice[a] - dice[b];
      if (d < (level == 2 ? 0 : 1) && dice[a] < 8) continue;
      // Being left with one die next to a strong neighbour is a risk.
      final open = near(a).where((n) => own[n] >= 0 && own[n] != seat && n != b).fold(0, (s, n) => s + dice[n]);
      final v = d + dice[a] * 0.2 + near(b).where((n) => own[n] == seat).length * 0.8 - (level == 2 ? open * 0.08 : 0) + r.nextDouble() * (level == 0 ? 3 : 0.5);
      if (v > top) {
        top = v;
        best = m;
      }
    }
    return best;
  }

  @override
  List<int> get scores => [for (var s = 0; s < seats; s++) lands(s)];
  @override
  int get turnSeconds => 75;
}

// ---------------------------------------------------------------- corner blocks

/// 21 pieces each on one board: every new piece touches one of your own at a
/// corner and never along a side. "piece:turn:square".
class CornerBlocks extends TableGame {
  CornerBlocks(super.seats, super.seed)
      : n = seats == 2 ? 14 : 20,
        left = List.generate(seats, (_) => {for (var i = 0; i < shapes.length; i++) i}),
        out = List.filled(seats, false) {
    at = List.filled(n * n, -1);
  }
  static const _raw = ['x', 'xx', 'xxx', 'xx/x', 'xxxx', 'xxx/x', 'xxx/.x', 'xx/xx', 'xx/.xx', 'xxxxx', 'xxxx/x', 'xxxx/.x', 'xxx/xx', 'xxx/x.x', 'xxx/x/x', 'xxx/.x/.x', 'xx/.xxx', '.xx/xx/.x', 'x/xxx/..x', 'xx/.xx/..x', '.x/xxx/.x'];

  /// Every piece in each of its turned and mirrored forms.
  static final List<List<List<(int, int)>>> shapes = [
    for (final s in _raw)
      () {
        final l = [for (final (y, row) in s.split('/').indexed) for (var x = 0; x < row.length; x++) if (row[x] == 'x') (x, y)], out = <String, List<(int, int)>>{};
        for (var k = 0; k < 8; k++) {
          var t = [for (final (x, y) in l) k < 4 ? (x, y) : (-x, y)];
          for (var i = 0; i < k % 4; i++) {
            t = [for (final (x, y) in t) (-y, x)];
          }
          final mx = t.map((p) => p.$1).reduce(math.min), my = t.map((p) => p.$2).reduce(math.min);
          t = [for (final (x, y) in t) (x - mx, y - my)]..sort((a, b) => a.$2 != b.$2 ? a.$2.compareTo(b.$2) : a.$1.compareTo(b.$1));
          out.putIfAbsent('$t', () => t);
        }
        return out.values.toList();
      }(),
  ];
  final int n;
  late final List<int> at;
  final List<Set<int>> left;
  final List<bool> out;
  int turn = 0;
  List<int> last = const [];

  int start(int s) => seats == 2 ? (s == 0 ? 4 * n + 4 : 9 * n + 9) : const [0, 19, 399, 380][s];
  bool fits(int s, int p, int k, int c) {
    final cells = shapes[p][k], x0 = c % n, y0 = c ~/ n;
    var corner = false;
    final first = left[s].length == shapes.length;
    for (final (dx, dy) in cells) {
      final x = x0 + dx, y = y0 + dy;
      if (x >= n || y >= n || at[y * n + x] >= 0) return false;
      if (first && y * n + x == start(s)) corner = true;
      for (final (a, b) in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
        if (x + a >= 0 && y + b >= 0 && x + a < n && y + b < n && at[(y + b) * n + x + a] == s) return false;
      }
      if (!corner) {
        for (final (a, b) in const [(1, 1), (-1, 1), (1, -1), (-1, -1)]) {
          if (x + a >= 0 && y + b >= 0 && x + a < n && y + b < n && at[(y + b) * n + x + a] == s) corner = true;
        }
      }
    }
    return corner;
  }

  /// Squares a new piece has to touch.
  Set<int> corners(int s) => left[s].length == shapes.length
      ? {start(s)}
      : {
          for (var i = 0; i < n * n; i++)
            if (at[i] < 0 &&
                [(1, 1), (-1, 1), (1, -1), (-1, -1)].any((d) => i % n + d.$1 >= 0 && i % n + d.$1 < n && i ~/ n + d.$2 >= 0 && i ~/ n + d.$2 < n && at[i + d.$1 + d.$2 * n] == s) &&
                ![(1, 0), (-1, 0), (0, 1), (0, -1)].any((d) => i % n + d.$1 >= 0 && i % n + d.$1 < n && i ~/ n + d.$2 >= 0 && i ~/ n + d.$2 < n && at[i + d.$1 + d.$2 * n] == s))
              i,
        };

  Iterable<String> _find(int s, Iterable<int> pieces) sync* {
    final cs = corners(s);
    for (final p in pieces) {
      for (var k = 0; k < shapes[p].length; k++) {
        final seen = <int>{};
        for (final c in cs) {
          for (final (dx, dy) in shapes[p][k]) {
            final x = c % n - dx, y = c ~/ n - dy;
            if (x >= 0 && y >= 0 && seen.add(y * n + x) && fits(s, p, k, y * n + x)) yield '$p:$k:${y * n + x}';
          }
        }
      }
    }
  }

  @override
  bool get over => out.every((x) => x);
  @override
  List<int> get turns => over ? const [] : [turn];
  @override
  List<String> moves(int seat) {
    final l = _find(seat, left[seat]).take(400).toList();
    return l.isEmpty ? ['stop'] : l;
  }

  void _next() {
    do {
      turn = (turn + 1) % seats;
      if (!out[turn] && _find(turn, left[turn]).isEmpty) out[turn] = true;
    } while (out[turn] && !over);
  }

  @override
  bool play(int seat, String m) {
    if (over || seat != turn) return false;
    if (m == 'stop') {
      out[seat] = true;
    } else {
      final x = m.split(':').map(int.tryParse).toList();
      if (x.length != 3 || x.contains(null)) return false;
      final p = x[0]!, k = x[1]!, c = x[2]!;
      if (!left[seat].contains(p) || k < 0 || k >= shapes[p].length || c < 0 || c >= n * n || !fits(seat, p, k, c)) return false;
      last = [for (final (dx, dy) in shapes[p][k]) c + dy * n + dx];
      for (final i in last) {
        at[i] = seat;
      }
      left[seat].remove(p);
      if (left[seat].isEmpty) out[seat] = true;
    }
    if (!over) _next();
    return true;
  }

  @override
  String bot(int seat, int level, math.Random r) {
    final pieces = left[seat].toList()..sort((a, b) => shapes[b][0].length.compareTo(shapes[a][0].length));
    for (var i = 0; i < pieces.length; i += 5) {
      final l = _find(seat, pieces.skip(i).take(5)).toList();
      if (l.isEmpty) continue;
      if (level == 0) return l[r.nextInt(l.length)];
      var best = l.first, top = -1e9;
      for (final m in (l..shuffle(r)).take(level == 2 ? 90 : 30)) {
        final x = m.split(':').map(int.parse).toList(), cells = [for (final (dx, dy) in shapes[x[0]][x[1]]) x[2] + dy * n + dx];
        for (final c in cells) {
          at[c] = seat;
        }
        left[seat].remove(x[0]);
        final v = cells.length * 6.0 + corners(seat).length * 1.5 - [for (var s = 0; s < seats; s++) if (s != seat && left[s].length < shapes.length) corners(s).length].fold(0, (a, b) => a + b);
        for (final c in cells) {
          at[c] = -1;
        }
        left[seat].add(x[0]);
        if (v > top) {
          top = v;
          best = m;
        }
      }
      return best;
    }
    return 'stop';
  }

  @override
  List<int> get scores => [for (var s = 0; s < seats; s++) at.where((x) => x == s).length];
  @override
  int get turnSeconds => 60;
}

// ---------------------------------------------------------------- a shared minefield

/// Players take turns looking for mines: a mine is a point and another turn.
class Minefield extends TableGame {
  Minefield(super.seats, super.seed) : found = List.filled(w * h, -1), score = List.filled(seats, 0) {
    final l = List.generate(w * h, (i) => i)..shuffle(r);
    mines = l.take(count).toSet();
  }
  static const w = 12, h = 12, count = 31;
  late final Set<int> mines;
  final Set<int> open = {};
  final List<int> found, score;
  int turn = 0, last = -1;
  Iterable<int> near(int i) sync* {
    for (var dy = -1; dy < 2; dy++) {
      for (var dx = -1; dx < 2; dx++) {
        final x = i % w + dx, y = i ~/ w + dy;
        if ((dx != 0 || dy != 0) && x >= 0 && y >= 0 && x < w && y < h) yield y * w + x;
      }
    }
  }

  int number(int i) => near(i).where(mines.contains).length;
  bool closed(int i) => !open.contains(i) && found[i] < 0;
  int get left => count - score.fold(0, (a, b) => a + b);
  @override
  bool get over {
    final l = [...score]..sort();
    return left == 0 || l.last > (l.length > 1 ? l[l.length - 2] : 0) + left;
  }

  @override
  List<int> get turns => over ? const [] : [turn];
  @override
  List<String> moves(int seat) => [for (var i = 0; i < w * h; i++) if (closed(i)) '$i'];
  @override
  bool play(int seat, String m) {
    final i = int.tryParse(m) ?? -1;
    if (over || seat != turn || i < 0 || i >= w * h || !closed(i)) return false;
    last = i;
    if (mines.contains(i)) {
      found[i] = seat;
      score[seat]++;
      return true;
    }
    final q = [i];
    while (q.isNotEmpty) {
      final c = q.removeLast();
      if (!open.add(c) || number(c) > 0) continue;
      q.addAll(near(c).where(closed));
    }
    turn = (turn + 1) % seats;
    return true;
  }

  @override
  String bot(int seat, int level, math.Random r) {
    final l = [for (var i = 0; i < w * h; i++) if (closed(i)) i]..shuffle(r);
    if (level == 0 && r.nextInt(3) == 0) return '${l.first}';
    final sure = <int>{}, not = <int>{};
    for (var k = 0; k < 4; k++) {
      for (final o in open) {
        final c = near(o).where(closed).toList(), known = near(o).where((x) => found[x] >= 0).length + c.where(sure.contains).length, rest = c.where((x) => !sure.contains(x) && !not.contains(x)).toList();
        if (number(o) - known == rest.length) sure.addAll(rest);
        if (number(o) == known) not.addAll(rest);
      }
    }
    if (sure.isNotEmpty) return '${sure.first}';
    double odds(int i) {
      if (not.contains(i)) return 0;
      var p = left / math.max(1, l.length);
      for (final o in near(i).where(open.contains)) {
        final c = near(o).where((x) => closed(x) && !not.contains(x)).length;
        p = math.max(p, (number(o) - near(o).where((x) => found[x] >= 0).length) / math.max(1, c));
      }
      return p;
    }

    final best = l.reduce((a, b) => odds(a) >= odds(b) ? a : b);
    return '$best';
  }

  @override
  List<int> get scores => [...score];
  @override
  int get turnSeconds => 20;
}

// ---------------------------------------------------------------- dice party

/// Five dice, three rolls, thirteen lines on the card. "r01011" keeps the dice
/// with a 1, "s7" writes in line 7.
class DiceParty extends TableGame {
  DiceParty(super.seats, super.seed) : card = List.generate(seats, (_) => List.filled(13, -1)) {
    _first();
  }
  static const lines = ['Ones', 'Twos', 'Threes', 'Fours', 'Fives', 'Sixes', 'Three of a kind', 'Four of a kind', 'Full house', 'Small straight', 'Large straight', 'Five of a kind', 'Chance'];
  final List<List<int>> card;
  List<int> dice = [1, 1, 1, 1, 1];
  int turn = 0, rolls = 1;
  void _first() {
    dice = [for (var i = 0; i < 5; i++) 1 + r.nextInt(6)];
    rolls = 1;
  }

  static int worth(List<int> d, int line) {
    final n = [for (var v = 1; v < 7; v++) d.where((x) => x == v).length], sum = d.fold(0, (a, b) => a + b), top = n.reduce(math.max);
    bool run(int k) => [for (var s = 0; s + k <= 6; s++) n.sublist(s, s + k).every((x) => x > 0)].contains(true);
    return switch (line) {
      < 6 => n[line] * (line + 1),
      6 => top >= 3 ? sum : 0,
      7 => top >= 4 ? sum : 0,
      8 => (n.contains(3) && n.contains(2)) || top == 5 ? 25 : 0,
      9 => run(4) ? 30 : 0,
      10 => run(5) ? 40 : 0,
      11 => top == 5 ? 50 : 0,
      _ => sum,
    };
  }

  int upper(int s) => card[s].take(6).where((x) => x >= 0).fold(0, (a, b) => a + b);
  int total(int s) => card[s].where((x) => x >= 0).fold(0, (a, b) => a + b) + (upper(s) >= 63 ? 35 : 0);
  @override
  bool get over => card.every((c) => !c.contains(-1));
  @override
  List<int> get turns => over ? const [] : [turn];
  @override
  List<String> moves(int seat) => [
        for (var i = 0; i < 13; i++) if (card[seat][i] < 0) 's$i',
        if (rolls < 3) for (var k = 0; k < 31; k++) 'r${k.toRadixString(2).padLeft(5, '0')}',
      ];
  @override
  bool play(int seat, String m) {
    if (over || seat != turn || !moves(seat).contains(m)) return false;
    if (m[0] == 'r') {
      for (var i = 0; i < 5; i++) {
        if (m[i + 1] == '0') dice[i] = 1 + r.nextInt(6);
      }
      rolls++;
      note = '';
      return true;
    }
    final i = int.parse(m.substring(1));
    card[seat][i] = worth(dice, i);
    note = '${lines[i]}: ${card[seat][i]}';
    turn = (turn + 1) % seats;
    if (!over) _first();
    return true;
  }

  @override
  String bot(int seat, int level, math.Random r) {
    final free = [for (var i = 0; i < 13; i++) if (card[seat][i] < 0) i];
    const usual = [2.1, 5.3, 8.6, 12.2, 15.7, 19.2, 21.7, 13.1, 22.6, 29.5, 32.7, 15.0, 22.0];
    double best(List<int> d) => free.map((i) => worth(d, i) - usual[i] * 0.8).reduce(math.max);
    final now = best(dice);
    if (rolls < 3 && !(level == 0 && r.nextInt(3) == 0)) {
      var top = now, pick = '';
      for (var k = 0; k < 31; k++) {
        final keep = k.toRadixString(2).padLeft(5, '0');
        var v = 0.0;
        final n = level == 2 ? 40 : 12;
        for (var t = 0; t < n; t++) {
          v += best([for (var i = 0; i < 5; i++) keep[i] == '1' ? dice[i] : 1 + r.nextInt(6)]);
        }
        if (v / n > top) {
          top = v / n;
          pick = 'r$keep';
        }
      }
      if (pick.isNotEmpty) return pick;
    }
    return 's${free.reduce((a, b) => worth(dice, a) - usual[a] * 0.8 >= worth(dice, b) - usual[b] * 0.8 ? a : b)}';
  }

  @override
  List<int> get scores => [for (var s = 0; s < seats; s++) total(s)];
}

// ---------------------------------------------------------------- bingo

/// A ball each turn of the cage; everyone marks their own card. The first line
/// wins, and the game goes on for two lines and a full card. "next" is played
/// for the cage, "b" calls bingo.
class Bingo extends TableGame {
  Bingo(super.seats, super.seed) {
    balls = List.generate(75, (i) => i + 1)..shuffle(r);
    cards = [
      for (var s = 0; s < seats; s++)
        () {
          final cols = [for (var c = 0; c < 5; c++) (List.generate(15, (i) => c * 15 + i + 1)..shuffle(r)).take(5).toList()];
          return [for (var y = 0; y < 5; y++) for (var x = 0; x < 5; x++) x == 2 && y == 2 ? 0 : cols[x][y]];
        }(),
    ];
  }
  late final List<int> balls;
  late final List<List<int>> cards;
  int drawn = 1, stage = 0;
  final Set<int> _ready = {};
  late final List<int> score = List.filled(seats, 0);

  static const goals = ['One line', 'Two lines', 'The whole card'], prizes = [3, 5, 10];
  bool called(int n) => n == 0 || balls.indexOf(n) < drawn;
  int linesOf(int s) {
    final c = cards[s];
    return [
      for (var i = 0; i < 5; i++) ...[[for (var k = 0; k < 5; k++) i * 5 + k], [for (var k = 0; k < 5; k++) k * 5 + i]],
      [0, 6, 12, 18, 24],
      [4, 8, 12, 16, 20],
    ].where((l) => l.every((i) => called(c[i]))).length;
  }

  bool has(int s) => stage == 0 ? linesOf(s) >= 1 : stage == 1 ? linesOf(s) >= 2 : cards[s].every(called);
  @override
  bool get over => stage > 2 || drawn > 75;
  @override
  List<int> get turns => over ? const [] : [for (var s = 0; s < seats; s++) if (!_ready.contains(s)) s];
  @override
  List<String> moves(int seat) => ['next', if (has(seat)) 'b'];
  @override
  bool play(int seat, String m) {
    if (over || _ready.contains(seat)) return false;
    if (m == 'b') {
      if (!has(seat)) return false;
      score[seat] += prizes[stage];
      note = '${goals[stage]}!';
      caller = seat;
      stage++;
      _ready.clear();
      return true;
    }
    if (m != 'next') return false;
    _ready.add(seat);
    if (_ready.length == seats) {
      _ready.clear();
      drawn++;
      note = '';
    }
    return true;
  }

  int caller = -1;
  @override
  String bot(int seat, int level, math.Random r) => has(seat) && r.nextInt(const [6, 3, 1][level]) == 0 ? 'b' : 'next';
  @override
  List<int> get scores => [for (var s = 0; s < seats; s++) score[s]];

  /// A ball every few seconds: nobody has to press anything for it.
  @override
  int get turnSeconds => 4;
}

// ---------------------------------------------------------------- the property game

class Plot {
  const Plot(this.name, this.kind, {this.price = 0, this.rent = 0, this.group = -1});
  final String name;

  /// 'go', 'land', 'station', 'chance', 'tax', 'rest', 'jail', 'police'.
  final String kind;
  final int price, rent, group;
}

/// Roll, buy, build and collect rent. Reaching the goal in worth wins; so does
/// being the last with money, or the richest after 30 rounds.
class Tycoon extends TableGame {
  Tycoon(super.seats, super.seed)
      : cash = List.filled(seats, 1200),
        at = List.filled(seats, 0),
        jail = List.filled(seats, 0),
        own = List.filled(plots.length, -1),
        houses = List.filled(plots.length, 0);
  static const goal = 4000;
  static const plots = [
    Plot('Start', 'go'), Plot('Pearl Court', 'land', price: 100, rent: 12, group: 0), Plot('Chance', 'chance'), Plot('Lotus Walk', 'land', price: 110, rent: 14, group: 0), Plot('North Station', 'station', price: 200, rent: 30), Plot('Split Alley', 'land', price: 140, rent: 18, group: 1), Plot('Haven Gate', 'land', price: 150, rent: 20, group: 1), //
    Plot('Jail', 'jail'), Plot('Bazaar Row', 'land', price: 180, rent: 24, group: 2), Plot('Hookah Lane', 'land', price: 190, rent: 26, group: 2), Plot('Chance', 'chance'), Plot('East Station', 'station', price: 200, rent: 30), Plot('Icebox Pier', 'land', price: 220, rent: 30, group: 3), Plot('Kitchen Street', 'land', price: 230, rent: 32, group: 3), //
    Plot('Free rest', 'rest'), Plot('Breeze Bay', 'land', price: 260, rent: 36, group: 4), Plot('Chance', 'chance'), Plot('Coral Reef', 'land', price: 270, rent: 38, group: 4), Plot('South Station', 'station', price: 200, rent: 30), Plot('Fracture Canyon', 'land', price: 300, rent: 44, group: 5), Plot('Arcade Hall', 'land', price: 310, rent: 46, group: 5), //
    Plot('Go to jail', 'police'), Plot('Sunset Hills', 'land', price: 340, rent: 52, group: 6), Plot('Tax office', 'tax'), Plot('Ascent Plaza', 'land', price: 360, rent: 58, group: 6), Plot('West Station', 'station', price: 200, rent: 30), Plot('Abyss Tower', 'land', price: 400, rent: 70, group: 7), Plot('Radiant Palace', 'land', price: 440, rent: 80, group: 7), //
  ];
  final List<int> cash, at, jail, own, houses;
  List<int> dice = [1, 1];
  int turn = 0, round = 1;

  /// 'roll', 'buy' or 'build'.
  String step = 'roll';
  bool double_ = false;
  int doubles = 0;

  /// An offer on the table: from, to, the plot, and the money.
  (int, int, int, int)? offer;

  bool broke(int s) => cash[s] < 0;
  int worth(int s) => math.max(0, cash[s]) + [for (var i = 0; i < plots.length; i++) if (own[i] == s) plots[i].price + houses[i] * _build(i)].fold(0, (a, b) => a + b);
  int _build(int i) => plots[i].price ~/ 2;
  bool full(int g) => g >= 0 && [for (var i = 0; i < plots.length; i++) if (plots[i].group == g) own[i]].toSet().length == 1 && [for (var i = 0; i < plots.length; i++) if (plots[i].group == g) own[i]].first >= 0;
  int rent(int i) => plots[i].kind == 'station'
      ? 30 * (1 << ([for (var k = 0; k < plots.length; k++) if (plots[k].kind == 'station' && own[k] == own[i]) k].length - 1))
      : plots[i].rent * (houses[i] == 0 ? (full(plots[i].group) ? 2 : 1) : const [1, 5, 10, 16, 22][houses[i]]);

  List<int> get alive => [for (var s = 0; s < seats; s++) if (!broke(s)) s];
  @override
  bool get over => alive.length < 2 || round > 30 || alive.any((s) => worth(s) >= goal);
  @override
  List<int> get turns => over ? const [] : offer != null ? [offer!.$2] : [turn];
  List<int> buildable(int s) => [for (var i = 0; i < plots.length; i++) if (own[i] == s && plots[i].group >= 0 && full(plots[i].group) && houses[i] < 4 && cash[s] >= _build(i)) i];
  @override
  List<String> moves(int seat) {
    if (offer != null) return ['yes', 'no'];
    return switch (step) {
      'roll' => ['roll', for (final i in buildable(seat)) 'h$i'],
      'buy' => [if (cash[seat] >= plots[at[seat]].price) 'buy', 'skip'],
      _ => ['end', for (final i in buildable(seat)) 'h$i', ..._offers(seat)],
    };
  }

  bool _asked = false;

  /// Money for a plot someone else has, when it would finish a colour.
  List<String> _offers(int s) => _asked
      ? const []
      : [
          for (var i = 0; i < plots.length; i++)
            if (own[i] >= 0 && own[i] != s && plots[i].group >= 0 && !full(plots[i].group) && houses[i] == 0 && [for (var k = 0; k < plots.length; k++) if (k != i && plots[k].group == plots[i].group) own[k]].every((o) => o == s))
              for (final x in const [15, 20, 30]) if (cash[s] >= plots[i].price * x ~/ 10) 'o$i:${plots[i].price * x ~/ 10}',
        ];

  void _pay(int s, int n, [int to = -1]) {
    cash[s] -= n;
    // Houses go first, then plots back to the bank.
    while (cash[s] < 0) {
      final h = [for (var i = 0; i < plots.length; i++) if (own[i] == s && houses[i] > 0) i];
      if (h.isNotEmpty) {
        houses[h.first]--;
        cash[s] += _build(h.first) ~/ 2;
        continue;
      }
      final l = [for (var i = 0; i < plots.length; i++) if (own[i] == s) i]..sort((a, b) => plots[a].price.compareTo(plots[b].price));
      if (l.isEmpty) break;
      own[l.first] = -1;
      cash[s] += plots[l.first].price ~/ 2;
    }
    if (to >= 0) cash[to] += cash[s] < 0 ? n + cash[s] : n;
    if (cash[s] < 0) note = '$note Out of money!';
  }

  void _land(int s) {
    final i = at[s], p = plots[i];
    step = 'build';
    switch (p.kind) {
      case 'land' || 'station':
        if (own[i] < 0) {
          step = 'buy';
          note = '${p.name} is for sale for ${p.price}';
        } else if (own[i] != s) {
          final n = rent(i);
          note = '${p.name}: $n rent';
          _pay(s, n, own[i]);
        } else {
          note = 'Home at ${p.name}';
        }
      case 'tax':
        note = 'Tax: 120';
        _pay(s, 120);
      case 'police':
        note = 'Off to jail';
        at[s] = 7;
        jail[s] = 2;
        double_ = false;
      case 'chance':
        switch (r.nextInt(7)) {
          case 0:
            note = 'You won a tournament: +200';
            cash[s] += 200;
          case 1:
            note = 'Repairs: -80';
            _pay(s, 80);
          case 2:
            note = 'Back to the start: +200';
            at[s] = 0;
            cash[s] += 200;
          case 3:
            note = 'Your birthday: 30 from everyone';
            for (final o in alive.where((o) => o != s).toList()) {
              _pay(o, 30, s);
            }
          case 4:
            note = 'A parking fine: -40';
            _pay(s, 40);
          case 5:
            note = 'You found a wallet: +100';
            cash[s] += 100;
          default:
            note = 'Three steps ahead';
            at[s] = (at[s] + 3) % plots.length;
            if (at[s] < 3) cash[s] += 200;
            _land(s);
        }
      default:
        note = p.name;
    }
  }

  void _end() {
    if (double_ && !broke(turn) && jail[turn] == 0) {
      step = 'roll';
      _asked = false;
      return;
    }
    doubles = 0;
    _asked = false;
    for (var k = 0; k < seats; k++) {
      turn = (turn + 1) % seats;
      if (turn == 0) round++;
      if (!broke(turn)) break;
    }
    step = 'roll';
  }

  @override
  bool play(int seat, String m) {
    if (over || !turns.contains(seat) || !moves(seat).contains(m)) return false;
    if (offer case final o?) {
      if (m == 'yes') {
        cash[o.$1] -= o.$4;
        cash[o.$2] += o.$4;
        own[o.$3] = o.$1;
        note = '${plots[o.$3].name} sold for ${o.$4}';
      } else {
        note = 'No deal';
      }
      offer = null;
      return true;
    }
    if (m[0] == 'h') {
      final i = int.parse(m.substring(1));
      cash[seat] -= _build(i);
      houses[i]++;
      note = 'Built at ${plots[i].name}';
      return true;
    }
    if (m[0] == 'o') {
      final x = m.substring(1).split(':'), i = int.parse(x[0]);
      _asked = true;
      offer = (seat, own[i], i, int.parse(x[1]));
      note = '${x[1]} for ${plots[i].name}?';
      return true;
    }
    switch (m) {
      case 'roll':
        dice = [1 + r.nextInt(6), 1 + r.nextInt(6)];
        double_ = dice[0] == dice[1];
        if (jail[seat] > 0 && !double_) {
          jail[seat]--;
          note = 'In jail: no double';
          step = 'build';
          return true;
        }
        jail[seat] = 0;
        if (double_ && ++doubles == 3) {
          at[seat] = 7;
          jail[seat] = 2;
          double_ = false;
          note = 'Three doubles: off to jail';
          step = 'build';
          return true;
        }
        final to = at[seat] + dice[0] + dice[1];
        if (to >= plots.length) cash[seat] += 200;
        at[seat] = to % plots.length;
        _land(seat);
        if (broke(seat)) _end();
      case 'buy':
        cash[seat] -= plots[at[seat]].price;
        own[at[seat]] = seat;
        note = 'Bought ${plots[at[seat]].name}';
        step = 'build';
      case 'skip':
        step = 'build';
        note = '';
      case 'end':
        _end();
    }
    return true;
  }

  @override
  String bot(int seat, int level, math.Random r) {
    final l = moves(seat);
    if (offer case final o?) {
      final danger = [for (var k = 0; k < plots.length; k++) if (k != o.$3 && plots[k].group == plots[o.$3].group) own[k]].every((x) => x == o.$1);
      return o.$4 >= plots[o.$3].price * (danger && level > 0 ? 2.5 : 1.5) || cash[seat] < 60 ? 'yes' : 'no';
    }
    if (step == 'buy') return l.contains('buy') && cash[seat] - plots[at[seat]].price >= const [200, 60, 0][level] ? 'buy' : 'skip';
    final h = l.where((m) => m[0] == 'h' && cash[seat] - _build(int.parse(m.substring(1))) >= const [500, 200, 120][level]).toList();
    if (h.isNotEmpty) return h.last;
    if (step == 'build' && level > 0) {
      final o = l.where((m) => m[0] == 'o' && cash[seat] - int.parse(m.split(':')[1]) >= 150).toList();
      if (o.isNotEmpty && r.nextBool()) return o[r.nextInt(o.length)];
    }
    return step == 'roll' ? 'roll' : 'end';
  }

  @override
  List<int> get scores => [for (var s = 0; s < seats; s++) broke(s) ? 0 : worth(s)];
}
