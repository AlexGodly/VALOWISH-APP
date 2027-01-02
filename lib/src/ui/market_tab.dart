// VALOWISH 39.0: the player market. One search bar for Discover and Browse, with
// cards and sellers as you type, one filter panel and one list of sorters.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/card_book.dart';
import '../data/card_economy.dart';
import '../data/json_util.dart';
import '../data/people.dart' show nameOf;
import '../data/store_prefs.dart';
import '../data/tcg_book.dart';
import '../engine/engine.dart' show fmt;
import 'card_deck.dart' show DeckPill, DeckTitle, deckKindIcon, deckKindName;
import 'card_market.dart';
import 'card_shop.dart';
import 'market_cards.dart';
import 'market_more.dart';
import 'market_sales.dart';
import 'profile_parts.dart' show ProfileEmpty;
import 'theme.dart';
import 'widgets.dart';

SupabaseClient get _db => Supabase.instance.client;

const kMarketSorts = [
  ('new', 'Newest', Icons.schedule),
  ('old', 'Oldest', Icons.history),
  ('cheap', 'Cheapest', Icons.south),
  ('expensive', 'Most expensive', Icons.north),
  ('deal', 'Best deal', Icons.local_offer_outlined),
  ('rarity', 'Rarest', Icons.auto_awesome),
  ('name', 'Name', Icons.sort_by_alpha),
];
const _editions = ['Ultra', 'Exclusive', 'Premium', 'Deluxe', 'Select'];

/// What you look for on the market.
class MarketFilter {
  MarketFilter({this.q = '', this.sort = 'new', Set<String>? kinds}) : kinds = {...?kinds};
  String q, sort, seller = '';
  Set<String> kinds, rarities = {};
  int min = 0, max = kMarketMax;

  /// Cards you don't have, cards you can pay for, below the usual price.
  bool missing = false, afford = false, below = false;

  bool get priced => min > 0 || max < kMarketMax;
  int get active => kinds.length + rarities.length + (priced ? 1 : 0) + (seller.isEmpty ? 0 : 1) + (missing ? 1 : 0) + (afford ? 1 : 0) + (below ? 1 : 0);
  void clear() {
    kinds = {};
    rarities = {};
    min = 0;
    max = kMarketMax;
    seller = '';
    missing = afford = below = false;
  }

  /// The question for the server. Rarity isn't something it knows.
  Map<String, dynamic> ask({required int coins, required int lim, required int off}) => {
        'q': q.trim(),
        'kinds': kinds.toList(),
        'sort': sort == 'rarity' ? 'new' : sort,
        'opts': {
          if (min > 0) 'min': min,
          if (max < kMarketMax || afford) 'max': afford && coins < max ? coins : max,
          if (seller.isNotEmpty) 'seller': seller,
          if (missing) 'missing': true,
          if (below) 'below': true,
        },
        'lim': lim,
        'off': off,
      };
}

class MarketTab extends StatefulWidget {
  const MarketTab({super.key, this.search});

  /// Opens on Browse, looking for this.
  final String? search;
  @override
  State<MarketTab> createState() => _MarketTabState();
}

class _MarketTabState extends State<MarketTab> {
  /// The anime shows looked for in the filters.
  String _show = '';
  late final f = MarketFilter(q: widget.search ?? '');
  late final ctl = TextEditingController(text: f.q);
  final focus = FocusNode();
  late String view = widget.search == null ? 'discover' : 'market';
  String mineSort = 'new';
  int _ask = 0, _mineShown = 60;
  List<Map<String, dynamic>>? found, mine;
  bool failed = false, more = false, loading = false;
  Timer? _debounce;

  // Suggestions while you type.
  List<Map> cards = const [], sellers = const [];
  String _suggested = '';

  @override
  void initState() {
    super.initState();
    focus.addListener(() => setState(() {}));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final s = AppScope.of(context);
      takeDeliveries(context, s);
      CardEconomy.instance.load();
      ensureCardData(s);
      if (view == 'market') _search();
      _loadMine(s);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    ctl.dispose();
    focus.dispose();
    super.dispose();
  }

  bool _fits(AppScope s, Map l) => f.rarities.isEmpty || f.rarities.contains(cardRarity(cardItem(s.catalog, '${l['card']}')));

  List<Map<String, dynamic>> _shown(AppScope s) {
    final l = [for (final x in found ?? const <Map<String, dynamic>>[]) if (_fits(s, x)) x];
    if (f.sort != 'rarity') return l;
    final worth = {for (final x in l) '${x['card']}': baseCardPrice(s.data, cardItem(s.catalog, '${x['card']}'))};
    return l..sort((a, b) => worth['${b['card']}']!.compareTo(worth['${a['card']}']!));
  }

  /// Asks the server for the first cards, or for more of them. A rarity isn't
  /// known there, so with one picked it keeps reading until a page is full.
  Future<void> _search({bool next = false}) async {
    if (!mounted) return;
    final s = AppScope.of(context);
    if (!marketReady(s)) return;
    final mineAsk = ++_ask;
    final wide = f.rarities.isNotEmpty || f.sort == 'rarity', lim = wide ? 200 : 60;
    setState(() {
      loading = true;
      failed = false;
      if (!next) found = null;
    });
    var l = next ? [...?found] : <Map<String, dynamic>>[];
    final had = next ? _shown(s).length : 0;
    try {
      for (var i = 0; i < 5; i++) {
        final r = [for (final x in asList(await _db.rpc('vw_market_search4', params: f.ask(coins: CardBook(s.data).coins, lim: lim, off: l.length)))) if (x is Map) Map<String, dynamic>.from(x)];
        if (!mounted || mineAsk != _ask) return;
        l = [...l, ...r];
        await TcgBook.instance.ensureCards([for (final x in r) '${x['card']}']);
        if (!mounted || mineAsk != _ask) return;
        setState(() {
          found = l;
          more = r.length == lim;
        });
        if (!more || !wide || _shown(s).length - had >= 24) break;
      }
    } catch (_) {
      if (mounted && mineAsk == _ask) {
        setState(() {
          found ??= const [];
          failed = true;
        });
      }
    }
    if (mounted && mineAsk == _ask) setState(() => loading = false);
  }

  Future<void> _suggest() async {
    final q = ctl.text.trim();
    if (q.length < 2) {
      setState(() => cards = sellers = const []);
      return;
    }
    try {
      final r = asMap(await _db.rpc('vw_market_suggest', params: {'q': q}));
      if (!mounted || ctl.text.trim() != q) return;
      TcgBook.instance.ensureCards([for (final x in asList(r['cards'])) '${asMap(x)['card']}']);
      setState(() {
        _suggested = q;
        cards = [for (final x in asList(r['cards'])) if (x is Map) x];
        sellers = [for (final x in asList(r['sellers'])) if (x is Map) x];
      });
    } catch (_) {}
  }

  /// Shows Browse with what is asked for now.
  void _browse() {
    focus.unfocus();
    setState(() => view = 'market');
    _search();
  }

  Future<void> _loadMine(AppScope s) async {
    if (!marketReady(s)) return;
    try {
      final r = await marketOf(s.cloud.username);
      if (mounted) {
        setState(() => mine = r);
      }
    } catch (_) {}
  }

  void _changed() {
    if (view == 'market') _search();
    _loadMine(AppScope.of(context));
  }

  // ---------------------------------------------------------------- search bar

  List<Widget> _bar(AppScope s) {
    final narrow = MediaQuery.sizeOf(context).width < 620;
    final sort = kMarketSorts.firstWhere((x) => x.$1 == f.sort);
    final typing = focus.hasFocus && ctl.text.trim().length >= 2;
    return [
      Row(children: [
        Expanded(
          child: TextField(
            controller: ctl,
            focusNode: focus,
            textInputAction: TextInputAction.search,
            style: VText.b(16, weight: FontWeight.w600),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: narrow ? 'Search the market' : 'Search every card for sale, or a seller',
              suffixIcon: ctl.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear',
                      icon: const Icon(Icons.close, size: 19),
                      onPressed: () {
                        ctl.clear();
                        f.q = '';
                        setState(() => cards = sellers = const []);
                        if (view == 'market') _search();
                      },
                    ),
            ),
            onChanged: (v) {
              f.q = v;
              setState(() {});
              _debounce?.cancel();
              _debounce = Timer(const Duration(milliseconds: 320), () {
                _suggest();
                if (view == 'market') _search();
              });
            },
            onSubmitted: (_) => _browse(),
          ),
        ),
        const SizedBox(width: 8),
        PopupMenuButton<String>(
          tooltip: 'Sort: ${sort.$2}',
          initialValue: f.sort,
          onSelected: (v) {
            f.sort = v;
            _browse();
          },
          itemBuilder: (_) => [
            for (final x in kMarketSorts)
              PopupMenuItem(
                value: x.$1,
                child: Row(children: [Icon(x.$3, size: 19, color: x.$1 == f.sort ? kMarketBlue : VColors.muted), const SizedBox(width: 12), Text(x.$2, style: VText.b(15, weight: x.$1 == f.sort ? FontWeight.w800 : FontWeight.w600))]),
              ),
          ],
          child: IgnorePointer(child: DeckPill(icon: sort.$3, label: sort.$2, compact: narrow, onTap: () {})),
        ),
        const SizedBox(width: 8),
        DeckPill(icon: Icons.tune, label: f.active == 0 ? 'Filters' : 'Filters (${f.active})', compact: narrow && f.active == 0, on: f.active > 0, color: kMarketBlue, onTap: () => _filters(s)),
      ]),
      if (typing) _suggestions(s),
    ];
  }

  Widget _suggestions(AppScope s) {
    final fresh = _suggested == ctl.text.trim();
    Widget row(Widget lead, String title, String sub, Widget? end, VoidCallback f) => InkWell(
          onTap: () {
            focus.unfocus();
            f();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Row(children: [
              SizedBox(width: 42, child: Center(child: lead)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(15, weight: FontWeight.w800)),
                  Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, color: VColors.muted)),
                ]),
              ),
              if (end != null) end,
            ]),
          ),
        );
    return Container(
      margin: const EdgeInsets.only(top: 7),
      decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 11, side: BorderSide(color: kMarketBlue.withValues(alpha: 0.5)))),
      clipBehavior: Clip.antiAlias,
      // Taps here keep the field's focus until they are done.
      child: TextFieldTapRegion(
        child: Material(
          type: MaterialType.transparency,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SizedBox(height: 5),
            for (final c in fresh ? cards : const <Map>[])
              Builder(builder: (context) {
                final it = cardItem(s.catalog, '${c['card']}'), n = (c['n'] as num).toInt();
                final game = it.kind.startsWith('tcg:') ? tcgGame(tcgGameOf(it.id))?.name ?? 'Card game' : cardRarity(it);
                return row(CardThumb(it, width: 38), '${c['name']}'.isEmpty ? it.name : '${c['name']}', '$game, $n for sale', Row(mainAxisSize: MainAxisSize.min, children: [Text('from  ', style: VText.b(12.5, color: VColors.muted)), CoinAmount((c['price'] as num).toInt(), size: 15)]),
                    () => openCardViewer(context, [it], 0));
              }),
            for (final x in fresh ? sellers : const <Map>[])
              row(PersonPic('${x['u']}', size: 36, tap: false), nameOf(x['u']), 'Sells ${x['n']} card${x['n'] == 1 ? '' : 's'}', const Icon(Icons.chevron_right, color: VColors.muted), () {
                ctl.clear();
                f
                  ..q = ''
                  ..seller = '${x['u']}';
                _browse();
              }),
            InkWell(
              onTap: _browse,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
                child: Row(children: [
                  const SizedBox(width: 42, child: Icon(Icons.search, size: 20, color: kMarketBlue)),
                  const SizedBox(width: 12),
                  Expanded(child: Text(fresh && cards.isEmpty && sellers.isEmpty ? 'Nobody sells "${ctl.text.trim()}" right now' : 'See everything for "${ctl.text.trim()}"', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(14.5, weight: FontWeight.w700, color: kMarketBlue))),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- filters

  Future<void> _filters(AppScope s) async {
    focus.unfocus();
    final lo = TextEditingController(text: f.min == 0 ? '' : '${f.min}'), hi = TextEditingController(text: f.max >= kMarketMax ? '' : '${f.max}'), who = TextEditingController(text: f.seller);
    final all = MediaQuery.sizeOf(context).height;
    final yes = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: VColors.bg,
      constraints: BoxConstraints(maxWidth: 780, maxHeight: all * 0.9),
      builder: (c) => StatefulBuilder(builder: (c, set) {
        void up(VoidCallback x) {
          setState(x);
          set(() {});
        }

        Widget block(String t, IconData i, List<Widget> kids, {String note = ''}) => Container(
              margin: const EdgeInsets.only(bottom: 11),
              padding: const EdgeInsets.all(15),
              decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 12, side: const BorderSide(color: VColors.line))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [Icon(i, size: 19, color: kMarketBlue), const SizedBox(width: 10), Expanded(child: Text(t, style: VText.d(18, weight: FontWeight.w900)))]),
                if (note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(note, style: VText.b(13, color: VColors.muted))),
                const SizedBox(height: 12),
                ...kids,
              ]),
            );
        Widget pick(String t, bool on, VoidCallback f, {IconData? icon, Color color = kMarketBlue}) => Material(
              color: on ? color.withValues(alpha: 0.26) : VColors.panel2,
              shape: cutShape(cut: 7, side: BorderSide(color: on ? color : VColors.lineHi, width: on ? 1.5 : 1)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: f,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (icon != null) ...[Icon(icon, size: 16, color: on ? color : VColors.muted), const SizedBox(width: 7)],
                    Flexible(child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w700, color: on ? VColors.text : VColors.muted))),
                  ]),
                ),
              ),
            );
        void kind(String k) => up(() {
              f.kinds.contains(k) ? f.kinds.remove(k) : f.kinds.add(k);
              f.rarities = {};
              if (k.startsWith('tcg:')) TcgBook.instance.ensure(k.substring(4)).then((_) => c.mounted ? set(() {}) : null);
            });
        final games = f.kinds.where((k) => k.startsWith('tcg:'));
        final rare = <String>{
          if (f.kinds.isEmpty || f.kinds.contains('skins') || f.kinds.contains('val')) ..._editions,
          for (final k in games)
            for (final r in (([...?TcgBook.instance.games[k.substring(4)]?.rarities]..sort((a, b) => b.$2.compareTo(a.$2))))) if (r.$1.isNotEmpty) r.$1,
          ...f.rarities,
        };
        Widget price(TextEditingController t, String hint, void Function(int? n) put) => Expanded(
              child: TextField(
                controller: t,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(isDense: true, hintText: hint, prefixIcon: const Icon(Icons.toll, size: 19)),
                onChanged: (v) => up(() => put(int.tryParse(v.replaceAll(RegExp('[^0-9]'), '')))),
              ),
            );
        void band(int a, int b) => up(() {
              f.min = a;
              f.max = b;
              lo.text = a == 0 ? '' : '$a';
              hi.text = b >= kMarketMax ? '' : '$b';
            });
        return SizedBox(
          height: all * 0.9,
          child: Column(children: [
            Container(
              padding: const EdgeInsets.fromLTRB(18, 16, 12, 14),
              decoration: BoxDecoration(gradient: LinearGradient(colors: [kMarketBlue.withValues(alpha: 0.28), VColors.bg]), border: const Border(bottom: BorderSide(color: VColors.line))),
              child: Row(children: [
                Expanded(child: Text('Filters', style: VText.d(27, weight: FontWeight.w900))),
                if (f.active > 0)
                  TextButton(
                    onPressed: () => up(() {
                      f.clear();
                      lo.clear();
                      hi.clear();
                      who.clear();
                    }),
                    child: const Text('Clear'),
                  ),
                const SizedBox(width: 6),
                FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Show cards')),
              ]),
            ),
            Expanded(
              child: ListView(padding: EdgeInsets.fromLTRB(16, 14, 16, 24 + MediaQuery.viewInsetsOf(c).bottom), children: [
                block('Only show', Icons.checklist, [
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    pick('Cards I don\'t have', f.missing, () => up(() => f.missing = !f.missing), icon: Icons.new_releases_outlined, color: VColors.green),
                    pick('Cards I can pay for', f.afford, () => up(() => f.afford = !f.afford), icon: Icons.account_balance_wallet_outlined, color: VColors.gold),
                    pick('Below their usual price', f.below, () => up(() => f.below = !f.below), icon: Icons.local_offer_outlined, color: VColors.red),
                  ]),
                ]),
                block('Price', Icons.toll, [
                  Row(children: [price(lo, 'From', (n) => f.min = n ?? 0), const SizedBox(width: 10), price(hi, 'Up to', (n) => f.max = n == null || n <= 0 ? kMarketMax : n)]),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final (t, a, b) in const [('Under 10,000', 0, 10000), ('10,000 to 50,000', 10000, 50000), ('50,000 to 250,000', 50000, 250000), ('250,000 and up', 250000, kMarketMax)])
                      pick(t, f.min == a && f.max == b, () => f.min == a && f.max == b ? band(0, kMarketMax) : band(a, b)),
                  ]),
                ]),
                block('Kind', Icons.category_outlined, [
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final k in ['val', for (final x in kCardKinds) x.$1, 'tcg']) pick(k == 'tcg' ? 'All card games' : deckKindName(k), f.kinds.contains(k), () => kind(k), icon: deckKindIcon(k)),
                  ]),
                ]),
                block('Card game', Icons.style_outlined, [
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final g in kTcgGames) pick(g.name, f.kinds.contains('tcg:${g.id}'), () => kind('tcg:${g.id}'), color: cardGameColor('tcg:${g.id}')),
                  ]),
                ]),
                if (TcgBook.instance.shows.isNotEmpty)
                  block('Anime', Icons.animation, [
                    TextField(decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search, size: 19), hintText: 'Search anime shows'), onChanged: (v) => up(() => _show = v.trim().toLowerCase())),
                    const SizedBox(height: 10),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final g in [
                        for (final g in TcgBook.instance.shows) if (f.kinds.contains('tcg:${g.id}')) g,
                        ...TcgBook.instance.shows.where((g) => !f.kinds.contains('tcg:${g.id}') && g.name.toLowerCase().contains(_show)).take(18),
                      ])
                        pick(g.name, f.kinds.contains('tcg:${g.id}'), () => kind('tcg:${g.id}'), color: cardGameColor('tcg:${g.id}')),
                    ]),
                  ]),
                if (rare.isNotEmpty)
                  block('Rarity', Icons.auto_awesome, [
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final r in rare) pick(r, f.rarities.contains(r), () => up(() => f.rarities.contains(r) ? f.rarities.remove(r) : f.rarities.add(r)), color: VColors.gold),
                    ]),
                  ], note: games.isEmpty ? 'Pick a card game above for its own rarities.' : ''),
                block('Seller', Icons.person_outline, [
                  TextField(controller: who, decoration: const InputDecoration(isDense: true, hintText: 'Username', prefixIcon: Icon(Icons.alternate_email, size: 19)), onChanged: (v) => up(() => f.seller = v.trim().toLowerCase().replaceAll('@', ''))),
                ]),
              ]),
            ),
          ]),
        );
      }),
    );
    if (!mounted) return;
    if (yes == true || view == 'market') _browse();
  }

  /// What is filtered now, each one to take off.
  Widget _chips() {
    void off(VoidCallback x) {
      setState(x);
      _search();
    }

    return Wrap(spacing: 7, runSpacing: 7, children: [
      for (final (t, x) in [
        if (f.seller.isNotEmpty) ('Sold by ${nameOf(f.seller)}', () => f.seller = ''),
        if (f.missing) ('Not in my collection', () => f.missing = false),
        if (f.afford) ('I can pay for it', () => f.afford = false),
        if (f.below) ('Below usual price', () => f.below = false),
        if (f.priced)
          (
            f.max >= kMarketMax ? 'From ${fmt(f.min)}' : '${fmt(f.min)} to ${fmt(f.max)}',
            () {
              f.min = 0;
              f.max = kMarketMax;
            }
          ),
        for (final k in f.kinds) (k == 'tcg' ? 'All card games' : deckKindName(k), () => f.kinds.remove(k)),
        for (final r in f.rarities) (r, () => f.rarities.remove(r)),
      ])
        InputChip(label: Text(t), onDeleted: () => off(x), visualDensity: VisualDensity.compact, side: BorderSide(color: kMarketBlue.withValues(alpha: 0.5)), backgroundColor: kMarketBlue.withValues(alpha: 0.12)),
    ]);
  }

  // ---------------------------------------------------------------- pages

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

  List<Widget> _marketView(AppScope s) {
    final l = _shown(s), none = f.q.trim().isEmpty && f.active == 0;
    return [
      if (f.active > 0) Padding(padding: const EdgeInsets.only(bottom: 12), child: _chips()),
      DeckTitle(none ? 'FOR SALE' : 'RESULTS', icon: Icons.storefront, color: kMarketBlue, sub: found == null ? 'Looking…' : none ? 'What other players sell right now' : l.isEmpty ? 'Nothing fits' : '${l.length}${more ? ' or more' : ''} card${l.length == 1 && !more ? '' : 's'}', trailing: _sizeMenu()),
      if (found == null)
        const Padding(padding: EdgeInsets.all(34), child: Center(child: CircularProgressIndicator()))
      else if (failed && l.isEmpty)
        Column(children: [const ProfileEmpty(Icons.cloud_off_outlined, 'The market didn\'t answer', 'Check your connection and try again.'), OutlinedButton(onPressed: _search, child: const Text('Try again'))])
      else if (l.isEmpty)
        Column(children: [
          ProfileEmpty(Icons.search_off, none ? 'Nobody else sells right now' : 'Nobody sells that right now', none ? 'Put some of your own cards up under Your listings.' : 'Try another word, or take off a filter.'),
          if (f.active > 0)
            OutlinedButton(
              onPressed: () {
                setState(f.clear);
                _search();
              },
              child: const Text('Clear the filters'),
            ),
        ])
      else
        CardColumns([for (final x in l) KeyedSubtree(key: ValueKey('${x['id']}'), child: listingCard(context, s, x, _changed))], card: marketCardSize(), extra: kListingExtra),
      if (l.isNotEmpty && more)
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Center(child: loading ? const CircularProgressIndicator() : OutlinedButton.icon(onPressed: () => _search(next: true), icon: const Icon(Icons.expand_more), label: const Text('Show more'))),
        ),
    ];
  }

  List<Widget> _mineView(AppScope s) {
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
      DeckTitle('YOUR LISTINGS',
          icon: Icons.sell_outlined,
          color: VColors.gold,
          sub: '${fmt(l.length)} card${l.length == 1 ? '' : 's'}, worth ${fmt(total)}. Sell as many as you want, and take one back any time before it sells.',
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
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
          ])),
      Wrap(spacing: 8, runSpacing: 8, children: [
        FilledButton.icon(icon: const Icon(Icons.sell_outlined, size: 18), label: const Text('Sell cards'), onPressed: () => openMultiSell(context, _changed)),
      ]),
      const SizedBox(height: 14),
      if (mine == null)
        const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator()))
      else if (l.isEmpty)
        const ProfileEmpty(Icons.sell_outlined, 'You\'re not selling anything', 'Tap Sell cards to put cards on the market at your own prices.')
      else ...[
        CardColumns([for (final x in l.take(_mineShown)) KeyedSubtree(key: ValueKey('${x['id']}'), child: listingCard(context, s, x, _changed, showSeller: false))], card: marketCardSize(), extra: kListingExtra),
        if (l.length > _mineShown)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Center(child: OutlinedButton.icon(onPressed: () => setState(() => _mineShown += 60), icon: const Icon(Icons.expand_more), label: Text('Show more (${fmt(l.length - _mineShown)} left)'))),
          ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        final book = CardBook(s.data), ready = marketReady(s);
        return ListenableBuilder(
          listenable: TcgBook.instance,
          builder: (context, _) => RefreshIndicator(
            onRefresh: () async {
              await takeDeliveries(context, s, force: true);
              _changed();
            },
            child: ListView(padding: pagePad(context), children: [
              if (widget.search == null)
                PremiumHero(
                  icon: Icons.storefront,
                  title: 'Player market',
                  subtitle: 'Players sell any card at their own price. When yours sells, the WishCoins come to you.',
                  color: kMarketBlue,
                  stats: [
                    ('YOUR WISHCOINS', fmt(book.coins)),
                    if (mine != null) ('YOUR LISTINGS', fmt(mine!.length)),
                  ],
                ),
              const SizedBox(height: 12),
              if (!ready)
                const Panel(child: Muted('Log in to your VALOWISH account (Settings › Account) to buy and sell on the player market and trade cards.'))
              else ...[
                // 18.0.1: Market (other players), Your listings and Trades.
                CutTabs(
                  tabs: [('discover', 'DISCOVER'), ('market', 'BROWSE'), ('live', 'LIVE SALES'), ('top', 'TOP TRADERS'), ('economy', 'ECONOMY'), ('mine', 'Your listings${mine == null ? '' : ' (${mine!.length})'}'), ('history', 'HISTORY'), ('trades', 'TRADES')],
                  icons: const {'discover': Icons.explore_outlined, 'market': Icons.storefront, 'live': Icons.sensors, 'top': Icons.emoji_events_outlined, 'economy': Icons.query_stats, 'mine': Icons.sell_outlined, 'history': Icons.receipt_long_outlined, 'trades': Icons.swap_horiz},
                  value: view,
                  onChanged: (v) {
                    setState(() => view = v);
                    if (v == 'market' && found == null) _search();
                  },
                ),
                const SizedBox(height: 12),
                if (view == 'discover' || view == 'market') ...[..._bar(s), const SizedBox(height: 14)],
                ...switch (view) {
                  'discover' => [
                      MarketDiscover(
                        changed: _changed,
                        onBrowse: (k, so) {
                          ctl.clear();
                          f
                            ..clear()
                            ..q = ''
                            ..kinds = {...k}
                            ..sort = so;
                          _browse();
                        },
                      ),
                    ],
                  'top' => [const MarketTop()],
                  'live' => [const MarketLive()],
                  'history' => [const MarketHistory()],
                  'economy' => [const MarketEconomy()],
                  'trades' => [const TradesPanel()],
                  'mine' => _mineView(s),
                  _ => _marketView(s),
                },
              ],
            ]),
          ),
        );
      });
}
