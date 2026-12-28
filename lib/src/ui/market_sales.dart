// VALOWISH 39.0: what happened on the player market. Live: the newest sale large,
// with who sold it to whom, then the ones before it. History: what you earned
// and spent, day by day.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/card_book.dart';
import '../data/json_util.dart';
import '../data/people.dart';
import '../data/perf.dart' show liteEffects;
import '../data/tcg_book.dart';
import '../engine/engine.dart' show fmt;
import 'card_deck.dart' show DeckPill, DeckTitle, deckKindName;
import 'card_market.dart' show marketValues;
import 'card_shop.dart';
import 'market_cards.dart';
import 'notices_screen.dart' show agoText;
import 'person.dart' show openPerson;
import 'profile_parts.dart' show ProfileEmpty, ProfileTile, TileGrid;
import 'theme.dart';
import 'widgets.dart';

SupabaseClient get _db => Supabase.instance.client;

List<Map<String, dynamic>> _list(Object? r) => [for (final x in asList(r)) if (x is Map) Map<String, dynamic>.from(x)];

void _ensure(Iterable<Map> l) {
  for (final g in {for (final x in l) if ('${x['card']}'.startsWith('tcg:')) tcgGameOf('${x['card']}')}) {
    if (tcgGame(g) != null) TcgBook.instance.ensure(g);
  }
}

int _price(Map x) => (x['price'] as num?)?.toInt() ?? 0;
DateTime _at(Map x) => DateTime.tryParse('${x['at'] ?? ''}')?.toLocal() ?? DateTime.now();

/// A person in a sale: picture, name, and what they did.
class _Side extends StatelessWidget {
  const _Side(this.username, this.did, {this.size = 60, required this.color});
  final String username, did;
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: () => openPerson(context, username),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          PersonPic(username, size: size, border: color, tap: false),
          const SizedBox(height: 6),
          ListenableBuilder(
            listenable: People.instance,
            builder: (_, __) => Text(nameOf(username), maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: VText.b(14.5, weight: FontWeight.w800)),
          ),
          Text(did, style: VText.b(12.5, color: color, weight: FontWeight.w700)),
        ]),
      );
}

/// The last sales on the market, live (looked at every 10 seconds while open;
/// the feed clears itself after 20 sales).
class MarketLive extends StatefulWidget {
  const MarketLive({super.key});
  @override
  State<MarketLive> createState() => _MarketLiveState();
}

class _MarketLiveState extends State<MarketLive> {
  List<Map<String, dynamic>>? rows;
  Map<String, int> values = const {};
  final Set<String> seen = {};
  Set<String> fresh = {};
  bool failed = false;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _load();
    _t = Timer.periodic(const Duration(seconds: 10), (_) => _load());
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  static String _key(Map x) => '${x['at']}${x['card']}';

  Future<void> _load() async {
    try {
      final r = _list(await _db.rpc('vw_market_live_feed'));
      final v = await marketValues({for (final x in r) '${x['card']}'});
      if (!mounted) return;
      _ensure(r);
      setState(() {
        fresh = seen.isEmpty ? {} : {for (final x in r) if (!seen.contains(_key(x))) _key(x)};
        seen.addAll(r.map(_key));
        rows = r;
        values = v;
        failed = false;
      });
    } catch (_) {
      if (mounted) setState(() => failed = rows == null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context), l = rows;
    return ListenableBuilder(
      listenable: Listenable.merge([s.catalog, TcgBook.instance]),
      builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const DeckTitle('LIVE SALES', icon: Icons.sensors, color: VColors.red, sub: 'Every sale as it happens. It starts over after 20.', trailing: _Pulse()),
        const SizedBox(height: 4),
        if (failed)
          const ProfileEmpty(Icons.cloud_off_outlined, 'The market didn\'t answer', 'It keeps trying every few seconds.')
        else if (l == null)
          const Padding(padding: EdgeInsets.all(34), child: Center(child: CircularProgressIndicator()))
        else if (l.isEmpty)
          const ProfileEmpty(Icons.sensors, 'No sales yet in this round', 'They show here the moment they happen.')
        else ...[
          AnimatedSwitcher(
            duration: Duration(milliseconds: liteEffects ? 0 : 420),
            transitionBuilder: (c, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(0, -0.06), end: Offset.zero).animate(a), child: c)),
            child: KeyedSubtree(key: ValueKey(_key(l.first)), child: _newest(s, l.first)),
          ),
          if (l.length > 1) ...[
            const SizedBox(height: 22),
            const DeckTitle('BEFORE THAT', icon: Icons.history, color: kMarketBlue),
            LayoutBuilder(builder: (context, box) {
              final cols = box.maxWidth >= 1240 ? 3 : box.maxWidth >= 760 ? 2 : 1, w = (box.maxWidth - 12.0 * (cols - 1)) / cols;
              return Wrap(spacing: 12, runSpacing: 12, children: [
                for (final x in l.skip(1))
                  SizedBox(
                    key: ValueKey(_key(x)),
                    width: w,
                    child: _In(on: fresh.contains(_key(x)), child: SaleTile(x, value: values['${x['card']}'], people: [('${x['seller']}', 'sold it to'), ('${x['buyer']}', '')])),
                  ),
              ]);
            }),
          ],
        ],
      ]),
    );
  }

  Widget _newest(AppScope s, Map x) {
    final it = cardItem(s.catalog, '${x['card']}'), c = cardColor(it), price = _price(x);
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= 680, cw = wide ? 230.0 : math.min(200.0, box.maxWidth * 0.5);
      final card = SizedBox(width: cw, height: cw / 0.72, child: CollectCard(item: it, big: true, count: CardBook(s.data).count(it.id), onTap: () => openCardViewer(context, [it], 0)));
      final info = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Just sold, ${agoText(_at(x))}', textAlign: wide ? TextAlign.left : TextAlign.center, style: VText.b(14, weight: FontWeight.w700, color: VColors.red)),
        const SizedBox(height: 3),
        Text('${x['name'] ?? ''}'.isEmpty ? it.name : '${x['name']}', maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: wide ? TextAlign.left : TextAlign.center, style: VText.d(30, weight: FontWeight.w900, height: 1.08)),
        const SizedBox(height: 10),
        Wrap(alignment: wide ? WrapAlignment.start : WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, spacing: 14, runSpacing: 6, children: [CoinAmount(price, size: 27), UsualPrice(price, values['${x['card']}'], size: 14)]),
        const SizedBox(height: 18),
        Row(children: [
          Expanded(child: _Side('${x['seller']}', 'Seller', color: VColors.gold)),
          Column(children: [Icon(Icons.arrow_forward, color: c, size: 30), const SizedBox(height: 34)]),
          Expanded(child: _Side('${x['buyer']}', 'Buyer', color: VColors.green)),
        ]),
      ]);
      return Container(
        padding: const EdgeInsets.all(18),
        decoration: ShapeDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.alphaBlend(c.withValues(alpha: 0.32), VColors.panel), VColors.panel], stops: const [0, 0.8]),
          shape: cutShape(cut: 18, side: BorderSide(color: c.withValues(alpha: 0.7), width: 1.4)),
        ),
        child: wide ? Row(children: [card, const SizedBox(width: 30), Expanded(child: info)]) : Column(children: [card, const SizedBox(height: 16), info]),
      );
    });
  }
}

/// A new one slides in.
class _In extends StatelessWidget {
  const _In({required this.on, required this.child});
  final bool on;
  final Widget child;
  @override
  Widget build(BuildContext context) => !on || liteEffects
      ? child
      : TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 480),
          curve: Curves.easeOutCubic,
          builder: (_, v, c) => Opacity(opacity: v, child: Transform.translate(offset: Offset(-40 * (1 - v), 0), child: c)),
          child: child,
        );
}

/// The red light that says it's live.
class _Pulse extends StatelessWidget {
  const _Pulse();
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: ShapeDecoration(color: VColors.red.withValues(alpha: 0.18), shape: cutShape(cut: 6, side: const BorderSide(color: VColors.red))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 9, height: 9, decoration: BoxDecoration(color: VColors.red, shape: BoxShape.circle, boxShadow: [BoxShadow(color: VColors.red.withValues(alpha: 0.8), blurRadius: 8)])),
          const SizedBox(width: 8),
          Text('Live', style: VText.b(13.5, weight: FontWeight.w800)),
        ]),
      );
}

/// One sale: the card large enough to read, its price and who was in it.
class SaleTile extends StatelessWidget {
  const SaleTile(this.x, {super.key, this.value, required this.people, this.gain});
  final Map x;
  final int? value;

  /// Who, and the words after them.
  final List<(String, String)> people;

  /// In your history: WishCoins in (true) or out (false).
  final bool? gain;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context), it = cardItem(s.catalog, '${x['card']}'), c = cardColor(it), price = _price(x);
    void open() => openCardViewer(context, [it], 0);
    return Material(
      color: Colors.transparent,
      shape: cutShape(cut: 13, side: BorderSide(color: (gain == null ? c : gain! ? VColors.green : kMarketBlue).withValues(alpha: 0.5))),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.alphaBlend(c.withValues(alpha: 0.22), VColors.panel), VColors.panel], stops: const [0, 0.7])),
        child: InkWell(
          onTap: open,
          child: Padding(
            padding: const EdgeInsets.all(11),
            child: Row(children: [
              SizedBox(width: 112, height: 112 / 0.72, child: CollectCard(item: it, count: CardBook(s.data).count(it.id), onTap: open, seller: people.first.$1)),
              const SizedBox(width: 15),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${x['name'] ?? ''}'.isEmpty ? it.name : '${x['name']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.d(20, weight: FontWeight.w900, height: 1.1)),
                  const SizedBox(height: 8),
                  Row(children: [
                    if (gain != null) Text(gain! ? '+ ' : '− ', style: VText.d(20, weight: FontWeight.w900, color: gain! ? VColors.green : kMarketBlue)),
                    CoinAmount(price, size: 20),
                  ]),
                  const SizedBox(height: 3),
                  UsualPrice(price, value, short: true, size: 13),
                  const SizedBox(height: 10),
                  for (final p in people)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: InkWell(
                        onTap: () => openPerson(context, p.$1),
                        child: Row(children: [
                          PersonPic(p.$1, size: 26, tap: false),
                          const SizedBox(width: 9),
                          Flexible(child: ListenableBuilder(listenable: People.instance, builder: (_, __) => Text(nameOf(p.$1), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w800)))),
                          if (p.$2.isNotEmpty) Text('  ${p.$2}', style: VText.b(13, color: VColors.muted)),
                        ]),
                      ),
                    ),
                  Text(agoText(_at(x)), style: VText.b(12.5, color: VColors.muted)),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- history

/// What you sold and bought (kept 30 days): totals, every day, and the cards
/// that made or cost you the most.
class MarketHistory extends StatefulWidget {
  const MarketHistory({super.key});
  @override
  State<MarketHistory> createState() => _MarketHistoryState();
}

class _MarketHistoryState extends State<MarketHistory> {
  String side = '', view = 'days', sort = 'newest', q = '', kind = '';
  List<Map<String, dynamic>>? rows;
  Map<String, int> values = const {};
  bool failed = false;
  int shown = 24;
  String? day;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([for (final k in const ['sold', 'bought']) _db.rpc('vw_market_history_mine', params: {'kind': k})]);
      final l = [
        for (final (i, x) in r.indexed)
          for (final y in _list(x)) {...y, 'in': i == 0},
      ];
      if (!mounted) return;
      _ensure(l);
      setState(() {
        rows = l;
        failed = false;
      });
      final v = await marketValues({for (final x in l.take(300)) '${x['card']}'});
      if (mounted) setState(() => values = v);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  static String _day(DateTime t) => '${t.year}-${'${t.month}'.padLeft(2, '0')}-${'${t.day}'.padLeft(2, '0')}';

  static String _dayName(DateTime t) {
    final now = DateTime.now(), n = DateTime(now.year, now.month, now.day).difference(DateTime(t.year, t.month, t.day)).inDays;
    const w = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    const m = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
    return n == 0 ? 'Today' : n == 1 ? 'Yesterday' : '${w[t.weekday - 1]}, ${m[t.month - 1]} ${t.day}';
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context), all = rows;
    if (failed && all == null) return Column(children: [const ProfileEmpty(Icons.cloud_off_outlined, 'Your history didn\'t load', 'Check your connection and try again.'), OutlinedButton(onPressed: _load, child: const Text('TRY AGAIN'))]);
    if (all == null) return const Padding(padding: EdgeInsets.all(34), child: Center(child: CircularProgressIndicator()));
    return ListenableBuilder(listenable: Listenable.merge([s.catalog, TcgBook.instance]), builder: (context, _) => _page(s, all));
  }

  Widget _page(AppScope s, List<Map<String, dynamic>> all) {
    final earned = all.where((x) => x['in'] == true).fold<int>(0, (a, x) => a + _price(x)), spent = all.where((x) => x['in'] != true).fold<int>(0, (a, x) => a + _price(x));
    final best = all.where((x) => x['in'] == true).fold<Map?>(null, (a, x) => a == null || _price(x) > _price(a) ? x : a);
    final ql = q.trim().toLowerCase();
    final l = [
      for (final x in all)
        if (side.isEmpty || (side == 'sold') == (x['in'] == true))
          if (day == null || _day(_at(x)) == day)
            if (kind.isEmpty || (kind == 'tcg' ? '${x['card']}'.startsWith('tcg:') : kind == 'skins' ? !'${x['card']}'.contains(':') : '${x['card']}'.startsWith('$kind:')))
              if (ql.isEmpty || '${x['name']} ${x['who']} ${nameOf(x['who'])}'.toLowerCase().contains(ql)) x,
    ];
    l.sort((a, b) => switch (sort) { 'oldest' => '${a['at']}'.compareTo('${b['at']}'), 'high' => _price(b).compareTo(_price(a)), 'low' => _price(a).compareTo(_price(b)), _ => '${b['at']}'.compareTo('${a['at']}') });
    const sorts = [('newest', 'Newest', Icons.schedule), ('oldest', 'Oldest', Icons.history), ('high', 'Highest price', Icons.north), ('low', 'Lowest price', Icons.south)];
    final now = sorts.firstWhere((x) => x.$1 == sort), narrow = MediaQuery.sizeOf(context).width < 620;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const DeckTitle('YOUR LAST 30 DAYS', icon: Icons.receipt_long_outlined, color: VColors.green, sub: 'What you sold and bought on the market'),
      TileGrid([
        ProfileTile('Earned', CoinAmount(earned, size: 21), icon: Icons.south_west, color: VColors.green, sub: '${all.where((x) => x['in'] == true).length} sold'),
        ProfileTile('Spent', CoinAmount(spent, size: 21), icon: Icons.north_east, color: kMarketBlue, sub: '${all.where((x) => x['in'] != true).length} bought'),
        ProfileTile(earned >= spent ? 'Profit' : 'Loss', CoinAmount((earned - spent).abs(), size: 21, color: earned >= spent ? VColors.green : VColors.red), icon: earned >= spent ? Icons.trending_up : Icons.trending_down, color: earned >= spent ? VColors.green : VColors.red),
        ProfileTile('Best sale', best == null ? ProfileTile.number('None yet', size: 18) : CoinAmount(_price(best), size: 21), icon: Icons.emoji_events_outlined, color: VColors.gold, sub: best == null ? '' : '${best['name']}', onTap: best == null ? null : () => openCardViewer(context, [cardItem(s.catalog, '${best['card']}')], 0)),
      ], phone: 2, tablet: 4, wide: 4),
      if (all.isNotEmpty) ...[const SizedBox(height: 12), _chart(all)],
      const SizedBox(height: 16),
      Row(children: [
        Expanded(child: TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search cards or players'), onChanged: (v) => setState(() => q = v))),
        const SizedBox(width: 8),
        PopupMenuButton<String>(
          tooltip: 'Sort: ${now.$2}',
          initialValue: sort,
          onSelected: (v) => setState(() => sort = v),
          itemBuilder: (_) => [for (final x in sorts) PopupMenuItem(value: x.$1, child: Row(children: [Icon(x.$3, size: 19, color: x.$1 == sort ? VColors.green : VColors.muted), const SizedBox(width: 12), Text(x.$2, style: VText.b(15, weight: FontWeight.w700))]))],
          child: IgnorePointer(child: DeckPill(icon: now.$3, label: now.$2, compact: narrow, onTap: () {})),
        ),
        const SizedBox(width: 8),
        DeckPill(icon: Icons.leaderboard_outlined, label: 'By card', compact: narrow, on: view == 'cards', color: VColors.gold, onTap: () => setState(() => view = view == 'cards' ? 'days' : 'cards')),
      ]),
      const SizedBox(height: 10),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final (k, t, c) in const [('', 'Everything', VColors.red), ('sold', 'Sold', VColors.green), ('bought', 'Bought', kMarketBlue)]) _pill(t, side == k, c, () => setState(() => side = k)),
          Container(width: 1, height: 26, margin: const EdgeInsets.only(left: 3, right: 10), color: VColors.lineHi),
          for (final k in ['', for (final x in kCardKinds) x.$1, 'tcg']) _pill(k == '' ? 'Any kind' : k == 'tcg' ? 'Card games' : deckKindName(k), kind == k, VColors.gold, () => setState(() => kind = k)),
        ]),
      ),
      if (day != null) Padding(padding: const EdgeInsets.only(top: 10), child: Align(alignment: Alignment.centerLeft, child: InputChip(label: Text('Only ${_dayName(DateTime.parse(day!))}'), onDeleted: () => setState(() => day = null)))),
      const SizedBox(height: 14),
      if (l.isEmpty)
        ProfileEmpty(Icons.receipt_long_outlined, all.isEmpty ? 'Nothing sold or bought yet' : 'Nothing fits', all.isEmpty ? 'Your sales and buys of the last 30 days show here.' : 'Try another word or filter.')
      else if (view == 'cards')
        ..._byCard(s, l)
      else
        ..._days(l),
    ]);
  }

  Widget _pill(String t, bool on, Color c, VoidCallback f) => Padding(
        padding: const EdgeInsets.only(right: 7),
        child: Material(
          color: on ? c.withValues(alpha: 0.24) : VColors.panel,
          shape: cutShape(cut: 7, side: BorderSide(color: on ? c : VColors.lineHi)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(onTap: f, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9), child: Text(t, style: VText.b(14, weight: FontWeight.w700, color: on ? VColors.text : VColors.muted)))),
        ),
      );

  /// Earned over spent, a bar for each of the last 30 days. A tap keeps only it.
  Widget _chart(List<Map<String, dynamic>> all) {
    final t = DateTime.now(), days = [for (var i = 29; i >= 0; i--) DateTime(t.year, t.month, t.day - i)];
    final got = <String, int>{}, paid = <String, int>{};
    for (final x in all) {
      final k = _day(_at(x)), m = x['in'] == true ? got : paid;
      m[k] = (m[k] ?? 0) + _price(x);
    }
    final top = math.max(1, [...got.values, ...paid.values].fold<int>(1, math.max));
    Widget bar(int n, Color c) => Expanded(child: Container(height: n == 0 ? 2 : math.max(4, n / top * 84), color: n == 0 ? VColors.line : c));
    Widget key(Color c, String t) => Row(mainAxisSize: MainAxisSize.min, children: [Container(width: 11, height: 11, color: c), const SizedBox(width: 7), Text(t, style: VText.b(13, color: VColors.muted, weight: FontWeight.w700))]);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 12),
      decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 12, side: const BorderSide(color: VColors.line))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 18, runSpacing: 4, children: [key(VColors.green, 'Earned'), key(kMarketBlue, 'Spent'), Text('Busiest day: ${fmt(top)}', style: VText.b(13, color: VColors.muted))]),
        const SizedBox(height: 12),
        SizedBox(
          height: 88,
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (final d in days)
              Expanded(
                child: Tooltip(
                  message: '${_dayName(d)}: earned ${fmt(got[_day(d)] ?? 0)}, spent ${fmt(paid[_day(d)] ?? 0)}',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: got[_day(d)] == null && paid[_day(d)] == null ? null : () => setState(() => day = day == _day(d) ? null : _day(d)),
                    child: Container(
                      height: 88,
                      alignment: Alignment.bottomCenter,
                      padding: const EdgeInsets.symmetric(horizontal: 1),
                      color: day == _day(d) ? const Color(0x1FFFFFFF) : null,
                      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [bar(got[_day(d)] ?? 0, VColors.green), bar(paid[_day(d)] ?? 0, kMarketBlue)]),
                    ),
                  ),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 6),
        Row(children: [Text('30 days ago', style: VText.b(12, color: VColors.muted)), const Spacer(), Text('Today', style: VText.b(12, color: VColors.muted))]),
      ]),
    );
  }

  List<Widget> _days(List<Map<String, dynamic>> l) {
    final grouped = sort == 'newest' || sort == 'oldest';
    final cut = l.take(shown).toList();
    final by = <String, List<Map<String, dynamic>>>{};
    for (final x in cut) {
      (by[grouped ? _day(_at(x)) : ''] ??= []).add(x);
    }
    return [
      for (final e in by.entries) ...[
        if (grouped)
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 10),
            child: Row(children: [
              Text(_dayName(DateTime.parse(e.key)), style: VText.d(20, weight: FontWeight.w900)),
              const SizedBox(width: 12),
              Expanded(child: Text([for (final (t, n) in [('earned', e.value.where((x) => x['in'] == true).fold<int>(0, (a, x) => a + _price(x))), ('spent', e.value.where((x) => x['in'] != true).fold<int>(0, (a, x) => a + _price(x)))]) if (n > 0) '$t ${fmt(n)}'].join(', '), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13.5, color: VColors.muted, weight: FontWeight.w700))),
            ]),
          ),
        LayoutBuilder(builder: (context, box) {
          final cols = box.maxWidth >= 1240 ? 3 : box.maxWidth >= 760 ? 2 : 1, w = (box.maxWidth - 12.0 * (cols - 1)) / cols;
          return Wrap(spacing: 12, runSpacing: 12, children: [
            for (final x in e.value) SizedBox(width: w, child: SaleTile(x, value: values['${x['card']}'], gain: x['in'] == true, people: [('${x['who']}', x['in'] == true ? 'bought it' : 'sold it')])),
          ]);
        }),
        const SizedBox(height: 10),
      ],
      if (l.length > cut.length) Center(child: OutlinedButton(onPressed: () => setState(() => shown += 48), child: Text('SHOW ${math.min(48, l.length - cut.length)} MORE OF ${l.length - cut.length}'))),
    ];
  }

  /// The cards that made or cost you the most.
  List<Widget> _byCard(AppScope s, List<Map<String, dynamic>> l) {
    final m = <String, (int, int, int)>{};
    for (final x in l) {
      final k = '${x['card']}', o = m[k] ?? (0, 0, 0), p = _price(x);
      m[k] = x['in'] == true ? (o.$1 + p, o.$2, o.$3 + 1) : (o.$1, o.$2 + p, o.$3 + 1);
    }
    final r = m.entries.toList()..sort((a, b) => math.max(b.value.$1, b.value.$2).compareTo(math.max(a.value.$1, a.value.$2)));
    return [
      CardColumns([
        for (final (i, e) in r.take(60).indexed)
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: CollectCard(item: cardItem(s.catalog, e.key), big: true, count: CardBook(s.data).count(e.key), onTap: () => openCardViewer(context, [for (final x in r.take(60)) cardItem(s.catalog, x.key)], i))),
            const SizedBox(height: 7),
            Text('${e.value.$3} time${e.value.$3 == 1 ? '' : 's'}', style: VText.b(13, color: VColors.muted)),
            if (e.value.$1 > 0) FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Row(children: [Text('Earned  ', style: VText.b(13, color: VColors.green, weight: FontWeight.w700)), CoinAmount(e.value.$1, size: 15)])),
            if (e.value.$2 > 0) FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Row(children: [Text('Spent  ', style: VText.b(13, color: kMarketBlue, weight: FontWeight.w700)), CoinAmount(e.value.$2, size: 15)])),
          ]),
      ], card: 176, extra: 74),
    ];
  }
}
