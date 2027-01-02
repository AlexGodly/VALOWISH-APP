// VALOWISH 39.0: one card, full page, the same everywhere: the card on its own
// color (it tilts under the mouse or your finger), what it is worth and how
// that moved, everyone who sells it, its last sales, and what you can do with it.
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/card_book.dart';
import '../data/card_economy.dart';
import '../data/catalog.dart' show Item;
import '../data/perf.dart' show liteEffects, smallPhone;
import '../data/prints.dart';
import '../data/tcg_book.dart';
import '../engine/engine.dart' show fmt;
import 'card_deck.dart' show DeckTitle;
import 'card_market.dart';
import 'card_shape.dart';
import 'card_shop.dart';
import 'card_sources.dart';
import 'friends_selling.dart';
import 'friends_with.dart';
import 'market_cards.dart';
import 'market_more.dart' show ValueTrend;
import 'notices_screen.dart' show agoText;
import 'profile_parts.dart' show ProfileRows, ProfileTile, TileGrid;
import 'skin_page.dart' show openSkin;
import 'theme.dart';
import 'widgets.dart';

class CardPage extends StatefulWidget {
  const CardPage({super.key, required this.items, this.start = 0, this.counts, this.owner = '', this.who = '', this.buyOf, this.listing});
  final List<Item> items;
  final int start;

  /// Another collector's counts (their cards); null = yours.
  final Map<String, int>? counts;

  /// Whose cards these are ('' for yours): the name, and the username.
  final String owner, who;
  final ViewerBuy? Function(Item it)? buyOf;

  /// Opened from someone's listing: their picture and profile are on the page.
  final Map? listing;
  @override
  State<CardPage> createState() => _CardPageState();
}

class _CardPageState extends State<CardPage> {
  late final PageController pc = PageController(initialPage: widget.start);
  late int page = widget.start;
  final Map<String, CardMarket?> market = {};
  final Set<String> failed = {};
  Timer? _soon;
  int days = 30;

  bool get theirs => widget.owner.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    CardEconomy.instance.load();
    Prints.instance.addListener(_numbers);
    WidgetsBinding.instance.addPostFrameCallback((_) => _ask());
  }

  void _numbers() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    Prints.instance.removeListener(_numbers);
    Prints.picked.clear();
    Prints.open = '';
    _soon?.cancel();
    pc.dispose();
    super.dispose();
  }

  /// Only the card you stay on is asked for, not every one you swipe past.
  void _ask({bool fresh = false}) {
    if (!mounted || !marketReady(AppScope.of(context))) return;
    final id = widget.items[page].id, mine = CardBook(AppScope.of(context).data).has(id);
    if (mine && !theirs) {
      Prints.open = id;
      ensureCardData(AppScope.of(context));
      Prints.instance.ask(AppScope.of(context).data, id);
    }
    if (!fresh && market[id] != null) return;
    CardMarket.of(id, fresh: fresh).then((m) {
      if (mounted) {
        setState(() {
          market[id] = m;
          failed.remove(id);
        });
      }
    }, onError: (_) {
      if (mounted) setState(() => failed.add(id));
    });
  }

  void _go(int by) => pc.animateToPage(page + by, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);

  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        final n = widget.items.length;
        final wide = MediaQuery.sizeOf(context).width >= 980;
        final now = widget.items[page.clamp(0, n - 1)];
        return Scaffold(
          backgroundColor: VColors.bg,
          appBar: AppBar(
            backgroundColor: VColors.bg,
            title: Text(theirs ? '${widget.owner.trim() == 'They' ? 'Their' : '${widget.owner}\'s'} cards' : 'Card'),
            actions: [if (n > 1) Padding(padding: const EdgeInsets.only(right: 16), child: Center(child: Text('${page + 1} of $n', style: VText.b(14, weight: FontWeight.w800, color: VColors.muted))))],
          ),
          bottomNavigationBar: wide ? null : _bar(s, now),
          body: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.arrowRight): () => _go(1),
              const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _go(-1),
            },
            child: Focus(
              autofocus: true,
              child: Stack(children: [
                Positioned.fill(
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(context).copyWith(dragDevices: {...PointerDeviceKind.values}),
                    child: PageView.builder(
                      controller: pc,
                      itemCount: n,
                      onPageChanged: (i) {
                        setState(() => page = i);
                        _soon?.cancel();
                        _soon = Timer(const Duration(milliseconds: 420), _ask);
                      },
                      itemBuilder: (context, i) => _one(s, widget.items[i], wide),
                    ),
                  ),
                ),
                if (n > 1 && page > 0) _arrow(Icons.chevron_left, 'Previous card', () => _go(-1), left: 10),
                if (n > 1 && page < n - 1) _arrow(Icons.chevron_right, 'Next card', () => _go(1), right: 10),
              ]),
            ),
          ),
        );
      });

  Widget _arrow(IconData i, String tip, VoidCallback f, {double? left, double? right}) => Positioned(
        left: left,
        right: right,
        top: 0,
        bottom: 0,
        child: Align(
          alignment: const Alignment(0, -0.45),
          child: Material(
            color: const Color(0xCC10161D),
            shape: cutShape(cut: 9, side: const BorderSide(color: VColors.lineHi)),
            clipBehavior: Clip.antiAlias,
            child: Tooltip(message: tip, child: InkWell(onTap: f, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 13), child: Icon(i, size: 26, color: Colors.white)))),
          ),
        ),
      );

  // ---------------------------------------------------------------- one card

  Widget _one(AppScope s, Item it, bool wide) {
    final c = cardColor(it), book = CardBook(s.data);
    final count = theirs ? (widget.counts?[it.id] ?? 0) : book.count(it.id);
    return DecoratedBox(
      decoration: BoxDecoration(gradient: RadialGradient(center: wide ? const Alignment(-0.55, -0.4) : const Alignment(0, -0.6), radius: wide ? 1.0 : 1.15, colors: [c.withValues(alpha: 0.36), c.withValues(alpha: 0.1), VColors.bg], stops: const [0, 0.5, 1])),
      child: LayoutBuilder(builder: (context, box) {
        final cardW = wide ? math.min(box.maxWidth * 0.32, (box.maxHeight - 130) * 0.72).clamp(220.0, 520.0) : math.min(box.maxWidth - 96, box.maxHeight * 0.52 * 0.72).clamp(180.0, 460.0);
        final card = Center(child: _card(it, count, cardW, book));
        final info = _info(s, it, count, book);
        if (wide) {
          final side = math.max(56.0, (box.maxWidth - 1500) / 2);
          return Padding(
            padding: EdgeInsets.symmetric(horizontal: side),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: cardW + 24,
                child: SingleChildScrollView(clipBehavior: Clip.none, padding: const EdgeInsets.only(top: 10, bottom: 30), child: Column(children: [card, const SizedBox(height: 20), _buttons(s, it)])),
              ),
              const SizedBox(width: 40),
              Expanded(child: ListView(padding: const EdgeInsets.only(top: 10, bottom: 50), children: info)),
            ]),
          );
        }
        return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 28), children: [card, const SizedBox(height: 18), ...info]);
      }),
    );
  }

  Widget _card(Item it, int count, double w, CardBook book) {
    final tcg = it.kind.startsWith('tcg:');
    return ListenableBuilder(
      listenable: CardSides.instance,
      builder: (context, child) => CardTilt(color: cardColor(it), gap: CardSides.instance.sideways(it) ? w * (1 / 0.72 - 0.72) / 2 : 0, child: child!),
      child: SizedBox(
        width: w,
        height: w / 0.72,
        child: CollectCard(
          item: it,
          count: count,
          locked: count == 0 && !theirs && widget.buyOf == null,
          big: true,
          menu: false,
          // 28.5: tap to see the card full size and zoom in on its text.
          onTap: tcg ? () => showCardZoom(context, it) : null,
        ),
      ),
    );
  }

  Widget _chip(String t, Color c, {IconData? icon, VoidCallback? onTap}) => Material(
        color: c.withValues(alpha: 0.18),
        shape: cutShape(cut: 6, side: BorderSide(color: c.withValues(alpha: 0.65))),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (icon != null) ...[Icon(icon, size: 15, color: c), const SizedBox(width: 6)],
              Flexible(child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w800))),
              if (onTap != null) const Icon(Icons.chevron_right, size: 16, color: VColors.muted),
            ]),
          ),
        ),
      );

  List<Widget> _info(AppScope s, Item it, int count, CardBook book) {
    final tcg = it.kind.startsWith('tcg:'), c = cardColor(it), m = market[it.id];
    final game = tcg ? tcgGame(tcgGameOf(it.id)) : null;
    final got = theirs ? null : DateTime.tryParse(book.firstGot(it.id))?.toLocal();
    final mine = book.count(it.id), today = cardPrice(s.data, it);
    final cheapest = m?.listings.where((l) => l['mine'] != true).firstOrNull;
    final buy = widget.buyOf?.call(it);
    final seller = '${widget.listing?['seller'] ?? ''}';
    const gap = SizedBox(height: 22);
    return [
      Text(it.name, style: VText.d(36, weight: FontWeight.w900, height: 1.05)),
      const SizedBox(height: 11),
      Wrap(spacing: 7, runSpacing: 7, children: [
        if (game != null) _chip(game.name, cardGameColor('tcg:${game.id}'), icon: Icons.style, onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CardCollection(fixedKind: 'tcg:${game.id}')))),
        _chip(cardRarity(it), c, icon: Icons.auto_awesome),
        if (tcg && it.theme.isNotEmpty) _chip(it.theme, VColors.muted, icon: Icons.layers_outlined),
        if (it.weapon.isNotEmpty) _chip(tcg ? 'Number ${it.weapon}' : it.weapon, VColors.muted, icon: tcg ? Icons.tag : Icons.gps_fixed),
      ]),
      const SizedBox(height: 13),
      Text(
        theirs
            ? [if (count > 0) '${widget.owner.trim()} ${widget.owner.trim() == 'They' ? 'have' : 'has'} $count.', mine == 0 ? 'You don\'t have it.' : 'You have $mine.'].join(' ')
            : count == 0
                ? 'Not in your collection yet'
                : 'You have $count${got == null ? '' : ', the first since ${got.day}/${got.month}/${got.year}'}',
        style: VText.b(15, weight: FontWeight.w700, color: (theirs ? mine : count) > 0 ? VColors.green : VColors.muted),
      ),
      if (!theirs && count > 1) ...[
        const SizedBox(height: 4),
        Text('${heldText(book.dupeSince(it.id)).isEmpty ? 'Your duplicates are new' : 'Your duplicates are ${heldText(book.dupeSince(it.id))} old'} and sell for ${heldBonus(book.dupeSince(it.id)).toStringAsFixed(2)} times ${fmt(sellPrice(s.data, it))}. That grows to 3 times after 8 weeks.', style: VText.b(13.5, color: VColors.gold)),
      ],
      if (!theirs && count > 0 && marketReady(s)) ..._copies(s, it, count, today),
      if (buy != null || seller.isNotEmpty) ...[
        const SizedBox(height: 18),
        if (seller.isNotEmpty) SellerPlate(seller, mine: widget.listing?['mine'] == true, big: true, label: widget.listing?['mine'] == true ? 'Your listing' : 'Sold by'),
        if (seller.isNotEmpty && buy != null) const SizedBox(height: 9),
        if (buy != null) _buy(buy, m?.value),
      ],
      gap,
      TileGrid([
        ProfileTile('Value today', Row(mainAxisSize: MainAxisSize.min, children: [CoinAmount(today, size: 20), const SizedBox(width: 6), ValueTrend(id: it.id, compact: true)]), icon: Icons.query_stats, color: VColors.gold),
        if (marketReady(s)) ...[
          ProfileTile('Players pay', m == null ? ProfileTile.number('…') : m.value == null ? ProfileTile.number('Never sold', size: 18) : CoinAmount(m.value!, size: 20), icon: Icons.handshake_outlined, color: kMarketBlue),
          ProfileTile('Cheapest now', m == null ? ProfileTile.number('…') : cheapest == null ? ProfileTile.number('Not for sale', size: 18) : CoinAmount((cheapest['price'] as num).toInt(), size: 20), icon: Icons.south_east, color: VColors.green),
          ProfileTile('For sale', ProfileTile.number(m == null ? '…' : fmt(m.count)), icon: Icons.storefront, color: VColors.red),
        ],
      ], phone: 2, tablet: 4, wide: 4),
      gap,
      // 39.1: the shop first, then friends; the whole market is one tap away.
      WhereToGet(key: ValueKey('get:${it.id}'), item: it),
      if (marketReady(s)) ...[gap, FriendsWith(key: ValueKey('with:${it.id}'), item: it)],
      if (marketReady(s)) ...[gap, FriendsSelling(key: ValueKey('friends:${it.id}'), item: it, market: m, failed: failed.contains(it.id), again: () => _ask(fresh: true))],
      gap,
      DeckTitle('VALUE', icon: Icons.show_chart, color: VColors.gold, sub: 'What it was worth each day', trailing: _daysPick()),
      Container(
        height: 190,
        padding: const EdgeInsets.fromLTRB(12, 14, 14, 10),
        decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 12, side: const BorderSide(color: VColors.line))),
        child: ListenableBuilder(
          listenable: CardEconomy.instance,
          builder: (context, _) {
            final base = baseCardPrice(s.data, it);
            return ValueChart([for (final x in CardEconomy.instance.history(it.id, days: days)) (x * base * kWorth).round()]);
          },
        ),
      ),
      if (m != null && m.sales.isNotEmpty) ...[gap, ..._sales(m)],
    ];
  }

  /// 43.1: your copies with their print numbers. With more than one, pick the
  /// copy that is sold, traded or given next.
  List<Widget> _copies(AppScope s, Item it, int count, int today) {
    final book = CardBook(s.data), l = book.prints(it.id), total = Prints.instance.total(it.id) ?? book.printTotal(it.id);
    final next = book.nextOut(it.id), many = count > 1 && l.isNotEmpty;
    Widget copy(int n) {
      final b = printBonus(n, total), on = many && next == n;
      final c = n == 1 ? VColors.gold : n <= 10 ? VColors.violet : n <= 100 ? kMarketBlue : VColors.muted;
      return Material(
        color: on ? c.withValues(alpha: 0.24) : VColors.panel,
        shape: cutShape(cut: 9, side: BorderSide(color: on ? c : VColors.line, width: on ? 1.8 : 1)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: many ? () => setState(() => Prints.picked[it.id] = n) : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text.rich(TextSpan(children: [
                TextSpan(text: '#${fmt(n)}', style: VText.d(22, weight: FontWeight.w900, color: c == VColors.muted ? VColors.text : c)),
                if (total >= n) TextSpan(text: '  of ${fmt(total)}', style: VText.b(13, weight: FontWeight.w700, color: VColors.muted)),
              ])),
              if (b > 1) ...[
                const SizedBox(height: 3),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  CoinAmount((today * b).round(), size: 14),
                  const SizedBox(width: 6),
                  Text('${b.toStringAsFixed(2)} times', style: VText.b(12, weight: FontWeight.w700, color: VColors.green)),
                ]),
              ],
            ]),
          ),
        ),
      );
    }

    return [
      const SizedBox(height: 18),
      DeckTitle(count > 1 ? 'YOUR COPIES' : 'YOUR COPY', icon: Icons.tag, color: VColors.violet, sub: many ? 'Pick the one to sell, trade or give' : 'Its number stays with it, whoever owns it'),
      if (l.isNotEmpty) Wrap(spacing: 8, runSpacing: 8, children: [for (final n in l.take(60)) copy(n)]),
      if (l.length < count) Padding(padding: EdgeInsets.only(top: l.isEmpty ? 0 : 8), child: Muted(count - l.length == 1 ? '${l.isEmpty ? 'Its' : 'One copy\'s'} number comes in a moment.' : '${fmt(count - l.length)} copies get their numbers in a moment.', size: 13)),
      if (l.any((n) => n <= 100) && total < 10) Padding(padding: const EdgeInsets.only(top: 8), child: const Muted('Low numbers are worth more once 10 copies exist.', size: 13)),
    ];
  }

  Widget _daysPick() => Row(mainAxisSize: MainAxisSize.min, children: [
        for (final d in const [14, 30, 90])
          InkWell(
            onTap: () => setState(() => days = d),
            child: Container(
              margin: const EdgeInsets.only(left: 5),
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              decoration: ShapeDecoration(color: days == d ? VColors.gold : VColors.panel, shape: cutShape(cut: 5, side: BorderSide(color: days == d ? VColors.gold : VColors.lineHi))),
              child: Text('$d days', style: VText.b(12, weight: FontWeight.w800, color: days == d ? Colors.black : VColors.muted)),
            ),
          ),
      ]);

  Widget _buy(ViewerBuy b, int? value) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (b.done)
          Container(
            height: 54,
            alignment: Alignment.center,
            decoration: ShapeDecoration(color: VColors.green.withValues(alpha: 0.15), shape: cutShape(cut: 10, side: const BorderSide(color: VColors.green))),
            child: Text(b.doneLabel, style: VText.d(18, weight: FontWeight.w900, color: VColors.green)),
          )
        else
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: VColors.gold, foregroundColor: Colors.black, minimumSize: const Size.fromHeight(54)),
            onPressed: () async {
              await b.buy();
              if (mounted) {
                setState(() {});
                _ask(fresh: true);
              }
            },
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              const Icon(Icons.shopping_bag_outlined),
              const SizedBox(width: 9),
              Text('${b.label}  ', style: VText.d(19, weight: FontWeight.w900, color: Colors.black)),
              if (!b.label.startsWith('Free')) CoinAmount(b.price, size: 18, color: Colors.black),
            ]),
          ),
        if (b.where.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(b.where, textAlign: TextAlign.center, style: VText.b(13, color: VColors.muted))),
        if (widget.listing != null) Padding(padding: const EdgeInsets.only(top: 7), child: Center(child: UsualPrice(b.price, value ?? (widget.listing!['value'] as num?)?.toInt()))),
      ]);

  List<Widget> _sales(CardMarket m) => [
        const DeckTitle('LAST SALES', icon: Icons.receipt_long_outlined, color: VColors.green, sub: 'What players paid for it'),
        ProfileRows([
          for (final x in m.sales.take(8))
            Row(children: [
              CoinAmount(x.price, size: 17),
              const SizedBox(width: 12),
              Expanded(child: UsualPrice(x.price, m.value, short: true)),
              Text(agoText(x.at), style: VText.b(13, color: VColors.muted)),
            ]),
        ]),
      ];

  // ---------------------------------------------------------------- what you can do

  List<CardAction> _actions(AppScope s, Item it) {
    final book = CardBook(s.data), n = theirs ? 0 : book.count(it.id);
    final quick = book.stats.perkOn('quicksell');
    return [
      if (theirs && widget.who.isNotEmpty && marketReady(s)) (id: 'ask', icon: Icons.swap_horiz, label: 'Trade for it', run: () => tradeCard(context, s, it, who: widget.who, want: true)),
      ...cardActions(context, s, it),
      if (it.kind == 'skins') (id: 'skin', icon: Icons.info_outline, label: 'About the skin', run: () => openSkin(context, it.id)),
      // 17.0: cards sell on the player market; Quick sell is a 7-day perk.
      if (n > 0 && !quick) (id: 'perk', icon: Icons.bolt, label: 'Unlock Quick sell', run: () => buyPerkDialog(context, book, 'quicksell')),
      if (n > 0 && quick)
        (
          id: 'quick',
          icon: Icons.bolt,
          label: 'Quick sell 1 for ${fmt(book.sellValue(it, 1))}',
          run: () async {
            if (n == 1 && !await confirm(context, title: 'Sell your only copy?', message: '${it.name} leaves your collection for ${coins(book.sellValue(it, 1))}.', ok: 'Sell', danger: true)) return;
            if (mounted) toast(context, '+${coins(book.sell(it, 1))}');
          },
        ),
      if (n > 2 && quick) (id: 'dupes', icon: Icons.copy_all, label: 'Sell ${n - 1} duplicates for ${fmt(book.sellValue(it, n - 1))}', run: () => toast(context, '+${coins(book.sell(it, n - 1))}')),
    ];
  }

  /// Computers: under the card.
  Widget _buttons(AppScope s, Item it) {
    final l = _actions(s, it);
    return LayoutBuilder(builder: (context, box) {
      final w = (box.maxWidth - 8) / 2;
      return Wrap(spacing: 8, runSpacing: 8, children: [
        for (final (i, a) in l.indexed)
          SizedBox(
            width: i == 0 || a.label.length > 21 || i == l.length - 1 && l.length.isEven ? box.maxWidth : w,
            height: 44,
            child: i == 0
                ? FilledButton.icon(onPressed: a.run, icon: Icon(a.icon, size: 18), label: FittedBox(child: Text(a.label.toUpperCase())))
                : OutlinedButton.icon(style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)), onPressed: a.run, icon: Icon(a.icon, size: 18), label: FittedBox(child: Text(a.label.toUpperCase()))),
          ),
      ]);
    });
  }

  /// Phones: one bar at the bottom, the rest behind "More".
  Widget _bar(AppScope s, Item it) {
    const short = {'sell': 'Sell', 'trade': 'Trade', 'ask': 'Trade', 'gift': 'Gift', 'market': 'Market', '3d': '3D', 'skin': 'Skin', 'perk': 'Quick sell', 'quick': 'Quick sell'};
    final all = _actions(s, it), first = all.length <= 5 ? all : all.take(4).toList(), rest = all.skip(first.length).toList();
    Widget b(IconData icon, String t, VoidCallback f, {bool main = false}) => Expanded(
          child: InkWell(
            onTap: f,
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 7),
              decoration: ShapeDecoration(color: main ? VColors.red : VColors.panel2, shape: cutShape(cut: 9, side: BorderSide(color: main ? VColors.red : VColors.line))),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon, size: 21, color: main ? Colors.white : VColors.text),
                const SizedBox(height: 3),
                Text(t, maxLines: 1, style: VText.b(12, weight: FontWeight.w800, color: main ? Colors.white : VColors.text)),
              ]),
            ),
          ),
        );
    return DecoratedBox(
      decoration: const BoxDecoration(color: VColors.panel, border: Border(top: BorderSide(color: VColors.line))),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 70,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(children: [
              for (final (i, a) in first.indexed) b(a.icon, short[a.id] ?? a.label, a.run, main: i == 0),
              if (rest.isNotEmpty) b(Icons.more_horiz, 'More', () => _more(it, rest)),
            ]),
          ),
        ),
      ),
    );
  }

  Future<void> _more(Item it, List<CardAction> l) async {
    final a = await showModalBottomSheet<CardAction>(
      context: context,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final a in l) ListTile(leading: Icon(a.icon, color: VColors.red), title: Text(a.label, style: VText.b(15.5, weight: FontWeight.w700)), onTap: () => Navigator.pop(c, a)),
          ]),
        ),
      ),
    );
    if (a != null && mounted) a.run();
  }
}

/// A card that leans towards the mouse or your finger, with a light that moves
/// across it. Still in the lightest performance mode.
class CardTilt extends StatefulWidget {
  const CardTilt({super.key, required this.child, required this.color, this.gap = 0});

  /// Empty over and under the card: it lies on its side (43.1).
  final double gap;
  final Widget child;
  final Color color;
  @override
  State<CardTilt> createState() => _CardTiltState();
}

class _CardTiltState extends State<CardTilt> {
  /// Where it is touched, from -1 to 1 both ways; null when it isn't.
  Offset? at;

  void _to(Offset local) {
    final z = context.size;
    if (z == null || z.isEmpty || liteEffects) return;
    setState(() => at = Offset((local.dx / z.width * 2 - 1).clamp(-1, 1), (local.dy / z.height * 2 - 1).clamp(-1, 1)));
  }

  void _off() {
    if (at != null) setState(() => at = null);
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: MouseRegion(
          onHover: (e) => _to(e.localPosition),
          onExit: (_) => _off(),
          child: Listener(
            onPointerDown: (e) => _to(e.localPosition),
            onPointerMove: (e) => _to(e.localPosition),
            onPointerUp: (e) => e.kind == PointerDeviceKind.touch ? _off() : null,
            onPointerCancel: (_) => _off(),
            child: TweenAnimationBuilder<Offset>(
              tween: Tween(end: at ?? Offset.zero),
              duration: Duration(milliseconds: at == null ? 420 : 110),
              curve: Curves.easeOut,
              builder: (context, o, child) => Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, 0.0011)
                  ..rotateX(-o.dy * 0.13)
                  ..rotateY(o.dx * 0.17),
                child: Stack(children: [
                  Positioned.fill(
                    top: widget.gap,
                    bottom: widget.gap,
                    child: DecoratedBox(
                  // 39.1: shadows of a plain box: the phone's graphics chip draws
                  // those directly, instead of blurring a shape again every frame.
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: [
                      BoxShadow(color: const Color(0x99000000), blurRadius: smallPhone ? 14 : 30, offset: Offset(-o.dx * 12, 16 - o.dy * 10)),
                      if (!liteEffects && !smallPhone) BoxShadow(color: widget.color.withValues(alpha: 0.42), blurRadius: 46),
                    ],
                  ),
                    ),
                  ),
                    child!,
                    if (at != null)
                      Positioned.fill(
                        top: widget.gap,
                        bottom: widget.gap,
                        child: IgnorePointer(
                          child: ClipPath(
                            clipper: ShapeBorderClipper(shape: cutShape(cut: 10)),
                            child: DecoratedBox(decoration: BoxDecoration(gradient: RadialGradient(center: Alignment(o.dx, o.dy), radius: 0.95, colors: const [Color(0x42FFFFFF), Color(0x00FFFFFF)]))),
                          ),
                        ),
                      ),
                  ]),
              ),
              child: widget.child,
            ),
          ),
        ),
      );
}

/// A value over days: the line, its highest and lowest, and where it is now.
class ValueChart extends StatelessWidget {
  const ValueChart(this.values, {super.key, this.color});
  final List<int> values;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    if (values.length < 2) return const SizedBox.shrink();
    final hi = values.reduce(math.max), lo = values.reduce(math.min), up = values.last >= values.first;
    final c = color ?? (up ? VColors.green : VColors.red);
    final p = values.first == 0 ? 0.0 : (values.last - values.first) / values.first * 100;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Icon(up ? Icons.trending_up : Icons.trending_down, size: 19, color: c),
        const SizedBox(width: 7),
        Text('${up ? 'Up' : 'Down'} ${p.abs().toStringAsFixed(1)}%', style: VText.b(14.5, weight: FontWeight.w800, color: c)),
        const Spacer(),
        Flexible(flex: 3, child: Text('High ${fmt(hi)}, low ${fmt(lo)}', maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.right, style: VText.b(13, color: VColors.muted, weight: FontWeight.w700))),
      ]),
      const SizedBox(height: 10),
      Expanded(child: RepaintBoundary(child: CustomPaint(painter: _ChartPainter(values, c)))),
      const SizedBox(height: 6),
      Row(children: [Text('${values.length} days ago', style: VText.b(12, color: VColors.muted)), const Spacer(), Text('Today', style: VText.b(12, color: VColors.muted))]),
    ]);
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter(this.v, this.c);
  final List<int> v;
  final Color c;
  @override
  void paint(Canvas canvas, Size z) {
    final hi = v.reduce(math.max).toDouble(), lo = v.reduce(math.min).toDouble(), span = math.max(1.0, hi - lo);
    final grid = Paint()
      ..color = const Color(0x1FFFFFFF)
      ..strokeWidth = 1;
    for (var i = 0; i < 4; i++) {
      final y = z.height * i / 3;
      canvas.drawLine(Offset(0, y), Offset(z.width, y), grid);
    }
    Offset at(int i) => Offset(i / (v.length - 1) * z.width, 5 + (z.height - 10) * (1 - (v[i] - lo) / span));
    final line = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < v.length; i++) {
      line.lineTo(at(i).dx, at(i).dy);
    }
    final under = Path.from(line)
      ..lineTo(z.width, z.height)
      ..lineTo(0, z.height)
      ..close();
    canvas
      ..drawPath(under, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [c.withValues(alpha: 0.32), c.withValues(alpha: 0)]).createShader(Offset.zero & z))
      ..drawPath(
          line,
          Paint()
            ..color = c
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.4
            ..strokeJoin = StrokeJoin.round)
      ..drawCircle(at(v.length - 1), 4.5, Paint()..color = c)
      ..drawCircle(at(v.length - 1), 2, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_ChartPainter old) => old.v != v || old.c != c;
}
