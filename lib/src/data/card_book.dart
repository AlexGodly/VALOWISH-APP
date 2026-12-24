// 14.1: the VALOWISH card collection. Every VALORANT cosmetic is a collectible
// card you buy with Minigames coins (just for fun, nothing real is unlocked):
// a daily coin store (4 skins + 4 accessories), a weekly Night Market of 6,
// card packs, duplicates you can sell, milestones, a daily check-in that grows
// every day, and coins for VALORANT matches. Synced as `cardBook`.
import 'dart:math' as math;

import 'app_data.dart';
import 'catalog.dart';
import 'json_util.dart';
import 'minigames.dart';
import 'pass_book.dart';
import 'prices.dart';

const kCardKinds = [
  ('skins', 'Skins'),
  ('buddies', 'Gun buddies'),
  ('playercards', 'Player cards'),
  ('sprays', 'Sprays'),
  ('playertitles', 'Titles'),
  ('flex', 'Flex'),
];
const kAccessoryKinds = ['buddies', 'playercards', 'sprays', 'playertitles', 'flex'];

/// Accessory prices follow the real Kingdom Credits tiers of the Accessory
/// Store (flex isn't sold there, so it gets its own tier).
const kAccessoryCoins = {'buddies': 5500, 'playercards': 4500, 'sprays': 4000, 'playertitles': 2500, 'flex': 5000};

/// Battle pass, event and agent skins cost 1,000; skins with no known price
/// (VCT, limited, unknown) cost like an Ultra skin.
const kPassSkinCoins = 1000, kUltraCoins = 2475;

bool collectible(Item it) {
  if (!it.known) return false;
  if (it.kind == 'skins') return !it.isDefault && it.weapon.isNotEmpty && it.icon.isNotEmpty && !it.name.toLowerCase().startsWith('standard ');
  if (it.kind == 'playertitles') return it.name.trim().isNotEmpty;
  return it.icon.isNotEmpty || it.small.isNotEmpty || it.hero.isNotEmpty;
}

int cardPrice(AppData d, Item it) {
  if (it.kind != 'skins') return kAccessoryCoins[it.kind] ?? 4000;
  final p = PriceBook.instance.price(it.id);
  if (p != null && p > 0) return p.round();
  final a = PriceBook.instance.availability(it, passOf: PassBook.instance.passOf, agentOf: PassBook.instance.agentOf, passesKnown: PassBook.instance.loaded);
  return a == Availability.battlePass || a == Availability.agent ? kPassSkinCoins : kUltraCoins;
}

int sellPrice(AppData d, Item it) => math.max(25, (cardPrice(d, it) * 0.1).round());

/// Rarity of a card, for its frame: the edition for skins, the kind otherwise.
String cardRarity(Item it) {
  if (it.kind == 'skins') return it.edition.isEmpty ? 'Special' : it.edition;
  return switch (it.kind) { 'buddies' => 'Gun buddy', 'playercards' => 'Player card', 'sprays' => 'Spray', 'playertitles' => 'Title', 'flex' => 'Flex', _ => 'Card' };
}

const kMilestones = [10, 25, 50, 100, 150, 250, 400, 600, 800, 1000, 1500, 2000, 3000];
int milestoneReward(int n) => n * 25;

/// Packs: what's inside and how much they cost.
class CardPack {
  const CardPack(this.id, this.title, this.sub, this.price, this.skins, this.accessories);
  final String id, title, sub;
  final int price, skins, accessories;
}

const kPacks = [
  CardPack('skin', 'Weapon pack', '1 random weapon skin, any edition', 2000, 1, 0),
  CardPack('mixed', 'Combo pack', '1 weapon skin and 1 accessory', 5500, 1, 1),
  CardPack('accessory', 'Accessory pack', '3 random accessories', 10000, 0, 3),
  CardPack('vault', 'Vault pack', '3 weapon skins, one Premium or better', 7500, 3, 0),
];

/// How likely each edition is in a pack (higher editions are rarer).
const kPackOdds = {'Select': 34, 'Deluxe': 30, 'Premium': 20, 'Exclusive': 10, 'Ultra': 6};

class CardBook {
  CardBook(this.d);
  final AppData d;

  Map<String, dynamic> get raw => Map<String, dynamic>.from(asMap(d.db['cardBook']));
  void _put(Map<String, dynamic> m) {
    d.db['cardBook'] = m;
    d.save();
  }

  MiniStats get stats => MiniStats(d);
  int get coins => stats.coins;

  Map<String, int> get cards => {for (final e in asMap(raw['cards']).entries) '${e.key}': (e.value as num?)?.toInt() ?? 0}..removeWhere((k, v) => v <= 0);
  int count(String id) => cards[id] ?? 0;
  bool has(String id) => count(id) > 0;
  int get unique => cards.length;
  int get duplicates => cards.values.fold(0, (n, c) => n + c - 1);
  String firstGot(String id) => '${asMap(raw['got'])[id] ?? ''}';

  int get _seed {
    final s = (raw['seed'] as num?)?.toInt();
    if (s != null) return s;
    final n = math.Random().nextInt(1 << 30);
    final m = raw;
    m['seed'] = n;
    _put(m);
    return n;
  }

  math.Random _rand(String key) => seededFor('$_seed-$key');

  static String weekKey([DateTime? at]) {
    final t = (at ?? DateTime.now()).toUtc();
    final monday = DateTime.utc(t.year, t.month, t.day).subtract(Duration(days: t.weekday - 1));
    return '${monday.year}-${monday.month.toString().padLeft(2, '0')}-${monday.day.toString().padLeft(2, '0')}';
  }

  static String dayKey([DateTime? at]) {
    final t = (at ?? DateTime.now()).toUtc();
    return '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
  }

  /// Seconds until the daily store (00:00 UTC) and the Night Market (Monday 00:00 UTC) change.
  static int secondsToNextDay() {
    final n = DateTime.now().toUtc();
    return DateTime.utc(n.year, n.month, n.day + 1).difference(n).inSeconds;
  }

  static int secondsToNextWeek() {
    final n = DateTime.now().toUtc();
    return DateTime.utc(n.year, n.month, n.day + (8 - n.weekday)).difference(n).inSeconds;
  }

  // ------------------------------------------------------------ stores

  /// Today's coin store: 4 skins and 4 accessories you don't have yet, the
  /// same all day, different for every VALOWISH account.
  ({List<String> skins, List<String> accessories}) dailyStore(Catalog c) {
    final day = dayKey();
    final saved = asMap(raw['store']);
    if (saved['day'] == day && asList(saved['skins']).length == 4) {
      return (skins: [for (final x in asList(saved['skins'])) '$x'], accessories: [for (final x in asList(saved['acc'])) '$x']);
    }
    final r = _rand('store-$day');
    final have = cards;
    final skins = c.kind('skins').where((x) => collectible(x) && !have.containsKey(x.id)).toList()..sort((a, b) => a.id.compareTo(b.id));
    final pick = <String>[];
    final weapons = <String>{};
    skins.shuffle(r);
    for (final x in skins) {
      if (pick.length >= 4) break;
      if (weapons.add(x.weapon)) pick.add(x.id);
    }
    final acc = <String>[];
    final kinds = [...kAccessoryKinds]..shuffle(r);
    for (final k in kinds) {
      if (acc.length >= 4) break;
      final l = c.kind(k).where((x) => collectible(x) && !have.containsKey(x.id)).toList()..sort((a, b) => a.id.compareTo(b.id));
      if (l.isEmpty) continue;
      acc.add(l[r.nextInt(l.length)].id);
    }
    if (pick.length < 4 || acc.length < 4) return (skins: pick, accessories: acc);
    final m = raw;
    m['store'] = {'day': day, 'skins': pick, 'acc': acc, 'bought': <String>[]};
    _put(m);
    return (skins: pick, accessories: acc);
  }

  List<String> get boughtToday {
    final s = asMap(raw['store']);
    return s['day'] == dayKey() ? [for (final x in asList(s['bought'])) '$x'] : const [];
  }

  /// This week's Night Market: 6 skins with 10–49% off.
  ({List<String> items, List<int> off}) nightMarket(Catalog c) {
    final wk = weekKey();
    final saved = asMap(raw['night']);
    if (saved['week'] == wk && asList(saved['items']).length == 6) {
      return (items: [for (final x in asList(saved['items'])) '$x'], off: [for (final x in asList(saved['off'])) (x as num).toInt()]);
    }
    final r = _rand('night-$wk');
    final have = cards;
    final l = c.kind('skins').where((x) => collectible(x) && !have.containsKey(x.id)).toList()..sort((a, b) => a.id.compareTo(b.id));
    if (l.length < 6) return (items: const [], off: const []);
    l.shuffle(r);
    final items = l.take(6).map((x) => x.id).toList();
    final off = [for (var i = 0; i < 6; i++) 10 + r.nextInt(40)];
    final m = raw;
    m['night'] = {'week': wk, 'items': items, 'off': off, 'bought': <String>[], 'seen': <String>[]};
    _put(m);
    return (items: items, off: off);
  }

  List<String> get boughtNight {
    final s = asMap(raw['night']);
    return s['week'] == weekKey() ? [for (final x in asList(s['bought'])) '$x'] : const [];
  }

  // ------------------------------------------------------------ buying

  void _add(Map<String, dynamic> m, String id) {
    final cs = Map<String, dynamic>.from(asMap(m['cards']));
    cs[id] = ((cs[id] as num?) ?? 0) + 1;
    m['cards'] = cs;
    final got = Map<String, dynamic>.from(asMap(m['got']));
    got.putIfAbsent(id, () => DateTime.now().toUtc().toIso8601String());
    m['got'] = got;
    m['recent'] = [id, ...asList(m['recent']).map((x) => '$x').where((x) => x != id)].take(40).toList();
  }

  /// Buys one card from a store. Returns false when there aren't enough coins.
  bool buy(String id, int price, String name, {String from = 'store'}) {
    if (!stats.spend(price, 'Bought $name')) return false;
    final m = raw;
    _add(m, id);
    final key = from == 'night' ? 'night' : 'store';
    final s = Map<String, dynamic>.from(asMap(m[key]));
    s['bought'] = {...asList(s['bought']).map((x) => '$x'), id}.toList();
    m[key] = s;
    _put(m);
    return true;
  }

  /// Buys a card outside the stores (a VALOWISH picture).
  bool unlock(String id, int price, String why) {
    if (!stats.spend(price, why)) return false;
    final m = raw;
    _add(m, id);
    _put(m);
    return true;
  }

  /// Opens a pack: picks its cards (duplicates possible), pays and adds them.
  List<String>? openPack(Catalog c, CardPack p) {
    final r = math.Random();
    final out = <String>[];
    final skins = c.kind('skins').where(collectible).toList();
    for (var i = 0; i < p.skins; i++) {
      var roll = r.nextInt(kPackOdds.values.fold(0, (a, b) => a + b));
      var ed = 'Select';
      for (final e in kPackOdds.entries) {
        if (roll < e.value) {
          ed = e.key;
          break;
        }
        roll -= e.value;
      }
      if (p.id == 'vault' && i == 0 && const ['Select', 'Deluxe'].contains(ed)) ed = 'Premium';
      final l = skins.where((x) => x.edition == ed).toList();
      final pool = l.isEmpty ? skins : l;
      if (pool.isEmpty) return null;
      out.add(pool[r.nextInt(pool.length)].id);
    }
    for (var i = 0; i < p.accessories; i++) {
      final k = kAccessoryKinds[r.nextInt(kAccessoryKinds.length)];
      final l = c.kind(k).where(collectible).toList();
      if (l.isEmpty) return null;
      out.add(l[r.nextInt(l.length)].id);
    }
    if (!stats.spend(p.price, 'Opened a ${p.title}')) return null;
    final m = raw;
    for (final id in out) {
      _add(m, id);
    }
    m['packs'] = ((m['packs'] as num?) ?? 0) + 1;
    _put(m);
    return out;
  }

  /// Sells [n] duplicates of a card (never the last copy).
  int sell(Item it, int n) {
    final have = count(it.id);
    final k = math.min(n, have - 1);
    if (k <= 0) return 0;
    final m = raw;
    final cs = Map<String, dynamic>.from(asMap(m['cards']));
    cs[it.id] = have - k;
    m['cards'] = cs;
    _put(m);
    final got = sellPrice(d, it) * k;
    stats.earn(got, 'Sold ${k == 1 ? 'a duplicate' : '$k duplicates'} of ${it.name}');
    return got;
  }

  /// Sells every duplicate in the collection at once.
  int sellAllDuplicates(Catalog c) {
    var total = 0, n = 0;
    final m = raw;
    final cs = Map<String, dynamic>.from(asMap(m['cards']));
    for (final e in cards.entries) {
      if (e.value <= 1) continue;
      total += sellPrice(d, c.item(e.key)) * (e.value - 1);
      n += e.value - 1;
      cs[e.key] = 1;
    }
    if (n == 0) return 0;
    m['cards'] = cs;
    _put(m);
    stats.earn(total, 'Sold $n duplicate${n == 1 ? '' : 's'}');
    return total;
  }

  // ------------------------------------------------------------ earning

  /// Daily check-in: day 1 gives 150 coins and every day in a row adds 50,
  /// up to 800 at day 14. Missing a day starts again from day 1.
  ({int day, int reward, bool claimed}) get checkIn {
    final c = asMap(raw['checkIn']);
    final today = dayKey(), yesterday = dayKey(DateTime.now().toUtc().subtract(const Duration(days: 1)));
    final last = '${c['day'] ?? ''}';
    final n = (c['n'] as num?)?.toInt() ?? 0;
    if (last == today) return (day: n, reward: checkInReward(n), claimed: true);
    final next = last == yesterday ? n + 1 : 1;
    return (day: next, reward: checkInReward(next), claimed: false);
  }

  static int checkInReward(int day) => 150 + 50 * (math.min(day, 14) - 1);

  int claimCheckIn() {
    final c = checkIn;
    if (c.claimed) return 0;
    final m = raw;
    m['checkIn'] = {'day': dayKey(), 'n': c.day};
    _put(m);
    stats.earn(c.reward, 'Daily check-in, day ${c.day}');
    return c.reward;
  }

  List<int> get claimedMilestones => [for (final x in asList(raw['milestones'])) (x as num).toInt()];
  int? get nextMilestone => kMilestones.where((n) => !claimedMilestones.contains(n)).firstOrNull;

  int claimMilestones() {
    final done = claimedMilestones;
    var total = 0;
    final now = <int>[];
    for (final n in kMilestones) {
      if (unique >= n && !done.contains(n)) {
        total += milestoneReward(n);
        now.add(n);
      }
    }
    if (total == 0) return 0;
    final m = raw;
    m['milestones'] = [...done, ...now];
    _put(m);
    stats.earn(total, 'Collection milestone: ${now.last} cards');
    return total;
  }

  /// Match coins: 80 per new VALORANT match, +60 for a win, +3 per kill, up to
  /// 15 matches a day. Only matches played after you started collecting count.
  static const kMatchCoins = 80, kWinCoins = 60, kKillCoins = 3, kMatchesPerDay = 15;

  String get matchesSince {
    final s = '${raw['matchSince'] ?? ''}';
    if (s.isNotEmpty) return s;
    final now = DateTime.now().toUtc().subtract(const Duration(hours: 24)).toIso8601String();
    final m = raw;
    m['matchSince'] = now;
    _put(m);
    return now;
  }

  List<String> get claimedMatches => [for (final x in asList(raw['matches'])) '$x'];
  int get matchesClaimedToday {
    final t = asMap(raw['matchDay']);
    return t['day'] == dayKey() ? (t['n'] as num?)?.toInt() ?? 0 : 0;
  }

  /// Win streaks: from the 2nd win in a row, +20 more per win (up to +100).
  static int streakBonus(int streak) => streak < 2 ? 0 : math.min(100, 20 * (streak - 1));
  int get winStreak => (raw['winStreak'] as num?)?.toInt() ?? 0;

  /// Records new matches (oldest first, so streaks count in order); returns coins earned.
  ({int coins, int bonus, int streak}) addMatches(List<({String id, bool won, int kills, int start})> found) {
    final have = claimedMatches.toSet();
    var left = kMatchesPerDay - matchesClaimedToday;
    var total = 0, n = 0, bonus = 0, streak = winStreak;
    final ids = <String>[];
    for (final f in [...found]..sort((a, b) => a.start.compareTo(b.start))) {
      if (have.contains(f.id) || left <= 0) continue;
      streak = f.won ? streak + 1 : 0;
      final b = f.won ? streakBonus(streak) : 0;
      bonus += b;
      total += kMatchCoins + (f.won ? kWinCoins : 0) + f.kills * kKillCoins + b;
      ids.add(f.id);
      n++;
      left--;
    }
    if (n == 0) return (coins: 0, bonus: 0, streak: winStreak);
    final m = raw;
    m['matches'] = [...ids, ...claimedMatches].take(300).toList();
    m['matchDay'] = {'day': dayKey(), 'n': matchesClaimedToday + n};
    m['winStreak'] = streak;
    m['bestWinStreak'] = math.max((m['bestWinStreak'] as num?)?.toInt() ?? 0, streak);
    _put(m);
    stats.earn(total, '$n VALORANT match${n == 1 ? '' : 'es'}${bonus > 0 ? ' (win streak +$bonus)' : ''}');
    return (coins: total, bonus: bonus, streak: streak);
  }

  /// Hidden from Collectors (search and profiles).
  bool get hidden => raw['private'] == true;
  void setHidden(bool v) {
    final m = raw;
    m['private'] = v;
    _put(m);
  }

  List<String> get recent => [for (final x in asList(raw['recent'])) '$x'];
  int get packsOpened => (raw['packs'] as num?)?.toInt() ?? 0;
}
