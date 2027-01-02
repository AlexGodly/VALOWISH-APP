// 14.0: Minigames data: level, XP, coins (just for fun, no real value), day
// streak, per-game stats, Quiz Show and Taste Sync history. Synced with the
// VALOWISH account as `minigames`.
import 'dart:math' as math;

import 'app_data.dart';
import 'json_util.dart';

class MiniStats {
  MiniStats(this.d);
  final AppData d;

  /// Minigames, WishCoins and cards belong to the VALOWISH account (14.1.5),
  /// the same on every Riot profile, so they live on the root, not the profile.
  Map<String, dynamic> get raw {
    accountGameData(d);
    return Map<String, dynamic>.from(asMap(d.root['minigames']));
  }

  void _put(Map<String, dynamic> m) {
    d.root['minigames'] = m;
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

  /// 14.1.4: each game pays WishCoins for a few runs a day (Quiz Show: answers);
  /// after that runs still give XP and count for bests, without limit.
  static const kPaidRuns = 5, kQuizPaid = 15, kBoostCoins = 150, kBoostRuns = 2, kBoostDays = 7, kBoostsPerDay = 2;

  /// Extra minigame cap bought with WishCoins: each adds 2 paid runs on every
  /// game for 7 days.
  List<Map<String, dynamic>> get boosts => [
        for (final b in asList(raw['gameBoosts']))
          if (b is Map && '${b['until']}'.compareTo(today()) >= 0) Map<String, dynamic>.from(b),
      ];
  int get boostsBoughtToday => boosts.where((b) => b['bought'] == today()).length;

  int capFor(String id) => (id == 'quiz' ? kQuizPaid : id == 'daily' ? 1 : kPaidRuns) + (id == 'daily' ? 0 : boosts.length * kBoostRuns);
  int paidToday(String id) {
    final g = game(id);
    return g['paidDay'] == today() ? (g['paidN'] as num?)?.toInt() ?? 0 : 0;
  }

  // 18.0.1: no cap on minigame coins (the Daily five stays once a day: it's the same puzzle).
  int paidLeft(String id) => id == 'daily' ? math.max(0, 1 - paidToday(id)) : 999;

  String? buyBoost() {
    if (boostsBoughtToday >= kBoostsPerDay) return 'You can buy $kBoostsPerDay extra minigame caps a day. More tomorrow.';
    if (!spend(kBoostCoins, 'Extra minigame cap (7 days)')) return 'An extra minigame cap costs $kBoostCoins WishCoins.';
    final m = raw;
    final until = _day(DateTime.now().add(const Duration(days: kBoostDays - 1)));
    m['gameBoosts'] = [...boosts, {'until': until, 'bought': today()}];
    _put(m);
    return null;
  }

  /// Saves a finished run. Returns what it earned (no WishCoins past the day's cap).
  ({int xp, int coins, bool best, bool cooldown}) record(String id, {required int score, int right = 0, int total = 0, String title = '', int? pay}) {
    final m = raw;
    final games = Map<String, dynamic>.from(asMap(m['games']));
    final g = Map<String, dynamic>.from(asMap(games[id]));
    final oldBest = (g['best'] as num?)?.toInt() ?? 0;
    final isBest = score > oldBest;
    final cd = paidLeft(id) <= 0;
    // XP has no limit; only WishCoins stop at the game's daily cap.
    // 46.0: games that count in hundreds say what their score is worth.
    final worth = pay ?? score;
    final gainXp = (10 + worth * 4) * 100;
    // 14.1: coins buy collectible cards, so runs pay more.
    // 18.0: minigames pay more.
    var gainCoins = cd ? 0 : (25 + worth * 12 + (isBest ? 75 : 0)).toInt();
    final oldLevel = level;
    final newLevel = levelFor(xp + gainXp);
    final levelBonus = newLevel > oldLevel ? levelReward(newLevel) : 0;
    gainCoins += levelBonus;
    g['best'] = math.max(oldBest, score);
    g['plays'] = ((g['plays'] as num?) ?? 0) + 1;
    g['right'] = ((g['right'] as num?) ?? 0) + right;
    g['total'] = ((g['total'] as num?) ?? 0) + total;
    g['last'] = DateTime.now().toUtc().toIso8601String();
    if (!cd) {
      g['paidN'] = paidToday(id) + 1;
      g['paidDay'] = today();
    }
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
  /// 17.0: WishCoins moving between players (trades, gifts): no XP, no
  /// streak multiplier, just the coins. False when there aren't enough.
  bool transfer(int delta, String why) {
    if (delta == 0) return true;
    if (delta < 0 && coins < -delta) return false;
    final m = raw;
    m['coins'] = coins + delta;
    _log(m, delta, why);
    _put(m);
    return true;
  }

  /// 17.0 perks bought with WishCoins for 7 days: 'quicksell' (7,000, sell
  /// cards instantly instead of on the market) and 'bountyquick' (1,000, quick
  /// price buttons in Bounty Hunter).
  static const kPerks = {'quicksell': ('Quick sell', 7000), 'bountyquick': ('Bounty Hunter quick prices', 1000)};
  DateTime? perkUntil(String k) => DateTime.tryParse('${asMap(raw['perks'])[k] ?? ''}');
  bool perkOn(String k) => perkUntil(k)?.isAfter(DateTime.now().toUtc()) ?? false;

  /// Buys (or extends by) 7 days of a perk; false when you can't afford it.
  bool buyPerk(String k) {
    final p = kPerks[k];
    if (p == null || !spend(p.$2, '${p.$1} for 7 days')) return false;
    final m = raw;
    final ps = Map<String, dynamic>.from(asMap(m['perks']));
    final now = DateTime.now().toUtc();
    final from = perkOn(k) ? perkUntil(k)! : now;
    ps[k] = from.add(const Duration(days: 7)).toIso8601String();
    m['perks'] = ps;
    _put(m);
    return true;
  }

  /// 16.2: your daily check-in streak multiplies everything you earn: ×1.1 on
  /// day 2, +0.1 every day in a row after that, up to ×5. Missing a day starts
  /// it over.
  static const kStreakStep = 0.1, kStreakMaxMult = 5.0;
  int get streakDays {
    final c = asMap(asMap(d.root['cardBook'])['checkIn']);
    final last = '${c['day'] ?? ''}';
    final now = DateTime.now().toUtc();
    String k(DateTime t) => t.toIso8601String().substring(0, 10);
    if (last != k(now) && last != k(now.subtract(const Duration(days: 1)))) return 0;
    return (c['n'] as num?)?.toInt() ?? 0;
  }

  double get checkInMultiplier => streakDays <= 1 ? 1 : math.min(kStreakMaxMult, 1 + kStreakStep * (streakDays - 1));

  /// 18.0: a second streak for days in a row with at least one VALORANT match
  /// (any mode): +0.1 a day up to ×3. Missing a day starts it over.
  static const kPlayStreakMax = 3.0;
  int get playDays {
    final c = asMap(asMap(d.root['cardBook'])['playStreak']);
    final last = '${c['day'] ?? ''}';
    final now = DateTime.now().toUtc();
    String k(DateTime t) => t.toIso8601String().substring(0, 10);
    if (last != k(now) && last != k(now.subtract(const Duration(days: 1)))) return 0;
    return (c['n'] as num?)?.toInt() ?? 0;
  }

  double get playMultiplier => playDays <= 1 ? 1 : math.min(kPlayStreakMax, 1 + kStreakStep * (playDays - 1));

  /// Both streaks together.
  double get streakMultiplier => checkInMultiplier * playMultiplier;

  // 40.0: a WishCoin event an admin started for everyone.
  static double _event = 1;
  static DateTime? eventUntil;
  static double get eventNow => eventUntil != null && DateTime.now().isBefore(eventUntil!) ? _event : 1;
  static void setEvent(double x, DateTime? until) {
    _event = x.clamp(1.0, 10.0);
    eventUntil = until;
  }

  void earn(int n, String why, {int xp = 0, bool boost = true, bool selling = false}) {
    if (n <= 0 && xp <= 0) return;
    // Not for selling cards: buying one and selling it back would pay.
    final event = boost && !selling ? eventNow : 1.0;
    if (event > 1) {
      n = (n * event).round();
      xp = (xp * event).round();
      if (n > 0) why = '$why (${eventText(event)} event)';
    }
    final mult = boost && !selling ? streakMultiplier : 1.0;
    if (mult > 1) {
      n = (n * mult).round();
      xp = (xp * mult).round();
      if (n > 0) why = '$why (streak ×${mult.toStringAsFixed(1)})';
    }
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

  /// 42.1: many small rewards at once: (what for, WishCoins, XP). One line per
  /// thing a day in the history, one save, and nothing on the screen.
  void earnQuiet(List<(String, int, int)> l) {
    final m = raw, log = coinLog, day = today(), at = DateTime.now();
    var coins = 0, xp = 0;
    void line(String why, int n) {
      if (n <= 0) return;
      coins += n;
      final had = log.where((x) => x['why'] == why && x['q'] == day).firstOrNull;
      if (had != null) {
        had['n'] = ((had['n'] as num?) ?? 0) + n;
      } else {
        log.insert(0, {'at': at.toUtc().toIso8601String(), 'n': n, 'why': why, 'q': day});
      }
    }

    for (final (why, n, x) in l) {
      line(why, n);
      xp += x;
    }
    final before = level, after = levelFor(this.xp + xp);
    var bonus = 0;
    for (var k = before + 1; k <= after; k++) {
      bonus += levelReward(k);
    }
    if (bonus > 0) line('Level $after bonus', bonus);
    m['xp'] = this.xp + xp;
    m['xp100'] = true;
    m['coins'] = this.coins + coins;
    m['earned'] = earned + coins;
    m['coinLog'] = log.take(120).toList();
    _put(m);
  }

  /// 28.5: an admin set the level and WishCoins (from a delivery).
  void adminSet(int coins, int level) {
    final m = raw;
    final diff = coins - this.coins;
    m['coins'] = coins;
    m['xp'] = xpFor(level);
    m['xp100'] = true;
    _log(m, diff, 'Set by an admin (level $level)');
    _put(m);
  }

  /// Spends coins; false (and nothing changes) when there aren't enough.
  /// 16.0: spending earns XP too (2 XP per WishCoin, up to 50,000).
  bool spend(int n, String why) {
    if (n < 0 || coins < n) return false;
    final m = raw;
    m['coins'] = coins - n;
    m['spent'] = ((m['spent'] as num?) ?? 0) + n;
    _log(m, -n, why);
    _put(m);
    if (n > 0) earn(0, why, xp: math.min(50000, n * 2));
    return true;
  }

  /// 16.0: running counts shown with your level (VALORANT matches, cards sold,
  /// sold to players, bought from players, trades).
  int count(String k) => ((asMap(raw['counts'])[k] as num?) ?? 0).toInt();
  void bump(String k, [int n = 1]) {
    if (n <= 0) return;
    final m = raw;
    final c = Map<String, dynamic>.from(asMap(m['counts']));
    c[k] = count(k) + n;
    m['counts'] = c;
    _put(m);
  }

  int get earned => (raw['earned'] as num?)?.toInt() ?? 0;
  int get spent => (raw['spent'] as num?)?.toInt() ?? 0;

  /// App use: 2 coins every 5 minutes, up to 24 a day.
  static int _minutes = 0;
  // 17.0: using VALOWISH pays much more.
  static const kUsageCoins = 25, kUsageCap = 600, kUsageXp = 1500;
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

/// Before 14.1.5 Minigames and cards were saved in whichever Riot profile was
/// open. This moves them to the VALOWISH account once: XP and WishCoins add up,
/// best scores keep the highest, and card counts add up.
void accountGameData(AppData d) {
  final root = d.root;
  final mg = Map<String, dynamic>.from(asMap(root['minigames']));
  if (mg['account'] == true) return;
  final cb = Map<String, dynamic>.from(asMap(root['cardBook']));
  num xpOf(Map m) => ((m['xp'] as num?) ?? 0) * (m['xp100'] == true ? 1 : 100);
  var xp = xpOf(mg), coins = (mg['coins'] as num?) ?? 0, earned = (mg['earned'] as num?) ?? 0, spent = (mg['spent'] as num?) ?? 0;
  final games = Map<String, dynamic>.from(asMap(mg['games']));
  final cards = Map<String, dynamic>.from(asMap(cb['cards']));
  final got = Map<String, dynamic>.from(asMap(cb['got']));
  var log = [...asList(mg['coinLog'])];
  final rp = root['riotProfiles'];
  if (rp is Map) {
    // The profile with the most XP keeps its other parts (streaks, quiz, check-in…).
    Map<String, dynamic>? bestMg, bestCb;
    num bestXp = -1;
    for (final p in rp.values) {
      if (p is! Map || p['data'] is! Map) continue;
      final pd = p['data'] as Map;
      final pm = asMap(pd['minigames']), pc = asMap(pd['cardBook']);
      if (pm.isNotEmpty) {
        xp += xpOf(pm);
        coins += (pm['coins'] as num?) ?? 0;
        earned += (pm['earned'] as num?) ?? 0;
        spent += (pm['spent'] as num?) ?? 0;
        log = [...log, ...asList(pm['coinLog'])];
        for (final e in asMap(pm['games']).entries) {
          final a = asMap(games[e.key]), b = asMap(e.value);
          games[e.key] = {
            ...a, ...b,
            'best': math.max((a['best'] as num?) ?? 0, (b['best'] as num?) ?? 0),
            'plays': ((a['plays'] as num?) ?? 0) + ((b['plays'] as num?) ?? 0),
            'right': ((a['right'] as num?) ?? 0) + ((b['right'] as num?) ?? 0),
            'total': ((a['total'] as num?) ?? 0) + ((b['total'] as num?) ?? 0),
          };
        }
        if (xpOf(pm) > bestXp) {
          bestXp = xpOf(pm);
          bestMg = Map<String, dynamic>.from(pm);
          bestCb = Map<String, dynamic>.from(pc);
        }
      }
      for (final e in asMap(pc['cards']).entries) {
        cards[e.key] = ((cards[e.key] as num?) ?? 0) + ((e.value as num?) ?? 0);
      }
      for (final e in asMap(pc['got']).entries) {
        got.putIfAbsent(e.key, () => e.value);
      }
      pd.remove('minigames');
      pd.remove('cardBook');
    }
    if (bestMg != null) {
      for (final e in bestMg.entries) {
        mg.putIfAbsent(e.key, () => e.value);
      }
    }
    if (bestCb != null) {
      for (final e in bestCb.entries) {
        cb.putIfAbsent(e.key, () => e.value);
      }
    }
  }
  log.sort((a, b) => '${asMap(b)['at']}'.compareTo('${asMap(a)['at']}'));
  mg
    ..['xp'] = xp.toInt()
    ..['xp100'] = true
    ..['coins'] = coins.toInt()
    ..['earned'] = earned.toInt()
    ..['spent'] = spent.toInt()
    ..['games'] = games
    ..['coinLog'] = log.take(120).toList()
    ..['account'] = true;
  cb
    ..['cards'] = cards
    ..['got'] = got;
  root['minigames'] = mg;
  root['cardBook'] = cb;
  d.save();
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

/// "double", "triple", or "1.5 times".
String eventText(double x) => x == 2 ? 'double' : x == 3 ? 'triple' : '${x == x.roundToDouble() ? x.toInt() : x} times';
