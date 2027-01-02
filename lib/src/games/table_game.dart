// VALOWISH 46.0: the table games. Each one is an engine without a screen: whose
// turn it is, which moves there are, what a move does, and a bot that plays it.
//
// A game starts from a number (its seed) and goes on with moves, which are short
// texts. The same seed and the same moves give the same table on every device,
// so a match with friends only has to send the moves.
import 'dart:math' as math;

abstract class TableGame {
  TableGame(this.seats, int seed) : r = math.Random(seed);

  final int seats;

  /// Only for what happens in the game (dice, shuffles), never for bots: every
  /// device draws the same numbers.
  math.Random r;

  /// Everyone who can move now. Usually one; none when the game is over.
  List<int> get turns;
  bool get over;

  /// The moves a seat can make. Never empty for a seat in [turns].
  List<String> moves(int seat);

  /// Does a move. False when it isn't allowed, and then nothing changed.
  bool play(int seat, String m);

  /// How well each seat is doing; the highest wins. Counted when it's over.
  List<int> get scores;

  /// What a bot does.
  String bot(int seat, int level, math.Random r) {
    final l = moves(seat);
    return l[r.nextInt(l.length)];
  }

  /// A line about what just happened, or what to do.
  String note = '';

  /// The seats that won.
  List<int> get winners {
    final s = scores, top = s.reduce(math.max);
    return [for (var i = 0; i < seats; i++) if (s[i] == top) i];
  }

  /// Seconds for a turn in a match.
  int get turnSeconds => 40;
}

/// A game for two with everything in the open, where a bot can look ahead.
abstract class OpenGame extends TableGame {
  OpenGame(super.seats, super.seed);
  OpenGame clone();

  /// How good the table is for [seat].
  double value(int seat);
  int depth(int level) => const [1, 3, 5][level];

  @override
  String bot(int seat, int level, math.Random r) {
    final l = moves(seat);
    if (l.length == 1) return l.first;
    if (level == 0 && r.nextInt(3) == 0) return l[r.nextInt(l.length)];
    var best = l.first, top = -1e18, left = 9000;
    double look(OpenGame g, int d, double a, double b) {
      if (--left < 0 || d == 0 || g.over) {
        final v = g.value(seat);
        return g.over ? v + (v > 0 ? d : -d) : v;
      }
      final t = g.turns.first, mine = t == seat;
      var v = mine ? -1e18 : 1e18;
      for (final m in g.moves(t)) {
        final n = g.clone()..play(t, m);
        final x = look(n, d - 1, a, b);
        if (mine) {
          v = math.max(v, x);
          a = math.max(a, v);
        } else {
          v = math.min(v, x);
          b = math.min(b, v);
        }
        if (a >= b) break;
      }
      return v;
    }

    for (final m in [...l]..shuffle(r)) {
      final v = look(clone()..play(seat, m), depth(level) - 1, top, 1e18);
      if (v > top) {
        top = v;
        best = m;
      }
    }
    return best;
  }
}

/// A game on a board of squares for two.
abstract class GridGame extends OpenGame {
  GridGame(super.seats, super.seed, this.w, this.h) : at = List.filled(w * h, 0);
  final int w, h;

  /// 0 is empty; what the rest mean is up to the game.
  List<int> at;
  int turn = 0, last = -1;
  bool ended = false;
  @override
  bool get over => ended;
  @override
  List<int> get turns => ended ? const [] : [turn];
  bool on(int x, int y) => x >= 0 && y >= 0 && x < w && y < h;
}

/// A card: 0 to 51, by suit (clubs, diamonds, hearts, spades) and then by rank
/// (2 to ace).
int cardRank(int c) => c % 13;
int cardSuit(int c) => c ~/ 13;
const kCardRanks = ['2', '3', '4', '5', '6', '7', '8', '9', '10', 'J', 'Q', 'K', 'A'], kCardSuits = ['♣', '♦', '♥', '♠'];
String cardName(int c) => '${kCardRanks[cardRank(c)]}${kCardSuits[cardSuit(c)]}';
List<int> newDeck(math.Random r) => List.generate(52, (i) => i)..shuffle(r);
