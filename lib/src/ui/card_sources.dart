// VALOWISH 39.1: where a card can be had in the WishCoin shop today: the stores
// that sell it, and every pack, single, case, crate, spin and jackpot it is in,
// with the chance. Worked out on this device, one shop at a time, so the page
// stays smooth; card games that aren't on the device are only named.
import 'package:flutter/material.dart';

import '../data/card_book.dart';
import '../data/drop_plan.dart';
import '../data/catalog.dart';
import '../data/monthly_packs.dart';
import '../data/perf.dart' show mgRevealOn;
import '../data/store_prefs.dart';
import '../data/tcg_book.dart';
import '../engine/engine.dart' show fmt;
import 'card_deck.dart' show DeckTitle;
import 'card_shop.dart';
import 'pack_rip.dart' show PackDetailScreen;
import 'theme.dart';
import 'widgets.dart';

class CardSource {
  const CardSource(this.tab, this.title, this.sub, {this.price, this.chance, this.pack, this.closed = false});

  /// The shop's tab it is in.
  final String tab;
  final String title, sub;
  final int? price;

  /// How likely one opening has it, null when it is simply for sale.
  final double? chance;
  final MonthlyPack? pack;

  /// Not open right now (the Vault between its months).
  final bool closed;

  (IconData, Color) get look => switch (tab) {
        'store' => (Icons.storefront_outlined, VColors.red),
        'drops' => (Icons.local_fire_department_outlined, VColors.amber),
        'night' => (Icons.nightlight_round, VColors.violet),
        'vault' => (Icons.diamond_outlined, VColors.gold),
        'rip' => (Icons.inventory_2, VColors.red),
        'singles' => (Icons.style, VColors.gold),
        'cases' => (Icons.work, VColors.amber),
        'crates' => (Icons.inventory, const VColor(0xFF9BA57A)),
        'packages' => (Icons.redeem, VColors.violet),
        'jackpot' => (Icons.casino, VColors.gold),
        _ => (Icons.inventory_2_outlined, VColors.amber),
      };
}

/// "12%", "0.3%", or "1 in 2,400" when it gets tiny.
String chanceText(double c) {
  final p = c * 100;
  if (p >= 10) return '${p.round()}%';
  if (p >= 1) return '${p.toStringAsFixed(1)}%';
  return c <= 0 ? '0%' : '1 in ${fmt((1 / c).round())}';
}

/// For sale first (the cheapest on top), then the best chance for your
/// WishCoins, then what is closed.
List<CardSource> sortSources(List<CardSource> l) {
  // Limited packs can hold anything, so they come after the real places.
  int group(CardSource x) => x.closed ? 4 : x.tab == 'packs' ? 3 : x.chance == null && x.price != null ? 0 : x.chance != null ? 1 : 2;
  double cost(CardSource x) => x.chance == null || x.chance! <= 0 ? (x.price ?? 0).toDouble() : (x.price ?? 1) / x.chance!;
  return [...l]..sort((a, b) => group(a) != group(b) ? group(a).compareTo(group(b)) : cost(a).compareTo(cost(b)));
}

String _in(Duration d) => d.inDays >= 1 ? '${d.inDays} day${d.inDays == 1 ? '' : 's'}' : '${d.inHours} h';
String _left(int seconds) => _in(Duration(seconds: seconds < 0 ? 0 : seconds));

class SourcesFound {
  const SourcesFound(this.list, this.missing);
  final List<CardSource> list;

  /// Card games that aren't on this device, so the packs mixed with them
  /// couldn't be looked through.
  final Set<String> missing;

  static final Map<String, SourcesFound> _known = {};
  static String _key(AppScope s, String id) => '$id|${CardBook.dayKey()}|${TcgBook.instance.games.length}|${s.catalog.kind('skins').length}|${CardBook(s.data).dealGames.length}';
  static SourcesFound? known(AppScope s, String id) => _known[_key(s, id)];

  /// One shop after the other, with a breath in between, so nothing stutters.
  static Future<SourcesFound> find(AppScope s, Item it, {bool Function()? stop}) async {
    final key = _key(s, it.id), hit = _known[key];
    if (hit != null) return hit;
    final book = CardBook(s.data), c = s.catalog, d = s.data, id = it.id, tcg = id.startsWith('tcg:');
    final value = cardPrice(d, it), out = <CardSource>[], missing = <String>{};
    final sp = StorePrefs.instance, day = CardBook.dayKey();
    // Cards you haven't turned over yet stay a surprise.
    bool hidden(String scope, int i) => mgRevealOn() && !sp.isRevealed(scope, '$i');
    final today = 'Today only, new store in ${_left(CardBook.secondsToNextDay())}';
    final period = vaultPeriod();
    final vaultSub = period.open ? 'On sale for ${_in(period.closes.difference(DateTime.now().toUtc()))} more' : 'Closed, opens in ${_in(period.opens.difference(DateTime.now().toUtc()))}';
    final who = s.cloud.user?.id ?? 'this-device';

    void packs(String tab, String what, List<MonthlyPack> Function() make, Duration left) {
      final (l, gaps) = packsOnDevice(tcgGameOf(id), make);
      missing.addAll(gaps);
      for (final p in l) {
        if (!p.cards.contains(id)) continue;
        out.add(CardSource(tab, p.name, '$what, ${chanceText(p.chanceOf(id))} each time, ${_in(left)} left', price: p.price, chance: p.chanceOf(id), pack: p));
      }
    }

    void bundles(List<CardBundle> l) {
      for (final b in l) {
        if (b.items.contains(id)) out.add(CardSource('vault', b.name, 'Bundle of ${b.items.length} cards. $vaultSub', price: book.bundlePrice(c, b), closed: !period.open));
      }
    }

    await DropPlan.instance.load();
    final steps = <void Function()>[
      () {
        final st = book.dailyStore(c), any = book.anySlots(c);
        final i = st.skins.indexOf(id), j = st.accessories.indexOf(id), k = any.indexOf(id);
        if (i >= 0 && !hidden('coin:$day:skins', i) || j >= 0 && !hidden('coin:$day:acc', j) || k >= 0 && !hidden('coin:$day:any', k)) {
          out.add(CardSource('store', 'Daily Store', book.boughtToday.contains(id) ? 'You bought it today' : today, price: (value * kStoreMarkup).round()));
        }
      },
      () {
        if (CardBook.nightKey().isEmpty) return;
        final nm = book.nightMarket(c), i = nm.items.indexOf(id);
        if (i < 0 || hidden('coinnight:${CardBook.nightKey()}', i)) return;
        final full = (value * kNightMarkup).round();
        out.add(CardSource('night', 'Night Market', '${nm.off[i]}% off, ${_left(CardBook.secondsToNightEnd())} left', price: (full * (100 - nm.off[i]) / 100).round()));
      },
      () {
        final l = DropPlan.instance.today(c, tcg: tcg), i = l.indexWhere((x) => x.id == id);
        if (i >= 0 && !hidden('${tcg ? 'tcgDropBought' : 'dropBought'}:$day', i)) out.add(CardSource('drops', 'Limited drop', 'One each while stock lasts, today only', price: l[i].price ?? value * 2));
      },
      () {
        final l = tcg ? book.tcgVaultItems() : vaultItems(c, d), i = l.indexOf(id);
        if (i >= 0 && !hidden('${tcg ? 'tcgVaultBought' : 'vaultBought'}:${period.id}', i)) out.add(CardSource('vault', 'The Vault', vaultSub, price: vaultPrice(d, it), closed: !period.open));
      },
      if (!tcg) () => bundles(book.valorantBundles(c)),
      () => bundles(book.cardBundles(c)),
      if (tcg && book.tcgOn) () => bundles(book.gameBundles()),
      for (final one in const [false, true]) ...[
        () => packs(one ? 'singles' : 'rip', one ? 'Single' : 'Pack of 10', () => monthlyPacks(d, c, singles: one), untilNextMonth()),
        () => packs(one ? 'singles' : 'rip', one ? 'Your weekly single' : 'Your weekly pack of 10', () => personalPacks(d, c, singles: one, who: who), untilNextWeek()),
      ],
      for (final kind in const ['case', 'crate']) ...[
        if (!tcg) () => packs('${kind}s', kind == 'case' ? 'Case' : 'Crate', () => monthlyBoxes(d, c, kind), untilNextMonth()),
        () => packs('${kind}s', kind == 'case' ? 'Your weekly case' : 'Your weekly crate', () => personalBoxes(d, c, kind, who: who), untilNextWeek()),
      ],
      if (!tcg) () => packs('packages', 'Spin', () => spinCollections(d, c), untilNextWeek()),
      if (!tcg) () => packs('jackpot', 'Jackpot', () => jackpots(d, c), untilNextWeek()),
      () => packs('jackpot', 'Your weekly jackpot', () => personalJackpots(d, c, who: who), untilNextWeek()),
    ];
    for (final step in steps) {
      if (stop?.call() ?? false) return SourcesFound(sortSources(out), missing);
      try {
        step();
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 12));
    }
    // Limited packs deal from everything, so they can always hold it.
    if (collectible(it)) {
      final game = tcgGameOf(id);
      if (!tcg) {
        out.add(CardSource('packs', 'Limited packs', it.kind == 'skins' ? 'Can hold any weapon skin, good ones are very rare' : 'Can hold any accessory', price: [for (final p in kPacks) if (it.kind == 'skins' ? p.skins > 0 : p.accessories > 0) p.price].reduce((a, b) => a < b ? a : b)));
      } else if (book.activeGames.contains(game)) {
        out.add(CardSource('packs', '${tcgGame(game)?.name ?? 'Card game'} Limited pack', '3 cards of this game, can hold any of them', price: tcgLimitedPack(game).price));
      }
    }
    final r = SourcesFound(sortSources(out), missing);
    if (_known.length > 60) _known.clear();
    return _known[key] = r;
  }
}

/// "Where to get it" on a card's page.
class WhereToGet extends StatefulWidget {
  const WhereToGet({super.key, required this.item});
  final Item item;
  @override
  State<WhereToGet> createState() => _WhereToGetState();
}

class _WhereToGetState extends State<WhereToGet> {
  SourcesFound? found;
  bool all = false, loading = false;
  static const _first = 5;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _find(wait: 420));
  }

  Future<void> _find({int wait = 0}) async {
    if (!mounted) return;
    final s = AppScope.of(context), k = SourcesFound.known(s, widget.item.id);
    if (k != null) {
      setState(() => found = k);
      return;
    }
    // After the page has slid in, and only for a card you stay on.
    await Future<void>.delayed(Duration(milliseconds: wait));
    if (!mounted) return;
    for (final x in ['skins', ...kAccessoryKinds, 'bundles']) {
      s.catalog.ensure(x);
    }
    final r = await SourcesFound.find(s, widget.item, stop: () => !mounted);
    if (mounted) setState(() => found = r);
  }

  /// Downloads the card games the other packs are mixed with, one at a time.
  Future<void> _load() async {
    final l = found!.missing.toList();
    setState(() => loading = true);
    for (final g in l) {
      if (!mounted) return;
      TcgBook.instance.ensure(g);
      for (var i = 0; i < 120 && mounted && !TcgBook.instance.loaded(g) && !TcgBook.instance.failed.contains(g); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    }
    await _find();
    if (mounted) setState(() => loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final l = found?.list ?? const <CardSource>[], gaps = found?.missing.length ?? 0;
    final real = l.where((x) => x.tab != 'packs' && !x.closed).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DeckTitle('WHERE TO GET IT', icon: Icons.shopping_bag_outlined, color: VColors.red, sub: found == null ? 'Looking through the shop…' : real == 0 ? 'Not in a store or pack right now' : 'In $real place${real == 1 ? '' : 's'} in the WishCoin shop'),
      if (found == null) const Padding(padding: EdgeInsets.symmetric(vertical: 14), child: LinearProgressIndicator(minHeight: 3)),
      for (final x in all ? l : l.take(_first)) Padding(padding: const EdgeInsets.only(bottom: 8), child: _row(x)),
      if (l.length > _first) TextButton(onPressed: () => setState(() => all = !all), child: Text(all ? 'SHOW LESS' : 'SHOW ALL ${l.length}')),
      if (gaps > 0)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Row(children: [
            Expanded(child: Text(loading ? 'Getting the card games…' : 'Some packs are mixed with $gaps card game${gaps == 1 ? '' : 's'} that ${gaps == 1 ? 'isn\'t' : 'aren\'t'} on this device yet.', style: VText.b(13, color: VColors.muted))),
            const SizedBox(width: 10),
            loading ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : OutlinedButton(onPressed: _load, child: const Text('CHECK THEM')),
          ]),
        ),
    ]);
  }

  Widget _row(CardSource x) {
    final (icon, color) = x.look;
    final c = x.closed ? VColors.muted : color;
    return Material(
      color: VColors.panel,
      shape: cutShape(cut: 10, side: BorderSide(color: c.withValues(alpha: 0.45))),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(MaterialPageRoute(settings: RouteSettings(name: 'Shop ${x.tab}'), builder: (_) => x.pack != null ? PackDetailScreen(pack: x.pack!) : CardShopScreen(tab: x.tab))),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(11, 10, 8, 10),
          child: Row(children: [
            Container(width: 40, height: 40, decoration: ShapeDecoration(color: c.withValues(alpha: 0.18), shape: cutShape(cut: 7, side: BorderSide(color: c.withValues(alpha: 0.6)))), child: Icon(icon, size: 21, color: c)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(x.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(17, weight: FontWeight.w800)),
                Text(x.sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(12.5, color: VColors.muted)),
              ]),
            ),
            const SizedBox(width: 8),
            if (x.price != null) CoinAmount(x.price!, size: 16, color: x.closed ? VColors.muted : VColors.gold),
            const Icon(Icons.chevron_right, size: 20, color: VColors.muted),
          ]),
        ),
      ),
    );
  }
}
