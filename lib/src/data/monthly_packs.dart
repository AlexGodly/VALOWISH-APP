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
  MonthlyPack({required this.id, required this.month, required this.index, required this.single, required this.name, required this.cards, required this.tiers, required this.weights, required this.price, required this.palette, required this.game, this.spin = false, this.kind = ''});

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

  int get cardsPerOpen => single ? 1 : 10;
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
      out.add(cards[n - 1 - r.nextInt(math.min(40, n))]);
    }
    for (var s = 0; s < 3; s++) {
      out.add(cards[_weighted(r, n ~/ 2, n, luck)]);
    }
    out.add(cards[_weighted(r, 0, n, luck)]);
    return out;
  }
}

/// 40.0: the 10 card games this player's packs come from this month, so every
/// player finds other cards, and nobody downloads every game to open a pack.
List<String> _games(AppData d) => CardBook(d).monthGames;

/// Builds this month's 10 packs or 10 singles. 40.0: every player has their own. Card-game packs are left out
/// until that game's cards are downloaded.
List<MonthlyPack> _monthlyPacks(AppData d, Catalog c, {required bool singles, String? month}) {
  final m = month ?? monthKey(), me = CardBook(d).who, own = _games(d);
  final val = <Item>[
    // Player titles aren't in Packs or Singles.
    for (final k in ['skins', ...kAccessoryKinds.where((k) => k != 'playertitles')])
      for (final it in c.kind(k))
        if (collectible(it)) it,
  ]..sort((a, b) => a.id.compareTo(b.id));
  if (val.length < 200) return const [];
  final out = <MonthlyPack>[];
  // Names and colours are dealt from shuffled lists, so no two of the month's
  // packs share a word or a colour.
  List<int> deal(int n, String salt) {
    final l = List<int>.generate(n, (k) => k);
    final r = math.Random(stableHash('$m:$me:$salt:${singles ? 's' : 'p'}'));
    for (var k = n - 1; k > 0; k--) {
      final j = r.nextInt(k + 1);
      final t = l[k];
      l[k] = l[j];
      l[j] = t;
    }
    return l;
  }

  final n1 = deal(_first.length, 'n1'), n2 = deal(_second.length, 'n2'), cols = deal(_palettes.length, 'col');
  // 10 regular, 4 All cards (VALORANT mixed with card games) and 4 Card
  // games (card games only, no VALORANT).
  for (var i = 0; i < 18; i++) {
    final seed = stableHash('$m:$me:${singles ? 's' : 'p'}:$i');
    final r = math.Random(seed);
    // Packs 9 and 10 (and singles 9 and 10) come from a card game.
    var game = '';
    List<Item> pool = val;
    if (i >= 14) {
      // Card games only: three card games picked for the month.
      final ids = <String>[];
      for (var k = 0; ids.length < math.min(3, own.length) && k < 60; k++) {
        final g = own[stableHash('$m:$me:only$k:${singles ? 's' : 'p'}:$i') % own.length];
        if (!ids.contains(g)) ids.add(g);
      }
      if (_skip(ids, val: false)) continue;
      final games = [for (final g in ids) TcgBook.instance.games[g]];
      if (games.any((g) => g == null)) {
        for (final g in ids) {
          _want(g);
        }
        continue;
      }
      game = 'games';
      pool = PackPool(const [], [for (final g in games) g!]);
    } else if (i >= 10) {
      // All cards: VALORANT plus two card games picked for the month.
      final g1 = own[stableHash('$m:$me:mix1:${singles ? 's' : 'p'}:$i') % own.length];
      var g2 = own[stableHash('$m:$me:mix2:${singles ? 's' : 'p'}:$i') % own.length];
      if (g2 == g1) g2 = own[(own.indexOf(g1) + 1) % own.length];
      if (_skip([g1, g2])) continue;
      final a = TcgBook.instance.games[g1], b = TcgBook.instance.games[g2];
      if (a == null || b == null) {
        _want(g1);
        _want(g2);
        continue;
      }
      game = 'all';
      pool = PackPool(val, [a, b]);
    } else if (i >= 8) {
      game = own[stableHash('$m:$me:game:${singles ? 's' : 'p'}:$i') % own.length];
      if (_skip([game], val: false)) continue;
      final g = TcgBook.instance.games[game];
      if (g == null) {
        _want(game);
        continue;
      }
      pool = PackPool(const [], [g]);
      if (pool.length < 120) continue;
    } else if (_skip(const [])) {
      continue;
    }
    final size = singles ? 40 : 100;
    final idx = List<int>.generate(pool.length, (k) => k);
    for (var k = 0; k < size; k++) {
      final j = k + r.nextInt(idx.length - k);
      final t = idx[k];
      idx[k] = idx[j];
      idx[j] = t;
    }
    final picked = [for (var k = 0; k < size; k++) pool[idx[k]]];
    int value(Item it) => baseCardPrice(d, it);
    picked.sort((a, b) {
      final v = value(b).compareTo(value(a));
      return v != 0 ? v : a.id.compareTo(b.id);
    });
    // Tiers: 1 card, then 2, 3, 4… until the last few, which are random cards.
    final tiers = <int>[];
    var tier = 1, left = 1;
    final structured = singles ? 36 : 91;
    for (var k = 0; k < size; k++) {
      if (k >= structured) {
        tiers.add(singles ? 9 : 14);
        continue;
      }
      tiers.add(tier);
      left--;
      if (left == 0) {
        tier++;
        left = tier;
      }
    }
    // Rare tiers are very hard to hit: each tier down is far more likely.
    final growth = singles ? 1.95 : 1.75;
    final weights = [for (final t in tiers) math.pow(growth, t - 1).toDouble()];
    final avg = picked.fold<int>(0, (a, it) => a + value(it)) / picked.length;
    final best = value(picked.first);
    final price = singles
        ? ((best * 0.5 + avg * 0.9) / 100).round().clamp(15, 250) * 100
        : ((best * 1.5 + avg * 6) / 500).round().clamp(10, 100) * 500;
    out.add(MonthlyPack(
      id: '$m-${singles ? 's' : 'p'}$i',
      month: m,
      index: i,
      single: singles,
      name: '${_first[n1[i]]} ${_second[n2[i]]}',
      cards: [for (final it in picked) it.id],
      tiers: tiers,
      weights: weights,
      price: price,
      palette: _palettes[cols[i % cols.length]],
      game: game,
    ));
  }
  return out;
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
    addCards([for (final l in pulls) ...l]);
    bumpRaw(p.single ? 'singles' : 'packs', n);
    return pulls;
  }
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

/// 19.0.2: Spin: 6 collections of 50 cards every week (VALORANT, without
/// titles). 1 top card, then 2, 3… a tier lower, the rest random; each spin
/// lands 1 card, with the rare ones very hard to hit.
List<MonthlyPack> _spinCollections(AppData d, Catalog c, {String? week}) {
  final wk = week ?? weekKey(), me = CardBook(d).who;
  final pool = <Item>[
    for (final k in ['skins', ...kAccessoryKinds.where((k) => k != 'playertitles')])
      for (final it in c.kind(k))
        if (collectible(it)) it,
  ]..sort((a, b) => a.id.compareTo(b.id));
  if (pool.length < 200) return const [];
  final names = List<int>.generate(kSpinNames.length, (k) => k);
  final cols = List<int>.generate(_palettes.length, (k) => k);
  final rr = math.Random(stableHash('$wk:$me:spin:deal'));
  names.shuffle(rr);
  cols.shuffle(rr);
  final out = <MonthlyPack>[];
  for (var i = 0; i < 6; i++) {
    final r = math.Random(stableHash('$wk:$me:spin:$i'));
    final idx = List<int>.generate(pool.length, (k) => k);
    for (var k = 0; k < 50; k++) {
      final j = k + r.nextInt(idx.length - k);
      final t = idx[k];
      idx[k] = idx[j];
      idx[j] = t;
    }
    final picked = [for (var k = 0; k < 50; k++) pool[idx[k]]]
      ..sort((a, b) {
        final v = baseCardPrice(d, b).compareTo(baseCardPrice(d, a));
        return v != 0 ? v : a.id.compareTo(b.id);
      });
    final tiers = <int>[];
    var tier = 1, left = 1;
    for (var k = 0; k < 50; k++) {
      if (k >= 45) {
        tiers.add(14);
        continue;
      }
      tiers.add(tier);
      if (--left == 0) left = ++tier;
    }
    final avg = picked.fold<int>(0, (a, it) => a + baseCardPrice(d, it)) / picked.length;
    final best = baseCardPrice(d, picked.first);
    out.add(MonthlyPack(
      id: '$wk-spin$i',
      month: wk,
      index: i,
      single: true,
      spin: true,
      name: kSpinNames[names[i]],
      cards: [for (final it in picked) it.id],
      tiers: tiers,
      // Spins are cheap, so rare cards only show up once in a while.
      weights: [for (final t in tiers) math.pow(2.4, t - 1).toDouble()],
      price: ((best * 0.2 + avg * 0.6) / 100).round().clamp(8, 150) * 100,
      palette: _palettes[cols[i % cols.length]],
      game: '',
    ));
  }
  return out;
}

extension SpinBook on CardBook {
  /// Spins [n] times (5 for the price of 3).
  List<List<String>>? openSpin(MonthlyPack p, int n) {
    if (!payOpenings(p.kind == 'jackpot' ? 'jackpot' : 'spin', p.price, n, 'Spin: ${p.name}${n > 1 ? ' ×$n' : ''}', deal: n == 5 ? p.price * 3 : null)) return null;
    final r = math.Random();
    final luck = takeLuck();
    final pulls = [for (var k = 0; k < n; k++) p.roll(r, luck: luck)];
    addCards([for (final l in pulls) ...l]);
    bumpRaw('spins', n);
    return pulls;
  }
}

/// 19.0.2: your own weekly packs or singles: 2 of each, made just for you
/// ([who] is your account), new every Monday. One is VALORANT, the other
/// mixes VALORANT with two card games.
List<MonthlyPack> _personalPacks(AppData d, Catalog c, {required bool singles, required String who, String? week}) {
  final wk = week ?? weekKey();
  final own = _games(d);
  final val = <Item>[
    for (final k in ['skins', ...kAccessoryKinds.where((k) => k != 'playertitles')])
      for (final it in c.kind(k))
        if (collectible(it)) it,
  ]..sort((a, b) => a.id.compareTo(b.id));
  if (val.length < 200) return const [];
  final out = <MonthlyPack>[];
  final tag = '$wk:me:$who:${singles ? 's' : 'p'}';
  // 27.4: four a week (two VALORANT, two mixed with card games).
  for (var i = 0; i < 4; i++) {
    List<Item> pool = val;
    var game = '';
    if (i.isOdd) {
      final gx = i == 1 ? '' : ':$i';
      final g1 = own[stableHash('$tag:g1$gx') % own.length];
      var g2 = own[stableHash('$tag:g2$gx') % own.length];
      if (g2 == g1) g2 = own[(own.indexOf(g1) + 1) % own.length];
      if (_skip([g1, g2])) continue;
      final a = TcgBook.instance.games[g1], b = TcgBook.instance.games[g2];
      if (a == null || b == null) {
        _want(g1);
        _want(g2);
        continue;
      }
      game = 'all';
      pool = PackPool(val, [a, b]);
    }
    final r = math.Random(stableHash('$tag:$i'));
    final size = singles ? 40 : 100;
    final idx = List<int>.generate(pool.length, (k) => k);
    for (var k = 0; k < size; k++) {
      final j = k + r.nextInt(idx.length - k);
      final t = idx[k];
      idx[k] = idx[j];
      idx[j] = t;
    }
    final picked = [for (var k = 0; k < size; k++) pool[idx[k]]]
      ..sort((a, b) {
        final v = baseCardPrice(d, b).compareTo(baseCardPrice(d, a));
        return v != 0 ? v : a.id.compareTo(b.id);
      });
    final tiers = <int>[];
    var tier = 1, left = 1;
    final structured = singles ? 36 : 91;
    for (var k = 0; k < size; k++) {
      if (k >= structured) {
        tiers.add(singles ? 9 : 14);
        continue;
      }
      tiers.add(tier);
      if (--left == 0) left = ++tier;
    }
    final avg = picked.fold<int>(0, (a, it) => a + baseCardPrice(d, it)) / picked.length;
    final best = baseCardPrice(d, picked.first);
    out.add(MonthlyPack(
      id: '$wk-me-${singles ? 's' : 'p'}$i',
      month: wk,
      index: 100 + i,
      single: singles,
      name: '${i == 0 ? 'Your' : 'Your Mixed'} ${_second[stableHash('$tag:n$i') % _second.length]}',
      cards: [for (final it in picked) it.id],
      tiers: tiers,
      weights: [for (final t in tiers) math.pow(singles ? 1.95 : 1.75, t - 1).toDouble()],
      price: singles ? ((best * 0.5 + avg * 0.9) / 100).round().clamp(15, 250) * 100 : ((best * 1.5 + avg * 6) / 500).round().clamp(10, 100) * 500,
      palette: _palettes[stableHash('$tag:c$i') % _palettes.length],
      game: game,
    ));
  }
  return out;
}

// ---------------------------------------------------------------- 19.1: cases and crates

const _caseNames = ['Recon', 'Vanguard', 'Phantom', 'Operator', 'Breach', 'Spectre', 'Bulldog', 'Guardian', 'Outlaw', 'Judge', 'Ares', 'Odin', 'Marshal', 'Stinger', 'Bucky', 'Sheriff', 'Ghost', 'Frenzy', 'Shorty', 'Classic'];
const _crateNames = ['Supply Drop', 'Cargo', 'Armory', 'Stockpile', 'Bunker', 'Depot', 'Field Kit', 'Arsenal', 'Payload', 'Outpost', 'Vault Box', 'Lockbox', 'Footlocker', 'Air Drop', 'Strongbox', 'War Chest', 'Munitions', 'Ammo Crate', 'Safehouse', 'Hideout'];

/// Cases are weapon skins (like CS cases); crates hold any VALORANT cosmetic.
List<Item> _boxPool(Catalog c, String kind) => <Item>[
      for (final k in kind == 'case' ? const ['skins'] : ['skins', ...kAccessoryKinds.where((k) => k != 'playertitles')])
        for (final it in c.kind(k))
          if (collectible(it)) it,
    ]..sort((a, b) => a.id.compareTo(b.id));

MonthlyPack? _box(AppData d, List<Item> pool, String tag, String kind, int index, String name, (int, int, int) palette, String game) {
  if (pool.length < 60) return null;
  final r = math.Random(stableHash(tag));
  final idx = List<int>.generate(pool.length, (k) => k);
  for (var k = 0; k < 50; k++) {
    final j = k + r.nextInt(idx.length - k);
    final t = idx[k];
    idx[k] = idx[j];
    idx[j] = t;
  }
  final picked = [for (var k = 0; k < 50; k++) pool[idx[k]]]
    ..sort((a, b) {
      final v = baseCardPrice(d, b).compareTo(baseCardPrice(d, a));
      return v != 0 ? v : a.id.compareTo(b.id);
    });
  // 1 rare item, then 2 a tier lower, then 3… (45 items), then 5 random ones.
  final tiers = <int>[];
  var tier = 1, left = 1;
  for (var k = 0; k < 50; k++) {
    if (k >= 45) {
      tiers.add(14);
      continue;
    }
    tiers.add(tier);
    if (--left == 0) left = ++tier;
  }
  final avg = picked.fold<int>(0, (a, it) => a + baseCardPrice(d, it)) / picked.length;
  final best = baseCardPrice(d, picked.first);
  return MonthlyPack(
    id: tag.replaceAll(':', '-'),
    month: tag.split(':').first,
    index: index,
    single: true,
    kind: kind,
    name: name,
    cards: [for (final it in picked) it.id],
    tiers: tiers,
    weights: [for (final t in tiers) math.pow(kind == 'case' ? 2.0 : 1.9, t - 1).toDouble()],
    price: ((best * 0.5 + avg * 0.9) / 100).round().clamp(12, 250) * 100,
    palette: palette,
    game: game,
  );
}

/// 10 cases or crates for the month, only yours.
List<MonthlyPack> _monthlyBoxes(AppData d, Catalog c, String kind, {String? month}) {
  final m = month ?? monthKey(), me = CardBook(d).who;
  final pool = _boxPool(c, kind);
  if (pool.length < 200) return const [];
  final names = kind == 'case' ? _caseNames : _crateNames;
  final ni = List<int>.generate(names.length, (k) => k), ci = List<int>.generate(_palettes.length, (k) => k);
  final rr = math.Random(stableHash('$m:$me:$kind:deal'));
  ni.shuffle(rr);
  ci.shuffle(rr);
  return [
    for (var i = 0; i < 10; i++)
      if (_box(d, pool, '$m:$me:$kind:$i', kind, i, '${names[ni[i]]} ${kind == 'case' ? 'Case' : ''}'.trim(), _palettes[ci[i % ci.length]], '') case final b?) b,
  ];
}

/// 6 cases or crates made just for you each week: 4 VALORANT, 2 mixed with
/// two card games.
List<MonthlyPack> _personalBoxes(AppData d, Catalog c, String kind, {required String who, String? week}) {
  final wk = week ?? weekKey();
  final own = _games(d);
  final val = _boxPool(c, kind);
  if (val.length < 200) return const [];
  final names = kind == 'case' ? _caseNames : _crateNames;
  final out = <MonthlyPack>[];
  for (var i = 0; i < 6; i++) {
    final tag = '$wk:$kind:me:$who:$i';
    List<Item> pool = val;
    var game = '';
    if (i >= 4) {
      final g1 = own[stableHash('$tag:g1') % own.length];
      var g2 = own[stableHash('$tag:g2') % own.length];
      if (g2 == g1) g2 = own[(own.indexOf(g1) + 1) % own.length];
      if (_skip([g1, g2])) continue;
      final a = TcgBook.instance.games[g1], b = TcgBook.instance.games[g2];
      if (a == null || b == null) {
        _want(g1);
        _want(g2);
        continue;
      }
      game = 'all';
      pool = PackPool(val, [a, b]);
    }
    final b = _box(d, pool, tag, kind, 100 + i, 'Your ${names[stableHash('$tag:n') % names.length]}${kind == 'case' ? ' Case' : ''}', _palettes[stableHash('$tag:c') % _palettes.length], game);
    if (b != null) out.add(b);
  }
  return out;
}

// ---------------------------------------------------------------- 19.1.1: cached

/// Working out a month of packs sorts thousands of cards, so each result is
/// kept until the catalog, the card games or the prices change: the shop
/// stays smooth while it redraws.
final Map<String, List<MonthlyPack>> _memo = {};

/// 39.1: a card's page looks through the packs without downloading the card
/// games it doesn't have: those packs are counted here instead.
bool _quiet = false;
String _only = '';
final Set<String> _missing = {};
/// A pack of these card games ([val]: and of VALORANT) can't hold it.
bool _skip(List<String> games, {bool val = true}) => _quiet && (_only.isEmpty ? !val : !games.contains(_only));
void _want(String game) => _quiet ? _missing.add(game) : TcgBook.instance.ensure(game);

/// [make], with only the card games on this device. Answers the packs, and the
/// card games that are needed for the rest.
///
/// [game]: the card game of the card that is looked for ('' for VALORANT), so
/// packs that can't hold it aren't worked out at all.
(List<MonthlyPack>, Set<String>) packsOnDevice(String game, List<MonthlyPack> Function() make) {
  _quiet = true;
  _only = game;
  _missing.clear();
  try {
    return (make(), {..._missing});
  } finally {
    _quiet = false;
  }
}

final Map<String, Set<String>> _gaps = {};

String _sig(Catalog c) {
  var n = 0;
  for (final k in ['skins', ...kAccessoryKinds]) {
    n = n * 31 + c.kind(k).length;
  }
  return '$n|${TcgBook.instance.games.length}|${kTcgGames.length}|${PriceBook.instance.riot.length}|${PriceBook.instance.shared.length}';
}

List<MonthlyPack> _cached(String key, Catalog c, List<MonthlyPack> Function() make) {
  // 24.0: wait for the list of card games, so packs don't change once it arrives.
  if (!TcgBook.instance.indexReady) {
    TcgBook.instance.loadIndexOnce();
    return const [];
  }
  final k = '$key|${_sig(c)}';
  final hit = _memo[k];
  if (hit != null) return hit;
  // What is missing card games isn't kept for the shop, which downloads them.
  final quiet = _memo['$k|quiet|$_only'];
  if (_quiet && quiet != null) {
    _missing.addAll(_gaps['$k|quiet|$_only'] ?? const {});
    return quiet;
  }
  final before = {..._missing};
  _missing.clear();
  final v = make();
  if (_quiet) {
    _memo['$k|quiet|$_only'] = v;
    _gaps['$k|quiet|$_only'] = {..._missing};
    _missing.addAll(before);
    return v;
  }
  _missing.addAll(before);
  // Empty results (still loading) aren't kept.
  if (v.isNotEmpty) {
    if (_memo.length > 40) _memo.clear();
    _memo[k] = v;
  }
  return v;
}

List<MonthlyPack> monthlyPacks(AppData d, Catalog c, {required bool singles, String? month}) =>
    _cached('mp|${CardBook(d).who}|$singles|${month ?? monthKey()}', c, () => _monthlyPacks(d, c, singles: singles, month: month));

List<MonthlyPack> spinCollections(AppData d, Catalog c, {String? week}) => _cached('spin|${CardBook(d).who}|${week ?? weekKey()}', c, () => _spinCollections(d, c, week: week));

List<MonthlyPack> personalPacks(AppData d, Catalog c, {required bool singles, required String who, String? week}) =>
    _cached('pp|${CardBook(d).who}|$singles|$who|${week ?? weekKey()}', c, () => _personalPacks(d, c, singles: singles, who: who, week: week));

List<MonthlyPack> monthlyBoxes(AppData d, Catalog c, String kind, {String? month}) => _cached('mb|${CardBook(d).who}|$kind|${month ?? monthKey()}', c, () => _monthlyBoxes(d, c, kind, month: month));

List<MonthlyPack> personalBoxes(AppData d, Catalog c, String kind, {required String who, String? week}) =>
    _cached('pb|${CardBook(d).who}|$kind|$who|${week ?? weekKey()}', c, () => _personalBoxes(d, c, kind, who: who, week: week));

// ---------------------------------------------------------------- 19.1.1: jackpot

const _jackpotNames = ['Golden Hour', 'Neon Jackpot', 'High Roller', 'Lucky Strike', 'Big Win', 'Ace High', 'Royal Flush', 'Wildcard', 'Double Down'];

/// Jackpot (the old weekly spin): 6 grids of 20 items every week, plus 2
/// just for you (one VALORANT, one mixed with two card games). 1 top item,
/// then 2, 3, 4 and 5 a tier lower each, then 5 random ones; a highlight
/// jumps around the grid and lands on your item.
List<Item> _jackpotPool(Catalog c) => <Item>[
      for (final k in ['skins', ...kAccessoryKinds.where((k) => k != 'playertitles')])
        for (final it in c.kind(k))
          if (collectible(it)) it,
    ]..sort((a, b) => a.id.compareTo(b.id));

MonthlyPack _jackpot(AppData d, List<Item> pool, String tag, String id, String wk, int index, String name, (int, int, int) palette, String game) {
  final r = math.Random(stableHash(tag));
  final idx = List<int>.generate(pool.length, (k) => k);
  for (var k = 0; k < 20; k++) {
    final j = k + r.nextInt(idx.length - k);
    final t = idx[k];
    idx[k] = idx[j];
    idx[j] = t;
  }
  final picked = [for (var k = 0; k < 20; k++) pool[idx[k]]]
    ..sort((a, b) {
      final v = baseCardPrice(d, b).compareTo(baseCardPrice(d, a));
      return v != 0 ? v : a.id.compareTo(b.id);
    });
  final tiers = <int>[];
  var tier = 1, left = 1;
  for (var k = 0; k < 20; k++) {
    if (k >= 15) {
      tiers.add(14);
      continue;
    }
    tiers.add(tier);
    if (--left == 0) left = ++tier;
  }
  final avg = picked.fold<int>(0, (a, it) => a + baseCardPrice(d, it)) / picked.length;
  return MonthlyPack(
    id: id,
    month: wk,
    index: index,
    single: true,
    kind: 'jackpot',
    name: name,
    cards: [for (final it in picked) it.id],
    tiers: tiers,
    weights: [for (final t in tiers) math.pow(2.6, t - 1).toDouble()],
    price: ((baseCardPrice(d, picked.first) * 0.25 + avg * 0.7) / 100).round().clamp(8, 150) * 100,
    palette: palette,
    game: game,
  );
}

List<MonthlyPack> _jackpots(AppData d, Catalog c, {String? week}) {
  final wk = week ?? weekKey(), me = CardBook(d).who;
  final pool = _jackpotPool(c);
  if (pool.length < 200) return const [];
  return [
    for (var i = 0; i < 6; i++)
      _jackpot(d, pool, '$wk:$me:jackpot:$i', '$wk-jackpot$i', wk, i, _jackpotNames[(stableHash('$wk:$me:jn') + i) % _jackpotNames.length], _palettes[(stableHash('$wk:$me:jc') + i * 5) % _palettes.length], ''),
  ];
}

List<MonthlyPack> _personalJackpots(AppData d, Catalog c, {required String who, String? week}) {
  final wk = week ?? weekKey();
  final own = _games(d);
  final val = _jackpotPool(c);
  if (val.length < 200) return const [];
  final out = <MonthlyPack>[];
  for (var i = 0; i < 2; i++) {
    final tag = '$wk:jackpot:me:$who:$i';
    List<Item> pool = val;
    var game = '';
    if (i == 1) {
      final g1 = own[stableHash('$tag:g1') % own.length];
      var g2 = own[stableHash('$tag:g2') % own.length];
      if (g2 == g1) g2 = own[(own.indexOf(g1) + 1) % own.length];
      if (_skip([g1, g2])) continue;
      final a = TcgBook.instance.games[g1], b = TcgBook.instance.games[g2];
      if (a == null || b == null) {
        _want(g1);
        _want(g2);
        continue;
      }
      game = 'all';
      pool = PackPool(val, [a, b]);
    }
    out.add(_jackpot(d, pool, tag, '$wk-myjackpot$i', wk, 100 + i, 'Your ${_jackpotNames[stableHash('$tag:n') % _jackpotNames.length]}', _palettes[stableHash('$tag:c') % _palettes.length], game));
  }
  return out;
}

List<MonthlyPack> jackpots(AppData d, Catalog c, {String? week}) => _cached('jp6|${CardBook(d).who}|${week ?? weekKey()}', c, () => _jackpots(d, c, week: week));
List<MonthlyPack> personalJackpots(AppData d, Catalog c, {required String who, String? week}) =>
    _cached('pjp|${CardBook(d).who}|$who|${week ?? weekKey()}', c, () => _personalJackpots(d, c, who: who, week: week));
