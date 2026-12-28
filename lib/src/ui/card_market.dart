// Minigames 15.0: the player market, trades, the limited drop, the Vault and
// bundles. The server only carries what moves between players (active
// listings, waiting trades, undelivered WishCoins and cards, who bought from
// today's drop); everything else stays in each player's own data.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart' show kWebsiteUrl;
import '../data/card_book.dart';
import '../data/card_economy.dart';
import '../data/catalog.dart';
import '../data/json_util.dart';
import '../data/notices.dart';
import '../data/store_prefs.dart';
import '../engine/engine.dart' show fmt;
import '../data/perf.dart';
import '../data/tcg_book.dart';
import 'card_shop.dart';
import 'card_deck.dart';
import 'collectors.dart' show CollectorProfile, CollectorsScreen, collectorPic;
import 'pack_sfx.dart';
import 'profile_picture.dart' show collectorPicture;
import 'wheel_reel.dart' show TokenIcon, kTokenKinds, tokenName;
import 'market_more.dart';
import 'notices_screen.dart' show agoText;
import 'person.dart';
import 'minigames_screen.dart' show MinigamesOff;
import 'reveal_card.dart' show RevealCard;
import 'pack_rip.dart' show showCard3D;
import 'purchase_ui.dart';
import '../data/monthly_packs.dart' show PackRarity;
import 'theme.dart';
import 'widgets.dart';

SupabaseClient get _db => Supabase.instance.client;

bool marketReady(AppScope s) => s.cloudAvailable && s.cloud.user != null;

String _err(Object e) {
  final m = e is PostgrestException ? e.message : '$e';
  return m.length > 140 ? 'Something went wrong. Try again in a moment.' : m;
}

List<Map<String, dynamic>> _rows(dynamic r) => [for (final x in (r is List ? r : const [])) if (x is Map) Map<String, dynamic>.from(x)];

/// Card games used by these card ids get downloaded (only those).
void _ensureGames(Iterable<String> ids) {
  for (final g in {for (final id in ids) if (id.startsWith('tcg:')) tcgGameOf(id)}) {
    if (tcgGame(g) != null) TcgBook.instance.ensure(g);
  }
}

// ---------------------------------------------------------------- market

Future<List<Map<String, dynamic>>> marketSearch(String q, String kind) async {
  final r = await _db.rpc('vw_market_search', params: {'q': q.trim(), 'kind': kind});
  final out = _rows(r);
  _ensureGames(out.map((x) => '${x['card']}'));
  return out;
}

/// 18.0: several kinds at once, a price range and sorting ('new', 'cheap',
/// 'expensive', 'name'). Kinds: 'skins', 'buddies', …, 'val', 'tcg', 'tcg:<game>'.
Future<List<Map<String, dynamic>>> marketSearch2(String q, Set<String> kinds, {String sort = 'new', int min = 0, int max = 1000000, int page = 0}) async {
  final r = await _db.rpc('vw_market_search2', params: {'q': q.trim(), 'kinds': kinds.toList(), 'sort': sort, 'min_price': min, 'max_price': max, 'lim': 60, 'off': page * 60});
  final out = _rows(r);
  _ensureGames(out.map((x) => '${x['card']}'));
  return out;
}

/// 18.0: sells many cards at once, each at its own price.
/// 18.0.1: other players' listings only (yours are in Your listings).
Future<List<Map<String, dynamic>>> marketSearch3(String q, Set<String> kinds, {String sort = 'new', int min = 0, int max = 1000000, int page = 0}) async {
  try {
    final r = await _db.rpc('vw_market_search3', params: {'q': q.trim(), 'kinds': kinds.toList(), 'sort': sort, 'min_price': min, 'max_price': max, 'lim': 60, 'off': page * 60});
    return _rows(r);
  } on PostgrestException catch (e) {
    if (e.code != 'PGRST202') rethrow;
    return [for (final l in await marketSearch2(q, kinds, sort: sort, min: min, max: max, page: page)) if (l['mine'] != true) l];
  }
}

Future<void> openMultiSell(BuildContext context, VoidCallback done) async {
  final s = AppScope.of(context);
  if (!marketReady(s)) {
    toast(context, 'Log in to your VALOWISH account to sell to other players.');
    return;
  }
  final book = CardBook(s.data);
  final picked = await pickCards(context, s, book.cards, title: 'CARDS TO SELL', max: 50, what: PickFor.sell);
  if (picked == null || picked.isEmpty || !context.mounted) return;
  final r = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _MultiSell(ids: picked)));
  if (r == true) done();
}

class _MultiSell extends StatefulWidget {
  const _MultiSell({required this.ids});
  final List<String> ids;
  @override
  State<_MultiSell> createState() => _MultiSellState();
}

class _MultiSellState extends State<_MultiSell> {
  // 27.3: the same card picked more than once is one row with its copies;
  // "same price for all" (on by default) keeps their prices together.
  late final List<String> ids = [for (final id in widget.ids) if (!_seen.contains(id) && _seen.add(id)) id];
  final Set<String> _seen = {};
  late final Map<String, int> copies = {for (final id in widget.ids) id: widget.ids.where((x) => x == id).length};
  late final Map<String, List<TextEditingController>> ctl = {for (final id in ids) id: [for (var k = 0; k < copies[id]!; k++) TextEditingController()]};
  late final Map<String, bool> linked = {for (final id in ids) id: true};
  Map<String, int> values = {};
  bool busy = false, loaded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final s = AppScope.of(context);
      Map<String, int> v = {};
      try {
        v = await marketValues(ids);
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        values = v;
        loaded = true;
        for (final id in ids) {
          for (final c in ctl[id]!) {
            c.text = '${_value(s, id)}';
          }
        }
      });
    });
  }

  @override
  void dispose() {
    for (final l in ctl.values) {
      for (final c in l) {
        c.dispose();
      }
    }
    super.dispose();
  }

  int _value(AppScope s, String id) => values[id] ?? cardPrice(s.data, cardItem(s.catalog, id));
  int _n(TextEditingController c) => int.tryParse(c.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
  int get _total => ids.fold(0, (a, id) => a + ctl[id]!.fold(0, (b, c) => b + _n(c).clamp(1, 1000000)));

  void _setAll(String id, String v) {
    for (final c in ctl[id]!.skip(1)) {
      c.text = v;
    }
  }

  Future<void> _list() async {
    final s = AppScope.of(context);
    final book = CardBook(s.data);
    final items = [
      for (final id in ids)
        for (final c in ctl[id]!) {'card': id, 'name': cardItem(s.catalog, id).name, 'price': _n(c).clamp(1, 1000000)},
    ];
    setState(() => busy = true);
    for (final id in widget.ids) {
      book.removeCard(id);
    }
    try {
      await _db.rpc('vw_market_list_many', params: {'items': items});
      book.stats.earn(0, 'Put ${items.length} cards on the market', xp: 500 * items.length);
      if (mounted) {
        toast(context, '${items.length} card${items.length == 1 ? '' : 's'} on the market');
        Navigator.pop(context, true);
      }
    } catch (e) {
      book.addCards(widget.ids);
      if (mounted) {
        setState(() => busy = false);
        toast(context, _err(e));
      }
    }
  }

  void _view(AppScope s, String id) => openCardViewer(context, [for (final x in ids) cardItem(s.catalog, x)], ids.indexOf(id));

  void _view3d(AppScope s, String id) {
    final it = cardItem(s.catalog, id);
    showCard3D(context, it, PackRarity(cardRarity(it), cardColor(it).toARGB32(), cardRarity(it).toLowerCase().contains('common') ? 0 : 2));
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final n = widget.ids.length;
    final wide = MediaQuery.sizeOf(context).width >= 760;
    final market = ids.fold<int>(0, (a, id) => a + _value(s, id) * copies[id]!);
    return Scaffold(
      appBar: AppBar(title: Text('SELL $n CARD${n == 1 ? '' : 'S'}')),
      body: ListView(padding: pagePad(context, top: 8), children: [
        // Summary: what you're listing and what it comes to.
        Container(
          padding: const EdgeInsets.all(16),
          decoration: ShapeDecoration(
            gradient: LinearGradient(colors: [VColors.green.withValues(alpha: 0.18), VColors.panel], begin: Alignment.topLeft, end: Alignment.bottomRight),
            shape: cutShape(cut: 14, side: BorderSide(color: VColors.green.withValues(alpha: 0.45))),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Icon(Icons.storefront, color: VColors.green),
              const SizedBox(width: 8),
              Expanded(child: Text('YOUR LISTING', style: VText.d(20, weight: FontWeight.w900))),
              Text('${ids.length} card${ids.length == 1 ? '' : 's'} · $n cop${n == 1 ? 'y' : 'ies'}', style: VText.b(12, color: VColors.muted)),
            ]),
            const SizedBox(height: 12),
            Wrap(spacing: 22, runSpacing: 10, children: [
              _stat('YOU ASK', CoinAmount(_total, size: 20)),
              _stat('MARKET VALUE', CoinAmount(market, size: 16, color: VColors.muted)),
              _stat('XP FOR LISTING', Text('+${fmt(500 * n)} XP', style: VText.d(16, weight: FontWeight.w900, color: VColors.green))),
            ]),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.auto_graph, size: 18),
                onPressed: () => setState(() {
                  for (final id in ids) {
                    for (final c in ctl[id]!) {
                      c.text = '${_value(s, id)}';
                    }
                  }
                }),
                label: const Text('ALL AT MARKET VALUE'),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.price_change_outlined, size: 18),
                onPressed: () async {
                  final v = await askText(context, title: 'ONE PRICE FOR ALL', hint: 'WishCoins', number: true);
                  final p = int.tryParse((v ?? '').replaceAll(RegExp(r'[^0-9]'), ''));
                  if (p == null) return;
                  setState(() {
                    for (final l in ctl.values) {
                      for (final c in l) {
                        c.text = '$p';
                      }
                    }
                  });
                },
                label: const Text('ONE PRICE FOR ALL'),
              ),
            ]),
          ]),
        ),
        const SizedBox(height: 14),
        if (!loaded) const Padding(padding: EdgeInsets.only(bottom: 10), child: LinearProgressIndicator(minHeight: 2)),
        if (wide)
          Wrap(spacing: 12, runSpacing: 12, children: [
            for (final id in ids) SizedBox(width: (math.min(1280.0, MediaQuery.sizeOf(context).width) - 64) / 2 - 6, child: _row(s, id)),
          ])
        else
          for (final id in ids) Padding(padding: const EdgeInsets.only(bottom: 12), child: _row(s, id)),
        const SizedBox(height: 14),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: VColors.green, foregroundColor: VColors.black, padding: const EdgeInsets.symmetric(vertical: 16)),
          onPressed: busy || !loaded ? null : _list,
          icon: busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.storefront),
          label: Text('PUT $n ON THE MARKET · ${fmt(_total)} WISHCOINS', style: VText.d(16, weight: FontWeight.w900, color: VColors.black)),
        ),
        const SizedBox(height: 6),
        const Muted('The cards leave your collection while they\'re listed. Take any back before it sells.', size: 11),
      ]),
    );
  }

  Widget _stat(String label, Widget v) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: VText.m(9)),
        const SizedBox(height: 3),
        v,
      ]);

  Widget _row(AppScope s, String id) {
    final it = cardItem(s.catalog, id);
    final col = cardColor(it);
    final k = copies[id]!;
    final link = linked[id]!;
    final mv = values[id];
    Widget price(TextEditingController c, {String label = 'Price', bool first = false}) => TextField(
          controller: c,
          keyboardType: TextInputType.number,
          onChanged: (v) => setState(() {
            if (first && link) _setAll(id, v);
          }),
          decoration: InputDecoration(isDense: true, labelText: label, prefixIcon: const Icon(Icons.toll, size: 18)),
        );
    return Container(
      decoration: ShapeDecoration(
        color: VColors.panel,
        shape: cutShape(cut: 12, side: BorderSide(color: col.withValues(alpha: 0.5))),
        shadows: [BoxShadow(color: col.withValues(alpha: 0.12), blurRadius: 18)],
      ),
      padding: const EdgeInsets.all(12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // The card: tap to view it, or open it in 3D.
        Column(children: [
          SizedBox(width: 96, height: 134, child: CollectCard(item: it, onTap: () => _view(s, id))),
          const SizedBox(height: 4),
          Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(tooltip: 'View', visualDensity: VisualDensity.compact, onPressed: () => _view(s, id), icon: const Icon(Icons.visibility_outlined, size: 18)),
            IconButton(tooltip: 'View in 3D', visualDensity: VisualDensity.compact, onPressed: () => _view3d(s, id), icon: const Icon(Icons.view_in_ar, size: 18)),
          ]),
        ]),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text(it.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.d(18, weight: FontWeight.w900))),
              if (k > 1)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: col.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(20), border: Border.all(color: col.withValues(alpha: 0.6))),
                  child: Text('×$k', style: VText.b(12, weight: FontWeight.w900)),
                ),
            ]),
            const SizedBox(height: 2),
            Text(cardRarity(it).toUpperCase(), style: VText.m(9, color: col)),
            const SizedBox(height: 4),
            Row(children: [
              Icon(mv == null ? Icons.fiber_new_outlined : Icons.show_chart, size: 15, color: VColors.muted),
              const SizedBox(width: 4),
              if (mv == null) Text('Never sold on the market yet · worth ', style: VText.b(11, color: VColors.muted)) else Text('Market value ', style: VText.b(11, color: VColors.muted)),
              CoinAmount(mv ?? cardPrice(s.data, it), size: 11),
            ]),
            const SizedBox(height: 10),
            if (k > 1)
              InkWell(
                onTap: () => setState(() {
                  linked[id] = !link;
                  if (!link) _setAll(id, ctl[id]!.first.text);
                }),
                child: Row(children: [
                  Checkbox(
                    value: link,
                    visualDensity: VisualDensity.compact,
                    onChanged: (v) => setState(() {
                      linked[id] = v ?? true;
                      if (v ?? true) _setAll(id, ctl[id]!.first.text);
                    }),
                  ),
                  Expanded(child: Text('Same price for all $k copies', style: VText.b(12, weight: FontWeight.w700))),
                ]),
              ),
            if (k == 1 || link)
              price(ctl[id]!.first, label: k > 1 ? 'Price for each copy' : 'Price', first: true)
            else
              for (var c = 0; c < k; c++) Padding(padding: const EdgeInsets.only(bottom: 8), child: price(ctl[id]![c], label: 'Copy ${c + 1} price')),
          ]),
        ),
      ]),
    );
  }
}

Future<List<Map<String, dynamic>>> marketOf(String username) async {
  final r = await _db.rpc('vw_market_of', params: {'uname': username});
  final out = _rows(r);
  _ensureGames(out.map((x) => '${x['card']}'));
  return out;
}

/// Puts a card on the market. The card leaves your collection while it's listed.
Future<bool> listCard(BuildContext context, AppScope s, Item it) async {
  if (!marketReady(s)) {
    toast(context, 'Log in to your VALOWISH account to sell to other players.');
    return false;
  }
  final book = CardBook(s.data);
  if (book.count(it.id) == 0) return false;
  // 17.0: the market decides what cards are worth: start from what it sold for.
  final mv = (await marketValues([it.id]))[it.id];
  if (!context.mounted) return false;
  final v = await askText(context, title: 'SELL ${it.name.toUpperCase()}', initial: '${mv ?? cardPrice(s.data, it)}', hint: mv == null ? 'Your price in WishCoins (never sold on the market yet)' : 'Your price · market value ${fmt(mv)}', number: true);
  final price = int.tryParse((v ?? '').replaceAll(RegExp(r'[^0-9]'), ''));
  if (price == null || !context.mounted) return false;
  if (price < 1 || price > 1000000) {
    toast(context, 'Pick a price from 1 to 1,000,000 WishCoins.');
    return false;
  }
  final last = book.count(it.id) == 1;
  final ok = await confirm(context,
      title: 'PUT IT ON THE MARKET?',
      message: '${it.name} for ${coins(price)}. It leaves your collection while it\'s listed${last ? ' (it\'s your only copy)' : ''}. Take it back any time before someone buys it.',
      ok: 'LIST IT');
  if (!ok || !context.mounted) return false;
  book.removeCard(it.id);
  try {
    await _db.rpc('vw_market_list', params: {'card': it.id, 'name': it.name, 'price': price});
    book.stats.earn(0, 'Put ${it.name} on the market', xp: 500);
    if (context.mounted) toast(context, '${it.name} is on the market for ${coins(price)}');
    return true;
  } catch (e) {
    book.addCards([it.id]);
    if (context.mounted) toast(context, _err(e));
    return false;
  }
}

Future<bool> buyListing(BuildContext context, AppScope s, Map l) async {
  if (!marketReady(s)) {
    toast(context, 'Log in to your VALOWISH account to buy from other players.');
    return false;
  }
  final book = CardBook(s.data);
  final it = cardItem(s.catalog, '${l['card']}');
  final price = (l['price'] as num?)?.toInt() ?? 0;
  if (book.coins < price) {
    toast(context, 'You need ${coins(price - book.coins)} more.');
    return false;
  }
  final ok = await confirm(context, title: 'BUY FROM @${l['seller']}?', message: '${it.name} for ${coins(price)}. You\'ll have ${coins(book.coins - price)} left. @${l['seller']} gets the WishCoins.', ok: 'BUY');
  if (!ok || !context.mounted) return false;
  try {
    await _db.rpc('vw_market_buy', params: {'listing': '${l['id']}'});
  } catch (e) {
    if (context.mounted) toast(context, _err(e));
    return false;
  }
  if (!book.buyOther(it.id, price, 'Bought ${it.name} from @${l['seller']}')) {
    // Coins changed in between: still give the card, it's paid on the server.
    book.addCards([it.id]);
  }
  book.stats.bump('bought');
  if (context.mounted) toast(context, 'Added ${it.name} to your collection');
  return true;
}

Future<bool> cancelListing(BuildContext context, AppScope s, Map l) async {
  try {
    final r = await _db.rpc('vw_market_cancel', params: {'listing': '${l['id']}'});
    if (r is String && r.isNotEmpty) {
      CardBook(s.data).addCards([r]);
      if (context.mounted) toast(context, 'Taken off the market and back in your collection');
      return true;
    }
  } catch (e) {
    if (context.mounted) toast(context, _err(e));
  }
  return false;
}

// ---------------------------------------------------------------- deliveries

/// Hands over what other players sent you (market sales, trades, gifts).
/// 35.0: it arrives by itself while VALOWISH is open; this looks right now.
Future<void> takeDeliveries(BuildContext context, AppScope s, {bool force = false}) =>
    marketReady(s) ? Notices.instance.refresh(force: force) : Future.value();

// ---------------------------------------------------------------- trades

Future<List<Map<String, dynamic>>> tradeList() async {
  final out = _rows(await _db.rpc('vw_trade_list'));
  _ensureGames([for (final t in out) ...asList(t['give']).map((x) => '$x'), for (final t in out) ...asList(t['want']).map((x) => '$x')]);
  return out;
}

Future<bool> sendTrade(BuildContext context, AppScope s, String to, List<String> give, List<String> want, {int giveCoins = 0, int wantCoins = 0}) async {
  final book = CardBook(s.data);
  for (final id in give.toSet()) {
    if (book.count(id) < give.where((x) => x == id).length) {
      toast(context, 'You don\'t have enough copies of one of the cards you\'re giving.');
      return false;
    }
  }
  if (giveCoins > book.coins) {
    toast(context, 'You have ${coins(book.coins)}.');
    return false;
  }
  // Held until they answer: your cards and WishCoins leave now.
  for (final id in give) {
    book.removeCard(id);
  }
  if (giveCoins > 0) book.stats.transfer(-giveCoins, 'Trade offer to @$to (held)');
  try {
    try {
      await _db.rpc('vw_trade_offer2', params: {'to_name': to, 'give': give, 'want': want, 'give_coins': giveCoins, 'want_coins': wantCoins});
    } on PostgrestException catch (e) {
      // Older server (before 17.0): card-only trades still work.
      if (e.code != 'PGRST202' || giveCoins + wantCoins > 0) rethrow;
      await _db.rpc('vw_trade_offer', params: {'to_name': to, 'give': give, 'want': want});
    }
    if (context.mounted) toast(context, 'Trade offer sent to @$to');
    return true;
  } catch (e) {
    book.addCards(give);
    if (giveCoins > 0) book.stats.transfer(giveCoins, 'Trade offer to @$to didn\'t go through');
    if (context.mounted) toast(context, _err(e));
    return false;
  }
}

int _coinsOf(Map t, String k) => (t[k] as num?)?.toInt() ?? 0;

Future<bool> acceptTrade(BuildContext context, AppScope s, Map t) async {
  final book = CardBook(s.data);
  final want = [for (final x in asList(t['want'])) '$x'];
  final wantCoins = _coinsOf(t, 'want_coins');
  for (final id in want.toSet()) {
    if (book.count(id) < want.where((x) => x == id).length) {
      toast(context, 'You don\'t have the cards @${t['from']} wants anymore.');
      return false;
    }
  }
  if (wantCoins > book.coins) {
    toast(context, '@${t['from']} wants ${coins(wantCoins)}; you have ${coins(book.coins)}.');
    return false;
  }
  final ok = await confirm(context,
      title: 'ACCEPT THIS TRADE?',
      message: 'You give ${want.length} card${want.length == 1 ? '' : 's'}${wantCoins > 0 ? ' and ${coins(wantCoins)}' : ''}, and get ${asList(t['give']).length} card${asList(t['give']).length == 1 ? '' : 's'}${_coinsOf(t, 'give_coins') > 0 ? ' and ${coins(_coinsOf(t, 'give_coins'))}' : ''} from @${t['from']}.',
      ok: 'ACCEPT');
  if (!ok || !context.mounted) return false;
  for (final id in want) {
    book.removeCard(id);
  }
  if (wantCoins > 0) book.stats.transfer(-wantCoins, 'Trade with @${t['from']}');
  try {
    final raw = await _db.rpc('vw_trade_accept', params: {'trade': '${t['id']}'});
    // Older servers return just the cards.
    final r = raw is List ? {'cards': raw} : asMap(raw);
    final got = [for (final x in asList(r['cards'])) '$x'];
    book.addCards(got);
    final gc = (r['coins'] as num?)?.toInt() ?? 0;
    if (gc > 0) book.stats.transfer(gc, 'Trade with @${t['from']}');
    book.stats.earn(0, 'Traded with @${t['from']}', xp: 2000 + 500 * got.length);
    book.stats.bump('trades');
    if (context.mounted) toast(context, 'Trade done. The cards are in your collection.');
    return true;
  } catch (e) {
    book.addCards(want);
    if (wantCoins > 0) book.stats.transfer(wantCoins, 'Trade with @${t['from']} didn\'t go through');
    if (context.mounted) toast(context, _err(e));
    return false;
  }
}

Future<bool> declineTrade(BuildContext context, Map t) async {
  try {
    await _db.rpc('vw_trade_decline', params: {'trade': '${t['id']}'});
    return true;
  } catch (e) {
    if (context.mounted) toast(context, _err(e));
    return false;
  }
}

Future<bool> cancelTrade(BuildContext context, AppScope s, Map t) async {
  try {
    final r = await _db.rpc('vw_trade_cancel', params: {'trade': '${t['id']}'});
    final book = CardBook(s.data);
    if (r is List) {
      book.addCards([for (final x in r) '$x']);
    } else if (r is Map) {
      book.addCards([for (final x in asList(r['cards'])) '$x']);
      final c = (r['coins'] as num?)?.toInt() ?? 0;
      if (c > 0) book.stats.transfer(c, 'Trade offer taken back');
    }
    return true;
  } catch (e) {
    if (context.mounted) toast(context, _err(e));
    return false;
  }
}

/// 17.0: gifts to another collector. 34.0: a page of its own, with WishCoins,
/// cards and the tokens, keys and tickets from the wheel and reel.
Future<void> openGift(BuildContext context, String username, {String pfp = ''}) async {
  if (!marketReady(AppScope.of(context))) {
    toast(context, 'Log in to your VALOWISH account to send gifts.');
    return;
  }
  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _GiftScreen(username: username, pfp: pfp)));
}

class _GiftScreen extends StatefulWidget {
  const _GiftScreen({required this.username, required this.pfp});
  final String username, pfp;
  @override
  State<_GiftScreen> createState() => _GiftScreenState();
}

class _GiftScreenState extends State<_GiftScreen> {
  final ctl = TextEditingController(), note = TextEditingController();
  List<String> cards = [];
  final Map<String, int> tokens = {};
  bool busy = false, sent = false;

  @override
  void dispose() {
    ctl.dispose();
    note.dispose();
    super.dispose();
  }

  Future<void> _send(AppScope s) async {
    final book = CardBook(s.data);
    final n = CoinField.read(ctl);
    final t = {for (final e in tokens.entries) if (e.value > 0) e.key: e.value};
    for (final id in cards.toSet()) {
      if (book.count(id) < cards.where((x) => x == id).length) {
        toast(context, 'You don\'t have enough copies of one of these cards any more.');
        return;
      }
    }
    if (n > book.coins || t.entries.any((e) => book.tokenCount(e.key) < e.value)) {
      toast(context, 'You don\'t have that much any more.');
      return;
    }
    setState(() => busy = true);
    for (final id in cards) {
      book.removeCard(id);
    }
    book.giveTokens(t);
    if (n > 0) book.stats.transfer(-n, 'Gift to @${widget.username}');
    try {
      await _db.rpc(t.isEmpty ? 'vw_gift' : 'vw_gift2', params: {'to_name': widget.username, 'coins': n, 'cards': cards, 'note': note.text.trim(), if (t.isNotEmpty) 'tokens': t});
      book.stats.bump('gifts');
      if (!mounted) return;
      PackSfx.instance.play('purchase-success', 0.8);
      setState(() => sent = true);
    } catch (e) {
      book.addCards(cards);
      book.takeTokens(t);
      if (n > 0) book.stats.transfer(n, 'Gift to @${widget.username} didn\'t go through');
      if (mounted) toast(context, e is PostgrestException && e.code == 'PGRST202' ? 'Gifting tokens isn\'t ready on the server yet. Try again later.' : _err(e));
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        final book = CardBook(s.data);
        final n = CoinField.read(ctl);
        final tk = tokens.values.fold(0, (a, b) => a + b);
        final empty = n == 0 && cards.isEmpty && tk == 0;
        const c = VColors.violet;
        if (sent) return _done(context);
        Widget box(String title, String sub, IconData icon, Color c, Widget child) => Container(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(14),
              decoration: ShapeDecoration(
                gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.withValues(alpha: 0.14), VColors.panel, VColors.panel], stops: const [0, 0.4, 1]),
                shape: cutShape(cut: 14, side: BorderSide(color: c.withValues(alpha: 0.4))),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [DeckTitle(title, icon: icon, color: c, sub: sub), child]),
            );
        final owned = [for (final k in kTokenKinds) if (book.tokenCount(k) > 0) k];
        final left = [
          box('CARDS', cards.isEmpty ? 'Up to 50 cards' : '${cards.length} card${cards.length == 1 ? '' : 's'} · worth ${fmt(cards.fold<int>(0, (a, id) => a + cardPrice(s.data, cardItem(s.catalog, id))))} WishCoins', Icons.style_outlined, VColors.red,
              _PickedCards(
                ids: cards,
                empty: 'ADD CARDS',
                color: VColors.red,
                onPick: () async {
                  final r = await pickCards(context, s, book.cards, title: 'CARDS TO GIFT', max: 50, start: cards, what: PickFor.gift);
                  if (r != null) setState(() => cards = r);
                },
              )),
          box('MESSAGE', 'They see it with the gift', Icons.edit_note, const VColor(0xFF4FB8E8), TextField(controller: note, maxLength: 60, decoration: const InputDecoration(hintText: 'Say something nice (optional)', isDense: true))),
        ];
        final right = [
          box('WISHCOINS', '', Icons.toll, VColors.gold, CoinField(c: ctl, max: book.coins, onChanged: () => setState(() {}), label: 'Amount')),
          box('TOKENS, KEYS AND TICKETS', owned.isEmpty ? 'You have none yet: win them on the Wheel and the Reel' : 'What you won on the Wheel and the Reel', Icons.confirmation_number_outlined, c,
              Column(children: [
                for (final k in owned)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(children: [
                      TokenIcon.of(k, size: 30),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(tokenName(k, 2).toUpperCase(), style: VText.d(15, weight: FontWeight.w800)),
                          Text('You have ${book.tokenCount(k)}', style: VText.b(11, color: VColors.muted)),
                        ]),
                      ),
                      IconButton(tooltip: 'One less', onPressed: (tokens[k] ?? 0) > 0 ? () => setState(() => tokens[k] = tokens[k]! - 1) : null, icon: const Icon(Icons.remove_circle_outline)),
                      SizedBox(width: 30, child: Text('${tokens[k] ?? 0}', textAlign: TextAlign.center, style: VText.d(19, weight: FontWeight.w900, color: (tokens[k] ?? 0) > 0 ? c : VColors.muted))),
                      IconButton(tooltip: 'One more', onPressed: (tokens[k] ?? 0) < math.min(999, book.tokenCount(k)) ? () => setState(() => tokens[k] = (tokens[k] ?? 0) + 1) : null, icon: const Icon(Icons.add_circle_outline)),
                    ]),
                  ),
              ])),
        ];
        return Scaffold(
          appBar: AppBar(title: const Text('SEND A GIFT')),
          bottomNavigationBar: _SendBar(
            label: 'SEND GIFT',
            icon: Icons.card_giftcard,
            color: const Color(0xFF7D4FD6),
            busy: busy,
            note: empty
                ? 'Add WishCoins, cards or tokens.'
                : [if (n > 0) '${fmt(n)} WishCoins', if (cards.isNotEmpty) '${cards.length} card${cards.length == 1 ? '' : 's'}', if (tk > 0) '$tk token${tk == 1 ? '' : 's'}'].join(' · '),
            onTap: empty || n > book.coins ? null : () => _send(s),
          ),
          body: LayoutBuilder(
            builder: (context, bx) => ListView(padding: pagePad(context, top: 8, bottom: 24), children: [
              Container(
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.all(16),
                decoration: ShapeDecoration(
                  gradient: LinearGradient(colors: [c.withValues(alpha: 0.35), VColors.panel]),
                  shape: cutShape(cut: 16, side: BorderSide(color: c.withValues(alpha: 0.7), width: 1.3)),
                ),
                child: Row(children: [
                  collectorPic(s, widget.pfp, size: 62, border: c),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('A gift for', style: VText.b(13, color: VColors.muted)),
                      Text('@${widget.username}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(28, weight: FontWeight.w900)),
                    ]),
                  ),
                  const Icon(Icons.redeem, size: 44, color: c),
                ]),
              ),
              if (bx.maxWidth >= 900)
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: Column(children: left)), const SizedBox(width: 14), Expanded(child: Column(children: right))])
              else ...[...right, ...left],
            ]),
          ),
        );
      });

  Widget _done(BuildContext context) => Scaffold(
        body: Center(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 520),
            curve: Curves.easeOutBack,
            builder: (_, v, child) => Transform.scale(scale: 0.6 + 0.4 * v, child: Opacity(opacity: v.clamp(0.0, 1.0), child: child)),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 120,
                height: 120,
                decoration: ShapeDecoration(
                  gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [VColors.violet, VColors.violet.withValues(alpha: 0.4)]),
                  shape: cutShape(cut: 26),
                  shadows: [BoxShadow(color: VColors.violet.withValues(alpha: 0.5), blurRadius: 40)],
                ),
                child: const Icon(Icons.redeem, size: 62, color: Colors.white),
              ),
              const SizedBox(height: 22),
              Text('GIFT SENT', style: VText.d(36, weight: FontWeight.w900)),
              const SizedBox(height: 6),
              Text('@${widget.username} gets it the next time they open Minigames.', textAlign: TextAlign.center, style: VText.b(14, color: VColors.muted)),
              const SizedBox(height: 22),
              FilledButton(onPressed: () => Navigator.pop(context), child: const Text('DONE')),
            ]),
          ),
        ),
      );
}

/// 17.0: what the market says cards are worth (median of their last sales),
/// cached for the session.
final Map<String, int> _values = {};
final Set<String> _asked = {};
Future<Map<String, int>> marketValues(Iterable<String> ids) async {
  final need = ids.where((x) => !_asked.contains(x)).take(500).toList();
  if (need.isNotEmpty) {
    _asked.addAll(need);
    try {
      final r = asMap(await _db.rpc('vw_market_values', params: {'cards': need}));
      r.forEach((k, v) => _values['$k'] = (v as num).toInt());
    } catch (_) {
      _asked.removeAll(need);
    }
  }
  return {for (final id in ids) if (_values.containsKey(id)) id: _values[id]!};
}

// ---------------------------------------------------------------- widgets

Widget _grid(BuildContext context, List<Widget> children, {double ratio = 0.62, int even = 0, double card = 190}) {
  return GridView.count(
    crossAxisCount: even > 0 ? evenCols(context, card, even) : gridCols(context, card, min: card < 150 ? 3 : 2),
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    crossAxisSpacing: 10,
    mainAxisSpacing: 10,
    childAspectRatio: ratio,
    children: children,
  );
}

Widget _sectionTitle(String title, String sub, {Widget? trailing}) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: VText.d(22, weight: FontWeight.w900)), Text(sub, style: VText.b(12, color: VColors.muted))])),
        if (trailing != null) trailing,
      ]),
    );

/// One market listing as a card, with buy (or take back for your own).
Widget listingCard(BuildContext context, AppScope s, Map l, VoidCallback changed, {bool showSeller = true}) {
  final it = cardItem(s.catalog, '${l['card']}');
  final book = CardBook(s.data);
  final price = (l['price'] as num?)?.toInt() ?? 0;
  final mine = l['mine'] == true;
  return CollectCard(
    item: it,
    big: it.kind.startsWith('tcg:'),
    count: book.count(it.id),
    onTap: () => openCardViewer(context, [it], 0,
        buyOf: mine
            ? null
            : (_) => (
                  price: price,
                  where: 'LISTED BY @${l['seller']}',
                  done: false,
                  doneLabel: 'BOUGHT',
                  label: 'BUY',
                  buy: () async {
                    if (await buyListing(context, s, l)) {
                      changed();
                      if (context.mounted) Navigator.of(context).maybePop();
                    }
                  },
                )),
    tag: book.has(it.id) ? null : Container(margin: const EdgeInsets.only(left: 4), padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1), color: VColors.green, child: Text('NEW', style: VText.b(8, weight: FontWeight.w900, color: VColors.black))),
    footer: Padding(
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (showSeller)
          InkWell(
            onTap: mine ? null : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CollectorProfile(username: '${l['seller']}'))),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(mine ? Icons.sell_outlined : Icons.person_outline, size: 12, color: mine ? VColors.gold : const VColor(0xFF4FB8E8)),
                const SizedBox(width: 3),
                Flexible(child: Text(mine ? 'YOUR LISTING' : 'BY @${l['seller']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(10, weight: FontWeight.w800, color: mine ? VColors.gold : const VColor(0xFF4FB8E8)))),
                if (!mine) const Icon(Icons.chevron_right, size: 12, color: VColor(0xFF4FB8E8)),
              ]),
            ),
          ),
        const SizedBox(height: 3),
        SizedBox(
          width: double.infinity,
          child: mine
              ? OutlinedButton(
                  style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 8)),
                  onPressed: () async {
                    if (await cancelListing(context, s, l)) changed();
                  },
                  child: Column(mainAxisSize: MainAxisSize.min, children: [CoinAmount(price, size: 11), Text('TAKE BACK', style: VText.b(9, weight: FontWeight.w900))]),
                )
              : FilledButton(
                  style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 8), backgroundColor: book.coins >= price ? VColors.red : VColors.line),
                  onPressed: () async {
                    if (await buyListing(context, s, l)) changed();
                  },
                  child: CoinAmount(price, size: 13, color: VColors.white),
                ),
        ),
      ]),
    ),
  );
}

/// 34.0: what cards are being picked for. Each one remembers its own filters.
enum PickFor { sell, give, gift, get }

/// Pick cards from a set of counts (yours or another collector's).
Future<List<String>?> pickCards(BuildContext context, AppScope s, Map<String, int> counts, {required String title, int max = 10, List<String> start = const [], PickFor what = PickFor.give}) {
  _ensureGames(counts.keys);
  // 25.0: on wide screens it opens as a big centred window instead of a
  // narrow sheet, with full-size cards.
  final size = MediaQuery.sizeOf(context);
  final picker = _CardPicker(counts: counts, title: title, max: max, start: start, what: what);
  if (size.width >= 900) {
    return showDialog<List<String>>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.75),
      builder: (c) => Dialog(
        backgroundColor: VColors.bg,
        insetPadding: const EdgeInsets.symmetric(horizontal: 32, vertical: 28),
        shape: cutShape(cut: 18, side: const BorderSide(color: VColors.lineHi)),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(width: math.min(1280.0, size.width - 64), height: size.height - 56, child: picker),
      ),
    );
  }
  return showModalBottomSheet<List<String>>(
    context: context,
    isScrollControlled: true,
    backgroundColor: VColors.bg,
    builder: (c) => FractionallySizedBox(heightFactor: 0.93, child: picker),
  );
}

class _CardPicker extends StatefulWidget {
  const _CardPicker({required this.counts, required this.title, required this.max, required this.start, required this.what});
  final Map<String, int> counts;
  final String title;
  final int max;
  final List<String> start;
  final PickFor what;
  @override
  State<_CardPicker> createState() => _CardPickerState();
}

class _CardPickerState extends State<_CardPicker> {
  final prefs = StorePrefs.instance;
  String _k(String x) => '${widget.what.name}.$x';

  /// Your own cards: "Always keep one" makes sense.
  bool get own => widget.what != PickFor.get;
  Color get color => switch (widget.what) { PickFor.get => VColors.green, PickFor.sell => VColors.amber, PickFor.gift => VColors.violet, _ => VColors.red };

  late final f = DeckFilter(kind: prefs.get<String>(_k('kind')), sort: prefs.get<String>(_k('sort')), show: prefs.get<String>(_k('show')));
  late bool keepOne = own && prefs.get<bool>(_k('keepOne'));

  /// How many of each card are picked, in the order you picked them.
  late final Map<String, int> picked = () {
    final m = <String, int>{};
    for (final id in widget.start) {
      m[id] = (m[id] ?? 0) + 1;
    }
    return m;
  }();
  int get total => picked.values.fold(0, (a, b) => a + b);
  List<String> get _result => [for (final e in picked.entries) for (var i = 0; i < e.value; i++) e.key];

  String _key = '';
  List<Item> _items = const [];

  @override
  void initState() {
    super.initState();
    if (f.kind.isNotEmpty && !widget.counts.keys.any(f.inKind)) f.kind = '';
    if (keepOne) {
      for (final id in [...picked.keys]) {
        final n = math.min(picked[id]!, _limit(id));
        n > 0 ? picked[id] = n : picked.remove(id);
      }
    }
  }

  void _changed() {
    prefs.put(_k('kind'), f.kind);
    prefs.put(_k('sort'), f.sort);
    prefs.put(_k('show'), f.show);
    setState(() {});
  }

  /// How many of a card you can pick.
  int _limit(String id) => math.max(0, (widget.counts[id] ?? 0) - (keepOne ? 1 : 0));

  void _add(Item it) {
    final n = picked[it.id] ?? 0;
    if (n >= _limit(it.id)) {
      if (keepOne && (widget.counts[it.id] ?? 0) <= 1) toast(context, 'You only have one ${it.name}. Turn off Always keep one to pick it.');
      return;
    }
    if (total >= widget.max) {
      toast(context, 'Up to ${widget.max} cards at once.');
      return;
    }
    HapticFeedback.selectionClick();
    setState(() => picked[it.id] = n + 1);
  }

  void _remove(String id) => setState(() {
        final n = (picked[id] ?? 0) - 1;
        n > 0 ? picked[id] = n : picked.remove(id);
      });

  /// Fills up with the cards shown: every spare copy, or one of each.
  void _addAll(List<Item> items, {required bool spares}) {
    var room = widget.max - total, added = 0;
    setState(() {
      for (final it in items) {
        if (room <= 0) break;
        final have = widget.counts[it.id] ?? 0, n = picked[it.id] ?? 0;
        final want = spares ? have - 1 : 1;
        final k = math.min(room, math.min(want, _limit(it.id)) - n);
        if (k <= 0) continue;
        picked[it.id] = n + k;
        room -= k;
        added += k;
      }
    });
    toast(context, added == 0 ? 'Nothing more to add here.' : '$added card${added == 1 ? '' : 's'} added${room <= 0 ? ' · that\'s the most at once' : ''}');
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([s.catalog, TcgBook.instance]),
      builder: (context, _) {
        final mine = CardBook(s.data).cards;
        final key = '${f.key}|${TcgBook.instance.games.length}|${s.catalog.kind('skins').length}';
        if (key != _key) {
          _key = key;
          _items = f.apply(s, widget.counts, mine: mine);
        }
        final items = _items;
        final dupes = widget.counts.values.where((n) => n > 1).length;
        final missing = own ? 0 : widget.counts.keys.where((id) => !mine.containsKey(id)).length;
        final value = picked.entries.fold<int>(0, (a, e) => a + cardPrice(s.data, cardItem(s.catalog, e.key)) * e.value);
        final head = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DeckBar(
            f: f,
            counts: widget.counts,
            color: color,
            onChanged: _changed,
            quick: [
              if (!own) ('missing', 'You don\'t have', Icons.fiber_new_outlined, missing),
              ('dupes', own ? 'Duplicates' : 'They have extra', Icons.copy_all, dupes),
            ],
          ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: Text('${fmt(items.length)} CARD${items.length == 1 ? '' : 'S'}', style: VText.m(10))),
            if (own && dupes > 0) TextButton.icon(onPressed: () => _addAll(items, spares: true), icon: const Icon(Icons.library_add_outlined, size: 17), label: const Text('ADD DUPLICATES')),
            TextButton.icon(onPressed: items.isEmpty ? null : () => _addAll(items, spares: false), icon: const Icon(Icons.done_all, size: 17), label: const Text('ONE OF EACH')),
          ]),
          if (own) _keep(),
          const SizedBox(height: 10),
        ]);
        return Column(children: [
          _header(value),
          Expanded(
            child: LayoutBuilder(builder: (context, box) {
              const gap = 12.0;
              final cols = math.max(2, ((box.maxWidth - 32 + gap) / (box.maxWidth < 560 ? 122 : 176)).floor());
              final w = (box.maxWidth - 32 - gap * (cols - 1)) / cols;
              return CustomScrollView(slivers: [
                SliverPadding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), sliver: SliverToBoxAdapter(child: head)),
                if (items.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.style_outlined, size: 40, color: VColors.muted),
                        const SizedBox(height: 8),
                        Muted(f.show == 'dupes' ? 'No duplicates here.' : 'No cards match.'),
                      ]),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
                    sliver: SliverGrid(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: 14, crossAxisSpacing: gap, mainAxisExtent: w / 0.72 + 42),
                      delegate: SliverChildBuilderDelegate((c, i) => _tile(c, items, i), childCount: items.length),
                    ),
                  ),
              ]);
            }),
          ),
          _tray(s),
        ]);
      },
    );
  }

  Widget _header(int value) => Container(
        padding: const EdgeInsets.fromLTRB(18, 16, 14, 14),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [color.withValues(alpha: 0.3), VColors.panel, VColors.bg], stops: const [0, 0.6, 1]),
          border: const Border(bottom: BorderSide(color: VColors.line)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(25, weight: FontWeight.w900)),
                const SizedBox(height: 4),
                Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, children: [
                  Text('$total of ${widget.max} picked', style: VText.b(12, color: VColors.muted)),
                  if (total > 0) CoinAmount(value, size: 13),
                ]),
              ]),
            ),
            if (total > 0) IconButton(tooltip: 'Clear', onPressed: () => setState(picked.clear), icon: const Icon(Icons.delete_sweep_outlined, color: VColors.muted)),
            const SizedBox(width: 4),
            FilledButton.icon(
              onPressed: total == 0 && widget.start.isEmpty ? null : () => Navigator.pop(context, _result),
              icon: const Icon(Icons.check, size: 18),
              label: Text(total == 0 ? 'DONE' : 'DONE ($total)'),
            ),
          ]),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: total / widget.max),
              duration: const Duration(milliseconds: 220),
              builder: (_, v, __) => LinearProgressIndicator(value: v, minHeight: 5, backgroundColor: VColors.line, color: color),
            ),
          ),
        ]),
      );

  Widget _keep() {
    final c = keepOne ? VColors.green : VColors.amber;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 2, 4, 2),
      decoration: ShapeDecoration(color: c.withValues(alpha: 0.08), shape: cutShape(cut: 8, side: BorderSide(color: c.withValues(alpha: 0.4)))),
      child: Row(children: [
        Icon(keepOne ? Icons.shield_outlined : Icons.warning_amber_rounded, size: 18, color: c),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Always keep one', style: VText.b(13, weight: FontWeight.w800)),
            Text(keepOne ? 'A tap by mistake can\'t take your last copy of a card.' : 'Off: your last copy of a card can be picked.', style: VText.b(11, color: VColors.muted)),
          ]),
        ),
        Switch(
          value: keepOne,
          onChanged: (v) {
            setState(() {
              keepOne = v;
              // Drop picks that now go over what you can give away.
              for (final id in [...picked.keys]) {
                final n = math.min(picked[id]!, _limit(id));
                n > 0 ? picked[id] = n : picked.remove(id);
              }
            });
            prefs.put(_k('keepOne'), v);
          },
        ),
      ]),
    );
  }

  Widget _tile(BuildContext context, List<Item> items, int i) {
    final it = items[i];
    final n = picked[it.id] ?? 0, have = widget.counts[it.id] ?? 0, can = _limit(it.id);
    final kept = can == 0 && n == 0;
    return Column(children: [
      Expanded(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          foregroundDecoration: n == 0 ? null : ShapeDecoration(shape: cutShape(cut: 10, side: BorderSide(color: color, width: 3))),
          decoration: ShapeDecoration(shape: cutShape(cut: 10), shadows: n > 0 ? [BoxShadow(color: color.withValues(alpha: 0.45), blurRadius: 16)] : const []),
          child: Stack(children: [
            Positioned.fill(child: Opacity(opacity: kept ? 0.45 : 1, child: CollectCard(key: ValueKey(it.id), item: it, count: have, onTap: () => _add(it)))),
            // Look at it closely without picking it.
            Positioned(
              right: 5,
              top: have > 1 ? 24 : 5,
              child: Material(
                color: Colors.black.withValues(alpha: 0.6),
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () {
                    final a = math.max(0, i - 100), b = math.min(items.length, i + 101);
                    openCardViewer(context, items.sublist(a, b), i - a, counts: widget.counts);
                  },
                  child: const Padding(padding: EdgeInsets.all(6), child: Icon(Icons.zoom_in, size: 16, color: Colors.white)),
                ),
              ),
            ),
            if (kept && keepOne)
              Positioned(
                left: 6,
                bottom: 40,
                child: IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(4)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.shield, size: 11, color: Color(0xFF3FD18B)), const SizedBox(width: 3), Text('KEPT', style: VText.m(8, color: Colors.white))]),
                  ),
                ),
              ),
          ]),
        ),
      ),
      const SizedBox(height: 6),
      // One less, how many, one more: always the card's own width.
      Container(
        height: 36,
        decoration: ShapeDecoration(color: n > 0 ? color.withValues(alpha: 0.14) : VColors.panel2, shape: cutShape(cut: 7, side: BorderSide(color: n > 0 ? color : VColors.line))),
        clipBehavior: Clip.antiAlias,
        child: Row(children: [
          _step(Icons.remove, 'One less', n > 0 ? () => _remove(it.id) : null),
          Expanded(child: FittedBox(fit: BoxFit.scaleDown, child: Text('$n/$can', style: VText.d(16, weight: FontWeight.w900, color: n > 0 ? color : VColors.muted)))),
          _step(Icons.add, 'One more', n < can ? () => _add(it) : null),
        ]),
      ),
    ]);
  }

  Widget _step(IconData icon, String tip, VoidCallback? onTap) => Expanded(
        child: Semantics(
          button: true,
          label: tip,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(onTap: onTap, child: SizedBox.expand(child: Icon(icon, size: 18, color: onTap == null ? VColors.dim : VColors.text))),
          ),
        ),
      );

  /// The picked cards along the bottom: tap one to put a copy back.
  Widget _tray(AppScope s) => AnimatedSize(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        alignment: Alignment.bottomCenter,
        child: picked.isEmpty
            ? const SizedBox(width: double.infinity)
            : Container(
                decoration: const BoxDecoration(color: VColors.panel, border: Border(top: BorderSide(color: VColors.lineHi))),
                child: SafeArea(
                  top: false,
                  child: SizedBox(
                    height: 92,
                    child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(16, 9, 16, 9), children: [
                      for (final e in picked.entries.toList().reversed)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: SizedBox(
                            width: 54,
                            child: Tooltip(
                              message: 'Put one back',
                              child: Stack(clipBehavior: Clip.none, children: [
                                Positioned.fill(child: _MiniCard(cardItem(s.catalog, e.key), onTap: () => _remove(e.key))),
                                if (e.value > 1) Positioned(right: -3, bottom: -3, child: IgnorePointer(child: _countBadge(e.value, color))),
                              ]),
                            ),
                          ),
                        ),
                    ]),
                  ),
                ),
              ),
      );
}

Widget _countBadge(int n, Color c) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(9)),
      child: Text('×$n', style: VText.b(10, weight: FontWeight.w900, color: VColors.black)),
    );

/// A card with no words on it, for small strips.
class _MiniCard extends StatelessWidget {
  const _MiniCard(this.item, {required this.onTap});
  final Item item;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = cardColor(item);
    final tcg = item.kind.startsWith('tcg:');
    final art = item.small.isNotEmpty && tcg ? item.small : item.icon;
    return Material(
      shape: cutShape(cut: 6, side: BorderSide(color: c, width: 1.3)),
      clipBehavior: Clip.antiAlias,
      color: VColors.panel2,
      child: InkWell(
        onTap: onTap,
        child: Ink(
          decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [c.withValues(alpha: 0.35), VColors.panel2])),
          child: art.isEmpty
              ? Center(child: Padding(padding: const EdgeInsets.all(3), child: Text(item.name, maxLines: 4, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: VText.b(8, weight: FontWeight.w700))))
              : Padding(padding: EdgeInsets.all(tcg || item.kind == 'playercards' ? 0 : 5), child: cardPic(art, fit: item.kind == 'playercards' ? BoxFit.cover : BoxFit.contain, missing: const SizedBox.shrink())),
        ),
      ),
    );
  }
}

/// The cards on one side of a trade or in a gift, stacked by copies.
class _PickedCards extends StatelessWidget {
  const _PickedCards({required this.ids, required this.empty, required this.onPick, required this.color});
  final List<String> ids;
  final String empty;
  final VoidCallback onPick;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (ids.isEmpty) {
      return Material(
        color: color.withValues(alpha: 0.05),
        shape: cutShape(cut: 10, side: BorderSide(color: color.withValues(alpha: 0.4))),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPick,
          child: SizedBox(
            height: 128,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.add_circle_outline, size: 30, color: color),
              const SizedBox(height: 8),
              Text(empty, style: VText.d(16, weight: FontWeight.w800)),
            ]),
          ),
        ),
      );
    }
    final n = <String, int>{};
    for (final id in ids) {
      n[id] = (n[id] ?? 0) + 1;
    }
    final list = [for (final id in n.keys) cardItem(s.catalog, id)];
    return SizedBox(
      height: 168,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemCount: list.length + 1,
        itemBuilder: (context, i) => Padding(
          padding: const EdgeInsets.only(right: 8),
          child: SizedBox(
            width: 120,
            child: i < list.length
                ? CollectCard(item: list[i], count: n[list[i].id]!, onTap: () => openCardViewer(context, list, i))
                : Material(
                    color: color.withValues(alpha: 0.07),
                    shape: cutShape(cut: 10, side: BorderSide(color: color.withValues(alpha: 0.4))),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(onTap: onPick, child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.edit_outlined, color: color), const SizedBox(height: 8), Text('CHANGE', style: VText.d(14, weight: FontWeight.w800))])),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Makes a trade offer to [username]: cards you give, cards of theirs you want.
Future<void> openTradeOffer(BuildContext context, String username, Map<String, int> theirs, {String pfp = ''}) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => _TradeOfferScreen(username: username, theirs: theirs, pfp: pfp)));

class _TradeOfferScreen extends StatefulWidget {
  const _TradeOfferScreen({required this.username, required this.theirs, required this.pfp});
  final String username, pfp;
  final Map<String, int> theirs;
  @override
  State<_TradeOfferScreen> createState() => _TradeOfferScreenState();
}

class _TradeOfferScreenState extends State<_TradeOfferScreen> {
  List<String> give = [], want = [];
  final giveC = TextEditingController(), wantC = TextEditingController();
  bool busy = false;

  @override
  void dispose() {
    giveC.dispose();
    wantC.dispose();
    super.dispose();
  }

  Future<void> _send(AppScope s) async {
    setState(() => busy = true);
    final ok = await sendTrade(context, s, widget.username, give, want, giveCoins: CoinField.read(giveC), wantCoins: CoinField.read(wantC));
    if (!mounted) return;
    setState(() => busy = false);
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        final book = CardBook(s.data);
        int worth(List<String> ids) => ids.fold(0, (a, id) => a + cardPrice(s.data, cardItem(s.catalog, id)));
        final gc = CoinField.read(giveC), wc = CoinField.read(wantC);
        final gw = worth(give) + gc, ww = worth(want) + wc;
        final empty = give.isEmpty && want.isEmpty && gc + wc == 0;
        Widget side({required String title, required String sub, required IconData icon, required Color c, required List<String> ids, required int value, required VoidCallback pick, required Widget coinsField}) => Container(
              padding: const EdgeInsets.all(14),
              decoration: ShapeDecoration(
                gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.withValues(alpha: 0.16), VColors.panel, VColors.panel], stops: const [0, 0.45, 1]),
                shape: cutShape(cut: 16, side: BorderSide(color: c.withValues(alpha: 0.55), width: 1.3)),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                DeckTitle(title, icon: icon, color: c, sub: sub, trailing: value == 0 ? null : CoinAmount(value, size: 17)),
                _PickedCards(ids: ids, empty: 'PICK CARDS', onPick: pick, color: c),
                const SizedBox(height: 14),
                coinsField,
              ]),
            );
        final a = side(
          title: 'YOU GIVE',
          sub: give.isEmpty ? 'Up to 50 of your cards' : '${give.length} card${give.length == 1 ? '' : 's'}',
          icon: Icons.north_east,
          c: VColors.red,
          ids: give,
          value: gw,
          pick: () async {
            final r = await pickCards(context, s, book.cards, title: 'YOU GIVE', start: give, max: 50, what: PickFor.give);
            if (r != null) setState(() => give = r);
          },
          coinsField: CoinField(c: giveC, max: book.coins, onChanged: () => setState(() {})),
        );
        final b = side(
          title: 'YOU GET',
          sub: want.isEmpty ? 'Up to 50 of @${widget.username}\'s cards' : '${want.length} card${want.length == 1 ? '' : 's'} from @${widget.username}',
          icon: Icons.south_west,
          c: VColors.green,
          ids: want,
          value: ww,
          pick: () async {
            final r = await pickCards(context, s, widget.theirs, title: 'YOU GET', start: want, max: 50, what: PickFor.get);
            if (r != null) setState(() => want = r);
          },
          coinsField: CoinField(c: wantC, onChanged: () => setState(() {}), label: 'WishCoins you ask for'),
        );
        return Scaffold(
          appBar: AppBar(title: const Text('OFFER A TRADE')),
          bottomNavigationBar: _SendBar(
            label: 'SEND TRADE OFFER',
            icon: Icons.swap_horiz,
            color: VColors.red,
            busy: busy,
            note: empty ? 'Pick cards or WishCoins for at least one side.' : 'Your side is held until @${widget.username} answers. You can take it back.',
            onTap: empty || gc > book.coins ? null : () => _send(s),
          ),
          body: LayoutBuilder(builder: (context, box) {
            final wide = box.maxWidth >= 900;
            return ListView(padding: pagePad(context, top: 8, bottom: 24), children: [
              _TradeScale(left: gw, right: ww, me: collectorPic(s, collectorPicture(s), size: 56, border: VColors.red), them: collectorPic(s, widget.pfp, size: 56, border: VColors.green), name: widget.username),
              const SizedBox(height: 14),
              if (wide)
                IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(child: a), const SizedBox(width: 14), Expanded(child: b)]))
              else ...[a, const SizedBox(height: 14), b],
            ]);
          }),
        );
      });
}

/// Both sides of a trade against each other: who gets more.
class _TradeScale extends StatelessWidget {
  const _TradeScale({required this.left, required this.right, required this.me, required this.them, required this.name});
  final int left, right;
  final Widget me, them;
  final String name;
  @override
  Widget build(BuildContext context) {
    final sum = left + right;
    final share = sum == 0 ? 0.5 : left / sum;
    final diff = right - left;
    final (text, c) = sum == 0
        ? ('Nothing on the table yet', VColors.muted)
        : diff.abs() <= math.max(left, right) * 0.1
            ? ('A fair trade', VColors.green)
            : diff > 0
                ? ('You get ${fmt(diff)} more', VColors.green)
                : ('You give ${fmt(-diff)} more', VColors.amber);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: ShapeDecoration(
        gradient: LinearGradient(colors: [VColors.red.withValues(alpha: 0.18), VColors.panel, VColors.green.withValues(alpha: 0.18)]),
        shape: cutShape(cut: 16, side: const BorderSide(color: VColors.lineHi)),
      ),
      child: Column(children: [
        Row(children: [
          me,
          const SizedBox(width: 12),
          Expanded(child: Text('YOU', style: VText.d(18, weight: FontWeight.w900))),
          const Icon(Icons.swap_horiz, color: VColors.gold, size: 30),
          Expanded(child: Text('@$name', textAlign: TextAlign.right, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(18, weight: FontWeight.w900))),
          const SizedBox(width: 12),
          them,
        ]),
        const SizedBox(height: 14),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: share),
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutCubic,
            builder: (_, v, __) => SizedBox(
              height: 8,
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(flex: math.max(1, (v * 1000).round()), child: ColoredBox(color: sum == 0 ? VColors.line : VColors.red)),
                const SizedBox(width: 2),
                Expanded(flex: math.max(1, ((1 - v) * 1000).round()), child: ColoredBox(color: sum == 0 ? VColors.line : VColors.green)),
              ]),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(children: [
          CoinAmount(left, size: 14),
          Expanded(child: Text(text, textAlign: TextAlign.center, style: VText.b(13, weight: FontWeight.w800, color: c))),
          CoinAmount(right, size: 14),
        ]),
      ]),
    );
  }
}

/// The big button that stays at the bottom of the trade and gift pages.
class _SendBar extends StatelessWidget {
  const _SendBar({required this.label, required this.icon, required this.color, required this.busy, required this.note, required this.onTap});
  final String label, note;
  final IconData icon;
  final Color color;
  final bool busy;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Container(
        decoration: const BoxDecoration(color: VColors.panel, border: Border(top: BorderSide(color: VColors.lineHi))),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + MediaQuery.viewInsetsOf(context).bottom),
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: color, padding: const EdgeInsets.symmetric(vertical: 16)),
                    onPressed: busy ? null : onTap,
                    icon: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Icon(icon),
                    label: Text(label, style: VText.d(18, weight: FontWeight.w900, color: onTap == null || busy ? VColors.muted : Colors.white)),
                  ),
                  const SizedBox(height: 7),
                  Text(note, textAlign: TextAlign.center, style: VText.b(11, color: VColors.muted)),
                ]),
              ),
            ),
          ),
        ),
      );
}

/// Your waiting trades: offers to you and offers you sent. 35.0: big cards,
/// what each side is worth, and the whole trade on a page of its own.
class TradesPanel extends StatefulWidget {
  const TradesPanel({super.key, this.header = true});
  final bool header;
  @override
  State<TradesPanel> createState() => _TradesPanelState();
}

class _TradesPanelState extends State<TradesPanel> {
  String show = '';

  @override
  void initState() {
    super.initState();
    Notices.instance.refresh(force: true);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([s.catalog, TcgBook.instance, Notices.instance]),
      builder: (context, _) {
        final t = Notices.instance.trades;
        ensureTradeCards(t);
        final mine = [for (final x in t) if (x['incoming'] == true) x], sent = [for (final x in t) if (x['incoming'] != true) x];
        final l = show == 'in' ? mine : show == 'out' ? sent : [...mine, ...sent];
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (widget.header)
            DeckTitle('TRADES', icon: Icons.swap_horiz, color: VColors.green, sub: 'Offer any cards to a collector from their profile', trailing: DeckPill(icon: Icons.refresh, label: 'Refresh', compact: true, onTap: () => Notices.instance.refresh(force: true))),
          Wrap(spacing: 8, runSpacing: 8, children: [
            DeckPill(icon: Icons.all_inbox_outlined, label: 'All ${t.length}', on: show.isEmpty, color: VColors.gold, onTap: () => setState(() => show = '')),
            DeckPill(icon: Icons.south_west, label: 'For you ${mine.length}', on: show == 'in', color: VColors.green, onTap: () => setState(() => show = 'in')),
            DeckPill(icon: Icons.north_east, label: 'Sent ${sent.length}', on: show == 'out', color: VColors.red, onTap: () => setState(() => show = 'out')),
          ]),
          const SizedBox(height: 12),
          if (!Notices.instance.loaded && t.isEmpty)
            const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
          else if (l.isEmpty)
            Container(
              padding: const EdgeInsets.all(26),
              decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 14, side: const BorderSide(color: VColors.line))),
              child: Column(children: [
                const Icon(Icons.handshake_outlined, size: 40, color: VColors.muted),
                const SizedBox(height: 10),
                Text(show == 'in' ? 'No offers for you' : show == 'out' ? 'No offers sent' : 'No trades waiting', style: VText.d(20, weight: FontWeight.w900)),
                const SizedBox(height: 4),
                const Muted('Open a collector\'s profile and tap OFFER A TRADE.'),
                const SizedBox(height: 12),
                FilledButton.icon(onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CollectorsScreen())), icon: const Icon(Icons.people_alt_outlined, size: 18), label: const Text('FIND A COLLECTOR')),
              ]),
            )
          else
            for (final x in l) Padding(padding: const EdgeInsets.only(bottom: 14), child: TradeCard(x)),
        ]);
      },
    );
  }
}

void ensureTradeCards(List<Map> trades) => _ensureGames([for (final t in trades) ...asList(t['give']).map((x) => '$x'), for (final t in trades) ...asList(t['want']).map((x) => '$x')]);

int _worthOf(AppScope s, List<String> ids) => ids.fold(0, (a, id) => a + cardPrice(s.data, cardItem(s.catalog, id)));

/// Accept, decline, or take back; used by the card and by its page.
class _TradeActions extends StatefulWidget {
  const _TradeActions(this.t, {this.onDone});
  final Map t;
  final VoidCallback? onDone;
  @override
  State<_TradeActions> createState() => _TradeActionsState();
}

class _TradeActionsState extends State<_TradeActions> {
  bool busy = false;

  Future<void> _do(Future<bool> Function(AppScope s) f) async {
    setState(() => busy = true);
    final ok = await f(AppScope.of(context));
    if (ok) await Notices.instance.refresh(force: true);
    if (!mounted) return;
    setState(() => busy = false);
    if (ok) widget.onDone?.call();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t, incoming = t['incoming'] == true;
    ButtonStyle st(Color c, Color on) => FilledButton.styleFrom(backgroundColor: c, foregroundColor: on, padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12));
    if (busy) return const Padding(padding: EdgeInsets.all(12), child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4))));
    if (!incoming) {
      return SizedBox(width: double.infinity, child: OutlinedButton.icon(style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)), onPressed: () => _do((s) => cancelTrade(context, s, t)), icon: const Icon(Icons.undo, size: 18), label: const Text('TAKE BACK OFFER')));
    }
    return Row(children: [
      Expanded(flex: 3, child: FilledButton.icon(style: st(VColors.green, Colors.black), onPressed: () => _do((s) => acceptTrade(context, s, t)), icon: const Icon(Icons.check, size: 19), label: const Text('ACCEPT'))),
      const SizedBox(width: 8),
      Expanded(flex: 2, child: OutlinedButton.icon(style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)), onPressed: () => _do((s) => declineTrade(context, t)), icon: const Icon(Icons.close, size: 18), label: const Text('DECLINE'))),
    ]);
  }
}

/// One trade, from your point of view: what you get is always first.
class TradeCard extends StatelessWidget {
  const TradeCard(this.t, {super.key, this.full = false});
  final Map t;

  /// On its own page: every card, large.
  final bool full;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final book = CardBook(s.data);
    final incoming = t['incoming'] == true;
    final other = '${incoming ? t['from'] : t['to']}';
    final theirs = [for (final c in asList(t[incoming ? 'give' : 'want'])) '$c'], yours = [for (final c in asList(t[incoming ? 'want' : 'give'])) '$c'];
    final theirCoins = _coinsOf(t, incoming ? 'give_coins' : 'want_coins'), yourCoins = _coinsOf(t, incoming ? 'want_coins' : 'give_coins');
    final get = _worthOf(s, theirs) + theirCoins, give = _worthOf(s, yours) + yourCoins;
    final missing = incoming && [for (final id in yours.toSet()) if (book.count(id) < yours.where((x) => x == id).length) id].isNotEmpty;
    final at = DateTime.tryParse('${t['at'] ?? ''}');

    Widget side(String title, IconData icon, Color c, List<String> ids, int coinsN, int worth, {required bool getting}) => Container(
          padding: const EdgeInsets.all(12),
          decoration: ShapeDecoration(
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.withValues(alpha: 0.17), VColors.panel2, VColors.panel2], stops: const [0, 0.5, 1]),
            shape: cutShape(cut: 12, side: BorderSide(color: c.withValues(alpha: 0.5))),
          ),
          child: LayoutBuilder(builder: (context, box) {
            final n = <String, int>{};
            for (final id in ids) {
              n[id] = (n[id] ?? 0) + 1;
            }
            final list = [for (final id in n.keys) cardItem(s.catalog, id)];
            // Large on purpose: two in a row on phones, more only with the room for it.
            final cols = (box.maxWidth / (full ? 190 : 170)).floor().clamp(2, full ? 8 : 4);
            final w = (box.maxWidth - (cols - 1) * 8) / cols;
            final fit = full ? list.length : cols == 2 ? 4 : cols;
            final shown = list.length > fit ? fit - 1 : list.length;
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Icon(icon, size: 20, color: c),
                const SizedBox(width: 8),
                Expanded(child: Text(title, style: VText.d(19, weight: FontWeight.w900))),
                Text('worth ', style: VText.b(11, color: VColors.muted)),
                CoinAmount(worth, size: 14),
              ]),
              const SizedBox(height: 10),
              if (coinsN > 0)
                Container(
                  margin: EdgeInsets.only(bottom: list.isEmpty ? 0 : 10),
                  padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
                  decoration: ShapeDecoration(color: VColors.gold.withValues(alpha: 0.13), shape: cutShape(cut: 9, side: BorderSide(color: VColors.gold.withValues(alpha: 0.6)))),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [CoinAmount(coinsN, size: 26), const SizedBox(width: 8), Text('WishCoins', style: VText.b(13, weight: FontWeight.w700))]),
                ),
              if (list.isEmpty && coinsN == 0) const Padding(padding: EdgeInsets.symmetric(vertical: 26), child: Center(child: Muted('Nothing'))),
              if (list.isNotEmpty)
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (var i = 0; i < shown; i++)
                    SizedBox(
                      width: w,
                      height: w / 0.72,
                      child: Stack(fit: StackFit.expand, children: [
                        CollectCard(item: list[i], big: true, count: n[list[i].id]!, onTap: () => openCardViewer(context, list, i)),
                        if (getting && !book.has(list[i].id)) const Positioned(left: 8, bottom: 40, child: IgnorePointer(child: Badge2('NEW FOR YOU', VColors.green))),
                        if (!getting && incoming && book.count(list[i].id) < n[list[i].id]!) const Positioned(left: 8, bottom: 40, child: IgnorePointer(child: Badge2('YOU DON\'T HAVE IT', VColors.red))),
                        if (!getting && incoming && book.count(list[i].id) == n[list[i].id]!) const Positioned(left: 8, bottom: 40, child: IgnorePointer(child: Badge2('YOUR LAST ONE', VColors.amber))),
                      ]),
                    ),
                  if (shown < list.length)
                    SizedBox(
                      width: w,
                      height: w / 0.72,
                      child: Material(
                        color: c.withValues(alpha: 0.09),
                        shape: cutShape(cut: 10, side: BorderSide(color: c.withValues(alpha: 0.5))),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => openTrade(context, t),
                          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Text('+${list.length - shown}', style: VText.d(34, weight: FontWeight.w900, color: c)), const SizedBox(height: 4), Text('SEE THEM ALL', style: VText.d(13, weight: FontWeight.w800))]),
                        ),
                      ),
                    ),
                ]),
            ]);
          }),
        );

    final a = side('YOU GET', Icons.south_west, VColors.green, theirs, theirCoins, get, getting: true);
    final b = side('YOU GIVE', Icons.north_east, VColors.red, yours, yourCoins, give, getting: false);
    return Container(
      decoration: ShapeDecoration(
        color: VColors.panel,
        shape: cutShape(cut: 16, side: BorderSide(color: incoming ? VColors.green.withValues(alpha: 0.7) : VColors.lineHi, width: incoming ? 1.5 : 1)),
        shadows: [if (incoming && !liteEffects) BoxShadow(color: VColors.green.withValues(alpha: 0.12), blurRadius: 24)],
      ),
      clipBehavior: Clip.antiAlias,
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          onTap: () => openPerson(context, other),
          child: Row(children: [
            PersonPic(other, size: 52, border: incoming ? VColors.green : VColors.lineHi),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(incoming ? '@$other offers you a trade' : 'Your offer to @$other', maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.d(20, weight: FontWeight.w900)),
                Text([if (at != null) agoText(at), incoming ? 'waiting for your answer' : 'waiting for their answer, your side is held'].join(' · '), style: VText.b(12, color: VColors.muted)),
              ]),
            ),
            if (!full) IconButton(tooltip: 'Open the whole trade', onPressed: () => openTrade(context, t), icon: const Icon(Icons.open_in_full, size: 20, color: VColors.muted)),
          ]),
        ),
        const SizedBox(height: 12),
        _TradeScale(left: give, right: get, me: collectorPic(s, collectorPicture(s), size: 40, border: VColors.red), them: PersonPic(other, size: 40, border: VColors.green), name: other),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, box) => box.maxWidth >= 760
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), const SizedBox(width: 12), Expanded(child: b)])
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [a, const SizedBox(height: 10), b]),
        ),
        if (missing) const Padding(padding: EdgeInsets.only(top: 10), child: Muted('You don\'t have every card they want anymore, so this can\'t be accepted.', size: 12)),
        if (!full) ...[const SizedBox(height: 12), _TradeActions(t)],
      ]),
    );
  }
}

/// The whole trade on its own page, every card large.
Future<void> openTrade(BuildContext context, Map t) => Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => Builder(builder: (context) {
        final s = AppScope.of(context);
        return Scaffold(
          appBar: AppBar(title: const Text('TRADE')),
          bottomNavigationBar: Container(
            decoration: const BoxDecoration(color: VColors.panel, border: Border(top: BorderSide(color: VColors.lineHi))),
            child: SafeArea(top: false, child: Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 12), child: Center(heightFactor: 1, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: _TradeActions(t, onDone: () => Navigator.of(context).pop()))))),
          ),
          body: ListenableBuilder(listenable: Listenable.merge([s.catalog, TcgBook.instance]), builder: (context, _) => ListView(padding: pagePad(context, top: 8, bottom: 24), children: [TradeCard(t, full: true)])),
        );
      }),
    ));

/// Store › Player Market: search what players sell, sell your own cards.
class MarketTab extends StatefulWidget {
  const MarketTab({super.key});
  @override
  State<MarketTab> createState() => _MarketTabState();
}

class _MarketTabState extends State<MarketTab> {
  final ctl = TextEditingController();
  String kind = '', sort = 'new', view = 'discover', mineSort = 'new';
  int cap = 100;
  Set<String> kinds = {};
  RangeValues price = const RangeValues(0, 1000000);
  int page = 0;
  List<Map<String, dynamic>>? results, mine;
  Timer? _debounce;
  bool failed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final s = AppScope.of(context);
      takeDeliveries(context, s);
      CardEconomy.instance.load();
      _search();
      _loadMine(s);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    ctl.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    try {
      final r = await marketSearch3(ctl.text, kinds, sort: sort, min: price.start.round(), max: price.end.round(), page: page);
      if (mounted) {
        setState(() {
          results = r;
          failed = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          results = const [];
          failed = true;
        });
      }
    }
  }

  Future<void> _loadMine(AppScope s) async {
    if (!marketReady(s)) return;
    try {
      final r = await marketOf(s.cloud.username);
      final c = await marketCap();
      if (mounted) {
        setState(() {
          mine = r;
          cap = c;
        });
      }
    } catch (_) {}
  }

  void _changed() {
    final s = AppScope.of(context);
    _search();
    _loadMine(s);
  }

  /// 18.0.2: how big market cards are (Small, Medium, Large), remembered.
  double get _card => switch (StorePrefs.instance.get<String>('market.size')) { 's' => 135.0, 'l' => 260.0, _ => 190.0 };

  Widget _sizeMenu() => PopupMenuButton<String>(
        tooltip: 'Card size',
        icon: const Icon(Icons.photo_size_select_large),
        initialValue: StorePrefs.instance.get<String>('market.size'),
        onSelected: (v) => setState(() => StorePrefs.instance.put('market.size', v)),
        itemBuilder: (_) => const [
          PopupMenuItem(value: 's', child: Text('Small cards')),
          PopupMenuItem(value: 'm', child: Text('Medium cards')),
          PopupMenuItem(value: 'l', child: Text('Large cards')),
        ],
      );

  /// 30.0: quick filter: only cards you don't have yet.
  bool notOwned = false;

  int get _filterCount => kinds.length + (price.start > 0 || price.end < 1000000 ? 1 : 0);

  Future<void> _filters(CardBook book) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: VColors.bg,
      builder: (c) => StatefulBuilder(builder: (c, set) {
        void both(VoidCallback f) {
          setState(f);
          set(() {});
        }

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text('FILTERS', style: VText.d(22, weight: FontWeight.w900))),
                TextButton(onPressed: () => both(() {
                      kinds = {};
                      price = const RangeValues(0, 1000000);
                    }), child: const Text('RESET')),
              ]),
              const SizedBox(height: 6),
              Text('KIND', style: VText.m(10)),
              const SizedBox(height: 4),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final k in [('val', 'All VALORANT'), for (final x in kCardKinds) (x.$1, x.$2), if (book.activeGames.isNotEmpty) ('tcg', 'All card games'), for (final g in book.activeGames) ('tcg:$g', tcgGame(g)!.name)])
                  FilterChip(label: Text(k.$2), selected: kinds.contains(k.$1), onSelected: (v) => both(() => v ? kinds.add(k.$1) : kinds.remove(k.$1))),
              ]),
              const SizedBox(height: 12),
              Text('PRICE · ${fmt(price.start.round())} TO ${price.end >= 1000000 ? 'ANY' : fmt(price.end.round())}', style: VText.m(10)),
              RangeSlider(
                values: RangeValues(math.sqrt(price.start), math.sqrt(price.end)),
                min: 0,
                max: 1000,
                onChanged: (v) => both(() => price = RangeValues((v.start * v.start).roundToDouble(), (v.end * v.end).roundToDouble())),
              ),
              const SizedBox(height: 6),
              FilledButton(onPressed: () => Navigator.pop(c), child: const Text('SHOW RESULTS')),
            ]),
          ),
        );
      }),
    );
    page = 0;
    _search();
  }

  List<Widget> _marketView(BuildContext context, AppScope s, CardBook book, List<Map<String, dynamic>>? r) => [
        Row(children: [
          Expanded(
            child: TextField(
              controller: ctl,
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search cards or sellers', isDense: true),
              onChanged: (_) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 450), () {
                  page = 0;
                  _search();
                });
              },
            ),
          ),
          const SizedBox(width: 6),
          Badge(
            backgroundColor: VColors.white,
            textColor: VColors.red,
            isLabelVisible: _filterCount > 0,
            label: Text('$_filterCount'),
            child: IconButton.filled(style: IconButton.styleFrom(backgroundColor: VColors.red, foregroundColor: Colors.white), tooltip: 'Filters', onPressed: () => _filters(book), icon: const Icon(Icons.tune)),
          ),
          const SizedBox(width: 2),
          PopupMenuButton<String>(
            tooltip: 'Sort',
            icon: const Icon(Icons.sort),
            initialValue: sort,
            onSelected: (v) {
              setState(() => sort = v);
              page = 0;
              _search();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'new', child: Text('Newest')),
              PopupMenuItem(value: 'old', child: Text('Oldest')),
              PopupMenuItem(value: 'cheap', child: Text('Cheapest')),
              PopupMenuItem(value: 'expensive', child: Text('Most expensive')),
              PopupMenuItem(value: 'name', child: Text('Name')),
            ],
          ),
          _sizeMenu(),
        ]),
        // 30.0: quick filters.
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            FilterChip(
              avatar: Icon(Icons.new_releases_outlined, size: 16, color: notOwned ? VColors.black : VColors.green),
              label: const Text('NOT OWNED'),
              selected: notOwned,
              showCheckmark: false,
              selectedColor: VColors.green,
              labelStyle: VText.b(12, weight: FontWeight.w900, color: notOwned ? VColors.black : VColors.text),
              side: BorderSide(color: notOwned ? VColors.green : VColors.line),
              onSelected: (v) => setState(() => notOwned = v),
            ),
            const SizedBox(width: 6),
            for (final q in const [('cheap', 'CHEAPEST', Icons.south), ('expensive', 'PRICIEST', Icons.north), ('new', 'NEWEST', Icons.schedule)])
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  avatar: Icon(q.$3, size: 15, color: sort == q.$1 ? VColors.black : VColors.muted),
                  label: Text(q.$2),
                  selected: sort == q.$1,
                  showCheckmark: false,
                  selectedColor: VColors.gold,
                  labelStyle: VText.b(12, weight: FontWeight.w900, color: sort == q.$1 ? VColors.black : VColors.text),
                  onSelected: (_) {
                    setState(() => sort = q.$1);
                    page = 0;
                    _search();
                  },
                ),
              ),
          ]),
        ),
        if (_filterCount > 0 || sort != 'new') ...[
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            if (sort != 'new') InputChip(label: Text('Sort: ${const {'old': 'Oldest', 'cheap': 'Cheapest', 'expensive': 'Most expensive', 'name': 'Name'}[sort]}'), onDeleted: () {
              setState(() => sort = 'new');
              _search();
            }),
            for (final k in kinds) InputChip(label: Text(k == 'val' ? 'All VALORANT' : k == 'tcg' ? 'All card games' : k.startsWith('tcg:') ? (tcgGame(k.substring(4))?.name ?? k) : (kCardKinds.where((x) => x.$1 == k).firstOrNull?.$2 ?? k)), onDeleted: () {
              setState(() => kinds.remove(k));
              _search();
            }),
            if (price.start > 0 || price.end < 1000000) InputChip(label: Text('${fmt(price.start.round())}–${price.end >= 1000000 ? 'any' : fmt(price.end.round())}'), onDeleted: () {
              setState(() => price = const RangeValues(0, 1000000));
              _search();
            }),
          ]),
        ],
        const SizedBox(height: 8),
        _sectionTitle(ctl.text.trim().isEmpty && _filterCount == 0 ? 'OTHER PLAYERS\' CARDS' : 'RESULTS', failed ? 'The market didn\'t answer. Pull down to try again.' : 'Page ${page + 1} · tap a seller to see their collector profile',
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(onPressed: page == 0 ? null : () {
                page--;
                _search();
              }, icon: const Icon(Icons.chevron_left)),
              IconButton(onPressed: (r?.length ?? 0) < 60 ? null : () {
                page++;
                _search();
              }, icon: const Icon(Icons.chevron_right)),
            ])),
        if (r == null)
          const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator()))
        else if (r.isEmpty)
          Muted(ctl.text.trim().isEmpty && _filterCount == 0 ? 'Nobody else is selling right now.' : 'No one is selling that right now.')
        else if (notOwned && r.every((l) => book.has('${l['card']}')))
          Muted('You already have every card on this page. Try the next page or another filter.')
        else
          _grid(context, [for (final l in r) if (!notOwned || !book.has('${l['card']}')) listingCard(context, s, l, _changed)], card: _card),
      ];

  List<Widget> _mineView(BuildContext context, AppScope s) {
    final l = [...?mine];
    int pr(Map x) => (x['price'] as num?)?.toInt() ?? 0;
    switch (mineSort) {
      case 'cheap':
        l.sort((a, b) => pr(a).compareTo(pr(b)));
      case 'expensive':
        l.sort((a, b) => pr(b).compareTo(pr(a)));
      case 'name':
        l.sort((a, b) => '${a['name']}'.compareTo('${b['name']}'));
      default:
        l.sort((a, b) => '${b['at']}'.compareTo('${a['at']}'));
    }
    final total = l.fold<int>(0, (a, x) => a + pr(x));
    return [
      Row(children: [
        Expanded(child: _sectionTitle('YOUR LISTINGS', '${l.length} of ${fmt(cap)} · worth ${fmt(total)} · take one back any time before it sells')),
        PopupMenuButton<String>(
          tooltip: 'Sort',
          icon: const Icon(Icons.sort),
          initialValue: mineSort,
          onSelected: (v) => setState(() => mineSort = v),
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'new', child: Text('Newest')),
            PopupMenuItem(value: 'cheap', child: Text('Cheapest')),
            PopupMenuItem(value: 'expensive', child: Text('Most expensive')),
            PopupMenuItem(value: 'name', child: Text('Name')),
          ],
        ),
        _sizeMenu(),
      ]),
      Wrap(spacing: 8, runSpacing: 8, children: [
        FilledButton.icon(icon: const Icon(Icons.sell_outlined, size: 18), label: const Text('SELL CARDS'), onPressed: () => openMultiSell(context, _changed)),
        // 27.1: 10 more listing slots for 10,000.
        OutlinedButton.icon(
          icon: const Icon(Icons.add_box_outlined, size: 18),
          label: Row(mainAxisSize: MainAxisSize.min, children: [const Text('+$kSlotPack SLOTS  '), CoinAmount(kSlotPrice, size: 12)]),
          onPressed: () async {
            final n = await buyListingSlots(context, s, cap);
            if (n != null && mounted) setState(() => cap = n);
          },
        ),
      ]),
      const SizedBox(height: 10),
      if (mine == null)
        const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator()))
      else if (l.isEmpty)
        const Muted('You\'re not selling anything. Tap Sell cards to put cards on the market at your own prices.')
      else
        _grid(context, [for (final x in l) listingCard(context, s, x, _changed, showSeller: false)], card: _card),
    ];
  }

  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        final book = CardBook(s.data);
        final ready = marketReady(s);
        final r = results;
        return ListenableBuilder(
          listenable: TcgBook.instance,
          builder: (context, _) => RefreshIndicator(
            onRefresh: () async {
              await takeDeliveries(context, s, force: true);
              _changed();
            },
            child: ListView(padding: pagePad(context), children: [
              PremiumHero(
                icon: Icons.storefront,
                title: 'PLAYER MARKET',
                subtitle: 'Players sell any card at their own price. When yours sells, the WishCoins come to you.',
                color: const VColor(0xFF4FB8E8),
                stats: [
                  ('YOUR WISHCOINS', fmt(book.coins)),
                  if (mine != null) ('YOUR LISTINGS', '${mine!.length} / ${fmt(cap)}'),
                  if (r != null && view == 'market') ('ON THIS PAGE', '${r.length}'),
                ],
              ),
              const SizedBox(height: 12),
              if (!ready)
                const Panel(child: Muted('Log in to your VALOWISH account (Settings › Account) to buy and sell on the player market and trade cards.'))
              else ...[
                // 18.0.1: Market (other players), Your listings and Trades.
                CutTabs(
                  tabs: [('discover', 'DISCOVER'), ('market', 'BROWSE'), ('live', 'LIVE SALES'), ('top', 'TOP TRADERS'), ('economy', 'ECONOMY'), ('mine', 'YOUR LISTINGS${mine == null ? '' : ' · ${mine!.length}'}'), ('history', 'HISTORY'), ('trades', 'TRADES')],
                  icons: const {'discover': Icons.explore_outlined, 'market': Icons.storefront, 'live': Icons.sensors, 'top': Icons.emoji_events_outlined, 'economy': Icons.query_stats, 'mine': Icons.sell_outlined, 'history': Icons.receipt_long_outlined, 'trades': Icons.swap_horiz},
                  value: view,
                  onChanged: (v) => setState(() => view = v),
                ),
                const SizedBox(height: 10),
                if (view == 'discover')
                  MarketDiscover(
                    changed: _changed,
                    onBrowse: (q, k, so) => setState(() {
                      ctl.text = q;
                      kinds = {...k};
                      sort = so;
                      page = 0;
                      view = 'market';
                      _search();
                    }),
                  )
                else if (view == 'top')
                  const MarketTop()
                else if (view == 'live')
                  const MarketLive()
                else if (view == 'history')
                  const MarketHistory()
                else if (view == 'economy')
                  const MarketEconomy()
                else if (view == 'trades')
                  const TradesPanel()
                else if (view == 'mine')
                  ..._mineView(context, s)
                else
                  ..._marketView(context, s, book, r),
              ],
            ]),
          ),
        );
      });
}

// ---------------------------------------------------------------- limited drop

/// Store › Limited drop: the same 6 cards for everyone today, a small stock each.
class LimitedDrop extends StatefulWidget {
  const LimitedDrop({super.key, this.tcg = false});
  /// 16.0: the card-game drop (6 cards from the card games, same rules).
  final bool tcg;
  @override
  State<LimitedDrop> createState() => _LimitedDropState();
}

class _LimitedDropState extends State<LimitedDrop> {
  Map<String, dynamic>? sold;
  late final String day = CardBook.dayKey();

  @override
  void initState() {
    super.initState();
    if (widget.tcg) {
      for (final p in tcgDropPlan()) {
        TcgBook.instance.ensure(p.game);
      }
    }
    _load();
  }

  String get _key => widget.tcg ? 'tcgDropBought' : 'dropBought';

  Future<void> _load() async {
    try {
      final r = await _db.rpc('vw_drop_state', params: {'d': day});
      if (mounted) setState(() => sold = r is Map ? Map<String, dynamic>.from(r) : {});
    } catch (_) {
      if (mounted) setState(() => sold = {});
    }
  }

  static int price(AppScope s, Item it) => cardPrice(s.data, it) * 2;

  Future<void> _buy(AppScope s, CardBook book, Item it, int stock) async {
    if (!marketReady(s)) {
      toast(context, 'Log in to your VALOWISH account to buy from the limited drop.');
      return;
    }
    final p = price(s, it);
    if (!book.canBuyStore(p)) {
      toast(context, 'You need ${coins(p - book.coins)} more.');
      return;
    }
    final ok = await confirmPurchase(context, items: [it], price: p, balance: book.coins, where: 'Limited drop', token: book.storeToken(p), note: 'One per player while stock lasts.');
    if (!ok || !mounted) return;
    try {
      await _db.rpc('vw_drop_buy', params: {'d': day, 'card': it.id, 'stock': stock});
      book.buyOther(it.id, p, 'Bought ${it.name} from the limited drop', pirate: true);
      book.markBought(_key, it.id, day);
      if (mounted) await showPurchased(context, [it]);
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final book = CardBook(s.data);
    return ListenableBuilder(listenable: TcgBook.instance, builder: (context, _) => _body(context, s, book));
  }

  Widget _body(BuildContext context, AppScope s, CardBook book) {
    final items = widget.tcg ? tcgDropItems() : dropItems(s.catalog);
    final st = sold;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _sectionTitle(widget.tcg ? 'CARD GAME DROP' : 'LIMITED DROP', widget.tcg ? '6 cards from the card games, the same for every player. Hurry.' : 'The same for every player, a few of each. Hurry.',
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(tooltip: 'Refresh stock', onPressed: _load, icon: const Icon(Icons.refresh)),
            ShopClock(seconds: CardBook.secondsToNextDay, color: VColors.amber),
          ])),
      if (items.isEmpty || st == null)
        const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()))
      else
        _grid(context, even: items.length, [
          for (final x in items)
            () {
              final it = cardItem(s.catalog, x.id);
              final info = asMap(st[x.id]);
              final left = x.stock - ((info['n'] as num?)?.toInt() ?? 0);
              final got = info['me'] == true || book.boughtFor(_key, x.id, day);
              final p = price(s, it);
              final idx = items.indexOf(x);
              // 17.0: tap to reveal, like the rest of the store.
              return RevealCard(enabled: mgRevealOn(), scope: '${_key}:$day', cardKey: '$idx', item: it, minHeight: 0, child: CollectCard(
                item: it,
                count: book.count(it.id),
                onTap: () => openCardViewer(context, [for (final y in items) cardItem(s.catalog, y.id)], idx, buyOf: (c) {
                  final y = items.where((z) => z.id == c.id).firstOrNull;
                  if (y == null) return null;
                  final inf = asMap(st[y.id]);
                  final lf = y.stock - ((inf['n'] as num?)?.toInt() ?? 0);
                  final g = inf['me'] == true || book.boughtFor(_key, y.id, day);
                  return (price: price(s, c), where: 'LIMITED DROP PRICE', done: g || lf <= 0, doneLabel: g ? 'YOU GOT ONE' : 'SOLD OUT', label: 'BUY', buy: () => _buy(s, book, c, y.stock));
                }),
                tag: Container(
                  margin: const EdgeInsets.only(left: 4),
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  color: left <= 0 ? VColors.line : left <= 2 ? VColors.red : VColors.amber,
                  child: Text(left <= 0 ? 'SOLD OUT' : '$left OF ${x.stock} LEFT', style: VText.b(8, weight: FontWeight.w900, color: left <= 0 ? VColors.text : VColors.black)),
                ),
                footer: Padding(
                  padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
                  child: SizedBox(
                    width: double.infinity,
                    child: got
                        ? const Center(child: Badge2('YOU GOT ONE', VColors.green, small: true))
                        : left <= 0
                            ? const Center(child: Badge2('SOLD OUT', VColors.line, small: true))
                            : FilledButton(
                                style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 8), backgroundColor: book.coins >= p ? VColors.amber : VColors.line),
                                onPressed: () => _buy(s, book, it, x.stock),
                                child: CoinAmount(p, size: 13, color: VColors.black),
                              ),
                  ),
                ),
              ));
            }(),
        ]),
    ]);
  }
}

// ---------------------------------------------------------------- vault and bundles

String _date(DateTime t) => '${t.day}/${t.month}/${t.year}';

/// Store › Vault & Bundles: every 2 months, on sale for the first month.
class VaultTab extends StatelessWidget {
  const VaultTab({super.key});

  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        final book = CardBook(s.data);
        final p = vaultPeriod();
        final vault = vaultItems(s.catalog);
        final vb = book.valorantBundles(s.catalog);
        final cb = book.cardBundles(s.catalog);
        int secs() => vaultPeriod().closes.difference(DateTime.now().toUtc()).inSeconds;
        int opensIn() => vaultPeriod().opens.difference(DateTime.now().toUtc()).inSeconds;
        return ListenableBuilder(
          listenable: TcgBook.instance,
          builder: (context, _) => ListView(padding: pagePad(context), children: [
            PremiumHero(
              icon: Icons.diamond,
              title: p.open ? 'THE VAULT IS OPEN' : 'THE VAULT IS CLOSED',
              subtitle: p.open
                  ? 'Every 2 months: 10 rare cards and new bundles, on sale until ${_date(p.closes)}. Very expensive, one of each.'
                  : 'It opens again on ${_date(p.opens)} with 10 new rare cards and new bundles. Have a look at what was in it.',
              color: VColors.gold,
              trailing: ShopClock(seconds: p.open ? secs : opensIn, color: VColors.gold),
              stats: [('YOUR WISHCOINS', fmt(book.coins)), ('RARE CARDS', '${vault.length}'), ('BUNDLES', '${vb.length + cb.length}')],
            ),
            const SizedBox(height: 16),
            _sectionTitle('THE VAULT', '10 rare cards · ${kVaultMultiplier}× their store price'),
            _vaultGrid(context, s, book, vault, 'vaultBought', p),
            if (book.tcgOn) ...[
              const SizedBox(height: 22),
              _sectionTitle('CARD GAME VAULT', '10 of the rarest cards from your card games · ${kVaultMultiplier}× their price'),
              _vaultGrid(context, s, book, book.tcgVaultItems(), 'tcgVaultBought', p),
            ],
            const SizedBox(height: 22),
            _sectionTitle('VALORANT BUNDLES', 'Whole bundles at once, picked for you · ${kBundleMultiplier}× what is inside'),
            if (vb.isEmpty) const Muted('Loading bundles…') else _bundles(context, [for (final b in vb) _bundle(context, s, book, b, p.open)]),
            const SizedBox(height: 22),
            _sectionTitle('CARD BUNDLES', book.readyGames.isEmpty ? '8 VALORANT cards each · turn on other card games in Settings to mix them in' : '8 cards each from VALORANT and your card games'),
            _bundles(context, [for (final b in cb) _bundle(context, s, book, b, p.open)]),
            if (book.tcgOn) ...[
              const SizedBox(height: 22),
              _sectionTitle('CARD GAME BUNDLES', 'One bundle of 8 cards for each of your card games'),
              _bundles(context, [for (final b in book.gameBundles()) _bundle(context, s, book, b, p.open)]),
            ],
          ]),
        );
      });

  Widget _vaultGrid(BuildContext context, AppScope s, CardBook book, List<String> vault, String key, ({String id, bool open, DateTime opens, DateTime closes}) p) {
    if (vault.isEmpty) return const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()));
    return _grid(context, even: vault.length, [
      for (final id in vault)
        () {
          final it = cardItem(s.catalog, id);
          final price = vaultPrice(s.data, it);
          final got = book.boughtFor(key, id, p.id);
          return RevealCard(enabled: mgRevealOn(), scope: '$key:${p.id}', cardKey: '${vault.indexOf(id)}', item: it, minHeight: 0, child: CollectCard(
            item: it,
            count: book.count(id),
            onTap: () => openCardViewer(context, [for (final x in vault) cardItem(s.catalog, x)], vault.indexOf(id),
                buyOf: (c) => (
                      price: vaultPrice(s.data, c),
                      where: p.open ? 'VAULT PRICE' : 'THE VAULT IS CLOSED',
                      done: book.boughtFor(key, c.id, p.id) || !p.open,
                      doneLabel: p.open ? 'BOUGHT' : 'CLOSED',
                      label: 'BUY',
                      buy: () => _buyVault(context, s, c, key, p.id),
                    )),
            footer: Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
              child: SizedBox(
                width: double.infinity,
                child: got
                    ? const Center(child: Badge2('BOUGHT', VColors.green, small: true))
                    : FilledButton(
                        style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 8), backgroundColor: p.open && book.coins >= price ? VColors.gold : VColors.line),
                        onPressed: !p.open
                            ? null
                            : () => _buyVault(context, s, it, key, p.id),
                        child: CoinAmount(price, size: 12, color: p.open ? VColors.black : VColors.muted),
                      ),
              ),
            ),
          ));
        }(),
    ]);
  }

  Future<void> _buyVault(BuildContext context, AppScope s, Item it, String key, String period) async {
    final book = CardBook(s.data);
    final price = vaultPrice(s.data, it);
    if (!book.canBuyStore(price)) {
      toast(context, 'You need ${coins(price - book.coins)} more.');
      return;
    }
    final ok = await confirmPurchase(context, items: [it], price: price, balance: book.coins, where: 'The Vault', token: book.storeToken(price));
    if (!ok || !context.mounted) return;
    if (book.buyOther(it.id, price, 'Bought ${it.name} from the Vault', pirate: true)) {
      book.markBought(key, it.id, period);
      await showPurchased(context, [it]);
    }
  }

  Future<void> _buyBundle(BuildContext context, AppScope s, CardBundle b) async {
    final book = CardBook(s.data);
    final items = [for (final id in b.items) cardItem(s.catalog, id)];
    final price = book.bundlePrice(s.catalog, b);
    if (!book.canBuyStore(price)) {
      toast(context, 'You need ${coins(price - book.coins)} more.');
      return;
    }
    final ok = await confirmPurchase(context, items: items, price: price, balance: book.coins, where: '${b.name} bundle', token: book.storeToken(price));
    if (!ok || !context.mounted) return;
    if (book.buyBundle(s.catalog, b)) await showPurchased(context, items);
  }

  /// 19.0.2: bundles side by side on big screens (2 or 3 a row), one per row on phones.
  Widget _bundles(BuildContext context, List<Widget> list) => LayoutBuilder(builder: (context, box) {
        final cols = box.maxWidth >= 1500 ? 3 : box.maxWidth >= 900 ? 2 : 1;
        if (cols == 1) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: list);
        final w = (box.maxWidth - 12 * (cols - 1)) / cols;
        return Wrap(spacing: 12, children: [for (final x in list) SizedBox(width: w, child: x)]);
      });

  Widget _bundle(BuildContext context, AppScope s, CardBook book, CardBundle b, bool open) {
    final items = [for (final id in b.items) cardItem(s.catalog, id)];
    final price = book.bundlePrice(s.catalog, b);
    final got = book.boughtFor('bundlesBought', b.id, vaultPeriod().id);
    final have = items.where((x) => book.has(x.id)).length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Panel(
        accent: VColors.violet,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (b.cover != null && b.cover!.isNotEmpty)
            ClipRRect(borderRadius: BorderRadius.circular(4), child: ConstrainedBox(constraints: const BoxConstraints(maxHeight: 200), child: AspectRatio(aspectRatio: 3.2, child: cardPic(b.cover!, fit: BoxFit.cover)))),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(b.name.toUpperCase(), style: VText.d(20, weight: FontWeight.w900)),
              Text('${items.length} cards · you have $have', style: VText.b(12, color: VColors.muted)),
            ])),
            got
                ? const Badge2('BOUGHT', VColors.green, small: true)
                : FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: open && book.coins >= price ? VColors.violet : VColors.line),
                    onPressed: !open
                        ? null
                        : () => _buyBundle(context, s, b),
                    child: CoinAmount(price, size: 13, color: VColors.white),
                  ),
          ]),
          const SizedBox(height: 10),
          // The cards fill the bundle's width: 4 a row on phones, all 8 on wider bundles.
          LayoutBuilder(builder: (context, box) {
            final per = box.maxWidth >= 640 ? items.length.clamp(1, 8) : 4;
            return GridView.count(
              crossAxisCount: per,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 6,
              mainAxisSpacing: 6,
              childAspectRatio: 0.7,
              children: [
                for (final (i, it) in items.indexed)
                  CollectCard(
                    item: it,
                    count: book.count(it.id),
                    onTap: () => openCardViewer(context, items, i,
                        buyOf: (_) => (
                              price: price,
                              where: open ? 'THE WHOLE ${b.name.toUpperCase()} BUNDLE (${items.length} CARDS)' : 'BUNDLES ARE CLOSED',
                              done: book.boughtFor('bundlesBought', b.id, vaultPeriod().id) || !open,
                              doneLabel: open ? 'BUNDLE BOUGHT' : 'CLOSED',
                              label: 'BUY THE BUNDLE',
                              buy: () => _buyBundle(context, s, b),
                            )),
                  ),
              ],
            );
          }),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- links

String collectorLink(String username) => '${kWebsiteUrl}collector/$username';

Future<void> shareCollector(BuildContext context, String username) async {
  await Clipboard.setData(ClipboardData(text: collectorLink(username)));
  if (context.mounted) toast(context, 'Link copied: ${collectorLink(username)}');
}

/// Opens a collector link the web app was started with (…/app/?collector=…).
void openCollectorFromStartLink(BuildContext context) {
  final u = Uri.base.queryParameters['collector'];
  if (u != null && RegExp(r'^[A-Za-z0-9_.]{3,20}$').hasMatch(u)) {
    // Minigames off: the link offers to turn them on first.
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => Live(builder: (context, s) => minigamesOn() ? CollectorProfile(username: u.toLowerCase()) : const MinigamesOff()),
    ));
  }
}

/// A short "x days" text for how long a duplicate has been held.
String heldText(String since) {
  final t = DateTime.tryParse(since);
  if (t == null) return '';
  final d = DateTime.now().toUtc().difference(t).inDays;
  return d < 1 ? 'today' : '$d day${d == 1 ? '' : 's'}';
}

