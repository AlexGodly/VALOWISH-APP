// VALOWISH 45.0: a match where everyone is in the same round: one coin flip,
// one roulette table, one crash, the same question, the same targets.
//
// What comes up is worked out from the match's number on every device, so only
// what people do is sent: their bet, their answer, the target they hit. Nothing
// is stored anywhere.
import 'dart:math' as math;

/// The gambling games that can be played at one table.
const kTogetherGames = {'coin', 'dice', 'roulette', 'crash', 'lucky', 'hilo', 'blackjack'};

/// The question games, all of them.
const kTogetherQuiz = {'ability', 'agentGuess', 'kitMaster', 'kitCheck', 'recon', 'higher', 'bundle', 'tier', 'fireRate', 'emoji', 'silhouette', 'skinZoom', 'buddyName', 'agentBio', 'abilityQuote', 'rankBadge', 'higherRank'};

/// Whether a game ('mini:x', 'gamble:x') can be played in the same round.
bool canTogether(String key) => key.startsWith('gamble:') ? kTogetherGames.contains(key.substring(7)) : key == 'mini:range' || (key.startsWith('mini:') && kTogetherQuiz.contains(key.substring(5)));

/// Where the chips come from.
const kTgBanks = [
  ('house', 'Against the house', 'One table. You bet what you want, the house pays'),
  ('pot', 'Against each other', 'Everyone puts in the same, the best pick takes it'),
];

enum TgPhase { bet, lock, play, rest, over }

class TgRound {
  const TgRound(this.i, this.start, this.bet, this.lock, this.play, this.rest);

  /// Milliseconds from the start of the match, then how long each part takes.
  final int i, start, bet, lock, play, rest;
  int get locked => start + bet;
  int get shown => locked + lock;
  int get done => shown + play;
  int get end => done + rest;
}

/// What someone did in a round.
class TgMove {
  TgMove(this.pick, this.amount, [this.at = 0]);
  String pick;
  int amount, at;

  /// Crash: where they got out (0: still in). Blackjack: cards taken, and standing.
  double out = 0;
  int hits = 0;
  bool stand = false;
}

const kTgReds = {1, 3, 5, 7, 9, 12, 14, 16, 18, 19, 21, 23, 25, 27, 30, 32, 34, 36};
const _wheel = [0, 32, 15, 19, 4, 21, 2, 25, 17, 34, 6, 27, 13, 36, 11, 30, 8, 23, 10, 5, 24, 16, 33, 1, 20, 14, 31, 9, 22, 18, 29, 7, 28, 12, 35, 3, 26];

/// A blackjack hand's worth. Cards are 2 to 14 (14: an ace).
int tgTotal(List<int> h) {
  var t = 0, aces = 0;
  for (final c in h) {
    if (c == 14) aces++;
    t += c == 14 ? 11 : math.min(10, c);
  }
  while (t > 21 && aces > 0) {
    t -= 10;
    aces--;
  }
  return t;
}

/// One table or one quiz.
class TgTable {
  TgTable({required this.game, required this.seed, required this.players, required this.me, required this.start, this.bank = 'house', this.level = 1}) {
    for (final p in players.where(_bot)) {
      botChips[p] = start;
    }
    var t = 0;
    for (var i = 0; i < 40; i++) {
      final r = _plan(i, t);
      if (quiz ? i >= 10 : r.end > 185000) break;
      rounds.add(r);
      t = r.end;
    }
  }

  /// 'coin', 'roulette', or a question game's id.
  final String game, me, bank;
  final int seed, start, level;
  final List<String> players;
  final List<TgRound> rounds = [];
  final Map<int, Map<String, TgMove>> moves = {};

  /// The bots' chips or points; everyone else sends their own.
  final Map<String, int> botChips = {};

  /// What a round did to everyone, once it is over.
  final Map<int, Map<String, int>> results = {};

  /// Against each other: what nobody won yet.
  int carry = 0;
  int _settled = 0, _botted = -1;

  bool get quiz => kTogetherQuiz.contains(game);
  bool get pot => !quiz && bank == 'pot';
  int get length => rounds.last.end;
  static bool _bot(String p) => p.startsWith('bot:');

  math.Random rng(int round, [int salt = 0]) => math.Random((seed ^ (round * 7919 + salt * 104729 + 13)) & 0x3FFFFFFF);

  TgRound _plan(int i, int t) => switch (game) {
        'coin' => TgRound(i, t, 9000, 1000, 2400, 3400),
        'dice' => TgRound(i, t, 9000, 1000, 2000, 3400),
        'roulette' => TgRound(i, t, 12000, 1000, 5200, 3800),
        'lucky' => TgRound(i, t, 10000, 1000, 2200, 3600),
        'hilo' => TgRound(i, t, 8000, 1000, 900, 3200),
        'crash' => TgRound(i, t, 8000, 1000, flight(crashAt(i)) + 900, 2800),
        'blackjack' => TgRound(i, t, 9000, 1000, 12000, 4500),
        _ => TgRound(i, t, 12000, 500, 0, 3500),
      };

  // ---------------------------------------------------------------- what comes up

  bool heads(int r) => rng(r).nextBool();
  int die(int r) => rng(r).nextInt(6) + 1;
  int spin(int r) => rng(r).nextInt(37);
  int ball(int r) => rng(r).nextInt(100) + 1;

  /// Hi-Lo: the card on the table in round [r]; the next round's is what comes.
  int card(int r) => rng(r, 5).nextInt(13) + 2;
  double crashAt(int r) {
    final u = rng(r).nextDouble();
    return ((u < 0.03 ? 1.0 : (0.97 / (1 - u)).clamp(1.0, 15.0)) * 100).floor() / 100;
  }

  /// Crash: the multiplier after [ms], and how long it takes to get to one.
  static double climb(int ms) => math.exp(0.0002 * math.max(0, ms));
  static int flight(double m) => (math.log(math.max(1, m)) / 0.0002).round();

  /// Blackjack: someone's cards, or the dealer's ('').
  List<int> hand(int r, String who, int n) {
    final x = rng(r, who.isEmpty ? 1 : players.indexOf(who) + 2);
    return [for (var k = 0; k < n; k++) x.nextInt(13) + 2];
  }

  List<int> dealer(int r) {
    var n = 2;
    while (tgTotal(hand(r, '', n)) < 17) {
      n++;
    }
    return hand(r, '', n);
  }

  /// What everyone puts in, when they play against each other.
  int ante(int r) => 500 * (1 + r ~/ 3);

  // ---------------------------------------------------------------- where we are

  TgRound? at(int ms) {
    for (final r in rounds) {
      if (ms < r.end) return r;
    }
    return null;
  }

  TgPhase phase(int ms) {
    final r = at(ms);
    if (r == null) return TgPhase.over;
    return ms < r.locked ? TgPhase.bet : ms < r.shown ? TgPhase.lock : ms < r.done ? TgPhase.play : TgPhase.rest;
  }

  TgMove? move(int r, [String? who]) => moves[r]?[who ?? me];

  /// Someone's move. A bet that comes after the cards are open doesn't count.
  void on(Map j, int ms) {
    final who = '${j['u'] ?? ''}', r = (j['r'] as num?)?.toInt() ?? -1;
    if (!players.contains(who) || who == me || r < 0 || r >= rounds.length || r < _settled) return;
    final l = moves[r] ??= {}, p = j['p'];
    if (p != null) {
      if (l.containsKey(who) || ms > rounds[r].shown + 800) return;
      l[who] = TgMove('$p', (j['a'] as num?)?.toInt() ?? 0, (j['t'] as num?)?.toInt() ?? 0);
      return;
    }
    final m = l[who];
    if (m == null) return;
    if (j['o'] is num) m.out = (j['o'] as num).toDouble();
    if (j['h'] is num) m.hits = (j['h'] as num).toInt().clamp(0, 9);
    if (j['s'] == true) m.stand = true;
  }

  /// The bots make up their minds when the bets close.
  void _bots(int r, int ms) {
    if (_botted >= r || ms < rounds[r].locked) return;
    _botted = r;
    for (final b in players.where(_bot)) {
      final x = rng(r, 100 + players.indexOf(b)), l = moves[r] ??= {};
      if (quiz) {
        final right = x.nextDouble() < const [0.45, 0.65, 0.85][level.clamp(0, 2)];
        l[b] = TgMove(right ? '+' : '-', 0, 2500 + x.nextInt(8000));
        continue;
      }
      final has = botChips[b] ?? 0;
      if (has < 100) continue;
      final bet = pot ? math.min(has, ante(r)) : math.max(100, (has * (0.05 + x.nextDouble() * 0.2)) ~/ 100 * 100);
      final m = TgMove(
          switch (game) {
            'coin' => x.nextBool() ? 'heads' : 'tails',
            'dice' => pot ? 'n${x.nextInt(6) + 1}' : const ['odd', 'even', 'low', 'high'][x.nextInt(4)],
            'roulette' => pot ? 'n${x.nextInt(37)}' : const ['red', 'black', 'odd', 'even', 'low', 'high'][x.nextInt(6)],
            'lucky' => 'n${x.nextInt(100) + 1}',
            'hilo' => card(r) < 8 || (card(r) == 8 && x.nextBool()) ? 'high' : 'low',
            _ => 'in',
          },
          bet);
      if (game == 'crash') {
        final want = 1.1 + x.nextDouble() * x.nextDouble() * const [6.0, 4.0, 3.0][level.clamp(0, 2)];
        if (want < crashAt(r)) m.out = (want * 100).floor() / 100;
      }
      if (game == 'blackjack') {
        while (tgTotal(hand(r, b, 2 + m.hits)) < 16) {
          m.hits++;
        }
        m.stand = true;
      }
      l[b] = m;
      botChips[b] = has - bet;
    }
  }

  // ---------------------------------------------------------------- who wins

  /// Against the house: what a bet gives back.
  int pays(int r, String who) {
    final m = moves[r]?[who];
    if (m == null) return 0;
    final n = int.tryParse(m.pick.startsWith('n') ? m.pick.substring(1) : '') ?? -1;
    double k;
    switch (game) {
      case 'coin':
        k = (m.pick == 'heads') == heads(r) ? 2 : 0;
      case 'dice':
        final d = die(r);
        k = n > 0 ? (d == n ? 5.7 : 0) : (switch (m.pick) { 'odd' => d.isOdd, 'even' => d.isEven, 'low' => d < 4, _ => d > 3 } ? 1.95 : 0);
      case 'roulette':
        final d = spin(r);
        k = n >= 0
            ? (d == n ? 36 : 0)
            : d == 0
                ? 0
                : switch (m.pick) {
                    'red' => kTgReds.contains(d),
                    'black' => !kTgReds.contains(d),
                    'odd' => d.isOdd,
                    'even' => d.isEven,
                    'low' => d <= 18,
                    'high' => d >= 19,
                    'dozen1' => d <= 12,
                    'dozen2' => d > 12 && d <= 24,
                    'dozen3' => d > 24,
                    'col1' => d % 3 == 1,
                    'col2' => d % 3 == 2,
                    _ => d % 3 == 0,
                  }
                    ? (m.pick.startsWith('dozen') || m.pick.startsWith('col') ? 3 : 2)
                    : 0;
      case 'lucky':
        final off = (ball(r) - n).abs();
        k = off == 0 ? 40 : off <= 3 ? 5 : off <= 10 ? 1.5 : 0;
      case 'hilo':
        final a = card(r), b = card(r + 1);
        k = (m.pick == 'high' ? b > a : b < a) ? hiloPays(a, m.pick == 'high') : 0;
      case 'crash':
        k = m.out > 1 && m.out <= crashAt(r) ? m.out : 0;
      default:
        final mine = hand(r, who, 2 + m.hits), t = tgTotal(mine), d = dealer(r), dt = tgTotal(d);
        final natural = t == 21 && mine.length == 2;
        k = t > 21 ? 0 : natural && !(dt == 21 && d.length == 2) ? 2.5 : dt > 21 || t > dt ? 2 : t == dt ? 1 : 0;
    }
    return (m.amount * k).round();
  }

  /// Hi-Lo: fairer odds for a harder call.
  static double hiloPays(int card, bool high) {
    final n = high ? 14 - card : card - 2;
    return n <= 0 ? 0 : math.max(1.05, (0.95 * 13 / n * 100).floor() / 100);
  }

  /// Against each other: how good a pick was, the lowest wins (null: out).
  double? _off(int r, String who) {
    final m = moves[r]![who]!, n = int.tryParse(m.pick.startsWith('n') ? m.pick.substring(1) : '') ?? -1;
    switch (game) {
      case 'coin':
        return (m.pick == 'heads') == heads(r) ? 0 : null;
      case 'dice':
        return (die(r) - n).abs().toDouble();
      case 'roulette':
        final k = (_wheel.indexOf(spin(r)) - _wheel.indexOf(n)).abs();
        return math.min(k, 37 - k).toDouble();
      case 'lucky':
        return (ball(r) - n).abs().toDouble();
      case 'hilo':
        return (m.pick == 'high' ? card(r + 1) > card(r) : card(r + 1) < card(r)) ? 0 : null;
      case 'crash':
        return m.out > 1 && m.out <= crashAt(r) ? -m.out : null;
      default:
        final h = hand(r, who, 2 + m.hits), t = tgTotal(h);
        return t > 21 ? null : -(t + (t == 21 && h.length == 2 ? 0.5 : 0.0));
    }
  }

  List<String> winners(int r) {
    final l = moves[r] ?? const {};
    final off = {for (final p in l.keys) if (_off(r, p) case final x?) p: x};
    if (off.isEmpty) return const [];
    final best = off.values.reduce(math.min);
    return [for (final p in players) if (off[p] == best) p];
  }

  /// A right answer: 100, and up to 100 more the faster it came.
  int points(TgMove m) => m.pick.startsWith('+') ? 100 + (100 * (1 - m.at / rounds.first.bet).clamp(0.0, 1.0)).round() : 0;

  /// Goes on to [ms]: closes the bets and pays what is over. Answers what came
  /// back to you: chips, or points.
  int step(int ms) {
    var mine = 0;
    while (_settled < rounds.length) {
      final r = _settled, x = rounds[r];
      _bots(r, ms);
      if (ms < x.done) break;
      _settled++;
      final l = moves[r] ?? const <String, TgMove>{};
      final back = <String, int>{};
      if (quiz) {
        for (final e in l.entries) {
          back[e.key] = points(e.value);
        }
      } else if (pot) {
        final all = carry + l.values.fold<int>(0, (a, m) => a + m.amount), w = winners(r);
        carry = w.isEmpty ? all : 0;
        for (final p in l.keys) {
          back[p] = w.contains(p) ? all ~/ w.length : 0;
        }
      } else {
        for (final p in l.keys) {
          back[p] = pays(r, p);
        }
      }
      results[r] = {for (final e in back.entries) e.key: quiz ? e.value : e.value - l[e.key]!.amount};
      for (final e in back.entries) {
        if (_bot(e.key)) botChips[e.key] = (botChips[e.key] ?? 0) + e.value;
      }
      mine += back[me] ?? 0;
    }
    return mine;
  }
}

/// A target everyone sees: where it is (0 to 1 both ways), and when.
typedef TgTarget = ({double x, double y, int born, int face});

/// The Shooting Range with the same targets for everyone: the first shot has it.
class TgRange {
  TgRange({required int seed, required this.players, required this.me, int level = 1}) {
    final r = math.Random(seed & 0x3FFFFFFF);
    var t = 400;
    double lx = 0.5, ly = 0.5;
    while (t < length - life) {
      // Never right on top of the last one.
      var x = 0.5, y = 0.5;
      for (var k = 0; k < 8; k++) {
        x = 0.1 + r.nextDouble() * 0.8;
        y = 0.12 + r.nextDouble() * 0.76;
        if ((x - lx).abs() + (y - ly).abs() > 0.35) break;
      }
      lx = x;
      ly = y;
      targets.add((x: x, y: y, born: t, face: r.nextInt(1000)));
      t += 520 + r.nextInt(300);
    }
    for (final b in players.where(TgTable._bot)) {
      final x = math.Random((seed ^ (players.indexOf(b) * 7919 + 77)) & 0x3FFFFFFF);
      for (var i = 0; i < targets.length; i++) {
        if (x.nextDouble() < const [0.3, 0.5, 0.7][level.clamp(0, 2)]) _botShots.add((targets[i].born + const [1100, 900, 700][level.clamp(0, 2)] + x.nextInt(1000), i, b, x.nextDouble() < 0.3));
      }
    }
    _botShots.sort((a, b) => a.$1.compareTo(b.$1));
  }
  static const length = 60000, life = 2400;
  final List<String> players;
  final String me;
  final List<TgTarget> targets = [];

  /// Who has a target, when they shot it, and whether it was a headshot.
  final Map<int, (int, String, bool)> taken = {};
  final List<(int, int, String, bool)> _botShots = [];
  int _b = 0;

  /// The same millisecond: the one whose name comes first.
  void claim(int i, int t, String who, bool head) {
    if (i < 0 || i >= targets.length || !players.contains(who) || t < targets[i].born || t > targets[i].born + life) return;
    final now = taken[i];
    if (now == null || t < now.$1 || (t == now.$1 && who.compareTo(now.$2) < 0)) taken[i] = (t, who, head);
  }

  void step(int ms) {
    while (_b < _botShots.length && _botShots[_b].$1 <= ms) {
      final s = _botShots[_b++];
      claim(s.$2, s.$1, s.$3, s.$4);
    }
  }

  int score(String who) => taken.values.fold(0, (a, x) => a + (x.$2 == who ? (x.$3 ? 2 : 1) : 0));

  /// How big a target is at [ms] (0: gone).
  double scale(int i, int ms) {
    final a = (ms - targets[i].born) / life;
    if (a < 0 || a > 1 || (taken[i]?.$1 ?? ms + 1) <= ms) return 0;
    return a < 0.12 ? a / 0.12 : a > 0.7 ? (1 - a) / 0.3 : 1;
  }
}
