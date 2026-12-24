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
/// Store, divided by 10 so every weapon skin costs more than any accessory
/// (flex isn't sold there, so it gets its own tier).
const kAccessoryCoins = {'buddies': 550, 'playercards': 450, 'sprays': 400, 'playertitles': 250, 'flex': 500};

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

/// Picks a card where something new is a low chance (20%): most picks are
/// cards you already have, once you have some of that kind.
Item? lowNewPick(List<Item> pool, Map<String, int> have, math.Random r, {double newChance = 0.2}) {
  if (pool.isEmpty) return null;
  final owned = pool.where((x) => (have[x.id] ?? 0) > 0).toList();
  final fresh = pool.where((x) => (have[x.id] ?? 0) == 0).toList();
  final l = owned.isEmpty || (fresh.isNotEmpty && r.nextDouble() < newChance) ? fresh : owned;
  return l.isEmpty ? pool[r.nextInt(pool.length)] : l[r.nextInt(l.length)];
}

/// Packages: two a month, each on for 7 days (from the 8th and the 22nd, UTC),
/// each with 20 random items. Open one item, or 5 for the price of 3.
const kPackageOpen = 300, kPackageFive = 900, kPackageStarts = [8, 22];
const _kPackageNames = ['Midnight Cache', 'Spike Crate', 'Radiant Drop', 'Ascent Stash', 'Kingdom Vault', 'Ember Box', 'Neon Bundle', 'Tactical Trunk', 'Ghost Locker', 'Sentinel Safe', 'Duelist Haul', 'Lotus Chest'];

class Package {
  const Package(this.id, this.name, this.start, this.end);
  final String id, name;
  final DateTime start, end;
}

Package _package(int year, int month, int slot) {
  final start = DateTime.utc(year, month, kPackageStarts[slot]);
  final id = '$year-${month.toString().padLeft(2, '0')}-$slot';
  final name = _kPackageNames[seededFor('pkgname-$id').nextInt(_kPackageNames.length)];
  return Package(id, name, start, start.add(const Duration(days: 7)));
}

List<Package> activePackages([DateTime? at]) {
  final n = (at ?? DateTime.now()).toUtc();
  return [
    for (var slot = 0; slot < kPackageStarts.length; slot++)
      if (!n.isBefore(_package(n.year, n.month, slot).start) && n.isBefore(_package(n.year, n.month, slot).end)) _package(n.year, n.month, slot),
  ];
}

int daysToNextPackage([DateTime? at]) {
  final n = (at ?? DateTime.now()).toUtc();
  for (var m = 0; m < 2; m++) {
    for (var slot = 0; slot < kPackageStarts.length; slot++) {
      final p = _package(n.year, n.month + m, slot);
      if (p.start.isAfter(n)) return p.start.difference(n).inHours ~/ 24 + 1;
    }
  }
  return 0;
}

/// A package's 20 items (12 weapon skins, 8 accessories), the same for everyone.
List<String> packageItems(Catalog c, String id) {
  final r = seededFor('pkg-$id');
  final skins = c.kind('skins').where(collectible).toList()..sort((a, b) => a.id.compareTo(b.id));
  final acc = [for (final k in kAccessoryKinds) ...c.kind(k).where(collectible)]..sort((a, b) => a.id.compareTo(b.id));
  if (skins.length < 12 || acc.length < 8) return const [];
  return [...(skins..shuffle(r)).take(12).map((x) => x.id), ...(acc..shuffle(r)).take(8).map((x) => x.id)];
}

const kMilestones = [10, 25, 50, 100, 150, 250, 400, 600, 800, 1000, 1500, 2000, 3000];
int milestoneReward(int n) => n * 5;

/// Packs: what's inside and how much they cost.
class CardPack {
  const CardPack(this.id, this.title, this.sub, this.price, this.skins, this.accessories);
  final String id, title, sub;
  final int price, skins, accessories;
}

const kPacks = [
  CardPack('skin', 'Weapon pack', '1 random weapon skin, any edition', 1200, 1, 0),
  CardPack('mixed', 'Combo pack', '1 weapon skin and 1 accessory', 1500, 1, 1),
  CardPack('accessory', 'Accessory pack', '3 random accessories', 1100, 0, 3),
  CardPack('vault', 'Vault pack', '3 weapon skins, one Premium or better', 3600, 3, 0),
];

/// How likely each edition is in a pack (higher editions are rarer).
const kPackOdds = {'Select': 34, 'Deluxe': 30, 'Premium': 20, 'Exclusive': 10, 'Ultra': 6};

class CardBook {
  CardBook(this.d);
  final AppData d;

  /// On the VALOWISH account, the same on every Riot profile (14.1.5).
  Map<String, dynamic> get raw {
    accountGameData(d);
    return Map<String, dynamic>.from(asMap(d.root['cardBook']));
  }

  void _put(Map<String, dynamic> m) {
    d.root['cardBook'] = m;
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
    final skins = c.kind('skins').where(collectible).toList()..sort((a, b) => a.id.compareTo(b.id));
    final pick = <String>[];
    final weapons = <String>{};
    for (var t = 0; t < 40 && pick.length < 4; t++) {
      final x = lowNewPick(skins.where((x) => !weapons.contains(x.weapon)).toList(), have, r);
      if (x == null) break;
      weapons.add(x.weapon);
      pick.add(x.id);
    }
    final acc = <String>[];
    final kinds = [...kAccessoryKinds]..shuffle(r);
    for (final k in kinds) {
      if (acc.length >= 4) break;
      final l = c.kind(k).where(collectible).toList()..sort((a, b) => a.id.compareTo(b.id));
      final x = lowNewPick(l, have, r);
      if (x != null) acc.add(x.id);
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
    final l = c.kind('skins').where(collectible).toList()..sort((a, b) => a.id.compareTo(b.id));
    if (l.length < 6) return (items: const [], off: const []);
    final items = <String>[];
    for (var t = 0; t < 60 && items.length < 6; t++) {
      final x = lowNewPick(l.where((x) => !items.contains(x.id)).toList(), have, r);
      if (x != null) items.add(x.id);
    }
    if (items.length < 6) return (items: const [], off: const []);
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

  /// VALOWISH pictures unlocked with WishCoins (player card uuids). Unlocking a
  /// picture doesn't add the card to the collection.
  List<String> get pictures => [for (final x in asList(raw['pictures'])) '$x'];
  bool pictureUnlocked(String uuid) => pictures.contains(uuid);
  bool unlockPicture(String uuid, int price, String name) {
    if (pictureUnlocked(uuid)) return true;
    if (!stats.spend(price, 'Picture: $name')) return false;
    final m = raw;
    m['pictures'] = [...pictures, uuid];
    _put(m);
    return true;
  }

  // ------------------------------------------------------------ packages

  /// How many times each package was opened.
  int packageOpens(String id) => (asMap(raw['packages'])[id] as num?)?.toInt() ?? 0;

  /// Opens a package [n] times (1, or 5 for the price of 3). Returns the cards.
  List<String>? openPackage(Catalog c, Package p, int n) {
    final items = packageItems(c, p.id);
    if (items.length < 20) return null;
    final price = n == 5 ? kPackageFive : kPackageOpen * n;
    final r = math.Random();
    final have = cards;
    final out = <String>[];
    for (var i = 0; i < n; i++) {
      // Cards you already have weigh 5, new ones 1: something new is always a low chance.
      final w = [for (final id in items) (have.containsKey(id) || out.contains(id)) ? 5 : 1];
      var roll = r.nextInt(w.fold(0, (a, b) => a + b));
      var k = 0;
      while (roll >= w[k]) {
        roll -= w[k];
        k++;
      }
      out.add(items[k]);
    }
    if (!stats.spend(price, 'Opened ${p.name} ×$n')) return null;
    final m = raw;
    for (final id in out) {
      _add(m, id);
    }
    final opens = Map<String, dynamic>.from(asMap(m['packages']));
    opens[p.id] = ((opens[p.id] as num?) ?? 0) + n;
    m['packages'] = opens;
    _put(m);
    return out;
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
      final pick = lowNewPick(l.isEmpty ? skins : l, cards, r);
      if (pick == null) return null;
      out.add(pick.id);
    }
    for (var i = 0; i < p.accessories; i++) {
      final k = kAccessoryKinds[r.nextInt(kAccessoryKinds.length)];
      final pick = lowNewPick(c.kind(k).where(collectible).toList(), cards, r);
      if (pick == null) return null;
      out.add(pick.id);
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

  /// Daily check-in: day 1 gives 30 coins and every day in a row adds 10,
  /// up to 160 at day 14. Missing a day starts again from day 1.
  ({int day, int reward, bool claimed}) get checkIn {
    final c = asMap(raw['checkIn']);
    final today = dayKey(), yesterday = dayKey(DateTime.now().toUtc().subtract(const Duration(days: 1)));
    final last = '${c['day'] ?? ''}';
    final n = (c['n'] as num?)?.toInt() ?? 0;
    if (last == today) return (day: n, reward: checkInReward(n), claimed: true);
    final next = last == yesterday ? n + 1 : 1;
    return (day: next, reward: checkInReward(next), claimed: false);
  }

  static int checkInReward(int day) => 30 + 10 * (math.min(day, 14) - 1);

  int claimCheckIn() {
    final c = checkIn;
    if (c.claimed) return 0;
    final m = raw;
    m['checkIn'] = {'day': dayKey(), 'n': c.day};
    _put(m);
    stats.earn(c.reward, 'Daily check-in, day ${c.day}', xp: 2000 + 500 * (math.min(c.day, 14) - 1));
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

  /// Match coins: 15 per new VALORANT match, +10 for a win, +1 per kill, up to
  /// each account's daily cap (capState). Only matches played after you started collecting count.
  static const kMatchCoins = 15, kWinCoins = 10, kKillCoins = 1;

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

  /// Paid matches per Riot account: a daily cap that starts at 3, goes up by
  /// one each day you fill it (up to 10) and down by one for each day you
  /// don't (down to 3). Matches past the cap still give their XP.
  static const kCapMin = 3, kCapMax = 10;

  /// Extra cap bought with WishCoins: +1 paid match a day for 7 days, 100
  /// WishCoins each, up to 2 bought a day per account. A day with fewer
  /// matches than the total cap takes a day off every boost.
  static const kBoostCoins = 100, kBoostDays = 7, kBoostsPerDay = 2;

  static DateTime _d(String k) => DateTime.parse('${k}T00:00:00Z');
  static String _k(DateTime d) => dayKey(d);

  /// Today's state for an account: base cap, paid matches, and boosts (each with
  /// the last day it counts and the day it was bought).
  ({int cap, int n, List<Map<String, dynamic>> boosts}) capState(String puuid) {
    final c = asMap(asMap(raw['matchCaps'])[puuid]);
    final today = dayKey();
    final last = '${c['day'] ?? ''}';
    var cap = (c['cap'] as num?)?.toInt() ?? kCapMin;
    final n = (c['n'] as num?)?.toInt() ?? 0;
    var boosts = [for (final b in asList(c['boosts'])) if (b is Map) Map<String, dynamic>.from(b)];
    if (last == today) return (cap: cap, n: n, boosts: boosts.where((b) => '${b['until']}'.compareTo(today) >= 0).toList());
    if (last.isEmpty) return (cap: kCapMin, n: 0, boosts: const []);
    final gap = _d(today).difference(_d(last)).inDays;
    // Boosts: a short day (fewer matches than the total cap) and every day not
    // played take one day off each boost.
    final activeLast = boosts.where((b) => '${b['until']}'.compareTo(last) >= 0).length;
    final int shrink = (n < cap + activeLast ? 1 : 0) + math.max(0, gap - 1);
    boosts = [
      for (final b in boosts) {...b, 'until': _k(_d('${b['until']}').subtract(Duration(days: shrink)))},
    ].where((b) => '${b['until']}'.compareTo(today) >= 0).toList();
    cap = n >= cap ? cap + 1 : cap - 1;
    cap -= math.max(0, gap - 1);
    return (cap: cap.clamp(kCapMin, kCapMax).toInt(), n: 0, boosts: boosts);
  }

  int matchesToday(String puuid) => capState(puuid).n;
  int baseCap(String puuid) => capState(puuid).cap;
  int capToday(String puuid) {
    final st = capState(puuid);
    return st.cap + st.boosts.length;
  }

  int boostsBoughtToday(String puuid) => capState(puuid).boosts.where((b) => b['bought'] == dayKey()).length;

  /// Buys +1 paid match a day for 7 days on one account.
  String? buyBoost(String puuid) {
    if (boostsBoughtToday(puuid) >= kBoostsPerDay) return 'You can buy $kBoostsPerDay extra caps a day for this account. More tomorrow.';
    if (!stats.spend(kBoostCoins, 'Extra match cap (7 days)')) return 'An extra cap costs $kBoostCoins WishCoins.';
    final st = capState(puuid);
    final today = dayKey();
    final all = Map<String, dynamic>.from(asMap(raw['matchCaps']));
    all[puuid] = {
      'day': today,
      'cap': st.cap,
      'n': st.n,
      'boosts': [...st.boosts, {'until': _k(DateTime.now().toUtc().add(const Duration(days: kBoostDays - 1))), 'bought': today}],
    };
    final m = raw;
    m['matchCaps'] = all;
    _put(m);
    return null;
  }

  Map<String, dynamic> _caps(Map<String, int> per, Map<String, int> caps, Map<String, List<Map<String, dynamic>>> boosts) {
    final all = Map<String, dynamic>.from(asMap(raw['matchCaps']));
    for (final k in per.keys) {
      all[k] = {'day': dayKey(), 'cap': caps[k] ?? kCapMin, 'n': per[k] ?? 0, 'boosts': boosts[k] ?? const []};
    }
    return all;
  }

  /// Win streaks: from the 2nd win in a row, +5 more per win (up to +25).
  static int streakBonus(int streak) => streak < 2 ? 0 : math.min(25, 5 * (streak - 1));
  int get winStreak => (raw['winStreak'] as num?)?.toInt() ?? 0;

  /// Records new matches (oldest first, so streaks count in order); returns coins earned.
  ({int coins, int bonus, int streak}) addMatches(List<({String id, bool won, int kills, int start, String account, int xp})> found) {
    final have = claimedMatches.toSet();
    final per = <String, int>{};
    final caps = <String, int>{};
    final boosts = <String, List<Map<String, dynamic>>>{};
    for (final f in found) {
      final st = capState(f.account);
      per[f.account] = st.n;
      caps[f.account] = st.cap;
      boosts[f.account] = st.boosts;
    }
    var total = 0, n = 0, bonus = 0, streak = winStreak, xpOnly = 0, xpPaid = 0;
    final ids = <String>[];
    for (final f in [...found]..sort((a, b) => a.start.compareTo(b.start))) {
      if (have.contains(f.id)) continue;
      if ((per[f.account] ?? 0) >= (caps[f.account] ?? kCapMin) + (boosts[f.account]?.length ?? 0)) {
        // Past today's WishCoin cap a match still gives XP.
        xpOnly += f.xp;
        ids.add(f.id);
        continue;
      }
      streak = f.won ? streak + 1 : 0;
      xpPaid += f.xp;
      final b = f.won ? streakBonus(streak) : 0;
      bonus += b;
      total += kMatchCoins + (f.won ? kWinCoins : 0) + f.kills * kKillCoins + b;
      ids.add(f.id);
      n++;
      per[f.account] = (per[f.account] ?? 0) + 1;
    }
    if (n == 0) {
      if (xpOnly > 0) {
        final m = raw;
        m['matches'] = [...ids, ...claimedMatches].take(300).toList();
        m['matchCaps'] = _caps(per, caps, boosts);
        _put(m);
        stats.earn(0, 'VALORANT matches', xp: xpOnly);
      }
      return (coins: 0, bonus: 0, streak: winStreak);
    }
    final m = raw;
    m['matches'] = [...ids, ...claimedMatches].take(300).toList();
    m['matchCaps'] = _caps(per, caps, boosts);
    m['winStreak'] = streak;
    m['bestWinStreak'] = math.max((m['bestWinStreak'] as num?)?.toInt() ?? 0, streak);
    _put(m);
    stats.earn(total, '$n VALORANT match${n == 1 ? '' : 'es'}${bonus > 0 ? ' (win streak +$bonus)' : ''}', xp: xpPaid + xpOnly);
    return (coins: total, bonus: bonus, streak: streak);
  }

  /// Hidden from Collectors (search and profiles).
  bool get hidden => raw['private'] == true;
  void setHidden(bool v) {
    final m = raw;
    m['private'] = v;
    _put(m);
  }

  // ------------------------------------------------------------ VALORANT activity

  /// 25 per weekly mission completed in VALORANT, 10 per battle pass tier,
  /// 5 for checking the daily store, 10 for a Night Market, 5 for the weekly
  /// accessories. Each pays once.
  static const kMissionCoins = 25, kTierCoins = 10, kStoreCheckCoins = 5, kNightCheckCoins = 10, kAccessoryCheckCoins = 5;

  List<String> _list(String k) => [for (final x in asList(raw[k])) '$x'];

  /// Pays for completed weekly missions (keys: account:mission:expiry) not paid yet.
  ({int coins, int n}) payMissions(Map<String, int> keysXp) {
    final paid = _list('missionsPaid').toSet();
    final fresh = keysXp.keys.where((k) => !paid.contains(k)).toSet().toList();
    if (fresh.isEmpty) return (coins: 0, n: 0);
    final m = raw;
    m['missionsPaid'] = [...fresh, ..._list('missionsPaid')].take(300).toList();
    _put(m);
    final c = fresh.length * kMissionCoins;
    stats.earn(c, '${fresh.length} VALORANT weekly mission${fresh.length == 1 ? '' : 's'}', xp: fresh.fold(0, (a, k) => a + (keysXp[k] ?? 0)));
    return (coins: c, n: fresh.length);
  }

  /// Pays for battle pass tiers reached since last time (account:contract → tier).
  /// The first time a pass is seen it only remembers where you are.
  ({int coins, int n}) payPass(Map<String, int> levels) {
    final seen = Map<String, dynamic>.from(asMap(raw['passLevels']));
    var tiers = 0;
    levels.forEach((k, v) {
      final before = (seen[k] as num?)?.toInt();
      if (before != null && v > before) tiers += v - before;
      if (before == null || v > before) seen[k] = v;
    });
    final m = raw;
    m['passLevels'] = seen;
    _put(m);
    if (tiers == 0) return (coins: 0, n: 0);
    final c = tiers * kTierCoins;
    stats.earn(c, '$tiers battle pass tier${tiers == 1 ? '' : 's'}');
    return (coins: c, n: tiers);
  }

  /// VALORANT daily checkpoints: 10 WishCoins and 15 XP each (keys: account:day:index).
  static const kCheckpointCoins = 10, kCheckpointXp = 2000;
  ({int coins, int n}) payCheckpoints(List<String> keys) {
    final paid = _list('checkpointsPaid').toSet();
    final fresh = keys.where((k) => !paid.contains(k)).toSet().toList();
    if (fresh.isEmpty) return (coins: 0, n: 0);
    final m = raw;
    m['checkpointsPaid'] = [...fresh, ..._list('checkpointsPaid')].take(200).toList();
    _put(m);
    final c = fresh.length * kCheckpointCoins;
    stats.earn(c, '${fresh.length} VALORANT daily checkpoint${fresh.length == 1 ? '' : 's'}', xp: fresh.length * kCheckpointXp);
    return (coins: c, n: fresh.length);
  }

  /// Riot account levels: 20 WishCoins per level gained (account → level). The
  /// first time an account is seen it only remembers its level.
  static const kRiotLevelCoins = 20;
  ({int coins, int n}) payRiotLevels(Map<String, int> levels) {
    final seen = Map<String, dynamic>.from(asMap(raw['riotLevels']));
    var n = 0;
    levels.forEach((k, v) {
      final before = (seen[k] as num?)?.toInt();
      if (before != null && v > before) n += v - before;
      if (before == null || v > before) seen[k] = v;
    });
    final m = raw;
    m['riotLevels'] = seen;
    _put(m);
    if (n == 0) return (coins: 0, n: 0);
    stats.earn(n * kRiotLevelCoins, '$n Riot account level${n == 1 ? '' : 's'}');
    return (coins: n * kRiotLevelCoins, n: n);
  }

  /// Pays once for checking a real store (key names the store and its period).
  int payStoreCheck(String key, int n, String why) {
    final done = _list('storeChecks');
    if (done.contains(key)) return 0;
    final m = raw;
    m['storeChecks'] = [key, ...done].take(60).toList();
    _put(m);
    stats.earn(n, why, xp: 1000);
    return n;
  }

  List<String> get recent => [for (final x in asList(raw['recent'])) '$x'];
  int get packsOpened => (raw['packs'] as num?)?.toInt() ?? 0;
}
