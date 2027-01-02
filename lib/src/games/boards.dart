// VALOWISH 46.0: chess, checkers, reversi, four in a row, dots and boxes,
// mancala, go and sea battle.
import 'dart:math' as math;

import 'table_game.dart';

// ---------------------------------------------------------------- chess

/// Pieces: 1 pawn, 2 knight, 3 bishop, 4 rook, 5 queen, 6 king, and 8 more for
/// black. Square 0 is a8. Moves: from, to and what a pawn becomes, like "52-36".
class Chess extends GridGame {
  Chess(int seed) : super(2, seed, 8, 8) {
    const back = [4, 2, 3, 5, 6, 3, 2, 4];
    for (var x = 0; x < 8; x++) {
      at[x] = back[x] + 8;
      at[8 + x] = 9;
      at[48 + x] = 1;
      at[56 + x] = back[x];
    }
    _seen[_key] = 1;
  }
  Chess._(Chess g) : super(2, 0, 8, 8) {
    at = [...g.at];
    turn = g.turn;
    ended = g.ended;
    won = g.won;
    castle = g.castle;
    pass = g.pass;
    quiet = g.quiet;
    last = g.last;
    from = g.from;
  }

  /// Who can still castle: white short 1, white long 2, black short 4, long 8.
  int castle = 15;

  /// The square a pawn just jumped over, -1 for none.
  int pass = -1, quiet = 0, from = -1;

  /// 0 or 1 won, 2 a draw.
  int won = -1;
  final Map<String, int> _seen = {};
  String get _key => '${at.join(',')} $turn $castle $pass';
  final List<String> line = [];

  @override
  OpenGame clone() => Chess._(this);
  @override
  int get turnSeconds => 90;
  @override
  int depth(int level) => const [1, 2, 3][level];

  static const _n = [(1, 2), (2, 1), (-1, 2), (-2, 1), (1, -2), (2, -1), (-1, -2), (-2, -1)], _b = [(1, 1), (1, -1), (-1, 1), (-1, -1)], _r = [(1, 0), (-1, 0), (0, 1), (0, -1)];

  bool _hit(int sq, int by) {
    final x = sq % 8, y = sq ~/ 8, c = by * 8;
    for (final (dx, dy) in _n) {
      if (on(x + dx, y + dy) && at[(y + dy) * 8 + x + dx] == 2 + c) return true;
    }
    final py = y + (by == 0 ? 1 : -1);
    for (final dx in const [-1, 1]) {
      if (on(x + dx, py) && at[py * 8 + x + dx] == 1 + c) return true;
    }
    for (final (k, dirs) in const [(3, _b), (4, _r)]) {
      for (final (dx, dy) in dirs) {
        for (var i = 1; on(x + dx * i, y + dy * i); i++) {
          final p = at[(y + dy * i) * 8 + x + dx * i];
          if (p == 0) continue;
          if (p == k + c || p == 5 + c || (i == 1 && p == 6 + c)) return true;
          break;
        }
      }
    }
    return false;
  }

  bool check([int? who]) {
    final s = who ?? turn, k = at.indexOf(6 + s * 8);
    return k >= 0 && _hit(k, 1 - s);
  }

  void _raw(List<int> out, int s) {
    void add(int a, int b, [int p = 0]) => out.add(a | b << 6 | p << 12);
    final c = s * 8;
    bool mine(int p) => p != 0 && (p >= 8) == (s == 1);
    for (var i = 0; i < 64; i++) {
      final p = at[i];
      if (!mine(p)) continue;
      final x = i % 8, y = i ~/ 8, k = p - c;
      if (k == 1) {
        final d = s == 0 ? -1 : 1, end = s == 0 ? 0 : 7;
        void pawn(int to) {
          if (to ~/ 8 == end) {
            for (final q in const [5, 2, 4, 3]) {
              add(i, to, q);
            }
          } else {
            add(i, to);
          }
        }

        if (on(x, y + d) && at[i + 8 * d] == 0) {
          pawn(i + 8 * d);
          if (y == (s == 0 ? 6 : 1) && at[i + 16 * d] == 0) add(i, i + 16 * d);
        }
        for (final dx in const [-1, 1]) {
          if (!on(x + dx, y + d)) continue;
          final to = i + 8 * d + dx;
          if ((at[to] != 0 && !mine(at[to])) || to == pass) pawn(to);
        }
        continue;
      }
      final far = k == 3 || k == 4 || k == 5;
      for (final (dx, dy) in k == 2 ? _n : k == 3 ? _b : k == 4 ? _r : const [..._b, ..._r]) {
        for (var n = 1; on(x + dx * n, y + dy * n); n++) {
          final to = (y + dy * n) * 8 + x + dx * n;
          if (mine(at[to])) break;
          add(i, to);
          if (at[to] != 0 || !far) break;
        }
      }
      if (k == 6 && i == (s == 0 ? 60 : 4) && !_hit(i, 1 - s)) {
        if (castle & (s == 0 ? 1 : 4) != 0 && at[i + 1] == 0 && at[i + 2] == 0 && !_hit(i + 1, 1 - s)) add(i, i + 2);
        if (castle & (s == 0 ? 2 : 8) != 0 && at[i - 1] == 0 && at[i - 2] == 0 && at[i - 3] == 0 && !_hit(i - 1, 1 - s)) add(i, i - 2);
      }
    }
  }

  void _do(int m) {
    final a = m & 63, b = m >> 6 & 63, q = m >> 12, p = at[a], k = p & 7, s = p >= 8 ? 1 : 0;
    quiet = k == 1 || at[b] != 0 ? 0 : quiet + 1;
    if (k == 1 && b == pass) at[b + (s == 0 ? 8 : -8)] = 0;
    at[b] = q > 0 ? q + s * 8 : p;
    at[a] = 0;
    if (k == 6 && (a - b).abs() == 2) {
      final short = b > a;
      at[short ? b - 1 : b + 1] = at[short ? b + 1 : b - 2];
      at[short ? b + 1 : b - 2] = 0;
    }
    pass = k == 1 && (a - b).abs() == 16 ? (a + b) ~/ 2 : -1;
    for (final (sq, bit) in const [(60, 3), (63, 1), (56, 2), (4, 12), (7, 4), (0, 8)]) {
      if (a == sq || b == sq) castle &= ~bit;
    }
    from = a;
    last = b;
  }

  List<int>? _legal;
  List<int> legal() => _legal ??= () {
        final raw = <int>[];
        _raw(raw, turn);
        final out = <int>[], keep = [...at], c0 = castle, p0 = pass, q0 = quiet, l0 = last, f0 = from;
        for (final m in raw) {
          _do(m);
          if (!check(turn)) out.add(m);
          at.setAll(0, keep);
          castle = c0;
          pass = p0;
          quiet = q0;
          last = l0;
          from = f0;
        }
        return out;
      }();

  static String text(int m) => '${m & 63}-${m >> 6 & 63}${m >> 12 > 0 ? '-${m >> 12}' : ''}';
  @override
  List<String> moves(int seat) => [for (final m in legal()) text(m)];

  @override
  bool play(int seat, String m) {
    if (ended || seat != turn) return false;
    final x = legal().where((x) => text(x) == m).firstOrNull;
    if (x == null) return false;
    _step(x);
    final k = _key, n = _seen[k] = (_seen[k] ?? 0) + 1;
    if (!ended && n >= 3) _end(2, 'A draw: the same position three times');
    line.add(m);
    return true;
  }

  void _step(int x) {
    _do(x);
    turn = 1 - turn;
    _legal = null;
    if (legal().isEmpty) {
      check() ? _end(1 - turn, 'Checkmate') : _end(2, 'Stalemate: a draw');
    } else if (quiet >= 100) {
      _end(2, 'A draw: 50 moves without a capture');
    } else if (!at.any((p) => p != 0 && const [1, 4, 5].contains(p & 7)) && at.where((p) => p != 0).length <= 3) {
      _end(2, 'A draw: nobody can win any more');
    } else {
      note = check() ? 'Check' : '';
    }
  }

  void _end(int w, String why) {
    won = w;
    ended = true;
    note = why;
  }

  static const worth = [0, 100, 320, 330, 500, 900, 20000, 0];
  double _place(int k, int i, int s) {
    final y = s == 0 ? 7 - i ~/ 8 : i ~/ 8, x = i % 8, mid = 3.5 - math.max((x - 3.5).abs(), (y - 3.5).abs());
    return switch (k) { 1 => y * 6.0 + (x > 1 && x < 6 ? mid * 7 : 0), 2 => mid * 13, 3 => mid * 8, 4 => y == 6 ? 18 : 0, 5 => mid * 3, _ => at.where((p) => p & 7 == 5).isEmpty ? mid * 12 : (y == 0 ? (x == 6 || x == 2 ? 34 : 0) : -24.0 * y) };
  }

  @override
  double value(int seat) {
    if (ended) return won == 2 ? 0 : won == seat ? 1e6 : -1e6;
    var v = 0.0;
    for (var i = 0; i < 64; i++) {
      final p = at[i];
      if (p == 0) continue;
      final s = p >= 8 ? 1 : 0, x = worth[p & 7] + _place(p & 7, i, s);
      v += s == seat ? x : -x;
    }
    return v;
  }

  @override
  String bot(int seat, int level, math.Random r) {
    // Captures first, so the search can skip more.
    final l = legal();
    if (l.length == 1) return text(l.first);
    if (level == 0 && r.nextInt(3) == 0) return text(l[r.nextInt(l.length)]);
    var left = const [400, 5000, 16000][level];
    int rank(Chess g, int m) => (m >> 12) * 100 + (g.at[m >> 6 & 63] == 0 ? 0 : 1000 + worth[g.at[m >> 6 & 63] & 7] - worth[g.at[m & 63] & 7] ~/ 10);
    List<int> sorted(Chess g, List<int> l) => [...l]..sort((a, b) => rank(g, b).compareTo(rank(g, a)));
    double look(Chess g, int d, double a, double b) {
      if (g.ended) return g.won == 2 ? 0 : -1e6 - d;
      if (--left < 0) return g.value(g.turn);
      var ms = g.legal();
      if (d <= 0) {
        // Keep going while pieces are being taken.
        final stand = g.value(g.turn);
        if (stand >= b || d < -3) return stand;
        a = math.max(a, stand);
        ms = [for (final m in ms) if (g.at[m >> 6 & 63] != 0) m];
        if (ms.isEmpty) return stand;
      }
      for (final m in sorted(g, ms)) {
        final n = Chess._(g).._step(m), v = -look(n, d - 1, -b, -a);
        if (v > a) a = v;
        if (a >= b) break;
      }
      return a;
    }

    var best = l.first, top = -1e18;
    for (final m in sorted(this, [...l]..shuffle(r))) {
      final n = Chess._(this).._step(m), v = -look(n, depth(level) - 1, -1e18, -top) + r.nextDouble() * (level == 2 ? 4 : 25);
      if (v > top) {
        top = v;
        best = m;
      }
    }
    return text(best);
  }

  @override
  List<int> get scores => ended ? [for (var i = 0; i < 2; i++) won == 2 ? 1 : won == i ? 3 : 0] : [0, 0];
}

// ---------------------------------------------------------------- checkers

/// 1 and 2 are men, 3 and 4 kings of the first and second player. Taking is a
/// must; a move is every square it passes: "40-26-12".
class Checkers extends GridGame {
  Checkers(int seed) : super(2, seed, 8, 8) {
    for (var i = 0; i < 64; i++) {
      if ((i % 8 + i ~/ 8).isEven) continue;
      if (i < 24) at[i] = 2;
      if (i >= 40) at[i] = 1;
    }
  }
  Checkers._(Checkers g) : super(2, 0, 8, 8) {
    at = [...g.at];
    turn = g.turn;
    ended = g.ended;
    quiet = g.quiet;
    draw = g.draw;
  }
  int quiet = 0;
  bool draw = false;
  List<int> path = const [];
  @override
  OpenGame clone() => Checkers._(this);
  @override
  int depth(int level) => const [1, 3, 6][level];
  int _who(int p) => p == 0 ? -1 : p.isOdd ? 0 : 1;

  @override
  List<String> moves(int seat) {
    final takes = <String>[], steps = <String>[];
    void jump(List<int> b, int i, int p, String s) {
      var more = false;
      for (final dy in p > 2 ? const [-1, 1] : [seat == 0 ? -1 : 1]) {
        for (final dx in const [-1, 1]) {
          final x = i % 8 + dx * 2, y = i ~/ 8 + dy * 2;
          if (!on(x, y)) continue;
          final to = y * 8 + x, mid = (i + to) ~/ 2;
          if (b[to] != 0 || _who(b[mid]) != 1 - seat) continue;
          final n = [...b];
          n[to] = p;
          n[i] = n[mid] = 0;
          more = true;
          // A man that reaches the end stops there.
          if (p < 3 && y == (seat == 0 ? 0 : 7)) {
            takes.add('$s-$to');
          } else {
            jump(n, to, p, '$s-$to');
          }
        }
      }
      if (!more && s.contains('-')) takes.add(s);
    }

    for (var i = 0; i < 64; i++) {
      if (_who(at[i]) != seat) continue;
      jump(at, i, at[i], '$i');
      if (takes.isNotEmpty) continue;
      for (final dy in at[i] > 2 ? const [-1, 1] : [seat == 0 ? -1 : 1]) {
        for (final dx in const [-1, 1]) {
          final x = i % 8 + dx, y = i ~/ 8 + dy;
          if (on(x, y) && at[y * 8 + x] == 0) steps.add('$i-${y * 8 + x}');
        }
      }
    }
    return takes.isNotEmpty ? takes : steps;
  }

  @override
  bool play(int seat, String m) {
    if (ended || seat != turn || !moves(seat).contains(m)) return false;
    final l = [for (final x in m.split('-')) int.parse(x)];
    var took = false;
    for (var i = 1; i < l.length; i++) {
      if ((l[i] - l[i - 1]).abs() > 9) {
        at[(l[i] + l[i - 1]) ~/ 2] = 0;
        took = true;
      }
      at[l[i]] = at[l[i - 1]];
      at[l[i - 1]] = 0;
    }
    final man = at[l.last] < 3;
    if (man && l.last ~/ 8 == (seat == 0 ? 0 : 7)) at[l.last] += 2;
    quiet = took || man ? 0 : quiet + 1;
    path = l;
    last = l.last;
    turn = 1 - seat;
    if (moves(turn).isEmpty) {
      ended = true;
      note = 'No moves left';
    } else if (quiet >= 60) {
      ended = draw = true;
      note = 'A draw: too long without a capture';
    }
    return true;
  }

  int count(int s) => at.where((p) => _who(p) == s).length;
  @override
  double value(int seat) {
    if (ended) return draw ? 0 : turn == seat ? -1e5 : 1e5;
    var v = 0.0;
    for (var i = 0; i < 64; i++) {
      if (at[i] == 0) continue;
      final s = _who(at[i]), x = at[i] > 2 ? 17.0 : 10 + (s == 0 ? 7 - i ~/ 8 : i ~/ 8) * 0.3 + (i % 8 > 1 && i % 8 < 6 ? 0.4 : 0);
      v += s == seat ? x : -x;
    }
    return v;
  }

  @override
  List<int> get scores => !ended ? [count(0), count(1)] : draw ? [1, 1] : [for (var s = 0; s < 2; s++) s == turn ? 0 : 3];
}

// ---------------------------------------------------------------- reversi

class Reversi extends GridGame {
  Reversi(int seed) : super(2, seed, 8, 8) {
    at[27] = at[36] = 2;
    at[28] = at[35] = 1;
  }
  Reversi._(Reversi g) : super(2, 0, 8, 8) {
    at = [...g.at];
    turn = g.turn;
    ended = g.ended;
  }
  @override
  OpenGame clone() => Reversi._(this);

  List<int> flips(int i, int seat) {
    if (at[i] != 0) return const [];
    final out = <int>[], me = seat + 1;
    for (var dy = -1; dy <= 1; dy++) {
      for (var dx = -1; dx <= 1; dx++) {
        if (dx == 0 && dy == 0) continue;
        final l = <int>[];
        for (var x = i % 8 + dx, y = i ~/ 8 + dy; on(x, y); x += dx, y += dy) {
          final p = at[y * 8 + x];
          if (p == 0) break;
          if (p == me) {
            out.addAll(l);
            break;
          }
          l.add(y * 8 + x);
        }
      }
    }
    return out;
  }

  @override
  List<String> moves(int seat) => [for (var i = 0; i < 64; i++) if (flips(i, seat).isNotEmpty) '$i'];
  @override
  bool play(int seat, String m) {
    final i = int.tryParse(m) ?? -1;
    if (ended || seat != turn || i < 0 || i > 63) return false;
    final f = flips(i, seat);
    if (f.isEmpty) return false;
    at[i] = seat + 1;
    for (final x in f) {
      at[x] = seat + 1;
    }
    last = i;
    note = '';
    turn = 1 - seat;
    if (moves(turn).isEmpty) {
      turn = seat;
      if (moves(seat).isEmpty) {
        ended = true;
      } else {
        note = 'No move: the turn stays';
      }
    }
    return true;
  }

  static const _w = [120, -20, 20, 5, 5, 20, -20, 120, -20, -40, -5, -5, -5, -5, -40, -20, 20, -5, 15, 3, 3, 15, -5, 20, 5, -5, 3, 3, 3, 3, -5, 5];
  @override
  double value(int seat) {
    final s = scores;
    if (ended) return (s[seat] - s[1 - seat]) * 1000.0;
    var v = 0.0;
    for (var i = 0; i < 64; i++) {
      if (at[i] == 0) continue;
      final w = _w[i < 32 ? i : 63 - i];
      v += at[i] == seat + 1 ? w : -w;
    }
    return v + (moves(seat).length - moves(1 - seat).length) * 4;
  }

  @override
  List<int> get scores => [at.where((x) => x == 1).length, at.where((x) => x == 2).length];
}

// ---------------------------------------------------------------- four in a row

class FourInARow extends GridGame {
  FourInARow(int seed) : super(2, seed, 7, 6);
  FourInARow._(FourInARow g) : super(2, 0, 7, 6) {
    at = [...g.at];
    turn = g.turn;
    ended = g.ended;
    win = g.win;
  }
  List<int> win = const [];
  @override
  OpenGame clone() => FourInARow._(this);
  @override
  int depth(int level) => const [2, 4, 6][level];
  @override
  List<String> moves(int seat) => [for (final x in const [3, 2, 4, 1, 5, 0, 6]) if (at[x] == 0) '$x'];
  @override
  bool play(int seat, String m) {
    final x = int.tryParse(m) ?? -1;
    if (ended || seat != turn || x < 0 || x > 6 || at[x] != 0) return false;
    var y = 5;
    while (at[y * 7 + x] != 0) {
      y--;
    }
    last = y * 7 + x;
    at[last] = seat + 1;
    for (final (dx, dy) in const [(1, 0), (0, 1), (1, 1), (1, -1)]) {
      final l = [last];
      for (final k in const [1, -1]) {
        for (var i = 1; on(x + dx * i * k, y + dy * i * k) && at[(y + dy * i * k) * 7 + x + dx * i * k] == seat + 1; i++) {
          l.add((y + dy * i * k) * 7 + x + dx * i * k);
        }
      }
      if (l.length >= 4) {
        win = l;
        ended = true;
      }
    }
    if (!at.contains(0)) ended = true;
    turn = 1 - seat;
    return true;
  }

  @override
  double value(int seat) {
    if (ended) return win.isEmpty ? 0 : at[win.first] == seat + 1 ? 1e5 : -1e5;
    var v = 0.0;
    for (var y = 0; y < 6; y++) {
      for (var x = 0; x < 7; x++) {
        for (final (dx, dy) in const [(1, 0), (0, 1), (1, 1), (1, -1)]) {
          if (!on(x + dx * 3, y + dy * 3)) continue;
          var a = 0, b = 0;
          for (var i = 0; i < 4; i++) {
            final p = at[(y + dy * i) * 7 + x + dx * i];
            if (p == seat + 1) a++;
            if (p == 2 - seat) b++;
          }
          if (b == 0) v += const [0, 1, 6, 30, 0][a];
          if (a == 0) v -= const [0, 1, 6, 34, 0][b];
        }
      }
    }
    return v;
  }

  @override
  List<int> get scores => win.isEmpty ? [if (ended) ...[1, 1] else ...[0, 0]] : [for (var s = 0; s < 2; s++) at[win.first] == s + 1 ? 3 : 0];
}

// ---------------------------------------------------------------- dots and boxes

/// [n] by [n] boxes. Lines: "h" and "v" with their number.
class DotsBoxes extends TableGame {
  DotsBoxes(super.seats, super.seed, {this.n = 6})
      : hs = List.filled(n * (n + 1), -1),
        vs = List.filled(n * (n + 1), -1),
        box = List.filled(n * n, -1);
  final int n;

  /// Who drew each line, and whose each box is.
  final List<int> hs, vs, box;
  int turn = 0;
  String last = '';
  @override
  bool get over => !box.contains(-1);
  @override
  List<int> get turns => over ? const [] : [turn];

  /// The lines around a box: above, below, left, right.
  List<(bool, int)> around(int b) {
    final x = b % n, y = b ~/ n;
    return [(true, y * n + x), (true, (y + 1) * n + x), (false, y * (n + 1) + x), (false, y * (n + 1) + x + 1)];
  }

  int _sides(int b) => around(b).where((l) => (l.$1 ? hs : vs)[l.$2] >= 0).length;
  @override
  List<String> moves(int seat) => [for (final (i, x) in hs.indexed) if (x < 0) 'h$i', for (final (i, x) in vs.indexed) if (x < 0) 'v$i'];
  List<int> _by(String m) {
    final h = m[0] == 'h', i = int.parse(m.substring(1));
    return [for (var b = 0; b < n * n; b++) if (around(b).contains((h, i))) b];
  }

  @override
  bool play(int seat, String m) {
    if (over || seat != turn || m.length < 2) return false;
    final l = m[0] == 'h' ? hs : vs, i = int.tryParse(m.substring(1)) ?? -1;
    if (i < 0 || i >= l.length || l[i] >= 0) return false;
    l[i] = seat;
    last = m;
    var got = false;
    for (final b in _by(m)) {
      if (_sides(b) == 4) {
        box[b] = seat;
        got = true;
      }
    }
    if (!got) turn = (turn + 1) % seats;
    return true;
  }

  @override
  String bot(int seat, int level, math.Random r) {
    final l = moves(seat)..shuffle(r);
    if (level > 0 || r.nextBool()) {
      for (final m in l) {
        if (_by(m).any((b) => _sides(b) == 3)) return m;
      }
    }
    // Lines that don't give a box away.
    final safe = l.where((m) => _by(m).every((b) => _sides(b) < 2)).toList();
    if (safe.isNotEmpty && (level > 0 || r.nextBool())) return safe.first;
    if (level < 2) return l.first;
    // All give something: the one that gives the least.
    int gives(String m) {
      final g = DotsBoxes(seats, 0, n: n);
      g.hs.setAll(0, hs);
      g.vs.setAll(0, vs);
      g.box.setAll(0, box);
      (m[0] == 'h' ? g.hs : g.vs)[int.parse(m.substring(1))] = 0;
      var k = 0;
      while (true) {
        final t = g.moves(0).where((x) => g._by(x).any((b) => g._sides(b) == 3)).firstOrNull;
        if (t == null) return k;
        (t[0] == 'h' ? g.hs : g.vs)[int.parse(t.substring(1))] = 0;
        k++;
      }
    }

    final few = l.take(24).toList();
    final cost = {for (final m in few) m: gives(m)};
    few.sort((a, b) => cost[a]!.compareTo(cost[b]!));
    return few.first;
  }

  @override
  List<int> get scores => [for (var s = 0; s < seats; s++) box.where((b) => b == s).length];
  @override
  int get turnSeconds => 25;
}

// ---------------------------------------------------------------- mancala

/// Pits 0 to 5 are the first player's, 6 their store; 7 to 12 and 13 the other's.
class Mancala extends OpenGame {
  Mancala(int seed) : super(2, seed);
  Mancala._(Mancala g) : super(2, 0) {
    at = [...g.at];
    turn = g.turn;
  }
  List<int> at = [4, 4, 4, 4, 4, 4, 0, 4, 4, 4, 4, 4, 4, 0];
  int turn = 0, last = -1;
  @override
  OpenGame clone() => Mancala._(this);
  @override
  bool get over => at.take(6).every((x) => x == 0) && at.skip(7).take(6).every((x) => x == 0);
  @override
  List<int> get turns => over ? const [] : [turn];
  @override
  int depth(int level) => const [1, 4, 7][level];
  @override
  List<String> moves(int seat) => [for (var i = 0; i < 6; i++) if (at[seat * 7 + i] > 0) '$i'];
  @override
  bool play(int seat, String m) {
    final k = int.tryParse(m) ?? -1;
    if (over || seat != turn || k < 0 || k > 5) return false;
    var i = seat * 7 + k, n = at[i];
    if (n == 0) return false;
    at[i] = 0;
    final store = seat * 7 + 6, other = (1 - seat) * 7 + 6;
    while (n > 0) {
      i = (i + 1) % 14;
      if (i == other) continue;
      at[i]++;
      n--;
    }
    last = i;
    note = '';
    if (i != store && i ~/ 7 == seat && at[i] == 1 && at[12 - i] > 0) {
      note = 'Captured ${at[12 - i] + 1}';
      at[store] += at[12 - i] + 1;
      at[i] = at[12 - i] = 0;
    }
    if (i == store) {
      note = 'Ended in the store: one more turn';
    } else {
      turn = 1 - seat;
    }
    for (var s = 0; s < 2; s++) {
      if (at.skip(s * 7).take(6).every((x) => x == 0)) {
        final o = 1 - s;
        for (var j = 0; j < 6; j++) {
          at[o * 7 + 6] += at[o * 7 + j];
          at[o * 7 + j] = 0;
        }
      }
    }
    return true;
  }

  @override
  double value(int seat) => (at[seat * 7 + 6] - at[(1 - seat) * 7 + 6]) * (over ? 100.0 : 1);
  @override
  List<int> get scores => [at[6], at[13]];
}

// ---------------------------------------------------------------- go

/// Go with area scoring and 6.5 points for white (here: 6, and white wins a tie).
/// "pass" twice ends it.
class GoGame extends GridGame {
  GoGame(int seed, {int size = 9}) : super(2, seed, size, size);
  GoGame._(GoGame g) : super(2, 0, g.w, g.h) {
    at = [...g.at];
    turn = g.turn;
    passes = g.passes;
    ended = g.ended;
    _before = g._before;
    count = g.count;
  }
  int passes = 0, count = 0;
  final taken = [0, 0];
  String _before = '';
  @override
  OpenGame clone() => GoGame._(this);
  @override
  int get turnSeconds => 60;

  Iterable<int> near(int i) sync* {
    final x = i % w, y = i ~/ w;
    if (x > 0) yield i - 1;
    if (x < w - 1) yield i + 1;
    if (y > 0) yield i - w;
    if (y < h - 1) yield i + w;
  }

  /// A group of stones and how many free points are next to it.
  (Set<int>, Set<int>) group(List<int> b, int i) {
    final me = b[i], g = {i}, free = <int>{}, q = [i];
    while (q.isNotEmpty) {
      for (final n in near(q.removeLast())) {
        if (b[n] == 0) free.add(n);
        if (b[n] == me && g.add(n)) q.add(n);
      }
    }
    return (g, free);
  }

  /// The board after a stone at [i], null when that isn't allowed.
  (List<int>, int)? _with(int i, int seat) {
    if (at[i] != 0) return null;
    final b = [...at];
    b[i] = seat + 1;
    var n = 0;
    for (final x in near(i)) {
      if (b[x] != 2 - seat) continue;
      final (g, free) = group(b, x);
      if (free.isEmpty) {
        for (final s in g) {
          b[s] = 0;
        }
        n += g.length;
      }
    }
    if (n == 0 && group(b, i).$2.isEmpty) return null;
    if (b.join() == _before) return null;
    return (b, n);
  }

  @override
  List<String> moves(int seat) => [for (var i = 0; i < w * h; i++) if (_with(i, seat) != null) '$i', 'pass'];
  @override
  bool play(int seat, String m) {
    if (ended || seat != turn) return false;
    if (m == 'pass') {
      passes++;
      last = -1;
      note = '${seat == 0 ? 'Black' : 'White'} passed';
      if (passes == 2) ended = true;
    } else {
      final i = int.tryParse(m) ?? -1;
      if (i < 0 || i >= w * h) return false;
      final n = _with(i, seat);
      if (n == null) return false;
      _before = at.join();
      at = n.$1;
      taken[seat] += n.$2;
      passes = 0;
      last = i;
      note = '';
    }
    count++;
    // Long past the point where anything can change.
    if (count > w * h * 3) ended = true;
    turn = 1 - seat;
    return true;
  }

  /// Whose each empty point is: -1 nobody's.
  List<int> land() {
    final out = [for (final p in at) p - 1], seen = <int>{};
    for (var i = 0; i < w * h; i++) {
      if (at[i] != 0 || !seen.add(i)) continue;
      final g = [i], edge = <int>{};
      for (var k = 0; k < g.length; k++) {
        for (final n in near(g[k])) {
          if (at[n] != 0) {
            edge.add(at[n]);
          } else if (seen.add(n)) {
            g.add(n);
          }
        }
      }
      for (final x in g) {
        out[x] = edge.length == 1 ? edge.first - 1 : -1;
      }
    }
    return out;
  }

  @override
  List<int> get scores {
    final l = land();
    // Doubled, so the half point for white counts.
    return [l.where((x) => x == 0).length * 2, l.where((x) => x == 1).length * 2 + 13];
  }

  @override
  double value(int seat) => (scores[seat] - scores[1 - seat]).toDouble();

  @override
  String bot(int seat, int level, math.Random r) {
    final l = moves(seat).where((m) => m != 'pass').map(int.parse).toList()..shuffle(r);
    var best = -1, top = 0.0;
    final me = seat + 1;
    for (final i in l) {
      final n = _with(i, seat)!;
      final (g, free) = group(n.$1, i);
      // Its own eyes stay open.
      if (near(i).every((x) => at[x] == me) && n.$2 == 0) continue;
      var v = n.$2 * 12.0 + math.min(4, free.length) * 1.5;
      if (free.length == 1) v -= 10.0 + g.length * 5;
      for (final x in near(i)) {
        if (at[x] == me && group(at, x).$2.length == 1 && free.length > 1) v += 9 + group(at, x).$1.length * 4;
        if (at[x] == 2 - seat) v += switch (group(n.$1, x).$2.length) { 1 => 7, 2 => 3, _ => 1 };
        if (at[x] == me) v += 1;
      }
      final x = i % w, y = i ~/ w, edge = [x, y, w - 1 - x, h - 1 - y].reduce(math.min);
      v += count < w * 2 ? const [-4.0, 1.0, 4.0, 3.0, 2.5][math.min(4, edge)] : edge == 0 ? -0.5 : 0.5;
      // Nothing to win inside what is settled.
      if (count > w * 3) {
        final owner = land()[i];
        if (owner == seat && n.$2 == 0) v -= 8;
        if (owner == 1 - seat && free.length < 3) v -= 8;
      }
      v += r.nextDouble() * const [8.0, 3.0, 1.0][level];
      if (v > top) {
        top = v;
        best = i;
      }
    }
    if (best < 0 || (passes > 0 && count > w * 4 && scores[seat] > scores[1 - seat])) return 'pass';
    return '$best';
  }
}

// ---------------------------------------------------------------- sea battle

/// Two fleets of 5, 4, 3, 3 and 2 on 10 by 10. Everyone's ships are laid out by
/// "new" until they say "ok"; then shots, one after a hit.
class SeaBattle extends TableGame {
  SeaBattle(int seed) : super(2, seed) {
    for (var s = 0; s < 2; s++) {
      _lay(s);
    }
  }
  static const sizes = [5, 4, 3, 3, 2];

  /// The squares of each ship, and where each player has shot.
  final List<List<List<int>>> ships = [[], []];
  final List<Set<int>> shots = [{}, {}];
  final List<bool> ok = [false, false];
  final List<int> deals = [0, 0];
  int turn = 0, last = -1;

  void _lay(int s) {
    final r = math.Random(this.r.nextInt(1 << 30)), used = <int>{}, out = <List<int>>[];
    for (final n in sizes) {
      while (true) {
        final across = r.nextBool(), x = r.nextInt(across ? 11 - n : 10), y = r.nextInt(across ? 10 : 11 - n);
        final l = [for (var i = 0; i < n; i++) across ? y * 10 + x + i : (y + i) * 10 + x];
        // Not touching another one.
        if (l.any((c) => [for (var dy = -1; dy < 2; dy++) for (var dx = -1; dx < 2; dx++) if (c % 10 + dx >= 0 && c % 10 + dx < 10) c + dy * 10 + dx].any(used.contains))) continue;
        used.addAll(l);
        out.add(l);
        break;
      }
    }
    ships[s] = out;
  }

  bool hit(int s, int c) => ships[s].any((x) => x.contains(c));
  bool sunk(int s, List<int> ship) => ship.every(shots[1 - s].contains);
  int left(int s) => ships[s].where((x) => !sunk(s, x)).length;
  @override
  bool get over => ok[0] && ok[1] && (left(0) == 0 || left(1) == 0);
  @override
  List<int> get turns => over ? const [] : !(ok[0] && ok[1]) ? [for (var s = 0; s < 2; s++) if (!ok[s]) s] : [turn];
  @override
  List<String> moves(int seat) => !(ok[0] && ok[1]) ? ['ok', if (deals[seat] < 30) 'new'] : [for (var i = 0; i < 100; i++) if (!shots[seat].contains(i)) '$i'];
  @override
  bool play(int seat, String m) {
    if (!turns.contains(seat)) return false;
    if (!(ok[0] && ok[1])) {
      if (m == 'ok') {
        ok[seat] = true;
      } else if (m == 'new' && deals[seat] < 30) {
        deals[seat]++;
        // From this player's own numbers, so the order the two press in doesn't matter.
        r = math.Random(seat * 1000 + deals[seat] * 7 + ships[seat].expand((x) => x).fold<int>(0, (a, b) => (a * 31 + b) & 0xffffff));
        _lay(seat);
      } else {
        return false;
      }
      return true;
    }
    final c = int.tryParse(m) ?? -1;
    if (c < 0 || c > 99 || !shots[seat].add(c)) return false;
    last = c;
    final o = 1 - seat, s = ships[o].where((x) => x.contains(c)).firstOrNull;
    note = s == null ? 'Miss' : sunk(o, s) ? 'Sunk!' : 'Hit';
    if (s == null) turn = o;
    return true;
  }

  @override
  String bot(int seat, int level, math.Random r) {
    if (!(ok[0] && ok[1])) return 'ok';
    final o = 1 - seat, free = [for (var i = 0; i < 100; i++) if (!shots[seat].contains(i)) i];
    if (level == 0 && r.nextInt(3) == 0) return '${free[r.nextInt(free.length)]}';
    final hurt = [for (final s in ships[o]) if (!sunk(o, s)) ...s.where(shots[seat].contains)];
    if (hurt.isNotEmpty) {
      final l = <int>{};
      for (final a in hurt) {
        for (final d in [if (a % 10 > 0) -1, if (a % 10 < 9) 1, if (a > 9) -10, if (a < 90) 10]) {
          if (free.contains(a + d) && (!hurt.any((b) => b != a && ((a - b).abs() < 10 || (a - b) % 10 == 0)) || hurt.contains(a - d))) l.add(a + d);
        }
      }
      if (l.isNotEmpty) return '${l.elementAt(r.nextInt(l.length))}';
    }
    // Where the biggest ship left could still be.
    final big = ships[o].where((s) => !sunk(o, s)).map((s) => s.length).fold(2, math.max), odds = List.filled(100, 0);
    final dead = {for (final s in ships[o]) if (sunk(o, s)) ...s, ...shots[seat].where((c) => !hit(o, c))};
    for (var i = 0; i < 100; i++) {
      for (final d in const [1, 10]) {
        final l = [for (var k = 0; k < big; k++) i + d * k];
        if (l.last > 99 || (d == 1 && l.last ~/ 10 != i ~/ 10) || l.any(dead.contains)) continue;
        for (final c in l) {
          odds[c]++;
        }
      }
    }
    final top = free.map((c) => odds[c]).reduce(math.max), l = [for (final c in free) if (odds[c] >= top * (level == 2 ? 0.95 : 0.6)) c];
    return '${l[r.nextInt(l.length)]}';
  }

  @override
  List<int> get scores => [for (var s = 0; s < 2; s++) 5 - left(1 - s)];
  @override
  int get turnSeconds => 30;
}
