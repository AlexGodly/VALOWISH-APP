// 19.0: monthly Packs and Singles. Every month brings 10 new packs (100 cards
// each, 10 cards per opening) and 10 new singles (40 cards each, 1 card per
// pull). What's in them is worked out from the month and the player (40.0:
// everyone has their own packs), without anything stored online. Each pack has 1 top
// card, then 2 cards a tier lower, then 3, then 4 and so on; the rest are
// random cards. The rare tiers are very hard to hit.
import 'dart:collection';
import 'dart:math' as math;

import 'app_data.dart';
import 'card_book.dart';
import 'card_rules.dart';
import 'catalog.dart';
import 'prices.dart';
import 'tcg_book.dart';

/// A stable hash (String.hashCode can differ between platforms and runs).
int stableHash(String s) {
  var h = 0x811c9dc5;
  for (final c in s.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0xFFFFFFFF;
  }
  return h & 0x7FFFFFFF;
}

/// 39.1: what a pack is dealt from: VALORANT cards, then card games, in the
/// order of their ids. Only the cards that are picked are made, so a game with
/// 30,000 cards costs a pack next to nothing.
class PackPool extends ListBase<Item> {
  PackPool(this.val, List<TcgGame> games) : games = [...games]..sort((a, b) => 'tcg:${a.info.id}:'.compareTo('tcg:${b.info.id}:'));

  /// Sorted by id; every VALORANT id comes before 'tcg:'.
  final List<Item> val;
  final List<TcgGame> games;

  @override
  late final int length = games.fold(val.length, (n, g) => n + g.dealt.length);
  @override
  set length(int n) => throw UnsupportedError('fixed');
  @override
  void operator []=(int i, Item v) => throw UnsupportedError('fixed');
  @override
  Item operator [](int i) {
    if (i < val.length) return val[i];
    var at = i - val.length;
    for (final g in games) {
      if (at < g.dealt.length) return g.make(g.dealt[at]);
      at -= g.dealt.length;
    }
    throw RangeError.index(i, this);
  }
}

String monthKey([DateTime? at]) {
  final t = (at ?? DateTime.now()).toUtc();
  return '${t.year}-${t.month.toString().padLeft(2, '0')}';
}

/// Time left until the next month's packs.
Duration untilNextMonth([DateTime? at]) {
  final t = (at ?? DateTime.now()).toUtc();
  final next = t.month == 12 ? DateTime.utc(t.year + 1) : DateTime.utc(t.year, t.month + 1);
  return next.difference(t);
}

const _first = ['Neon', 'Radiant', 'Shadow', 'Crimson', 'Frost', 'Solar', 'Void', 'Golden', 'Midnight', 'Arcane', 'Storm', 'Ember', 'Crystal', 'Phantom', 'Prime', 'Glitch', 'Spectral', 'Royal', 'Toxic', 'Celestial', 'Ruin', 'Nova', 'Onyx', 'Sakura', 'Tidal', 'Venom', 'Lunar', 'Iron', 'Astral', 'Inferno'];
const _second = ['Rush', 'Reign', 'Origins', 'Protocol', 'Fracture', 'Legacy', 'Eclipse', 'Uprising', 'Ascent', 'Overdrive', 'Dynasty', 'Vortex', 'Requiem', 'Mirage', 'Pulse', 'Horizon', 'Paradox', 'Covenant', 'Rift', 'Siege', 'Odyssey', 'Spark', 'Haven', 'Reckoning', 'Bloom', 'Breach', 'Echo', 'Frontier', 'Genesis', 'Zenith'];

/// Wrapper colours: two-colour gradients with an accent.
const _palettes = [
  (0xFF1B1446, 0xFF6C3BFF, 0xFFFFD23F),
  (0xFF0D2B45, 0xFF1FB6FF, 0xFFE8FBFF),
  (0xFF3A0A12, 0xFFFF4655, 0xFFFFC2C8),
  (0xFF0B3325, 0xFF1ED98B, 0xFFE6FFE9),
  (0xFF3A2405, 0xFFFFA21F, 0xFFFFF1C9),
  (0xFF2A0B3A, 0xFFE040FB, 0xFFFFD1FF),
  (0xFF071B2E, 0xFF00E5FF, 0xFFFF4DD2),
  (0xFF2B2B2B, 0xFFC0C6CC, 0xFFFFFFFF),
  (0xFF33100A, 0xFFFF6A00, 0xFFFFE066),
  (0xFF0C1A3A, 0xFF4C6FFF, 0xFFFFD86B),
  (0xFF1F0F2E, 0xFFFF3C7E, 0xFF7CF7FF),
  (0xFF102A12, 0xFF9BE15D, 0xFF00E3AE),
];

/// Rarity of a tier, shown on the card and the hit banner.
class PackRarity {
  const PackRarity(this.name, this.color, this.level);
  final String name;
  final int color;

  /// 0 common … 4 mythic: decides the glow, the banner and the sound.
  final int level;
}

PackRarity rarityForTier(int tier) => switch (tier) {
      1 => const PackRarity('Mythic', 0xFFFF3D6E, 4),
      2 => const PackRarity('Secret Rare', 0xFFFFC23D, 4),
      3 => const PackRarity('Legendary', 0xFFFF8A1F, 3),
      4 || 5 => const PackRarity('Ultra Rare', 0xFFB36BFF, 3),
      6 || 7 || 8 => const PackRarity('Rare', 0xFF3FA9FF, 2),
      9 || 10 || 11 => const PackRarity('Uncommon', 0xFF2FD18B, 1),
      _ => const PackRarity('Common', 0xFF9AA4AE, 0),
    };

class MonthlyPack {
  MonthlyPack({required this.id, required this.month, required this.index, required this.single, required this.name, required this.cards, required this.tiers, required this.weights, required this.price, required this.palette, required this.game, this.spin = false, this.kind = '', this.drop});

  /// 43.0: a special drop an admin made, with its own rules.
  final SpecialDrop? drop;

  /// 19.1: 'case' or 'crate' ('' for packs, singles and spin).
  final String kind;

  /// 19.0.2: a Spin collection (50 cards, a new set of 6 every week).
  final bool spin;
  final String id, month, name;
  final int index;
  final bool single;

  /// Rarest first.
  final List<String> cards;

  /// The tier of each card (1 = the top card).
  final List<int> tiers;

  /// Weight of each card for a full-odds pull (the last card of a pack, or a single).
  final List<double> weights;
  final int price;
  final (int, int, int) palette;

  /// '' for VALORANT, 'all' for All cards, 'games' for card games only,
  /// otherwise the card game's id.
  final String game;

  int get cardsPerOpen => drop?.per ?? (single ? 1 : 10);
  String get best => cards.first;
  late final double _sum = weights.fold(0.0, (a, b) => a + b);
  double chance(int i) => weights[i] / _sum;

  /// 39.1: how likely one opening has this card in it at all.
  double chanceOf(String id) {
    final i = cards.indexOf(id), n = cards.length;
    if (i < 0) return 0;
    if (single) return chance(i);
    var none = 1 - chance(i);
    if (i >= n - math.min(40, n)) none *= math.pow(1 - 1 / math.min(40, n), 6);
    if (i >= n ~/ 2) {
      final half = [for (var k = n ~/ 2; k < n; k++) weights[k]].fold(0.0, (a, b) => a + b);
      none *= math.pow(1 - weights[i] / half, 3);
    }
    return 1 - none;
  }
  PackRarity rarityOf(String id) {
    final i = cards.indexOf(id);
    return rarityForTier(i < 0 ? 99 : tiers[i]);
  }

  int _weighted(math.Random r, int from, int to, [bool luck = false]) {
    // 21.0: a Luck token rolls twice and keeps the rarer card (cards go rarest first).
    if (luck) return math.min(_weighted(r, from, to), _weighted(r, from, to));
    var total = 0.0;
    for (var i = from; i < to; i++) {
      total += weights[i];
    }
    var x = r.nextDouble() * total;
    for (var i = from; i < to; i++) {
      x -= weights[i];
      if (x <= 0) return i;
    }
    return to - 1;
  }

  /// One opening: 10 cards for a pack (slots 1-6 from the commons, 7-9 from
  /// the lower half, 10 at full odds), 1 card for a single.
  List<String> roll(math.Random r, {bool luck = false}) {
    if (single) return [cards[_weighted(r, 0, cards.length, luck)]];
    final n = cards.length;
    final out = <String>[];
    for (var s = 0; s < 6; s++) {
      out.add(cards[n - 1 - r.nextInt(math.max(1, math.min(40, n)))]);
    }
    for (var s = 0; s < 3; s++) {
      out.add(cards[_weighted(r, n ~/ 2, n, luck)]);
    }
    out.add(cards[_weighted(r, 0, n, luck)]);
    return out;
  }
}

/// 43.0: the card games this player's packs come from: all of them (or the ones
/// you picked), a handful of each, so nobody downloads every game to open a pack.
List<TcgGame> _games(AppData d) => [for (final g in CardBook(d).dealGames) TcgBook.instance.mix[g]!];

/// Every VALORANT card packs can hold (titles aren't in them).
List<Item> _valorant(Catalog c, {bool skinsOnly = false}) => <Item>[
      for (final k in skinsOnly ? const ['skins'] : ['skins', ...kAccessoryKinds.where((k) => k != 'playertitles')])
        for (final it in c.kind(k))
          if (collectible(it)) it,
    ]..sort((a, b) => a.id.compareTo(b.id));

/// What one pack is dealt from. [solo]: a single game picked at random, which
/// can be VALORANT; otherwise every game at once, VALORANT being just one of
/// them (it counts for a few, it has thousands of cards). Answers the cards and
/// the pack's [MonthlyPack.game].
(List<Item>, String) _poolOf(List<Item> val, List<TcgGame> games, String tag, int size, {bool solo = false}) {
  if (games.isEmpty) return (val, '');
  final r = math.Random(stableHash('$tag:pool'));
  if (solo) {
    final big = [for (final g in games) if (g.dealt.length >= size + 10) g];
    final k = r.nextInt(big.length + 1);
    return k == big.length ? (val, '') : (PackPool(const [], [big[k]]), big[k].info.id);
  }
  final share = math.min(val.length, math.max(60, games.fold<int>(0, (n, g) => n + g.dealt.length) ~/ 12));
  return (PackPool(_some(val, share, r), games), 'all');
}

/// [n] random cards of a list, without touching it.
List<Item> _some(List<Item> from, int n, math.Random r) {
  final idx = List<int>.generate(from.length, (k) => k);
  for (var k = 0; k < n; k++) {
    final j = k + r.nextInt(idx.length - k), t = idx[k];
    idx[k] = idx[j];
    idx[j] = t;
  }
  return [for (var k = 0; k < n; k++) from[idx[k]]];
}

/// How a kind of pack is built: how many cards, how many of them are ranked
/// (1 top card, then 2, 3, 4 a tier lower each; the rest are common cards), how
/// fast the odds grow, and what it costs from its best card and the average.
typedef _Recipe = ({int size, int ranked, int rest, double growth, double best, double avg, int step, int times});
const _pack = (size: 100, ranked: 91, rest: 14, growth: 1.75, best: 0.8, avg: 6.0, step: 500, times: 6);
const _one = (size: 40, ranked: 36, rest: 9, growth: 1.95, best: 0.25, avg: 1.1, step: 100, times: 5);
const _case = (size: 50, ranked: 45, rest: 14, growth: 2.0, best: 0.25, avg: 1.1, step: 100, times: 5);
const _crate = (size: 50, ranked: 45, rest: 14, growth: 1.9, best: 0.25, avg: 1.1, step: 100, times: 5);
const _spinOf = (size: 50, ranked: 45, rest: 14, growth: 2.4, best: 0.15, avg: 0.55, step: 100, times: 5);
const _grid = (size: 20, ranked: 15, rest: 14, growth: 2.6, best: 0.2, avg: 0.65, step: 100, times: 5);

MonthlyPack _build(AppData d, _Recipe k, (List<Item>, String) from, {required String tag, required String id, required String month, required int index, required String name, required (int, int, int) palette, bool spin = false, String kind = ''}) {
  int value(Item it) => baseCardPrice(d, it);
  final picked = _some(from.$1, math.min(k.size, from.$1.length), math.Random(stableHash(tag)))
    ..sort((a, b) {
      final v = value(b).compareTo(value(a));
      return v != 0 ? v : a.id.compareTo(b.id);
    });
  final tiers = <int>[];
  var tier = 1, left = 1;
  for (var i = 0; i < picked.length; i++) {
    if (i >= k.ranked) {
      tiers.add(k.rest);
      continue;
    }
    tiers.add(tier);
    if (--left == 0) left = ++tier;
  }
  final avg = picked.fold<int>(0, (a, it) => a + value(it)) / picked.length;
  // One very dear card doesn't make a pack out of reach.
  final best = math.min(6000, value(picked.first));
  final keep = [for (var i = 0; i < picked.length; i++) if (!CardRules.instance.banned(picked[i].id)) i];
  return MonthlyPack(
    id: id,
    month: month,
    index: index,
    single: k.size != 100,
    spin: spin,
    kind: kind,
    name: name,
    cards: [for (final i in keep) picked[i].id],
    tiers: [for (final i in keep) tiers[i]],
    // Rare tiers are very hard to hit: each tier down is far more likely.
    weights: [for (final i in keep) math.pow(k.growth, tiers[i] - 1).toDouble()],
    price: ((best * k.best + avg * k.avg) * k.times / k.step).round() * k.step,
    palette: palette,
    game: from.$2,
  );
}

/// Numbers 0 to n in an order made from [salt], so no two packs share a name.
List<int> _deal(int n, String salt) {
  final l = List<int>.generate(n, (k) => k), r = math.Random(stableHash(salt));
  for (var k = n - 1; k > 0; k--) {
    final j = r.nextInt(k + 1), t = l[k];
    l[k] = l[j];
    l[j] = t;
  }
  return l;
}

/// This month's 18 packs or singles, yours alone. 15 mix every card game, 3
/// hold a single one.
List<MonthlyPack> _monthlyPacks(AppData d, Catalog c, {required bool singles, String? month}) {
  final m = month ?? monthKey(), me = CardBook(d).who, t = singles ? 's' : 'p';
  final val = _valorant(c), games = _games(d);
  if (val.length < 200) return const [];
  final n1 = _deal(_first.length, '$m:$me:n1:$t'), n2 = _deal(_second.length, '$m:$me:n2:$t'), cols = _deal(_palettes.length, '$m:$me:col:$t');
  return [
    for (var i = 0; i < 18; i++)
      _build(
        d,
        singles ? _one : _pack,
        _poolOf(val, games, '$m:$me:$t:$i', singles ? 40 : 100, solo: i % 6 == 5),
        tag: '$m:$me:$t:$i',
        id: '$m-$t$i',
        month: m,
        index: i,
        name: '${_first[n1[i]]} ${_second[n2[i]]}',
        palette: _palettes[cols[i % cols.length]],
      ),
  ];
}

/// 19.0: the old packs are Limited packs; 27.4: 5 openings a month in all,
/// across every Limited pack.
const kLimitedOpensPerMonth = 5;

extension MonthlyBook on CardBook {
  int limitedOpened(String packId) => ((rawMap('limitedOpens')[monthKey()] as Map?)?[packId] as num?)?.toInt() ?? 0;

  /// Limited packs opened this month, all packs together.
  int get limitedOpenedAll => ((rawMap('limitedOpens')[monthKey()] as Map?) ?? const {}).values.fold<int>(0, (a, v) => a + ((v as num?)?.toInt() ?? 0));

  /// Openings left this month (shared by every Limited pack).
  int limitedLeft(String packId) => math.max(0, kLimitedOpensPerMonth - limitedOpenedAll);

  void countLimited(String packId) {
    final all = Map<String, dynamic>.from(rawMap('limitedOpens'));
    final m = monthKey();
    final cur = Map<String, dynamic>.from((all[m] as Map?) ?? const {});
    cur[packId] = ((cur[packId] as num?) ?? 0) + 1;
    putRaw('limitedOpens', {m: cur});
  }

  /// Opens [n] monthly packs or singles. Returns one list of cards per
  /// opening, or null when there aren't enough WishCoins.
  List<List<String>>? openMonthly(MonthlyPack p, int n) {
    if (!payOpenings(CardBook.openingKind(spin: p.spin, single: p.single, kind: p.kind), p.price, n, '${p.single ? 'Single' : 'Pack'}: ${p.name}${n > 1 ? ' ×$n' : ''}')) return null;
    final r = math.Random();
    final luck = takeLuck();
    final pulls = [for (var k = 0; k < n; k++) p.roll(r, luck: luck)];
    FreshPull.look(this, pulls);
    addCards([for (final l in pulls) ...l]);
    bumpRaw(p.single ? 'singles' : 'packs', n);
    return pulls;
  }

  // ------------------------------------------------------------ 43.0 special drops

  /// What [n] openings cost, after the tokens that are switched on.
  int costOf(MonthlyPack p, int n) => p.drop != null && !p.drop!.tokens
      ? p.price * n
      : openingCost(CardBook.openingKind(spin: p.spin, single: p.single, kind: p.kind), p.price, n, deal: p.drop == null && (p.spin || p.kind == 'jackpot') && n == 5 ? p.price * 3 : null);

  /// The openings tokens pay for.
  int freeOf(MonthlyPack p, int n) => p.drop != null && !p.drop!.tokens ? 0 : freeOpenings(CardBook.openingKind(spin: p.spin, single: p.single, kind: p.kind), n);

  /// Opens any of them [n] times.
  List<List<String>>? openAny(MonthlyPack p, int n) => p.drop != null ? openDrop(p, n) : p.spin || p.kind == 'jackpot' ? openSpin(p, n) : openMonthly(p, n);

  /// A demo: nothing is paid, nothing is kept.
  List<List<String>> demoOf(MonthlyPack p, int n) {
    final r = math.Random(), pulls = p.drop != null ? rollDrop(p, n) : [for (var k = 0; k < n; k++) p.roll(r)];
    FreshPull.look(this, pulls);
    return pulls;
  }

  int dropOpened(String id) => (rawMap('dropOpens')[id] as num?)?.toInt() ?? 0;

  /// How many times you can still open it; null for as often as you like.
  int? dropLeft(SpecialDrop x) => x.limit <= 0 ? null : math.max(0, x.limit - dropOpened(x.id));

  /// The cards it could still give you (without duplicates, only new ones).
  List<String> dropPool(MonthlyPack p) => p.drop!.duplicates ? p.cards : [for (final id in p.cards) if (!has(id)) id];

  /// Why it can't be opened [n] times now, or '' when it can.
  String dropBlock(MonthlyPack p, int n) {
    final x = p.drop!, left = dropLeft(x);
    if (!x.live) return x.soon ? 'This drop hasn\'t started yet.' : 'This drop is over.';
    if (left != null && left < n) return left == 0 ? 'You opened this drop as often as you can.' : 'You can open it $left more time${left == 1 ? '' : 's'}.';
    final pool = dropPool(p).length;
    if (!x.duplicates && pool == 0) return 'You have every card of this drop.';
    if (!x.duplicates && pool < n * x.per) return 'Only $pool card${pool == 1 ? '' : 's'} you don\'t have ${pool == 1 ? 'is' : 'are'} left in it.';
    return coins < p.price * n && !x.tokens ? 'You don\'t have enough WishCoins.' : '';
  }

  List<List<String>>? openDrop(MonthlyPack p, int n) {
    final x = p.drop!;
    if (dropBlock(p, n).isNotEmpty) return null;
    final why = '${p.name}${n > 1 ? ' ×$n' : ''}', cat = CardBook.openingKind(spin: false, single: p.single, kind: p.kind);
    if (!(x.tokens ? payOpenings(cat, p.price, n, why) : stats.spend(p.price * n, why))) return null;
    final pulls = rollDrop(p, n, luck: x.tokens && takeLuck());
    FreshPull.look(this, pulls);
    addCards([for (final l in pulls) ...l]);
    final m = Map<String, dynamic>.from(rawMap('dropOpens'));
    m[x.id] = dropOpened(x.id) + n;
    putRaw('dropOpens', m);
    bumpRaw(p.single ? 'singles' : 'packs', n);
    return pulls;
  }

  /// Draws [n] openings by the drop's own odds.
  List<List<String>> rollDrop(MonthlyPack p, int n, {bool luck = false}) {
    final r = math.Random(), pool = {...dropPool(p)};
    if (pool.isEmpty) pool.addAll(p.cards);
    String one() {
      final idx = [for (var i = 0; i < p.cards.length; i++) if (pool.contains(p.cards[i])) i];
      int pick() {
        var x = r.nextDouble() * idx.fold<double>(0, (a, i) => a + p.weights[i]);
        for (final i in idx) {
          x -= p.weights[i];
          if (x <= 0) return i;
        }
        return idx.last;
      }

      var i = pick();
      if (luck) {
        final j = pick();
        if (p.weights[j] < p.weights[i]) i = j;
      }
      if (!p.drop!.duplicates && pool.length > 1) pool.remove(p.cards[i]);
      return p.cards[i];
    }

    return [
      for (var k = 0; k < n; k++)
        // The best card of an opening comes last.
        [for (var c = 0; c < p.cardsPerOpen; c++) one()]..sort((a, b) => p.cards.indexOf(b).compareTo(p.cards.indexOf(a))),
    ];
  }
}

/// 43.0: which cards of the last opening weren't in the collection before it.
class FreshPull {
  static Set<String> _ids = const {};
  static bool has(String id) => _ids.contains(id);
  static void look(CardBook b, List<List<String>> pulls) => _ids = {for (final l in pulls) for (final id in l) if (!b.has(id)) id};
}

/// A special drop as something the shop can show and open. Null while none of
/// its cards is known here, or all of them are banned.
MonthlyPack? dropPack(SpecialDrop x) {
  final l = [for (final c in x.cards) if (!CardRules.instance.banned(c.id) && TcgBook.instance.knows(c.id)) c]..sort((a, b) => a.tier != b.tier ? a.tier.compareTo(b.tier) : a.weight.compareTo(b.weight));
  if (l.isEmpty) return null;
  return MonthlyPack(
    id: 'drop:${x.id}',
    month: 'drop',
    index: 0,
    single: x.kind != 'pack',
    kind: const ['case', 'crate', 'jackpot'].contains(x.kind) ? x.kind : '',
    name: x.name,
    cards: [for (final c in l) c.id],
    tiers: [for (final c in l) c.tier],
    weights: [for (final c in l) c.weight <= 0 ? 0.0001 : c.weight],
    price: x.price,
    palette: _palettes[stableHash(x.id) % _palettes.length],
    game: 'all',
    drop: x,
  );
}

/// Monday (UTC) of this week, as the Spin collections' key.
String weekKey([DateTime? at]) {
  final t = (at ?? DateTime.now()).toUtc();
  final d = DateTime.utc(t.year, t.month, t.day).subtract(Duration(days: t.weekday - 1));
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

Duration untilNextWeek([DateTime? at]) {
  final t = (at ?? DateTime.now()).toUtc();
  final monday = DateTime.parse('${weekKey(t)}T00:00:00Z');
  return monday.add(const Duration(days: 7)).difference(t);
}

const kSpinNames = ['Blackout', 'Gilded', 'Overclock', 'Wildfire', 'Afterglow', 'Static', 'Hyperion', 'Riptide', 'Monolith', 'Prism', 'Undertow', 'Firestorm', 'Halcyon', 'Ironclad', 'Kingpin', 'Lotus', 'Outlaw', 'Specter'];

/// 19.0.2: Spin: 6 collections of 50 cards every week; each spin lands 1 card,
/// with the rare ones very hard to hit. One of them holds a single game.
List<MonthlyPack> _spinCollections(AppData d, Catalog c, {String? week}) {
  final wk = week ?? weekKey(), me = CardBook(d).who;
  final val = _valorant(c), games = _games(d);
  if (val.length < 200) return const [];
  final names = _deal(kSpinNames.length, '$wk:$me:spin:n'), cols = _deal(_palettes.length, '$wk:$me:spin:c');
  return [
    for (var i = 0; i < 6; i++)
      _build(d, _spinOf, _poolOf(val, games, '$wk:$me:spin:$i', 50, solo: i == 5),
          tag: '$wk:$me:spin:$i', id: '$wk-spin$i', month: wk, index: i, spin: true, name: kSpinNames[names[i]], palette: _palettes[cols[i % cols.length]]),
  ];
}

extension SpinBook on CardBook {
  /// Spins [n] times (5 for the price of 3).
  List<List<String>>? openSpin(MonthlyPack p, int n) {
    if (!payOpenings(p.kind == 'jackpot' ? 'jackpot' : 'spin', p.price, n, 'Spin: ${p.name}${n > 1 ? ' ×$n' : ''}', deal: n == 5 ? p.price * 3 : null)) return null;
    final r = math.Random();
    final luck = takeLuck();
    final pulls = [for (var k = 0; k < n; k++) p.roll(r, luck: luck)];
    FreshPull.look(this, pulls);
    addCards([for (final l in pulls) ...l]);
    bumpRaw('spins', n);
    return pulls;
  }
}

/// 19.0.2: your own weekly packs or singles: 4 of each, made just for you
/// ([who] is your account), new every Monday, mixed from every card game.
List<MonthlyPack> _personalPacks(AppData d, Catalog c, {required bool singles, required String who, String? week}) {
  final wk = week ?? weekKey(), tag = '$wk:me:$who:${singles ? 's' : 'p'}';
  final val = _valorant(c), games = _games(d);
  if (val.length < 200) return const [];
  final n2 = _deal(_second.length, '$tag:n'), cols = _deal(_palettes.length, '$tag:c');
  return [
    for (var i = 0; i < 4; i++)
      _build(d, singles ? _one : _pack, _poolOf(val, games, '$tag:$i', singles ? 40 : 100),
          tag: '$tag:$i', id: '$wk-me-${singles ? 's' : 'p'}$i', month: wk, index: 100 + i, name: 'Your ${_second[n2[i]]}', palette: _palettes[cols[i % cols.length]]),
  ];
}

// ---------------------------------------------------------------- 19.1: cases and crates

const _caseNames = ['Recon', 'Vanguard', 'Phantom', 'Operator', 'Breach', 'Spectre', 'Bulldog', 'Guardian', 'Outlaw', 'Judge', 'Ares', 'Odin', 'Marshal', 'Stinger', 'Bucky', 'Sheriff', 'Ghost', 'Frenzy', 'Shorty', 'Classic'];
const _crateNames = ['Supply Drop', 'Cargo', 'Armory', 'Stockpile', 'Bunker', 'Depot', 'Field Kit', 'Arsenal', 'Payload', 'Outpost', 'Vault Box', 'Lockbox', 'Footlocker', 'Air Drop', 'Strongbox', 'War Chest', 'Munitions', 'Ammo Crate', 'Safehouse', 'Hideout'];

/// 10 cases or crates for the month, only yours: 8 mixed, 2 of a single game.
List<MonthlyPack> _monthlyBoxes(AppData d, Catalog c, String kind, {String? month}) {
  final m = month ?? monthKey(), me = CardBook(d).who, t = '$m:$me:$kind';
  final val = _valorant(c, skinsOnly: kind == 'case'), games = _games(d);
  if (val.length < 200) return const [];
  final names = kind == 'case' ? _caseNames : _crateNames;
  final ni = _deal(names.length, '$t:n'), ci = _deal(_palettes.length, '$t:c');
  return [
    for (var i = 0; i < 10; i++)
      _build(d, kind == 'case' ? _case : _crate, _poolOf(val, games, '$t:$i', 50, solo: i % 5 == 4),
          tag: '$t:$i', id: '$m-$kind-$i', month: m, index: i, kind: kind, name: '${names[ni[i]]} ${kind == 'case' ? 'Case' : ''}'.trim(), palette: _palettes[ci[i % ci.length]]),
  ];
}

/// 6 cases or crates made just for you each week, mixed from every game.
List<MonthlyPack> _personalBoxes(AppData d, Catalog c, String kind, {required String who, String? week}) {
  final wk = week ?? weekKey(), t = '$wk:$kind:me:$who';
  final val = _valorant(c, skinsOnly: kind == 'case'), games = _games(d);
  if (val.length < 200) return const [];
  final names = kind == 'case' ? _caseNames : _crateNames;
  final ni = _deal(names.length, '$t:n'), ci = _deal(_palettes.length, '$t:c');
  return [
    for (var i = 0; i < 6; i++)
      _build(d, kind == 'case' ? _case : _crate, _poolOf(val, games, '$t:$i', 50),
          tag: '$t:$i', id: '$wk-my$kind-$i', month: wk, index: 100 + i, kind: kind, name: 'Your ${names[ni[i]]}${kind == 'case' ? ' Case' : ''}', palette: _palettes[ci[i % ci.length]]),
  ];
}

// ---------------------------------------------------------------- 19.1.1: cached

/// Working out a month of packs sorts thousands of cards, so each result is
/// kept until the catalog, the card games or the prices change: the shop
/// stays smooth while it redraws.
final Map<String, List<MonthlyPack>> _memo = {};

String _sig(Catalog c) {
  var n = 0;
  for (final k in ['skins', ...kAccessoryKinds]) {
    n = n * 31 + c.kind(k).length;
  }
  return '$n|${TcgBook.mixSlot()}|${TcgBook.instance.mix.length}|${CardRules.instance.version}|${PriceBook.instance.riot.length}|${PriceBook.instance.shared.length}';
}

List<MonthlyPack> _cached(String key, Catalog c, List<MonthlyPack> Function() make) {
  // 24.0: wait for the card games, so packs don't change once they arrive.
  if (!TcgBook.instance.mixReady && !TcgBook.instance.mixFailed) {
    TcgBook.instance.ensureMix();
    return const [];
  }
  final k = '$key|${_sig(c)}';
  final hit = _memo[k];
  if (hit != null) return hit;
  final v = make();
  // Empty results (still loading) aren't kept.
  if (v.isNotEmpty) {
    if (_memo.length > 40) _memo.clear();
    _memo[k] = v;
  }
  return v;
}

List<MonthlyPack> monthlyPacks(AppData d, Catalog c, {required bool singles, String? month}) =>
    _cached('mp|${CardBook(d).who}:${CardBook(d).dealGames.length}|$singles|${month ?? monthKey()}', c, () => _monthlyPacks(d, c, singles: singles, month: month));

List<MonthlyPack> spinCollections(AppData d, Catalog c, {String? week}) => _cached('spin|${CardBook(d).who}:${CardBook(d).dealGames.length}|${week ?? weekKey()}', c, () => _spinCollections(d, c, week: week));

List<MonthlyPack> personalPacks(AppData d, Catalog c, {required bool singles, required String who, String? week}) =>
    _cached('pp|${CardBook(d).who}:${CardBook(d).dealGames.length}|$singles|$who|${week ?? weekKey()}', c, () => _personalPacks(d, c, singles: singles, who: who, week: week));

List<MonthlyPack> monthlyBoxes(AppData d, Catalog c, String kind, {String? month}) => _cached('mb|${CardBook(d).who}:${CardBook(d).dealGames.length}|$kind|${month ?? monthKey()}', c, () => _monthlyBoxes(d, c, kind, month: month));

List<MonthlyPack> personalBoxes(AppData d, Catalog c, String kind, {required String who, String? week}) =>
    _cached('pb|${CardBook(d).who}:${CardBook(d).dealGames.length}|$kind|$who|${week ?? weekKey()}', c, () => _personalBoxes(d, c, kind, who: who, week: week));

// ---------------------------------------------------------------- 19.1.1: jackpot

const _jackpotNames = ['Golden Hour', 'Neon Jackpot', 'High Roller', 'Lucky Strike', 'Big Win', 'Ace High', 'Royal Flush', 'Wildcard', 'Double Down'];

/// Jackpot (the old weekly spin): 6 grids of 20 items every week, plus 2
/// just for you; a highlight jumps around the grid and lands on your item.
List<MonthlyPack> _jackpots(AppData d, Catalog c, {String? week}) {
  final wk = week ?? weekKey(), t = '$wk:${CardBook(d).who}:jackpot';
  final val = _valorant(c), games = _games(d);
  if (val.length < 200) return const [];
  final ni = _deal(_jackpotNames.length, '$t:n'), ci = _deal(_palettes.length, '$t:c');
  return [
    for (var i = 0; i < 6; i++)
      _build(d, _grid, _poolOf(val, games, '$t:$i', 20, solo: i == 5), tag: '$t:$i', id: '$wk-jackpot$i', month: wk, index: i, kind: 'jackpot', name: _jackpotNames[ni[i]], palette: _palettes[ci[i]]),
  ];
}

List<MonthlyPack> _personalJackpots(AppData d, Catalog c, {required String who, String? week}) {
  final wk = week ?? weekKey(), t = '$wk:jackpot:me:$who';
  final val = _valorant(c), games = _games(d);
  if (val.length < 200) return const [];
  final ni = _deal(_jackpotNames.length, '$t:n'), ci = _deal(_palettes.length, '$t:c');
  return [
    for (var i = 0; i < 2; i++)
      _build(d, _grid, _poolOf(val, games, '$t:$i', 20), tag: '$t:$i', id: '$wk-myjackpot$i', month: wk, index: 100 + i, kind: 'jackpot', name: 'Your ${_jackpotNames[ni[i]]}', palette: _palettes[ci[i]]),
  ];
}

List<MonthlyPack> jackpots(AppData d, Catalog c, {String? week}) => _cached('jp6|${CardBook(d).who}:${CardBook(d).dealGames.length}|${week ?? weekKey()}', c, () => _jackpots(d, c, week: week));
List<MonthlyPack> personalJackpots(AppData d, Catalog c, {required String who, String? week}) =>
    _cached('pjp|${CardBook(d).who}:${CardBook(d).dealGames.length}|$who|${week ?? weekKey()}', c, () => _personalJackpots(d, c, who: who, week: week));
