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

  /// XP is on VALORANT's scale since 14.1.2 (a match gives its real XP), so
  /// older saves (without xp100) are multiplied by 100 when read.
  int get xp {
    final v = (raw['xp'] as num?) ?? 0;
    return (raw['xp100'] == true ? v : v * 100).toInt();
  }
  int get coins => (raw['coins'] as num?)?.toInt() ?? 0;
  int get level => levelFor(xp);
  static int levelFor(int xp) => math.sqrt(xp / 4000).floor() + 1;
  static int xpFor(int level) => 4000 * (level - 1) * (level - 1);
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
    // XP has no cooldown or limit; only WishCoins wait between runs.
    final gainXp = (10 + score * 4) * 100;
    // 14.1: coins buy collectible cards, so runs pay more.
    var gainCoins = cd ? 0 : (5 + score * 3 + (isBest ? 15 : 0)).clamp(0, 60).toInt();
    final oldLevel = level;
    final newLevel = levelFor(xp + gainXp);
    final levelBonus = newLevel > oldLevel ? levelReward(newLevel) : 0;
    gainCoins += levelBonus;
    g['best'] = math.max(oldBest, score);
    g['plays'] = ((g['plays'] as num?) ?? 0) + 1;
    g['right'] = ((g['right'] as num?) ?? 0) + right;
    g['total'] = ((g['total'] as num?) ?? 0) + total;
    g['last'] = DateTime.now().toUtc().toIso8601String();
    if (!cd) g['rewardAt'] = DateTime.now().toUtc().toIso8601String();
    games[id] = g;
    m['games'] = games;
    m['xp'] = xp + gainXp;
    m['xp100'] = true;
    m['coins'] = coins + gainCoins;
    if (gainCoins > 0) {
      m['coinLog'] = [
        {'at': DateTime.now().toUtc().toIso8601String(), 'n': gainCoins, 'why': '${title.isEmpty ? id : title}${levelBonus > 0 ? ' + level $newLevel bonus' : ''}'},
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

  /// Coins for reaching a level: 50 per level, up to 1,000.
  static int levelReward(int level) => math.min(1000, 50 * level);

  void _log(Map<String, dynamic> m, int n, String why) {
    m['coinLog'] = [
      {'at': DateTime.now().toUtc().toIso8601String(), 'n': n, 'why': why},
      ...coinLog,
    ].take(120).toList();
  }

  /// Adds WishCoins, and [xp] XP: every way to earn WishCoins also gives XP
  /// of its own (14.1.2). Reaching a new level adds its WishCoin bonus.
  void earn(int n, String why, {int xp = 0}) {
    if (n <= 0 && xp <= 0) return;
    final m = raw;
    var add = n;
    var note = why;
    if (xp > 0) {
      final before = levelFor(this.xp), after = levelFor(this.xp + xp);
      m['xp'] = this.xp + xp;
      m['xp100'] = true;
      if (after > before) {
        final bonus = levelReward(after);
        add += bonus;
        note = '$why + level $after bonus';
      }
    }
    m['coins'] = coins + add;
    m['earned'] = ((m['earned'] as num?) ?? 0) + add;
    if (add > 0) _log(m, add, note);
    _put(m);
  }

  /// Spends coins; false (and nothing changes) when there aren't enough.
  bool spend(int n, String why) {
    if (n < 0 || coins < n) return false;
    final m = raw;
    m['coins'] = coins - n;
    m['spent'] = ((m['spent'] as num?) ?? 0) + n;
    _log(m, -n, why);
    _put(m);
    return true;
  }

  int get earned => (raw['earned'] as num?)?.toInt() ?? 0;
  int get spent => (raw['spent'] as num?)?.toInt() ?? 0;

  /// App use: 2 coins every 5 minutes, up to 24 a day.
  static int _minutes = 0;
  static const kUsageCoins = 2, kUsageCap = 24, kUsageXp = 500;
  int usageToday() {
    final u = asMap(raw['usage']);
    return u['day'] == today() ? (u['n'] as num?)?.toInt() ?? 0 : 0;
  }

  void usageMinute() {
    _minutes++;
    if (_minutes % 5 != 0) return;
    final got = usageToday();
    if (got >= kUsageCap) {
      // WishCoins for app use stop at the daily cap; XP keeps coming.
      final m = raw;
      m['xp'] = xp + kUsageXp;
      m['xp100'] = true;
      _put(m);
      return;
    }
    final m = raw;
    m['usage'] = {'day': today(), 'n': got + kUsageCoins};
    m['xp'] = xp + kUsageXp;
    m['xp100'] = true;
    m['coins'] = coins + kUsageCoins;
    m['earned'] = ((m['earned'] as num?) ?? 0) + kUsageCoins;
    // Grouped into one line per day in the history.
    final log = coinLog;
    if (log.isNotEmpty && log.first['why'] == 'Using VALOWISH' && '${log.first['at']}'.startsWith(today())) {
      log.first['n'] = ((log.first['n'] as num?) ?? 0) + kUsageCoins;
      m['coinLog'] = log;
    } else {
      _log(m, kUsageCoins, 'Using VALOWISH');
    }
    _put(m);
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
