// 14.0: Minigames data: level, XP, coins (just for fun, no real value), day
// streak, per-game stats, Quiz Show and Taste Sync history. Synced with the
// VALOWISH account as `minigames`.
import 'dart:math' as math;

import 'app_data.dart';
import 'json_util.dart';

class MiniStats {
  MiniStats(this.d);
  final AppData d;

  Map<String, dynamic> get raw => Map<String, dynamic>.from(asMap(d.db['minigames']));
  void _put(Map<String, dynamic> m) {
    d.db['minigames'] = m;
    d.save();
  }

  int get xp => (raw['xp'] as num?)?.toInt() ?? 0;
  int get coins => (raw['coins'] as num?)?.toInt() ?? 0;
  int get level => levelFor(xp);
  static int levelFor(int xp) => math.sqrt(xp / 40).floor() + 1;
  static int xpFor(int level) => 40 * (level - 1) * (level - 1);
  double get levelProgress {
    final a = xpFor(level), b = xpFor(level + 1);
    return ((xp - a) / (b - a)).clamp(0, 1).toDouble();
  }

  int get streak {
    final s = asMap(raw['streak']);
    final last = '${s['day'] ?? ''}';
    final today = _day(DateTime.now()), yesterday = _day(DateTime.now().subtract(const Duration(days: 1)));
    return last == today || last == yesterday ? (s['n'] as num?)?.toInt() ?? 0 : 0;
  }

  static String _day(DateTime t) => '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
  static String today() => _day(DateTime.now());

  Map<String, dynamic> game(String id) => Map<String, dynamic>.from(asMap(asMap(raw['games'])[id]));
  List<Map<String, dynamic>> get coinLog => [for (final x in asList(raw['coinLog'])) if (x is Map) Map<String, dynamic>.from(x)];

  /// Seconds left before this game gives XP and coins again.
  int cooldownLeft(String id) {
    final last = DateTime.tryParse('${game(id)['rewardAt'] ?? ''}');
    if (last == null) return 0;
    final left = 120 - DateTime.now().difference(last).inSeconds;
    return left > 0 ? left : 0;
  }

  /// Saves a finished run. Returns what it earned (nothing during the cooldown).
  ({int xp, int coins, bool best, bool cooldown}) record(String id, {required int score, int right = 0, int total = 0, String title = ''}) {
    final m = raw;
    final games = Map<String, dynamic>.from(asMap(m['games']));
    final g = Map<String, dynamic>.from(asMap(games[id]));
    final oldBest = (g['best'] as num?)?.toInt() ?? 0;
    final isBest = score > oldBest;
    final cd = cooldownLeft(id) > 0;
    final gainXp = cd ? 0 : 10 + score * 4;
    final gainCoins = cd ? 0 : (score * 2 + (isBest ? 10 : 0)).clamp(0, 200).toInt();
    g['best'] = math.max(oldBest, score);
    g['plays'] = ((g['plays'] as num?) ?? 0) + 1;
    g['right'] = ((g['right'] as num?) ?? 0) + right;
    g['total'] = ((g['total'] as num?) ?? 0) + total;
    g['last'] = DateTime.now().toUtc().toIso8601String();
    if (!cd) g['rewardAt'] = DateTime.now().toUtc().toIso8601String();
    games[id] = g;
    m['games'] = games;
    m['xp'] = xp + gainXp;
    m['coins'] = coins + gainCoins;
    if (gainCoins > 0) {
      m['coinLog'] = [
        {'at': DateTime.now().toUtc().toIso8601String(), 'n': gainCoins, 'why': title.isEmpty ? id : title},
        ...coinLog,
      ].take(80).toList();
    }
    final st = asMap(m['streak']);
    final t = today();
    if (st['day'] != t) {
      final yesterday = _day(DateTime.now().subtract(const Duration(days: 1)));
      m['streak'] = {'day': t, 'n': st['day'] == yesterday ? ((st['n'] as num?) ?? 0) + 1 : 1};
    }
    _put(m);
    return (xp: gainXp, coins: gainCoins, best: isBest, cooldown: cd);
  }

  /// Saves any other part (daily, quiz, taste…).
  Map<String, dynamic> part(String k) => Map<String, dynamic>.from(asMap(raw[k]));
  void putPart(String k, Map<String, dynamic> v) {
    final m = raw;
    m[k] = v;
    _put(m);
  }
}

/// A random generator that gives everyone the same numbers on the same day.
math.Random seededFor(String key) {
  var h = 0;
  for (final c in key.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return math.Random(h);
}

String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

int _lev(String a, String b) {
  final dp = List.generate(a.length + 1, (i) => List<int>.filled(b.length + 1, 0));
  for (var i = 0; i <= a.length; i++) {
    dp[i][0] = i;
  }
  for (var j = 0; j <= b.length; j++) {
    dp[0][j] = j;
  }
  for (var i = 1; i <= a.length; i++) {
    for (var j = 1; j <= b.length; j++) {
      dp[i][j] = [dp[i - 1][j] + 1, dp[i][j - 1] + 1, dp[i - 1][j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1)].reduce(math.min);
    }
  }
  return dp[a.length][b.length];
}

/// Typed answer check: case and punctuation don't matter, and small typos are
/// allowed when [typos] is on (1 letter for short words, 2 for longer).
bool answerMatches(String typed, String answer, {bool typos = true, List<String> aka = const []}) {
  final t = _norm(typed);
  if (t.isEmpty) return false;
  for (final a in [answer, ...aka]) {
    final n = _norm(a);
    if (t == n) return true;
    if (typos && _lev(t, n) <= (n.length <= 5 ? 1 : 2)) return true;
  }
  return false;
}

const kQuizRanks = [(0, 'Rookie'), (10, 'Iron mind'), (25, 'Bronze brain'), (50, 'Silver scholar'), (90, 'Gold guru'), (150, 'Platinum pro'), (250, 'Diamond know-it-all'), (400, 'Immortal'), (600, 'Radiant')];
String quizRank(int solved) => kQuizRanks.lastWhere((r) => solved >= r.$1).$2;
