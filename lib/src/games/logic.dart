// VALOWISH 46.0: the rules and makers behind the number and tile puzzles.
import 'dart:math' as math;

// ---------------------------------------------------------------- sudoku

/// Solves [g] (0 is empty). Returns how many solutions there are, up to [most],
/// and leaves the first one in [out].
int solveSudoku(List<int> g, {int most = 2, List<int>? out, math.Random? r}) {
  final row = List.filled(9, 0), col = List.filled(9, 0), box = List.filled(9, 0), c = [...g];
  for (var i = 0; i < 81; i++) {
    if (c[i] == 0) continue;
    final b = 1 << c[i], x = i % 9, y = i ~/ 9, z = y ~/ 3 * 3 + x ~/ 3;
    if ((row[y] | col[x] | box[z]) & b != 0) return 0;
    row[y] |= b;
    col[x] |= b;
    box[z] |= b;
  }
  var n = 0;
  bool go() {
    var at = -1, few = 10, can = 0;
    for (var i = 0; i < 81; i++) {
      if (c[i] != 0) continue;
      final m = ~(row[i ~/ 9] | col[i % 9] | box[i ~/ 27 * 3 + i % 9 ~/ 3]) & 0x3fe;
      var k = 0;
      for (var b = m; b != 0; b &= b - 1) {
        k++;
      }
      if (k < few) {
        few = k;
        at = i;
        can = m;
        if (k < 2) break;
      }
    }
    if (at < 0) {
      if (n++ == 0) out?.setAll(0, c);
      return n >= most;
    }
    final l = [for (var v = 1; v < 10; v++) if (can & (1 << v) != 0) v];
    if (r != null) l.shuffle(r);
    for (final v in l) {
      final b = 1 << v, y = at ~/ 9, x = at % 9, z = y ~/ 3 * 3 + x ~/ 3;
      c[at] = v;
      row[y] |= b;
      col[x] |= b;
      box[z] |= b;
      if (go()) return true;
      c[at] = 0;
      row[y] &= ~b;
      col[x] &= ~b;
      box[z] &= ~b;
    }
    return false;
  }

  go();
  return n;
}

/// A sudoku with one solution and about [clues] numbers given: (puzzle, solution).
(List<int>, List<int>) makeSudoku(math.Random r, int clues) {
  final full = List.filled(81, 0);
  solveSudoku(List.filled(81, 0), most: 1, out: full, r: r);
  final p = [...full], order = List.generate(41, (i) => i)..shuffle(r);
  var left = 81;
  for (final i in order) {
    if (left <= clues) break;
    final j = 80 - i, a = p[i], b = p[j];
    p[i] = p[j] = 0;
    if (solveSudoku(p) != 1) {
      p[i] = a;
      p[j] = b;
    } else {
      left -= i == j ? 1 : 2;
    }
  }
  return (p, full);
}

// ---------------------------------------------------------------- dominoes with conditions

enum DominoRule { none, sum, same, different, less, more }

class DominoArea {
  const DominoArea(this.cells, this.rule, this.n);
  final List<int> cells;
  final DominoRule rule;
  final int n;
  String get label => switch (rule) { DominoRule.sum => '$n', DominoRule.same => '=', DominoRule.different => '≠', DominoRule.less => '<$n', DominoRule.more => '>$n', _ => '' };

  /// Null while it can still go either way.
  bool? check(Map<int, int> at) {
    final v = [for (final c in cells) if (at[c] case final x?) x], full = v.length == cells.length, sum = v.fold(0, (a, b) => a + b);
    final bad = switch (rule) {
      DominoRule.sum => sum > n || (full && sum != n),
      DominoRule.same => v.toSet().length > 1,
      DominoRule.different => v.toSet().length < v.length,
      DominoRule.less => sum >= n,
      DominoRule.more => full && sum <= n,
      _ => false,
    };
    return bad ? false : full ? true : null;
  }
}

class DominoPuzzle {
  DominoPuzzle(this.width, this.height, this.cells, this.areas, this.tiles, this.solution);
  final int width, height;
  final Set<int> cells;
  final List<DominoArea> areas;
  final List<(int, int)> tiles;

  /// Where each tile goes: (cell of its first half, cell of its second).
  final List<(int, int)> solution;

  bool solved(Map<int, int> at) => at.length == cells.length && areas.every((a) => a.check(at) == true);

  static DominoPuzzle make(math.Random r, int count) {
    final w = count <= 5 ? 5 : count <= 8 ? 6 : 7, h = count <= 5 ? 4 : count <= 8 ? 5 : 6;
    List<int> near(int c) => [if (c % w > 0) c - 1, if (c % w < w - 1) c + 1, if (c >= w) c - w, if (c < w * (h - 1)) c + w];
    while (true) {
      // Grow a shape domino by domino, so the tiles always fit.
      final cells = <int>{}, places = <(int, int)>[];
      var start = w * (h ~/ 2) + w ~/ 2;
      while (places.length < count) {
        final edge = cells.isEmpty ? [start] : ({for (final c in cells) ...near(c)}..removeAll(cells)).toList();
        final a = edge[r.nextInt(edge.length)], to = near(a).where((c) => !cells.contains(c)).toList();
        if (to.isEmpty) {
          if (r.nextInt(30) == 0) break;
          continue;
        }
        final b = to[r.nextInt(to.length)];
        places.add((a, b));
        cells.addAll([a, b]);
      }
      if (places.length < count) continue;
      // The tiles: all different, like a real set.
      final set = [for (var a = 0; a < 7; a++) for (var b = a; b < 7; b++) r.nextBool() ? (a, b) : (b, a)]..shuffle(r);
      final tiles = set.take(count).toList(), at = <int, int>{};
      for (final (i, (a, b)) in places.indexed) {
        at[a] = tiles[i].$1;
        at[b] = tiles[i].$2;
      }
      // Areas: neighbours that share a condition.
      final left = {...cells}, areas = <DominoArea>[];
      while (left.isNotEmpty) {
        final first = (left.toList()..sort())[r.nextInt(left.length)], area = [first];
        left.remove(first);
        final same = r.nextInt(3) == 0, size = 1 + r.nextInt(4);
        while (area.length < size) {
          final to = [for (final c in area) ...near(c)].where((c) => left.contains(c) && (!same || at[c] == at[first])).toList();
          if (to.isEmpty) break;
          final c = to[r.nextInt(to.length)];
          area.add(c);
          left.remove(c);
        }
        final v = [for (final c in area) at[c]!], sum = v.fold(0, (a, b) => a + b), kinds = v.toSet().length;
        final rule = area.length == 1
            ? [DominoRule.sum, DominoRule.sum, if (v.first < 6) DominoRule.less, if (v.first > 0) DominoRule.more, DominoRule.none][r.nextInt(3 + (v.first < 6 && v.first > 0 ? 2 : 1))]
            : kinds == 1
                ? DominoRule.same
                : kinds == v.length && area.length > 2 && r.nextBool()
                    ? DominoRule.different
                    : DominoRule.sum;
        areas.add(DominoArea(area, rule, rule == DominoRule.less ? v.first + 1 + r.nextInt(2) : rule == DominoRule.more ? v.first - 1 : sum));
      }
      if (areas.where((a) => a.rule == DominoRule.none).length > 2) continue;
      final order = List.generate(count, (i) => i)..shuffle(r);
      return DominoPuzzle(w, h, cells, areas, [for (final i in order) tiles[i]], [for (final i in order) places[i]]);
    }
  }
}

// ---------------------------------------------------------------- tile match

/// A board of tiles with [layers] of pictures on each, where a pair can always
/// be found: every layer's picture is there an even number of times.
List<List<int>> makeTiles(math.Random r, int count, int layers, int kinds) {
  final out = List.generate(count, (_) => <int>[]);
  for (var k = 0; k < layers; k++) {
    final l = <int>[];
    while (l.length < count) {
      final v = r.nextInt(kinds);
      l.addAll([v, v]);
    }
    l.shuffle(r);
    for (var i = 0; i < count; i++) {
      out[i].add(l[i]);
    }
  }
  return out;
}
