// 14.1: the VALOWISH card collection. Every VALORANT cosmetic is a collectible
// card you buy with Minigames coins (just for fun, nothing real is unlocked):
// a daily coin store (4 skins + 4 accessories), a weekly Night Market of 6,
// card packs, duplicates you can sell, milestones, a daily check-in that grows
// every day, and coins for VALORANT matches. Synced as `cardBook`.
import 'dart:math' as math;

import 'anime_book.dart';
import 'app_data.dart';
import 'card_economy.dart';
import 'card_rules.dart';
import 'catalog.dart';
import 'game_content.dart' show ContractDef;
import 'json_util.dart';
import 'minigames.dart';
import 'monthly_packs.dart' show stableHash;
import 'pass_book.dart';
import 'prices.dart';
import 'prints.dart';
import 'tcg_book.dart';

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
  if (it.kind.startsWith('tcg:')) return it.icon.isNotEmpty;
  if (!it.known) return false;
  if (it.kind == 'skins') return !it.isDefault && it.weapon.isNotEmpty && it.icon.isNotEmpty && !it.name.toLowerCase().startsWith('standard ');
  if (it.kind == 'playertitles') return it.name.trim().isNotEmpty;
  return it.icon.isNotEmpty || it.small.isNotEmpty || it.hero.isNotEmpty;
}

/// 43.0: cards are worth ten times what they were.
const kWorth = 10;

/// 26.0: what a card is worth today: its base price times the moving market
/// index (card_economy.dart), so values rise and fall day to day.
int cardPrice(AppData d, Item it) => math.max(1, (baseCardPrice(d, it) * kWorth * CardEconomy.instance.index(it.id)).round());

/// How dear a card is next to the others (packs use it to decide rarity, so it
/// never moves). Its worth starts from ten times this.
int baseCardPrice(AppData d, Item it) {
  if (it.kind.startsWith('tcg:')) return kTcgTierCoins[TcgBook.instance.tier(it.id)] ?? 450;
  if (it.kind != 'skins') return kAccessoryCoins[it.kind] ?? 4000;
  final p = PriceBook.instance.price(it.id);
  if (p != null && p > 0) return p.round();
  final a = PriceBook.instance.availability(it, passOf: PassBook.instance.passOf, agentOf: PassBook.instance.agentOf, passesKnown: PassBook.instance.loaded);
  return a == Availability.battlePass || a == Availability.agent ? kPassSkinCoins : kUltraCoins;
}

int sellPrice(AppData d, Item it) => math.max(25, (cardPrice(d, it) * 0.1).round());

/// 43.0: what the whole collection is worth, for the leaderboard: one number,
/// saved when it moved by more than a hundredth.
void writeCardWorth(AppData d, Catalog c) {
  final book = CardBook(d), cards = book.cards;
  if (cards.isEmpty || c.kind('skins').isEmpty) return;
  var n = 0, known = 0;
  for (final e in cards.entries) {
    if (!TcgBook.instance.knows(e.key)) continue;
    known++;
    final p = cardPrice(d, cardItem(c, e.key));
    n += p * e.value + book.printExtra(e.key, p);
  }
  // Not while most of the names are still on their way.
  if (known < cards.length * 0.9) return;
  final was = (book.raw['worth'] as num?)?.toInt() ?? 0;
  if ((n - was).abs() * 100 <= was) return;
  book.putRaw('worth', n);
}

/// Duplicates gain value the longer you hold them (15.0): +25% a week, up to 3×
/// after 8 weeks. The last copy of a card sells for the base price.
double heldBonus(String since) {
  final t = DateTime.tryParse(since);
  if (t == null) return 1;
  final weeks = DateTime.now().toUtc().difference(t).inDays / 7;
  return math.min(3.0, 1 + 0.25 * weeks);
}

/// Rarity of a card, for its frame: the edition for skins, the kind otherwise.
String cardRarity(Item it) {
  if (it.kind.startsWith('tcg:')) return it.tierName.isEmpty ? (tcgGame(tcgGameOf(it.id))?.name ?? 'Card') : it.tierName;
  if (it.kind == 'skins') return it.edition.isEmpty ? 'Special' : it.edition;
  return switch (it.kind) { 'buddies' => 'Gun buddy', 'playercards' => 'Player card', 'sprays' => 'Spray', 'playertitles' => 'Title', 'flex' => 'Flex', _ => 'Card' };
}

/// Store picks (15.0): completely random from everything, with a chance (30%)
/// of showing again a card from the last store you saw.
Item? repeatPick(List<Item> pool, List<String> last, math.Random r, {Set<String> not = const {}}) {
  if (pool.isEmpty) return null;
  if (last.isNotEmpty && r.nextDouble() < 0.3) {
    final ids = pool.map((x) => x.id).toSet();
    final again = [for (final id in last) if (ids.contains(id) && !not.contains(id)) id];
    if (again.isNotEmpty) {
      final id = again[r.nextInt(again.length)];
      return pool.firstWhere((x) => x.id == id);
    }
  }
  for (var t = 0; t < 8; t++) {
    final x = pool[r.nextInt(pool.length)];
    if (!not.contains(x.id)) return x;
  }
  return pool[r.nextInt(pool.length)];
}

/// The same for a card game (without building every card).
Item? tcgRepeat(String game, List<String> last, math.Random r, {Set<String> not = const {}}) {
  // A show's first characters, the same before and after the rest is here.
  final g = (isAnime(game) ? TcgBook.instance.mix[game] : null) ?? TcgBook.instance.dealt(game);
  if (g == null || g.length == 0) return null;
  if (r.nextDouble() < 0.3) {
    final again = [for (final id in last) if (id.startsWith('tcg:$game:') && !not.contains(id)) id];
    if (again.isNotEmpty) {
      final x = TcgBook.instance.item(again[r.nextInt(again.length)]);
      if (x != null) return x;
    }
  }
  final l = g.dealt;
  for (var t = 0; t < 8 && l.isNotEmpty; t++) {
    final x = l[r.nextInt(l.length)];
    if (!not.contains(g.idAt(x)) && !CardRules.instance.banned(g.idAt(x))) return g.itemAt(x);
  }
  return null;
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

/// A random card of another card game (14.2), with the same low chance of
/// something new: cards you have are picked from your collection, new ones at
/// random from the game's whole list (without building every card).
Item? tcgPick(String game, Map<String, int> have, math.Random r, {double newChance = 0.2, Set<String> not = const {}, Map<int, int> odds = kTcgTierOdds}) {
  final g = TcgBook.instance.dealt(game);
  if (g == null || g.length == 0) return null;
  final owned = [for (final id in have.keys) if (id.startsWith('tcg:$game:') && !not.contains(id)) id];
  if (owned.isNotEmpty && r.nextDouble() >= newChance) {
    final x = TcgBook.instance.item(owned[r.nextInt(owned.length)]);
    if (x != null) return x;
  }
  // Roll a rarity first (rare tiers are a low chance), then a card of it.
  var roll = r.nextInt(odds.values.fold(0, (a, b) => a + b));
  var tier = 1;
  for (final e in odds.entries) {
    if (roll < e.value) {
      tier = e.key;
      break;
    }
    roll -= e.value;
  }
  Item? any;
  // 45.0: with every character of a show in its pack, the loved ones stay as
  // likely as they were among 25; the common card can be anyone.
  final top = isAnime(game) ? math.min(g.length, 25) : g.length;
  for (var t = 0; t < 60; t++) {
    var i = r.nextInt(top);
    if (top < g.length && i >= 18) i = 18 + r.nextInt(g.length - 18);
    if (g.tierAt(i) > tier || !g.pictured(i) || CardRules.instance.banned(g.idAt(i))) continue;
    final it = g.itemAt(i);
    any ??= it;
    if (!have.containsKey(it.id) && !not.contains(it.id)) return it;
  }
  return any ?? g.itemAt(r.nextInt(g.length));
}

/// One VALORANT match for WishCoins (16.2).
typedef VMatch = ({String id, bool won, int kills, int start, String account, int xp, String queue, int assists, int rounds, int plants, int party, int tier, int rr, int peak, int rrGain, int level});

/// The Vault (15.0): every 2 months, 10 rare cards (Exclusive and Ultra skins)
/// for the first month only. 43.0: the same cards for every player, with a
/// small stock they share, at 25 times what a card is worth.
const kVaultMultiplier = 25, kVaultMin = 250000;

({String id, bool open, DateTime opens, DateTime closes}) vaultPeriod([DateTime? at]) {
  final n = (at ?? DateTime.now()).toUtc();
  final startMonth = n.month.isOdd ? n.month : n.month - 1;
  final start = DateTime.utc(n.year, startMonth, 1);
  final closes = DateTime.utc(n.year, startMonth + 1, 1);
  final next = DateTime.utc(n.year, startMonth + 2, 1);
  final open = n.isBefore(closes);
  return (id: '${start.year}-${start.month}', open: open, opens: open ? start : next, closes: open ? closes : DateTime.utc(next.year, next.month + 1, 1));
}

String _prevPeriod(String id) {
  final y = int.parse(id.split('-')[0]), m = int.parse(id.split('-')[1]);
  final t = DateTime.utc(y, m - 2, 1);
  return '${t.year}-${t.month}';
}

/// Mixes this period's picks with last period's: each slot has a 30% chance of
/// showing again what was there last time.
List<T> withRepeats<T>(List<T> now, List<T> before, math.Random r, [Object? Function(T)? key]) {
  final k = key ?? (T x) => x;
  final out = <T>[];
  for (var i = 0; i < now.length; i++) {
    final again = i < before.length && r.nextDouble() < 0.3 && !out.any((x) => k(x) == k(before[i]));
    final x = again ? before[i] : now[i];
    out.add(out.any((y) => k(y) == k(x)) ? now[i] : x);
  }
  return out;
}

/// This period's cards, the same for everyone. What was there last time can
/// come back. [pool] in a fixed order.
List<String> vaultItems(Catalog c) {
  final p = vaultPeriod();
  final pool = c.kind('skins').where((x) => collectible(x) && (x.edition == 'Ultra' || x.edition == 'Exclusive')).toList()..sort((a, b) => a.id.compareTo(b.id));
  if (pool.length < 10) return const [];
  List<String> base(String id) => ([...pool]..shuffle(seededFor('vault-$id'))).take(10).map((x) => x.id).toList();
  return _allowed(withRepeats(base(p.id), base(_prevPeriod(p.id)), seededFor('vault-mix-${p.id}')));
}

/// Without the cards an admin banned.
List<String> _allowed(List<String> l) => [for (final x in l) if (!CardRules.instance.banned(x)) x];

/// The card games 43.1 brought: on for everyone, also with a choice made before.
const kNew431 = {'wrennymoo', 'tygadu', 'afterskoolhobby', 'openzoo', 'somethingmon', 'disgruntledgames', 'fireemblemcipher', 'vssystem2pcg', 'saintseiyaccg', 'thesimpsonstcg'};

/// Every card game's handful, in a fixed order: what the shop shares between
/// players is dealt from it, whatever games someone collects.
List<TcgGame> _sharedGames() {
  final m = TcgBook.instance.mix;
  return [for (final k in m.keys.toList()..sort()) if (!k.startsWith('own-') && !isAnime(k) && !TcgBook.instance.isLater(k) && m[k]!.dealt.isNotEmpty) m[k]!];
}

String _any(TcgGame g, math.Random r) => g.idAt(g.dealt[r.nextInt(g.dealt.length)]);

/// 16.0: the card-game Vault: 10 of the rarest cards of all the card games.
List<String> tcgVaultItems() {
  final games = _sharedGames();
  if (games.isEmpty) return const [];
  final p = vaultPeriod(), r = seededFor('tcgvault-${p.id}'), out = <String>[], from = <String>{};
  for (var t = 0; t < 4000 && out.length < 10; t++) {
    final g = games[r.nextInt(games.length)], i = g.dealt[r.nextInt(g.dealt.length)];
    // The rarest prints only, each of another game.
    if (g.tierAt(i) < (t < 3000 ? 5 : 4) || (t < 2000 && from.contains(g.info.id))) continue;
    if (!out.contains(g.idAt(i))) {
      out.add(g.idAt(i));
      from.add(g.info.id);
    }
  }
  return _allowed(out);
}

/// Bundles (15.0): every 2 months, on sale the first month, like the Vault.
/// VALORANT bundles hold a real bundle's cosmetics; card bundles mix every card
/// game. Bought whole, once each per period. 43.0: the same for every player,
/// with a shared stock, for 10 times what the cards inside are worth.
const kBundleMultiplier = 10, kBundleMin = 200000;

class CardBundle {
  const CardBundle(this.id, this.name, this.items, {this.cover});
  final String id, name;
  final List<String> items;
  final String? cover;
}

int vaultPrice(AppData d, Item it) => math.max(kVaultMin, cardPrice(d, it) * kVaultMultiplier);

/// The limited drop (15.0): 6 VALORANT cards a day, the same for everyone, each
/// with a small stock shared by all players (one per player). Completely random,
/// with a chance of yesterday's cards coming back.
List<String> dropItems(Catalog c, [DateTime? at]) {
  final day = CardBook.dayKey(at);
  final pool = [for (final k in ['skins', 'skins', 'skins', ...kAccessoryKinds]) ...c.kind(k).where(collectible)].toSet().toList()..sort((a, b) => a.id.compareTo(b.id));
  if (pool.length < 12) return const [];
  List<String> base(String key) {
    final r = seededFor('drop-$key');
    final out = <String>[];
    for (var t = 0; t < 40 && out.length < 6; t++) {
      final x = pool[r.nextInt(pool.length)];
      if (!out.contains(x.id)) out.add(x.id);
    }
    return out;
  }

  final today = base(day);
  final yesterday = base(CardBook.dayKey(_dayDate(day).subtract(const Duration(days: 1))));
  final r = seededFor('drop-mix-$day');
  final ids = <String>[];
  for (var i = 0; i < 6; i++) {
    final again = r.nextDouble() < 0.3 && i < yesterday.length && !ids.contains(yesterday[i]);
    final id = again ? yesterday[i] : today[i];
    ids.add(ids.contains(id) ? today[i] : id);
  }
  return _allowed(ids);
}

/// 16.0: the card-game limited drop, the same for every player: a card from
/// each of 6 card games, other games every day.
List<String> tcgDropItems([DateTime? at]) {
  final games = _sharedGames();
  if (games.isEmpty) return const [];
  final r = seededFor('tcgdrop-${CardBook.dayKey(at)}');
  games.shuffle(r);
  return _allowed([for (final g in games.take(6)) _any(g, r)]);
}

DateTime _dayDate(String k) => DateTime.parse('${k}T00:00:00Z');

const kMilestones = [10, 25, 50, 100, 150, 250, 400, 600, 800, 1000, 1500, 2000, 3000];
/// 18.0: milestones pay ten times more.
int milestoneReward(int n) => n * 50;

/// Packs: what's inside and how much they cost.
class CardPack {
  const CardPack(this.id, this.title, this.sub, this.price, this.skins, this.accessories, {this.tcg = 0, this.game = ''});
  final String id, title, sub;

  /// 27.1: a card game's own Limited pack ('' for the mixed ones).
  final String game;
  final int price, skins, accessories;
  /// Cards from your other card games (14.2).
  final int tcg;
}

const kPacks = [
  // 43.0: priced for cards that are worth ten times more.
  CardPack('allin', 'Everything pack', '1 weapon skin, 1 accessory and 2 cards from any card game', 38000, 1, 1, tcg: 2),
  CardPack('cards', 'Card game pack', '3 cards from any of the card games', 25000, 0, 0, tcg: 3),
  CardPack('big', 'Big card pack', '8 cards from any of the card games', 60000, 0, 0, tcg: 8),
  CardPack('mixed', 'Combo pack', '1 weapon skin and 2 cards from any card game', 30000, 1, 0, tcg: 2),
  CardPack('skin', 'Weapon pack', '1 random weapon skin, any edition', 15000, 1, 0),
  CardPack('accessory', 'Accessory pack', '3 random accessories', 14000, 0, 3),
  CardPack('vault', 'Vault pack', '3 weapon skins, one Premium or better', 45000, 3, 0),
];

/// How likely each edition is in a pack (higher editions are rarer).
/// 17.0: good cards are a low chance.
const kPackOdds = {'Select': 45, 'Deluxe': 30, 'Premium': 16, 'Exclusive': 6, 'Ultra': 3};

/// 27.1: Limited packs make good cards extremely rare (per 1,000).
const kLimitedSkinOdds = {'Select': 640, 'Deluxe': 270, 'Premium': 75, 'Exclusive': 12, 'Ultra': 3};
const kLimitedTcgOdds = {1: 640, 2: 250, 3: 85, 4: 20, 5: 4, 6: 1};

/// 27.1: every card game has its own Limited pack too, the priciest ones.
CardPack tcgLimitedPack(String game) {
  final name = tcgGame(game)?.name ?? 'Card game';
  return CardPack('tcg:$game', '$name pack', '3 $name cards', 50000, 0, 0, tcg: 3, game: game);
}

/// Card-game rarity odds in packs and packages (tier 1 common … 6 rarest).
const kTcgTierOdds = {1: 45, 2: 28, 3: 15, 4: 8, 5: 3, 6: 1};

class CardBook {
  CardBook(this.d) {
    final b = d.root['cardBook'];
    player = b is Map && b['seed'] is num ? '${b['seed']}' : '';
  }
  final AppData d;

  /// Who is playing on this device: what only they are dealt starts from it.
  static String player = '';

  /// 42.0: what you are dealt belongs to your account. Two accounts that began
  /// from the same data (one phone, a copied backup) get their own from here on.
  void tieTo(String user) {
    if (user.isEmpty || '${raw['seedOf'] ?? ''}' == user) return;
    final m = raw;
    m['seedOf'] = user;
    m['seed'] = seededFor('deal:$user').nextInt(1 << 30);
    _put(m);
    player = '${m['seed']}';
  }

  /// On the VALOWISH account, the same on every Riot profile (14.1.5).
  Map<String, dynamic> get raw {
    accountGameData(d);
    return Map<String, dynamic>.from(asMap(d.root['cardBook']));
  }

  /// Saves several parts at once.
  void putAll(Map<String, dynamic> m) => _put(m);

  void _put(Map<String, dynamic> m) {
    d.root['cardBook'] = m;
    d.save();
  }

  MiniStats get stats => MiniStats(d);
  int get coins => stats.coins;

  /// 32.0: worked out once per change (every change stores a new map), not on
  /// every call: asking for one card's count used to copy the collection.
  Map<String, int> get cards {
    final src = raw['cards'];
    if (src == null) return const {};
    if (!identical(src, _cardsOf)) {
      _cardsOf = src;
      _cards = Map.unmodifiable({for (final e in asMap(src).entries) '${e.key}': (e.value as num?)?.toInt() ?? 0}..removeWhere((k, v) => v <= 0));
    }
    return _cards;
  }

  static Object? _cardsOf;
  static Map<String, int> _cards = const {};
  int count(String id) => cards[id] ?? 0;
  bool has(String id) => count(id) > 0;
  int get unique => cards.length;
  int get duplicates => cards.values.fold(0, (n, c) => n + c - 1);
  String firstGot(String id) => '${asMap(raw['got'])[id] ?? ''}';

  /// 32.0: every date at once (sorting asked for the whole map per card).
  Map<String, dynamic> get gotDates => asMap(raw['got']);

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

  /// 40.0: what makes this player's packs, cases, Vault and stores their own.
  String get who => '$_seed';

  /// 43.0: the card games the shop deals from: every one, or the ones you
  /// picked in Settings (none with card games off).
  List<String> get dealGames {
    // Nothing is dealt until everything is here, so it doesn't change after.
    final t = TcgBook.instance..wantAnime = animeOn;
    if (!tcgOn || (!t.mixReady && !t.mixFailed)) return const [];
    return [for (final g in t.mix.keys) if (gameOn(g)) g]..sort();
  }

  /// Every game the shop could deal from, also the ones switched off: a store
  /// skips those, so switching a game doesn't deal you another store.
  List<String> get _allDealt => tcgOn ? (TcgBook.instance.mix.keys.toList()..sort()) : const [];

  /// Changes with the games you have on.
  String get dealKey => tcgOn ? '${stableHash(dealGames.join(','))}' : 'off';

  /// [dealGames], once this period's handful of cards is here; null while it loads.
  List<String>? get dealReady {
    final t = TcgBook.instance..wantAnime = animeOn;
    if (!tcgOn) return const [];
    if (!t.mixReady && !t.mixFailed) {
      t.ensureMix();
      return null;
    }
    return dealGames;
  }

  /// The card games with a Limited pack of their own. 43.1: every one you have
  /// on (43.0 only showed 4 a month), anime shows last.
  List<String> get soloGames => tcgOn
      ? [
          for (final g in kTcgGames) if (gameOn(g.id) && g.cards > 0) g.id,
          for (final g in TcgBook.instance.shows) if (gameOn(g.id)) g.id,
        ]
      : const [];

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
    final r = _rand('store-$day'), rules = CardRules.instance;
    // Yesterday's store (and the any-card slots): some of its cards can come back.
    final last = [...asList(saved['skins']), ...asList(saved['acc']), ...asList(saved['any'])].map((x) => '$x').toList();
    final skins = c.kind('skins').where((x) => collectible(x) && !rules.banned(x.id)).toList()..sort((a, b) => a.id.compareTo(b.id));
    final pick = <String>[];
    final weapons = <String>{};
    for (var t = 0; t < 40 && pick.length < 4; t++) {
      final x = repeatPick(skins.where((x) => !weapons.contains(x.weapon)).toList(), last, r);
      if (x == null) break;
      weapons.add(x.weapon);
      pick.add(x.id);
    }
    final acc = <String>[];
    final kinds = [...kAccessoryKinds]..shuffle(r);
    for (final k in kinds) {
      if (acc.length >= 4) break;
      final l = c.kind(k).where((x) => collectible(x) && !rules.banned(x.id)).toList()..sort((a, b) => a.id.compareTo(b.id));
      final x = repeatPick(l, last, r);
      if (x != null) acc.add(x.id);
    }
    if (pick.length < 4 || acc.length < 4) return (skins: pick, accessories: acc);
    final m = raw;
    m['lastShown'] = [...last, ...lastShown].toSet().take(40).toList();
    m['store'] = {'day': day, 'skins': pick, 'acc': acc, 'bought': <String>[]};
    _put(m);
    return (skins: pick, accessories: acc);
  }

  List<String> get boughtToday {
    final s = asMap(raw['store']);
    return s['day'] == dayKey() ? [for (final x in asList(s['bought'])) '$x'] : const [];
  }

  /// 27.1: the Night Market comes at random. Each month it has an even chance
  /// of opening (42.0: every player has their own), on a random day, and then stays open
  /// for 30 days with the same six cards. Some months it never comes.
  static const kNightChance = 0.5, kNightDays = 30;
  static ({DateTime start, DateTime end})? nightWindow([DateTime? at]) {
    final now = (at ?? DateTime.now()).toUtc();
    for (final back in const [0, 1]) {
      final m = DateTime.utc(now.year, now.month - back, 1);
      // The one that was open when 42.0 came out stays until its end.
      final r = m.year < 2027 || player.isEmpty ? math.Random(m.year * 100 + m.month + 7919) : seededFor('$player-nightwindow-${m.year}-${m.month}');
      if (r.nextDouble() >= kNightChance) continue;
      final start = DateTime.utc(m.year, m.month, 1 + r.nextInt(28));
      final end = start.add(const Duration(days: kNightDays));
      if (!now.isBefore(start) && now.isBefore(end)) return (start: start, end: end);
    }
    return null;
  }

  /// The open Night Market's key ('' when it's closed).
  static String nightKey() {
    final w = nightWindow();
    return w == null ? '' : 'nm-${dayKey(w.start)}';
  }

  static int secondsToNightEnd() => nightWindow()?.end.difference(DateTime.now().toUtc()).inSeconds ?? 0;

  /// The open Night Market: 6 cards with 15–54% off, for its 30 days
  /// (empty while it's closed).
  ({List<String> items, List<int> off}) nightMarket(Catalog c) {
    final wk = nightKey();
    if (wk.isEmpty) return (items: const [], off: const []);
    final saved = asMap(raw['night']);
    if (saved['week'] == wk && asList(saved['items']).length == 6 && asList(saved['bought']).isNotEmpty) {
      return (items: [for (final x in asList(saved['items'])) '$x'], off: [for (final x in asList(saved['off'])) (x as num).toInt()]);
    }
    final games = dealReady;
    if (games == null) return (items: const [], off: const []);
    final all = _allDealt, key = '431:${stableHash(all.join(','))}', mine = '$key:$dealKey';
    // A market made before other card games were turned on is remade if nothing was bought from it.
    final fresh = saved['week'] == wk && (saved['for'] ?? '') != mine && asList(saved['bought']).isEmpty;
    if (saved['week'] == wk && asList(saved['items']).length == 6 && !fresh) {
      return (items: [for (final x in asList(saved['items'])) '$x'], off: [for (final x in asList(saved['off'])) (x as num).toInt()]);
    }
    final r = _rand('night-$wk');
    final last = {...asList(saved['items']).map((x) => '$x'), ...lastShown}.toList();
    final l = c.kind('skins').where((x) => collectible(x) && !CardRules.instance.banned(x.id)).toList()..sort((a, b) => a.id.compareTo(b.id));
    if (l.length < 6) return (items: const [], off: const []);
    final items = <String>[];
    final rt = _rand('night-$wk-$key');
    for (var t = 0; t < 400 && items.length < 6; t++) {
      // With other card games on, most of the market is their cards.
      final x = games.isNotEmpty && rt.nextDouble() < 0.84
          ? _onOnly(tcgRepeat(all[rt.nextInt(all.length)], last, rt, not: items.toSet()))
          : repeatPick(l.where((x) => !items.contains(x.id)).toList(), last, r);
      if (x != null && !items.contains(x.id)) items.add(x.id);
    }
    if (items.length < 6) return (items: const [], off: const []);
    final off = [for (var i = 0; i < 6; i++) 15 + r.nextInt(40)];
    final m = raw;
    m['night'] = {'week': wk, 'items': items, 'off': off, 'bought': <String>[], 'seen': <String>[], 'for': mine};
    _put(m);
    return (items: items, off: off);
  }

  List<String> get boughtNight {
    final s = asMap(raw['night']);
    final k = nightKey();
    return k.isNotEmpty && s['week'] == k ? [for (final x in asList(s['bought'])) '$x'] : const [];
  }

  // ------------------------------------------------------------ buying

  void _add(Map<String, dynamic> m, String tagged) {
    final (id, number) = splitPrint(tagged);
    if (number != null) _number(m, id, add: number);
    final cs = Map<String, dynamic>.from(asMap(m['cards']));
    cs[id] = ((cs[id] as num?) ?? 0) + 1;
    m['cards'] = cs;
    if (cs[id] >= 2) {
      // Since when this card has a duplicate (its sell value grows with time).
      final ds = Map<String, dynamic>.from(asMap(m['dupeAt']));
      ds.putIfAbsent(id, () => DateTime.now().toUtc().toIso8601String());
      m['dupeAt'] = ds;
    }
    final got = Map<String, dynamic>.from(asMap(m['got']));
    got.putIfAbsent(id, () => DateTime.now().toUtc().toIso8601String());
    m['got'] = got;
    m['recent'] = [id, ...asList(m['recent']).map((x) => '$x').where((x) => x != id)].take(40).toList();
  }

  /// Buys one card from a store. Returns false when there aren't enough coins.
  bool buy(String id, int price, String name, {String from = 'store'}) {
    if (!payStore(price, 'Bought $name')) return false;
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

  /// Opens a pack: picks its cards (duplicates possible), pays and adds them.
  List<String>? openPack(Catalog c, CardPack p, {bool luck = false}) {
    final r = math.Random();
    final out = <String>[];
    final skins = c.kind('skins').where((x) => collectible(x) && !CardRules.instance.banned(x.id)).toList();
    final total = kLimitedSkinOdds.values.fold(0, (a, b) => a + b);
    for (var i = 0; i < p.skins; i++) {
      // Lucky: two rolls, the rarer edition (rarer editions come later) wins.
      var roll = luck ? math.max(r.nextInt(total), r.nextInt(total)) : r.nextInt(total);
      var ed = 'Select';
      for (final e in kLimitedSkinOdds.entries) {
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
      final pick = lowNewPick(c.kind(k).where((x) => collectible(x) && !CardRules.instance.banned(x.id)).toList(), cards, r);
      if (pick == null) return null;
      out.add(pick.id);
    }
    for (var i = 0; i < p.tcg; i++) {
      final from = p.game.isNotEmpty ? [p.game] : dealReady ?? const <String>[];
      if (from.isEmpty) return null;
      final pick = tcgPick(from[r.nextInt(from.length)], cards, r, not: out.toSet(), odds: kLimitedTcgOdds, newChance: 0.15);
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
  String dupeSince(String id) => '${asMap(raw['dupeAt'])[id] ?? ''}';

  /// What selling [n] copies brings: duplicates with their held bonus, the
  /// last copy at the base price.
  int sellValue(Item it, int n) {
    final have = count(it.id);
    final k = math.min(n, have);
    if (k <= 0) return 0;
    final dupes = math.min(k, have - 1), last = k - dupes;
    return (sellPrice(d, it) * heldBonus(dupeSince(it.id)) * dupes).round() + sellPrice(d, it) * last;
  }

  /// Sells [n] copies of a card (15.0: even the last one). 17.0: only with the
  /// Quick sell perk (7 days for 7,000); otherwise cards sell on the market.
  int sell(Item it, int n) {
    if (!stats.perkOn('quicksell')) return 0;
    final have = count(it.id);
    final k = math.min(n, have);
    if (k <= 0) return 0;
    final got = sellValue(it, k);
    removeCard(it.id, k);
    stats.earn(got, 'Sold ${k == 1 ? 'a copy' : '$k copies'} of ${it.name}', xp: 500 * k + got ~/ 5, selling: true);
    stats.bump('sold', k);
    return got;
  }

  /// A copy's print number (43.1) coming or going with it.
  void _number(Map<String, dynamic> m, String id, {int? add, int? out}) {
    final p = Map<String, dynamic>.from(asMap(m['prints'])), l = [...asList(p[id])];
    if (out != null) l.remove(out);
    if (add != null && !l.contains(add)) l.add(add);
    l.isEmpty ? p.remove(id) : p[id] = l;
    m['prints'] = p;
  }

  /// Takes copies out of the collection (selling, market, trades). Answers the
  /// last one with its print number ("card#3"), to send it on with.
  String removeCard(String tagged, [int n = 1]) {
    final m = raw;
    final (id, number) = splitPrint(tagged);
    var gone = tagged;
    for (var k = 0; k < n; k++) {
      // Copies without a number yet go first, then the highest number.
      final l = [for (final x in asList(asMap(m['prints'])[id])) if (x is num) x.toInt()]..sort();
      final out = number ?? (k == 0 ? nextOut(id) : l.length < count(id) - k || count(id) <= k ? null : l[count(id) - k - 1]);
      if (out != null) _number(m, id, out: out);
      gone = withPrint(id, out);
    }
    Prints.picked.remove(id);
    final cs = Map<String, dynamic>.from(asMap(m['cards']));
    final left = ((cs[id] as num?) ?? 0).toInt() - n;
    if (left > 0) {
      cs[id] = left;
    } else {
      cs.remove(id);
    }
    m['cards'] = cs;
    if (left < 2) {
      final ds = Map<String, dynamic>.from(asMap(m['dupeAt']))..remove(id);
      m['dupeAt'] = ds;
    }
    _put(m);
    return gone;
  }

  /// 42.1: takes out many cards in one save. Answers them with their print
  /// numbers, in the same order.
  List<String> removeCards(Iterable<String> ids) {
    final m = raw, gone = <String>[];
    final cs = Map<String, dynamic>.from(asMap(m['cards'])), ds = Map<String, dynamic>.from(asMap(m['dupeAt']));
    for (final id in ids) {
      final have = ((cs[id] as num?) ?? 0).toInt(), left = have - 1;
      final l = [for (final x in asList(asMap(m['prints'])[id])) if (x is num) x.toInt()]..sort();
      final out = l.length < have || have < 1 ? null : l[have - 1];
      if (out != null) _number(m, id, out: out);
      gone.add(withPrint(id, out));
      left > 0 ? cs[id] = left : cs.remove(id);
      if (left < 2) ds.remove(id);
    }
    m['cards'] = cs;
    m['dupeAt'] = ds;
    _put(m);
    return gone;
  }

  /// 43.0: cards an admin banned leave the collection for what they are worth in
  /// WishCoins. When one is allowed again its copies come back, and the
  /// WishCoins stay yours. Answers what changed: (banned, back, WishCoins).
  (List<String>, List<String>, int) settleBans(Catalog c) {
    final rules = CardRules.instance, kept = Map<String, dynamic>.from(asMap(raw['banned']));
    final back = [for (final id in kept.keys) if (!rules.banned(id)) id], out = [for (final id in cards.keys) if (rules.banned(id)) id];
    if (back.isEmpty && out.isEmpty) return (out, back, 0);
    final m = raw;
    final cs = Map<String, dynamic>.from(asMap(m['cards'])), ds = Map<String, dynamic>.from(asMap(m['dupeAt']));
    var pay = 0;
    for (final id in back) {
      cs[id] = ((cs[id] as num?) ?? 0) + ((kept.remove(id) as num?) ?? 0);
    }
    for (final id in out) {
      final n = ((cs.remove(id) as num?) ?? 0).toInt();
      ds.remove(id);
      kept[id] = ((kept[id] as num?) ?? 0) + n;
      pay += cardPrice(d, cardItem(c, id)) * n;
    }
    m['cards'] = cs;
    m['dupeAt'] = ds;
    m['banned'] = kept;
    _put(m);
    if (pay > 0) stats.transfer(pay, '${out.length} banned card${out.length == 1 ? '' : 's'} paid back');
    return (out, back, pay);
  }

  /// Puts cards into the collection (trades, deliveries, market buys).
  void addCards(List<String> ids) {
    if (ids.isEmpty) return;
    final m = raw;
    for (final id in ids) {
      _add(m, id);
    }
    _put(m);
  }

  /// Buys a card outside the stores (market, limited drop, vault).
  bool buyOther(String id, int price, String why, {bool pirate = false, bool vault = false}) {
    if (!(pirate || vault ? payStore(price, why, vault: vault) : stats.spend(price, why))) return false;
    addCards([id]);
    return true;
  }

  /// Bought from today's limited drop / this period's vault.
  bool boughtFor(String key, String id, String period) => '${raw['${key}For'] ?? ''}' == period && boughtIn(key, id);
  bool boughtIn(String key, String id) => [for (final x in asList(raw[key])) '$x'].contains(id);
  void markBought(String key, String id, String period) {
    final m = raw;
    final prev = '${m['${key}For'] ?? ''}';
    m[key] = [if (prev == period) ...asList(m[key]).map((x) => '$x'), id];
    m['${key}For'] = period;
    _put(m);
  }

  /// This period's VALORANT bundles (3), the same for every player.
  List<CardBundle> valorantBundles(Catalog c) {
    final p = vaultPeriod();
    final bs = c.kind('bundles').where((b) => c.themedContents(b).where(collectible).length >= 3).toList()..sort((a, b) => a.id.compareTo(b.id));
    if (bs.isEmpty) return const [];
    List<Item> base(String id) => ([...bs]..shuffle(seededFor('vbundle-$id'))).take(3).toList();
    final picks = withRepeats(base(p.id), base(_prevPeriod(p.id)), seededFor('vbundle-mix-${p.id}'), (x) => x.id);
    return [
      for (final b in picks)
        CardBundle('vb:${b.id}', b.name, _allowed([for (final x in c.themedContents(b).where(collectible).take(12)) x.id]), cover: b.hero.isNotEmpty ? b.hero : b.icon),
    ];
  }

  /// One bundle of 8 cards of a single game, for 3 games picked at random.
  List<CardBundle> gameBundles() {
    final p = vaultPeriod(), r = seededFor('gbundle-${p.id}');
    final games = [for (final g in _sharedGames()) if (g.dealt.length >= 30) g]..shuffle(r);
    return [
      for (final g in games.take(3))
        CardBundle('gb:${p.id}:${g.info.id}', '${g.info.name} bundle', _allowed(_eight(() => _any(g, r)))),
    ];
  }

  /// This period's card bundles (6 of 8 cards), from every card game with
  /// some VALORANT between them.
  List<CardBundle> cardBundles(Catalog c) {
    const names = ['Collector Crate', 'Mixed Deck', 'Grand Binder', 'Worlds Apart', 'Full House', 'Wild Draw'];
    final p = vaultPeriod(), r = seededFor('cbundle-${p.id}');
    final games = _sharedGames();
    final pool = [for (final k in ['skins', ...kAccessoryKinds]) ...c.kind(k).where(collectible)]..sort((a, b) => a.id.compareTo(b.id));
    if (pool.isEmpty || games.isEmpty) return const [];
    return [
      for (var b = 0; b < names.length; b++)
        CardBundle('cb:${p.id}:$b', names[b], _allowed(_eight(() => r.nextInt(9) == 0 ? pool[r.nextInt(pool.length)].id : _any(games[r.nextInt(games.length)], r)))),
    ];
  }

  static List<String> _eight(String Function() pick) {
    final out = <String>{};
    for (var t = 0; t < 60 && out.length < 8; t++) {
      out.add(pick());
    }
    return out.toList();
  }

  int bundlePrice(Catalog c, CardBundle b) => math.max(kBundleMin, b.items.fold<int>(0, (s, id) => s + cardPrice(d, cardItem(c, id))) * kBundleMultiplier);

  /// Buys a whole bundle; false when you can't afford it.
  bool buyBundle(Catalog c, CardBundle b) {
    if (boughtFor('bundlesBought', b.id, vaultPeriod().id) || b.items.isEmpty) return false;
    // 43.0: Pirate tokens don't reach the Vault and its bundles. 45.0: Rare
    // Pirate tokens do again, as they always said.
    if (!payStore(bundlePrice(c, b), 'Bought the ${b.name} bundle', vault: true)) return false;
    addCards(b.items);
    markBought('bundlesBought', b.id, vaultPeriod().id);
    return true;
  }

  /// The last stores you saw (for cards coming back).
  List<String> get lastShown => [for (final x in asList(raw['lastShown'])) '$x'];

  /// Sells every duplicate in the collection at once.
  int sellAllDuplicates(Catalog c) {
    if (!stats.perkOn('quicksell')) return 0;
    var total = 0, n = 0;
    final m = raw;
    final cs = Map<String, dynamic>.from(asMap(m['cards']));
    for (final e in cards.entries) {
      if (e.value <= 1) continue;
      total += (sellPrice(d, cardItem(c, e.key)) * heldBonus(dupeSince(e.key)) * (e.value - 1)).round();
      n += e.value - 1;
      cs[e.key] = 1;
    }
    if (n == 0) return 0;
    m['cards'] = cs;
    m['dupeAt'] = <String, dynamic>{};
    _put(m);
    stats.earn(total, 'Sold $n duplicate${n == 1 ? '' : 's'}', xp: math.min(100000, 500 * n + total * 2), selling: true);
    stats.bump('sold', n);
    return total;
  }

  // ------------------------------------------------------------ earning

  /// Daily check-in: day 1 gives 250 coins and every day in a row adds 75,
  /// up to 1,225 at day 14 (26.0, was 30 to 160). Missing a day starts again
  /// from day 1, unless you buy the streak back.
  ({int day, int reward, bool claimed}) get checkIn {
    final c = asMap(raw['checkIn']);
    final today = dayKey(), yesterday = dayKey(DateTime.now().toUtc().subtract(const Duration(days: 1)));
    final last = '${c['day'] ?? ''}';
    final n = (c['n'] as num?)?.toInt() ?? 0;
    if (last == today) return (day: n, reward: checkInReward(n), claimed: true);
    final next = last == yesterday ? n + 1 : 1;
    return (day: next, reward: checkInReward(next), claimed: false);
  }

  static int checkInReward(int day) => 250 + 75 * (math.min(day, 14) - 1);

  int claimCheckIn() {
    final c = checkIn;
    if (c.claimed) return 0;
    final m = raw;
    m['checkIn'] = {'day': dayKey(), 'n': c.day};
    _put(m);
    stats.earn(c.reward, 'Daily check-in, day ${c.day}', xp: 2000 + 500 * (math.min(c.day, 14) - 1));
    return c.reward;
  }

  /// 18.0.1: the daily play streak works like the check-in: play at least one
  /// VALORANT game a day, then claim that day's reward. Day 1 gives 2,000
  /// WishCoins and every day in a row adds 750, up to 11,750 at day 14
  /// (26.0, was 100 to 750): playing VALORANT pays far more than the app.
  ({int day, int reward, bool played, bool claimed}) get playStreak {
    final c = asMap(raw['playStreak']);
    final today = dayKey(), yesterday = dayKey(DateTime.now().toUtc().subtract(const Duration(days: 1)));
    final last = '${c['day'] ?? ''}';
    final n = (c['n'] as num?)?.toInt() ?? 0;
    if (last == today) return (day: n, reward: playReward(n), played: true, claimed: c['claimed'] == today);
    final next = last == yesterday ? n + 1 : 1;
    return (day: next, reward: playReward(next), played: false, claimed: false);
  }

  static int playReward(int day) => 2000 + 750 * (math.min(day, 14) - 1);

  /// 26.0: a broken streak can be bought back, day by day, at a price meant to
  /// make starting over the smarter choice: 50,000 (check-in) or 150,000
  /// (play) for every missed day, ×1 more for every full week the streak had.
  /// Up to 30 missed days; streaks of 2 days or more.
  static const kRestoreCheckIn = 50000, kRestorePlay = 150000;

  ({int streak, int missed, int cost})? restoreInfo(String key) {
    final c = asMap(raw[key]);
    final last = DateTime.tryParse('${c['day'] ?? ''}');
    final n = (c['n'] as num?)?.toInt() ?? 0;
    if (last == null || n < 2) return null;
    final now = DateTime.now().toUtc();
    final today = DateTime.utc(now.year, now.month, now.day);
    final missed = today.difference(DateTime.utc(last.year, last.month, last.day)).inDays - 1;
    if (missed < 1 || missed > 30) return null;
    final per = key == 'playStreak' ? kRestorePlay : kRestoreCheckIn;
    return (streak: n, missed: missed, cost: per * missed * (1 + n ~/ 7));
  }

  /// Pays to bring a streak back: it continues as if yesterday was done.
  bool restoreStreak(String key) {
    final r = restoreInfo(key);
    if (r == null || !stats.spend(r.cost, 'Bought back a ${r.streak}-day ${key == 'playStreak' ? 'play' : 'check-in'} streak (${r.missed} missed day${r.missed == 1 ? '' : 's'})')) return false;
    final m = raw;
    m[key] = {...asMap(m[key]), 'day': dayKey(DateTime.now().toUtc().subtract(const Duration(days: 1)))};
    _put(m);
    return true;
  }

  int claimPlayStreak() {
    final p = playStreak;
    if (!p.played || p.claimed) return 0;
    final m = raw;
    m['playStreak'] = {...asMap(m['playStreak']), 'claimed': dayKey()};
    _put(m);
    stats.earn(p.reward, 'Play streak, day ${p.day}', xp: 3000 + 750 * (math.min(p.day, 14) - 1));
    return p.reward;
  }

  /// 18.0.2: every purchase made in the VALORANT game that VALOWISH records
  /// itself (seen on your Riot account, not logged by hand) pays 20,000
  /// WishCoins, once each. Only purchases made after this started count.
  static const kGamePurchaseCoins = 20000;
  int payGamePurchases(List<Map<String, dynamic>> detected) {
    final m = raw;
    final since = DateTime.tryParse('${m['buySince'] ?? ''}');
    if (since == null) {
      m['buySince'] = DateTime.now().toUtc().toIso8601String();
      _put(m);
      return 0;
    }
    final paid = [for (final x in asList(m['buyPaid'])) '$x'];
    final now = <String>[];
    for (final x in detected) {
      final id = '${x['itemId'] ?? ''}';
      final at = DateTime.tryParse('${x['date'] ?? ''}');
      if (id.isEmpty || at == null || at.isBefore(since)) continue;
      final key = '${id.hashCode.toUnsigned(32).toRadixString(36)}-${at.toUtc().toIso8601String().substring(0, 16)}';
      if (paid.contains(key) || now.contains(key)) continue;
      now.add(key);
    }
    if (now.isEmpty) return 0;
    m['buyPaid'] = [...now, ...paid].take(300).toList();
    _put(m);
    final total = kGamePurchaseCoins * now.length;
    stats.earn(total, now.length == 1 ? 'Bought in VALORANT' : '${now.length} purchases in VALORANT', boost: false);
    return total;
  }

  /// 19.0: small helpers for the monthly packs (monthly_packs.dart).
  Map<String, dynamic> rawMap(String key) => Map<String, dynamic>.from(asMap(raw[key]));
  void putRaw(String key, Object value) {
    final m = raw;
    m[key] = value;
    _put(m);
  }

  void bumpRaw(String key, int n) {
    final m = raw;
    m[key] = ((m[key] as num?) ?? 0) + n;
    _put(m);
  }

  // ------------------------------------------------------------ 21.0 tokens

  /// Tokens (27.4: an armed token stays on until you turn it off or run out):
  ///   luck     every card of an opening rolls twice, the rarer one kept
  ///   pirate   a free store purchase, when you have the WishCoins for it
  ///   rare     Rare Pirate: a free store purchase even without the WishCoins
  ///   keys     a free case or crate opening each
  ///   tickets  a free Spin or Jackpot each
  ///   free     Free Token: a free opening of anything (packs, singles,
  ///            cases, crates, Spin, Jackpot)
  ///   limited  43.1: one more Limited pack once the month's are used (you
  ///            still pay for the pack)
  Map<String, dynamic> get _tok => rawMap('tokens');
  int tokenCount(String k) => (_tok[k] as num?)?.toInt() ?? 0;
  bool tokenArmed(String k) => _tok['${k}On'] == true && tokenCount(k) > 0;
  void armToken(String k, bool on) => putRaw('tokens', _tok..['${k}On'] = on);

  int get luckTokens => tokenCount('luck');
  int get pirateTokens => tokenCount('pirate');
  int get rareTokens => tokenCount('rare');
  int get keyTokens => tokenCount('keys');
  int get ticketTokens => tokenCount('tickets');
  int get freeTokens => tokenCount('free');
  int get limitedTokens => tokenCount('limited');
  bool get luckArmed => tokenArmed('luck');
  bool get pirateArmed => tokenArmed('pirate');
  bool get rareArmed => tokenArmed('rare');

  void addTokens({int luck = 0, int pirate = 0, int rare = 0, int keys = 0, int tickets = 0, int free = 0, int limited = 0}) {
    final add = {'limited': limited, 'luck': luck, 'pirate': pirate, 'rare': rare, 'keys': keys, 'tickets': tickets, 'free': free};
    if (add.values.every((v) => v <= 0)) return;
    final t = _tok;
    for (final e in add.entries) {
      if (e.value > 0) t[e.key] = tokenCount(e.key) + e.value;
    }
    putRaw('tokens', t);
  }

  /// 34.0: tokens leaving in a gift, and arriving in one.
  static const _kinds = {'luck', 'pirate', 'rare', 'keys', 'tickets', 'free', 'limited'};
  void giveTokens(Map<String, int> n) => _moveTokens(n, -1);
  void takeTokens(Map<String, int> n) => _moveTokens(n, 1);
  void _moveTokens(Map<String, int> n, int by) {
    if (n.values.every((x) => x <= 0)) return;
    final t = _tok;
    for (final e in n.entries) {
      if (e.value > 0 && _kinds.contains(e.key)) t[e.key] = math.max(0, tokenCount(e.key) + e.value * by);
    }
    putRaw('tokens', t);
  }

  void armLuck(bool on) => armToken('luck', on);
  void armPirate(bool on) => armToken('pirate', on);

  bool _take(String k, [int n = 1]) {
    if (n <= 0) return true;
    if (!tokenArmed(k) || tokenCount(k) < n) return false;
    final t = _tok;
    t[k] = tokenCount(k) - n;
    putRaw('tokens', t);
    return true;
  }

  /// 43.1: uses a Limited Token for one more Limited pack.
  bool takeLimited() {
    if (limitedTokens < 1) return false;
    putRaw('tokens', _tok..['limited'] = limitedTokens - 1);
    return true;
  }

  /// Uses an armed Luck token; true when this opening is lucky.
  bool takeLuck() => _take('luck');

  /// Which token would pay for a store purchase of [price]: 'pirate' (needs
  /// the WishCoins), 'rare' (doesn't), or '' for none.
  /// 45.0: in the Vault ([vault]) only a Rare Pirate token does.
  String storeToken(int price, {bool vault = false}) => pirateArmed && coins >= price && !vault
      ? 'pirate'
      : rareArmed
          ? 'rare'
          : '';

  /// Whether you can buy something of [price] in a store now.
  bool canBuyStore(int price) => coins >= price || rareArmed;

  bool takePirate() => _take('pirate');

  /// Pays for a store purchase, with an armed Pirate or Rare Pirate token.
  bool payStore(int price, String why, {bool vault = false}) {
    final tk = storeToken(price, vault: vault);
    if (tk.isNotEmpty && _take(tk)) {
      stats.earn(0, '$why (${tk == 'rare' ? 'Rare Pirate token' : 'Pirate token'})', boost: false);
      return true;
    }
    return stats.spend(price, why);
  }

  /// The kind of opening a pack is, for keys, tickets and Free Tokens:
  /// 'case', 'crate', 'spin', 'jackpot', 'single' or 'pack'.
  static String openingKind({required bool spin, required bool single, required String kind}) => kind == 'case' || kind == 'crate' || kind == 'jackpot'
      ? kind
      : spin
          ? 'spin'
          : single
              ? 'single'
              : 'pack';

  /// How many of [n] openings your armed tokens pay for.
  int freeOpenings(String cat, int n) {
    var a = tokenArmed('free') ? freeTokens : 0;
    if ((cat == 'case' || cat == 'crate') && tokenArmed('keys')) a += keyTokens;
    if ((cat == 'spin' || cat == 'jackpot') && tokenArmed('tickets')) a += ticketTokens;
    return math.min(n, a);
  }

  /// What [n] openings cost after tokens ([deal] is the bundle price when
  /// no token is used, like 5 spins for the price of 3).
  int openingCost(String cat, int unit, int n, {int? deal}) {
    final f = freeOpenings(cat, n);
    return f == 0 ? (deal ?? unit * n) : unit * (n - f);
  }

  /// Pays for [n] openings: keys or tickets first, then Free Tokens, then
  /// WishCoins. False when you can't afford the rest.
  bool payOpenings(String cat, int unit, int n, String why, {int? deal}) {
    final f = freeOpenings(cat, n);
    final cost = openingCost(cat, unit, n, deal: deal);
    if (cost > 0 && !stats.spend(cost, why)) return false;
    var left = f;
    final special = cat == 'case' || cat == 'crate' ? 'keys' : (cat == 'spin' || cat == 'jackpot' ? 'tickets' : '');
    if (special.isNotEmpty && tokenArmed(special)) {
      final k = math.min(left, tokenCount(special));
      _take(special, k);
      left -= k;
    }
    if (left > 0) _take('free', left);
    if (f > 0) stats.earn(0, '$why ($f free with tokens)', boost: false);
    return true;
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

  /// Win streaks: from the 2nd win in a row, +5 more per win (up to +25).
  static int streakBonus(int streak) => streak < 2 ? 0 : math.min(25, 5 * (streak - 1));
  int get winStreak => (raw['winStreak'] as num?)?.toInt() ?? 0;

  /// Records new matches (oldest first, so streaks count in order); returns coins earned.
  /// 16.2: a VALORANT match pays far more than anything else, with no caps.
  /// Competitive 3000 (+1000 for a win), Unrated 2000 (+1000), Swiftplay 1500
  /// (+500); every other mode (and any new one) 1000 to 1500, mostly 1000
  /// (+500). Then the extras, the match's after-game XP as WishCoins, the
  /// first win of the day, then the rank and party multipliers.
  static const kModeCoins = {'premier': 6000, 'competitive': 3000, 'unrated': 2000, 'swiftplay': 1500};
  static const kModeWin = {'premier': 2500, 'competitive': 1000, 'unrated': 1000, 'swiftplay': 500};
  static const kOtherWin = 500, kStreakCoins = 300, kStreakMax = 10, kKillCoins = 30, kAssistCoins = 20, kRoundCoins = 40, kPlantCoins = 100;
  static const kFirstWinCoins = 1000, kRrCoins = 50;

  static bool knownMode(String queue) => kModeCoins.containsKey(queue.toLowerCase());

  /// What a mode pays before the extras. Other modes: 1000 to 1500 for each
  /// match, mostly close to 1000 ([matchId] decides, so it never changes).
  static int modeCoins(String queue, [String matchId = '']) {
    final known = kModeCoins[queue.toLowerCase()];
    if (known != null) return known;
    final r = math.Random(matchId.hashCode).nextDouble();
    return 1000 + (500 * r * r * r * r).round();
  }

  static int winCoins(String queue) => kModeWin[queue.toLowerCase()] ?? kOtherWin;

  /// Rank multiplier: every rank pays more than the one below (Iron 1 ×1.15 up
  /// to Radiant ×4.75), RR in the rank adds up to one more step, and your peak
  /// rank adds ×0.05 per rank. Unranked is ×1.
  static double rankMultiplier(int tier, int rr, int peak) {
    if (tier < 3 && peak < 3) return 1;
    final t = tier < 3 ? 0.0 : 0.15 * (tier - 2) + 0.15 * (math.min(rr, 200) / 100).clamp(0, 2);
    final p = peak < 3 ? 0.0 : 0.05 * (peak - 2);
    return 1 + t + p;
  }

  /// 17.0: your Riot account level: +0.25% per level, up to ×2 (level 400).
  static double levelMultiplier(int level) => 1 + (level.clamp(0, 400) / 400);

  /// Party multiplier: solo ×1, duo ×1.5, trio ×2, four ×2.5, five-stack ×3.
  static double partyMultiplier(int size) => 1 + 0.5 * (size.clamp(1, 5) - 1);

  static String modeName(String queue) => switch (queue.toLowerCase()) {
        'competitive' => 'Competitive',
        'premier' => 'Premier',
        'unrated' => 'Unrated',
        'swiftplay' => 'Swiftplay',
        'spikerush' => 'Spike Rush',
        'deathmatch' => 'Deathmatch',
        'hurm' => 'Team Deathmatch',
        'ggteam' => 'Escalation',
        'newmap' => 'New Map',
        '' => 'Custom',
        final q => q[0].toUpperCase() + q.substring(1),
      };

  ({int coins, int bonus, int streak}) addMatches(List<VMatch> found) {
    final have = claimedMatches.toSet();
    var total = 0, n = 0, bonus = 0, streak = winStreak, xp = 0, firsts = 0;
    final ids = <String>[];
    final firstWin = Map<String, dynamic>.from(asMap(raw['firstWin']));
    for (final f in [...found]..sort((a, b) => a.start.compareTo(b.start))) {
      if (have.contains(f.id)) continue;
      streak = f.won ? streak + 1 : 0;
      final rank = rankMultiplier(f.tier, f.rr, f.peak), party = partyMultiplier(f.party), lvl = levelMultiplier(f.level);
      // 17.0: the party and your account level count for XP too. 43.0: once: the
      // XP's own WishCoins are multiplied with the rest of the match below.
      final mx = (f.xp * rank * party * lvl).round();
      xp += mx;
      final b = f.won && streak >= 2 ? math.min(kStreakMax, streak - 1) * kStreakCoins : 0;
      bonus += b;
      var c = modeCoins(f.queue, f.id) + (f.won ? winCoins(f.queue) : 0) + b + f.kills * kKillCoins + f.assists * kAssistCoins + f.rounds * kRoundCoins + f.plants * kPlantCoins + f.xp;
      // First win of the day, per Riot account.
      final day = dayKey(DateTime.fromMillisecondsSinceEpoch(f.start, isUtc: true));
      if (f.won && firstWin[f.account] != day) {
        firstWin[f.account] = day;
        c += kFirstWinCoins;
        firsts++;
      }
      var got = c * rank * party * lvl;
      if (f.rrGain > 0) got += f.rrGain * rank * kRrCoins;
      total += got.round();
      ids.add(f.id);
      n++;
    }
    if (n == 0) return (coins: 0, bonus: 0, streak: winStreak);
    stats.bump('valorant', n);
    final m = raw;
    // 18.0: the play streak: days in a row with at least one match.
    final ps = Map<String, dynamic>.from(asMap(m['playStreak']));
    final days = {for (final f in found) if (ids.contains(f.id)) dayKey(DateTime.fromMillisecondsSinceEpoch(f.start, isUtc: true))}.toList()..sort();
    for (final day in days) {
      final last = '${ps['day'] ?? ''}';
      if (day.compareTo(last) <= 0) continue;
      final y = dayKey(DateTime.parse('${day}T00:00:00Z').subtract(const Duration(days: 1)));
      ps['n'] = last == y ? ((ps['n'] as num?)?.toInt() ?? 0) + 1 : 1;
      ps['day'] = day;
    }
    m['playStreak'] = ps;
    m['matches'] = [...ids, ...claimedMatches].take(300).toList();
    m['winStreak'] = streak;
    m['firstWin'] = firstWin;
    m['bestWinStreak'] = math.max((m['bestWinStreak'] as num?)?.toInt() ?? 0, streak);
    _put(m);
    stats.earn(total, '$n VALORANT match${n == 1 ? '' : 'es'}${firsts > 0 ? ' (first win of the day)' : ''}${bonus > 0 ? ' (win streak)' : ''}', xp: xp);
    return (coins: total, bonus: bonus, streak: streak);
  }

  // ------------------------------------------------------------ other card games (14.2)

  /// 40.0: every card game is on for everyone, until you choose otherwise in
  /// Settings (a choice made before 40.0 starts over, once).
  Map get _tcg {
    final t = asMap(raw['tcg']);
    return t['v'] == 40 || t['v'] == 41 ? t : const {'on': true, 'all': true};
  }

  /// 43.1: what is saved is what you switched off, so every card game added
  /// later is on. Games someone had left out before stay off.
  Set<String> get offGames {
    final t = _tcg;
    if (t['v'] == 41) return {for (final x in asList(t['off'])) '$x'};
    final l = t['all'] == true ? const <String>{} : {for (final x in asList(t['games'])) '$x'};
    return l.isEmpty ? const {} : {for (final g in kTcgGames) if (!l.contains(g.id) && !kNew431.contains(g.id) && !g.id.startsWith('own-')) g.id};
  }

  /// Anime as a whole; single shows are in [offGames] too.
  static const kAnimeAll = 'anime';
  bool get animeOn => tcgOn && !offGames.contains(kAnimeAll);
  bool gameOn(String g) {
    if (!tcgOn) return false;
    final off = offGames;
    return !off.contains(g) && !(isAnime(g) && off.contains(kAnimeAll));
  }

  Item? _onOnly(Item? it) => it == null || (it.id.startsWith('tcg:') && !gameOn(tcgGameOf(it.id))) ? null : it;

  bool get tcgOn => _tcg['on'] == true;

  /// The card games you have on (anime shows aren't in it: see [animeOn]).
  List<String> get tcgGames {
    final off = offGames;
    return [for (final g in kTcgGames) if (!off.contains(g.id)) g.id];
  }

  /// The games to collect from now (none when turned off).
  List<String> get activeGames => tcgOn ? tcgGames : const [];
  /// Turned-on games whose card lists are downloaded.
  List<String> get readyGames => [for (final g in activeGames) if (TcgBook.instance.loaded(g)) g];

  void setTcg({bool? on, List<String>? games}) {
    final m = raw;
    final off = {...offGames};
    if (games != null) {
      for (final g in kTcgGames) {
        games.contains(g.id) ? off.remove(g.id) : off.add(g.id);
      }
    }
    m['tcg'] = {'v': 41, 'on': on ?? tcgOn, 'off': off.toList()..sort()};
    _put(m);
  }

  /// Switches card games, anime shows or all of anime ([kAnimeAll]).
  void switchGames(Iterable<String> ids, bool on) {
    final m = raw, off = {...offGames};
    on ? off.removeAll(ids) : off.addAll(ids);
    m['tcg'] = {'v': 41, 'on': tcgOn, 'off': off.toList()..sort()};
    _put(m);
  }

  /// The anime shows you have a card of.
  List<String> get ownedShows {
    _lookOwned();
    return _ownedShows;
  }

  /// Every card game you have a card of: switched off, its cards stay in your
  /// collection.
  Set<String> get ownedGames {
    _lookOwned();
    return _ownedGames;
  }

  void _lookOwned() {
    final c = cards;
    if (!identical(c, _showsOf)) {
      _showsOf = c;
      final have = {for (final id in c.keys) if (id.startsWith('tcg:')) tcgGameOf(id)};
      _ownedGames = have;
      _ownedShows = [for (final s in TcgBook.instance.shows) if (have.contains(s.id)) s.id];
      if (TcgBook.instance.shows.isEmpty) _showsOf = null;
    }
  }

  static Set<String> _ownedGames = const {};

  static Object? _showsOf;
  static List<String> _ownedShows = const [];

  /// Every kind of card the collection shows: VALORANT's, then each game turned on.
  List<(String, String)> get kinds => [...kCardKinds, if (tcgOn) for (final g in kTcgGames) if (gameOn(g.id) || ownedGames.contains(g.id)) ('tcg:${g.id}', g.name), if (tcgOn) for (final g in ownedShows) ('tcg:$g', tcgGame(g)!.name)];

  /// Today's 8 "any card" slots (card games on): a card of any game, VALORANT
  /// being one of them.
  List<String> anySlots(Catalog c) {
    final games = dealReady ?? const <String>[];
    if (games.isEmpty) return const [];
    final day = dayKey();
    final saved = asMap(raw['store']);
    final all = _allDealt, key = '431:${stableHash(all.join(','))}', mine = '$key:$dealKey';
    if (saved['day'] == day && saved['anyFor'] == mine && asList(saved['any']).length == 8) return [for (final x in asList(saved['any'])) '$x'];
    final r = _rand('any-$day-$key');
    final last = lastShown;
    final out = <String>[];
    for (var t = 0; t < 600 && out.length < 8; t++) {
      Item? x;
      if (r.nextInt(10) > 0) {
        x = _onOnly(tcgRepeat(all[r.nextInt(all.length)], last, r, not: out.toSet()));
      } else {
        final k = ['skins', 'skins', ...kAccessoryKinds][r.nextInt(2 + kAccessoryKinds.length)];
        x = repeatPick(c.kind(k).where((i) => collectible(i) && !CardRules.instance.banned(i.id) && !out.contains(i.id)).toList()..sort((a, b) => a.id.compareTo(b.id)), last, r);
      }
      if (x != null && !out.contains(x.id)) out.add(x.id);
    }
    if (out.length < 8 || saved['day'] != day) return out;
    final m = raw;
    m['store'] = {...saved, 'any': out, 'anyFor': mine};
    _put(m);
    return out;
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
  static const kMissionCoins = 2000, kTierCoins = 100, kStoreCheckCoins = 5, kNightCheckCoins = 10, kAccessoryCheckCoins = 5;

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

  /// 16.2 battle pass: each tier pays 100 more than the one before it on its
  /// page, and each page steps by 100 more (page 1: 100, 200, …; page 2: 200,
  /// 400, …). Epilogue tiers pay 1000. Finishing a page adds 500, and
  /// finishing the whole pass pays 10,000 to 50,000 (above 10,000 is rare).
  static const kEpilogueTierCoins = 1000, kPageDoneCoins = 500;

  static int tierCoins(ContractDef? def, int tier) {
    if (def == null || tier < 1 || tier > def.levels.length) return kTierCoins;
    final l = def.levels[tier - 1];
    if (l.epilogue) return kEpilogueTierCoins;
    final pos = def.levels.sublist(0, tier).where((x) => x.chapter == l.chapter).length;
    return pos * kTierCoins * (l.chapter + 1);
  }

  static bool pageDone(ContractDef? def, int tier) => def != null && tier >= 1 && tier <= def.levels.length && (tier == def.levels.length || def.levels[tier].chapter != def.levels[tier - 1].chapter);

  /// Pays for battle pass tiers reached since last time (account:contract → tier).
  /// The first time a pass is seen it only remembers where you are.
  ({int coins, int n}) payPass(Map<String, (int, ContractDef?)> levels) {
    final seen = Map<String, dynamic>.from(asMap(raw['passLevels']));
    // 18.0: tiers reached before VALOWISH saw the pass pay too (once): the
    // first time a pass is seen, and once for passes seen before 18.0.
    final back = raw['passBack18'] != true;
    var tiers = 0, c = 0, pages = 0, done = 0;
    levels.forEach((k, v) {
      final known = (seen[k] as num?)?.toInt();
      final before = known == null || back ? 0 : known;
      final def = v.$2;
      if (v.$1 > before) {
        for (var t = before + 1; t <= v.$1; t++) {
          tiers++;
          c += tierCoins(def, t);
          if (pageDone(def, t)) {
            c += kPageDoneCoins;
            pages++;
          }
          if (def != null && t == def.levels.length) {
            final r = math.Random().nextDouble();
            c += 10000 + (40000 * math.pow(r, 8)).round();
            done++;
          }
        }
      }
      if (known == null || v.$1 > known) seen[k] = v.$1;
    });
    final m = raw;
    m['passLevels'] = seen;
    if (levels.isNotEmpty) m['passBack18'] = true;
    _put(m);
    if (tiers == 0) return (coins: 0, n: 0);
    stats.earn(c, '$tiers battle pass tier${tiers == 1 ? '' : 's'}${pages > 0 ? ', $pages page${pages == 1 ? '' : 's'} finished' : ''}${done > 0 ? ', pass completed!' : ''}');
    return (coins: c, n: tiers);
  }

  /// 16.2 daily checkpoints: 50 per part, 500 per checkpoint finished (keys:
  /// account:day:index for checkpoints, account:day:index:part for parts).
  static const kCheckpointCoins = 500, kCheckpointPartCoins = 50, kCheckpointXp = 2000;
  ({int coins, int n}) payCheckpoints(List<String> keys, [List<String> parts = const []]) {
    final paid = _list('checkpointsPaid').toSet();
    final fresh = keys.where((k) => !paid.contains(k)).toSet().toList();
    final freshParts = parts.where((k) => !paid.contains(k)).toSet().toList();
    if (fresh.isEmpty && freshParts.isEmpty) return (coins: 0, n: 0);
    final m = raw;
    m['checkpointsPaid'] = [...fresh, ...freshParts, ..._list('checkpointsPaid')].take(400).toList();
    _put(m);
    final c = fresh.length * kCheckpointCoins + freshParts.length * kCheckpointPartCoins;
    stats.earn(c, '${fresh.length} VALORANT daily checkpoint${fresh.length == 1 ? '' : 's'}${freshParts.isEmpty ? '' : ' (${freshParts.length} part${freshParts.length == 1 ? '' : 's'})'}', xp: fresh.length * kCheckpointXp);
    return (coins: c, n: fresh.length);
  }

  /// Riot account levels: 20 WishCoins per level gained (account → level). The
  /// first time an account is seen it only remembers its level.
  static const kRiotLevelCoins = 20;
  ({int coins, int n}) payRiotLevels(Map<String, int> levels) {
    final seen = Map<String, dynamic>.from(asMap(raw['riotLevels']));
    // 18.0: levels you had before VALOWISH pay too (once).
    final back = raw['levelBack18'] != true;
    var n = 0;
    levels.forEach((k, v) {
      final known = (seen[k] as num?)?.toInt();
      final before = known == null || back ? 0 : known;
      if (v > before) n += v - before;
      if (known == null || v > known) seen[k] = v;
    });
    final m = raw;
    m['riotLevels'] = seen;
    if (levels.isNotEmpty) m['levelBack18'] = true;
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
