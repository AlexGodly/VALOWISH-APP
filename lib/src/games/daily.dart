// VALOWISH 46.0: the daily puzzles: the same one for everyone each day, a streak
// for each game, and the puzzle you are in the middle of.
import 'dart:math' as math;

import '../data/json_util.dart';
import '../data/minigames.dart';

/// The day of a puzzle, counted from VALOWISH 46. It changes at midnight.
int dayNumber([DateTime? at]) {
  final t = at ?? DateTime.now();
  return DateTime.utc(t.year, t.month, t.day).difference(DateTime.utc(2027, 1, 1)).inDays;
}

/// A well spread number for a day and a game, the same on every device.
int daySeed(String game, int day) {
  var h = 2166136261;
  for (final c in '$game/$day'.codeUnits) {
    h = ((h ^ c) * 403) & 0x3fffffff;
  }
  return h ^ (h >> 13);
}

class Dailies {
  Dailies(this.st);
  final MiniStats st;
  static const _part = 'dailies';

  Map<String, dynamic> of(String game) => Map<String, dynamic>.from(asMap(st.part(_part)[game]));
  void _put(String game, Map<String, dynamic> v) => st.putPart(_part, {...st.part(_part), game: v});

  bool done(String game, [int? day]) => of(game)['done'] == (day ?? dayNumber());
  int score(String game) => (of(game)['score'] as num?)?.toInt() ?? 0;
  bool won(String game) => of(game)['won'] == true;

  /// Days in a row, still alive until tomorrow ends.
  int streak(String game) {
    final m = of(game), last = (m['done'] as num?)?.toInt() ?? -9;
    return dayNumber() - last <= 1 ? (m['streak'] as num?)?.toInt() ?? 0 : 0;
  }

  int best(String game) => (of(game)['best'] as num?)?.toInt() ?? 0;
  int played(String game) => (of(game)['played'] as num?)?.toInt() ?? 0;
  int wins(String game) => (of(game)['wins'] as num?)?.toInt() ?? 0;

  /// Where you are in today's puzzle.
  Map<String, dynamic>? open(String game) {
    final m = of(game);
    return m['day'] == dayNumber() && m['state'] is Map ? Map<String, dynamic>.from(m['state'] as Map) : null;
  }

  void keep(String game, Map<String, dynamic> state) => _put(game, {...of(game), 'day': dayNumber(), 'state': state});

  /// What finishing today pays, for a score of 0 to 100.
  static int pay(int score, int streak) => 400 + score * 8 + math.min(10, math.max(0, streak - 1)) * 100;

  /// Today's puzzle is over. Returns the WishCoins it paid, 0 when it was over already.
  int finish(String game, String title, {required int score, required bool won}) {
    if (done(game)) return 0;
    final day = dayNumber(), m = of(game), s = (m['done'] as num?)?.toInt() == day - 1 ? ((m['streak'] as num?)?.toInt() ?? 0) + 1 : 1;
    _put(game, {
      ...m,
      'done': day,
      'day': day,
      'score': score,
      'won': won,
      'streak': s,
      'best': math.max((m['best'] as num?)?.toInt() ?? 0, s),
      'played': ((m['played'] as num?)?.toInt() ?? 0) + 1,
      'wins': ((m['wins'] as num?)?.toInt() ?? 0) + (won ? 1 : 0),
    });
    final coins = pay(score, s), before = st.coins;
    st.earn(coins, '$title, daily', xp: 3000 + score * 60);
    return st.coins - before;
  }
}
