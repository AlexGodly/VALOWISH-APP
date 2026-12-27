// 26.0: the player market grows: Discover (trending cards, deals under their
// usual price, just listed, priciest), Top sellers and Top earners (this week
// or all time), the community Economy (rarest cards, biggest risers and
// fallers, totals) and 100 more listing slots for 10,000 WishCoins.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/card_book.dart';
import '../data/card_economy.dart';
import '../data/catalog.dart' show Item;
import '../data/json_util.dart';
import '../data/tcg_book.dart';
import '../engine/engine.dart' show fmt;
import 'card_market.dart' show listingCard, marketValues;
import 'card_shop.dart' show CoinAmount, CollectCard, coins, gridCols, openCardViewer;
import 'collectors.dart' show CollectorProfile, collectorPic, parseBg, BgImage, bgArt;
import 'theme.dart';
import 'widgets.dart';

SupabaseClient get _db => Supabase.instance.client;

const kSlotPack = 10, kSlotPrice = 10000;
const _blue = VColor(0xFF4FB8E8);

/// Your listing cap (100 plus the slots you bought).
Future<int> marketCap() async {
  try {
    return ((await _db.rpc('vw_market_cap')) as num).toInt();
  } catch (_) {
    return 100;
  }
}

/// Buys 100 more listing slots for 10,000 WishCoins. Returns the new cap.
Future<int?> buyListingSlots(BuildContext context, AppScope s, int cap) async {
  final book = CardBook(s.data);
  if (book.coins < kSlotPrice) {
    toast(context, 'You need ${coins(kSlotPrice - book.coins)} more for $kSlotPack more slots.');
    return null;
  }
  if (!await confirm(context, title: '+$kSlotPack LISTING SLOTS', message: 'Pay ${fmt(kSlotPrice)} WishCoins to have ${fmt(cap + kSlotPack)} cards on the market at once instead of ${fmt(cap)}. The slots are yours for good.', ok: 'BUY FOR ${fmt(kSlotPrice)}')) return null;
  try {
    final n = ((await _db.rpc('vw_market_add_slots')) as num).toInt();
    book.stats.spend(kSlotPrice, '$kSlotPack more market listing slots');
    if (context.mounted) toast(context, 'You can list ${fmt(n)} cards now');
    return n;
  } catch (e) {
    if (context.mounted) toast(context, e is PostgrestException ? e.message : 'That didn\'t go through. Check your connection and try again.');
    return null;
  }
}

List<Map<String, dynamic>> _list(Object? r) => [for (final x in (r is List ? r : const [])) if (x is Map) Map<String, dynamic>.from(x)];

/// A small up/down value line: today's change with a 14-day sparkline.
class ValueTrend extends StatelessWidget {
  const ValueTrend({super.key, required this.id, this.compact = false});
  final String id;
  final bool compact;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: CardEconomy.instance,
        builder: (context, _) {
          final ch = CardEconomy.instance.change(id);
          final up = ch >= 0;
          final c = ch.abs() < 0.0005 ? VColors.muted : (up ? VColors.green : VColors.red);
          final pct = '${up ? '+' : '−'}${(ch.abs() * 100).toStringAsFixed(1)}%';
          final row = Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(ch.abs() < 0.0005 ? Icons.remove : (up ? Icons.arrow_drop_up : Icons.arrow_drop_down), color: c, size: compact ? 16 : 20),
            Text(pct, style: VText.b(compact ? 10 : 12, color: c, weight: FontWeight.w800)),
          ]);
          if (compact) return row;
          return Row(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(width: 70, height: 22, child: CustomPaint(painter: _Spark(CardEconomy.instance.history(id), c))),
            const SizedBox(width: 6),
            row,
          ]);
        },
      );
}

class _Spark extends CustomPainter {
  _Spark(this.v, this.c);
  final List<double> v;
  final Color c;
  @override
  void paint(Canvas canvas, Size size) {
    if (v.length < 2) return;
    final lo = v.reduce(math.min), hi = v.reduce(math.max);
    final span = math.max(0.0001, hi - lo);
    final path = Path();
    for (var i = 0; i < v.length; i++) {
      final p = Offset(i / (v.length - 1) * size.width, size.height - (v[i] - lo) / span * size.height);
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(path, Paint()..color = c..style = PaintingStyle.stroke..strokeWidth = 1.8..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(covariant _Spark old) => old.c != c || old.v != v;
}

Widget _header(String title, String sub, IconData icon, Color c, {Widget? trailing}) => Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 10),
      child: Row(children: [
        Container(padding: const EdgeInsets.all(7), decoration: BoxDecoration(color: c.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(8)), child: Icon(icon, color: c, size: 20)),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: VText.d(20, weight: FontWeight.w900)), Text(sub, style: VText.b(12, color: VColors.muted))])),
        if (trailing != null) trailing,
      ]),
    );

Widget _row(List<Widget> cards, {double w = 150, double h = 250}) => SizedBox(
      height: h,
      child: ListView.separated(scrollDirection: Axis.horizontal, itemCount: cards.length, separatorBuilder: (_, i) => const SizedBox(width: 10), itemBuilder: (_, j) => SizedBox(width: w, child: cards[j])),
    );

// ---------------------------------------------------------------- discover

class MarketDiscover extends StatefulWidget {
  const MarketDiscover({super.key, required this.onBrowse, required this.changed});

  /// Opens the full market with a search and kinds.
  final void Function(String q, Set<String> kinds, String sort) onBrowse;
  final VoidCallback changed;
  @override
  State<MarketDiscover> createState() => _MarketDiscoverState();
}

class _MarketDiscoverState extends State<MarketDiscover> {
  List<Map<String, dynamic>>? trending, deals, fresh, top;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    Future<List<Map<String, dynamic>>> q(String f, Map<String, dynamic> p) async {
      try {
        return _list(await _db.rpc(f, params: p));
      } catch (_) {
        return const [];
      }
    }

    final r = await Future.wait([
      q('vw_market_trending', {'lim': 16}),
      q('vw_market_deals', {'lim': 16}),
      q('vw_market_search2', {'q': '', 'kinds': <String>[], 'sort': 'new', 'min_price': 0, 'max_price': 1000000, 'lim': 16, 'off': 0}),
      q('vw_market_search2', {'q': '', 'kinds': <String>[], 'sort': 'expensive', 'min_price': 0, 'max_price': 1000000, 'lim': 16, 'off': 0}),
    ]);
    if (!mounted) return;
    setState(() {
      trending = r[0];
      deals = r[1];
      fresh = [for (final x in r[2]) if (x['mine'] != true) x];
      top = [for (final x in r[3]) if (x['mine'] != true) x];
    });
  }

  void _changed() {
    widget.changed();
    _load();
  }

  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        Widget loading() => const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()));
        Widget empty(String t) => Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Muted(t));
        final cats = <(String, String, IconData, Set<String>)>[
          ('Skins', 'skins', Icons.gps_fixed, {'skins'}),
          ('Gun buddies', 'buddies', Icons.key, {'buddies'}),
          ('Player cards', 'playercards', Icons.badge_outlined, {'playercards'}),
          ('Sprays', 'sprays', Icons.format_paint_outlined, {'sprays'}),
          ('All VALORANT', 'val', Icons.local_fire_department_outlined, {'val'}),
          ('Card games', 'tcg', Icons.style, {'tcg'}),
          for (final g in kTcgGames.take(8)) (g.name, 'tcg:${g.id}', Icons.style_outlined, {'tcg:${g.id}'}),
        ];
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // Browse by kind.
          SizedBox(
            height: 44,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final c in cats)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ActionChip(
                    avatar: Icon(c.$3, size: 16, color: _blue),
                    label: Text(c.$1),
                    side: BorderSide(color: _blue.withValues(alpha: 0.4)),
                    onPressed: () => widget.onBrowse('', c.$4, 'new'),
                  ),
                ),
            ]),
          ),
          _header('TRENDING THIS WEEK', 'The cards players bought the most in the last 7 days', Icons.local_fire_department, VColors.red),
          if (trending == null)
            loading()
          else if (trending!.isEmpty)
            empty('Nothing has sold this week yet.')
          else
            _row([
              for (final (i, t) in trending!.indexed)
                Builder(builder: (context) {
                  final it = cardItem(s.catalog, '${t['card']}');
                  return CollectCard(
                    item: it,
                    big: it.kind.startsWith('tcg:'),
                    count: CardBook(s.data).count(it.id),
                    onTap: () => widget.onBrowse(it.name, const {}, 'cheap'),
                    tag: Container(margin: const EdgeInsets.only(left: 4), padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1), color: VColors.red, child: Text('#${i + 1}', style: VText.b(9, weight: FontWeight.w900, color: VColors.white))),
                    footer: Padding(
                      padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text('${t['n']} sold · ${t['listed']} listed', style: VText.b(10, color: VColors.muted, weight: FontWeight.w700)),
                        Row(mainAxisAlignment: MainAxisAlignment.center, children: [CoinAmount((t['median'] as num?)?.toInt() ?? 0, size: 12), const SizedBox(width: 4), ValueTrend(id: it.id, compact: true)]),
                      ]),
                    ),
                  );
                }),
            ]),
          _header('DEALS', 'Listed for less than they usually sell for', Icons.local_offer, VColors.green),
          if (deals == null)
            loading()
          else if (deals!.isEmpty)
            empty('No deals right now: everything is at or above its usual price.')
          else
            _row([
              for (final d in deals!)
                Stack(children: [
                  Positioned.fill(child: listingCard(context, s, d, _changed)),
                  Positioned(
                    top: 6,
                    right: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(color: VColors.green, borderRadius: BorderRadius.circular(4)),
                      child: Text('−${(100 - (d['price'] as num) / math.max(1, (d['value'] as num?) ?? 1) * 100).round()}%', style: VText.b(10, weight: FontWeight.w900, color: VColors.black)),
                    ),
                  ),
                ]),
            ], h: 280),
          _header('JUST LISTED', 'The newest cards on the market', Icons.fiber_new, _blue, trailing: TextButton(onPressed: () => widget.onBrowse('', const {}, 'new'), child: const Text('SEE ALL'))),
          if (fresh == null) loading() else if (fresh!.isEmpty) empty('Nobody else is selling right now.') else _row([for (final l in fresh!) listingCard(context, s, l, _changed)], h: 280),
          _header('TOP OF THE MARKET', 'The priciest cards for sale', Icons.diamond_outlined, VColors.gold, trailing: TextButton(onPressed: () => widget.onBrowse('', const {}, 'expensive'), child: const Text('SEE ALL'))),
          if (top == null) loading() else if (top!.isEmpty) empty('Nothing for sale yet.') else _row([for (final l in top!) listingCard(context, s, l, _changed)], h: 280),
          const SizedBox(height: 10),
        ]);
      });
}

// ---------------------------------------------------------------- top traders

class MarketTop extends StatefulWidget {
  const MarketTop({super.key});
  @override
  State<MarketTop> createState() => _MarketTopState();
}

class _MarketTopState extends State<MarketTop> {
  String by = 'sold', period = 'week';
  List<Map<String, dynamic>>? rows;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => rows = null);
    try {
      final r = _list(await _db.rpc('vw_market_top', params: {'by': by, 'period': period, 'lim': 30}));
      if (mounted) setState(() => rows = r);
    } catch (_) {
      if (mounted) setState(() => rows = const []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = rows;
    const medal = [VColor(0xFFFFC23D), VColor(0xFFC9D3DD), VColor(0xFFD08A4B)];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 8, runSpacing: 8, children: [
        SegmentedButton<String>(
          segments: const [ButtonSegment(value: 'sold', icon: Icon(Icons.sell_outlined), label: Text('TOP SELLERS')), ButtonSegment(value: 'earned', icon: Icon(Icons.savings_outlined), label: Text('TOP EARNERS'))],
          selected: {by},
          onSelectionChanged: (v) {
            by = v.first;
            _load();
          },
        ),
        SegmentedButton<String>(
          segments: const [ButtonSegment(value: 'week', label: Text('THIS WEEK')), ButtonSegment(value: 'all', label: Text('ALL TIME'))],
          selected: {period},
          onSelectionChanged: (v) {
            period = v.first;
            _load();
          },
        ),
      ]),
      const SizedBox(height: 6),
      Muted(by == 'sold' ? 'Most cards sold to other players.' : 'Most WishCoins made selling cards.', size: 11),
      const SizedBox(height: 10),
      if (l == null)
        const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
      else if (l.isEmpty)
        Panel(child: Muted(period == 'week' ? 'Nobody has sold a card this week yet. Be the first.' : 'Nobody has sold a card yet.'))
      else
        for (final (i, r) in l.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CollectorProfile(username: '${r['u']}'))),
                child: Container(
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    gradient: LinearGradient(colors: [(i < 3 ? medal[i] : _blue).withValues(alpha: i < 3 ? 0.18 : 0.06), VColors.panel]),
                    border: Border.all(color: (i < 3 ? medal[i] : VColors.line).withValues(alpha: i < 3 ? 0.6 : 1)),
                  ),
                  // 27.9: their VALOWISH background, picture and name.
                  child: Stack(children: [
                    if ('${r['bg'] ?? ''}'.isNotEmpty)
                      Positioned.fill(
                        child: Builder(builder: (context) {
                          final b = parseBg('${r['bg']}');
                          final it = cardItem(AppScope.of(context).catalog, b.id);
                          final url = bgArt(it);
                          if (!it.known || url.isEmpty) return const SizedBox.shrink();
                          return Opacity(opacity: 0.3, child: BgImage(item: it, url: url, bg: b));
                        }),
                      ),
                    Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [VColors.panel.withValues(alpha: 0.9), VColors.panel.withValues(alpha: 0.45)])))),
                    Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(children: [
                    SizedBox(
                      width: 40,
                      child: i < 3
                          ? Icon(Icons.emoji_events, color: medal[i], size: 26)
                          : Text('#${i + 1}', textAlign: TextAlign.center, style: VText.d(18, color: VColors.muted, weight: FontWeight.w900)),
                    ),
                    const SizedBox(width: 8),
                    collectorPic(AppScope.of(context), '${r['pfp'] ?? ''}', size: 44, border: i < 3 ? medal[i] : VColors.lineHi),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${r['name'] ?? ''}'.isNotEmpty ? '${r['name']}' : '@${r['u']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(18, weight: FontWeight.w900)),
                        if ('${r['name'] ?? ''}'.isNotEmpty) Text('@${r['u']}', style: VText.b(11, color: VColors.muted)),
                        Text('${fmt((r['listings'] as num?)?.toInt() ?? 0)} on the market now', style: VText.b(11, color: VColors.muted)),
                      ]),
                    ),
                    Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      if (by == 'sold') Text('${fmt((r['sold'] as num?)?.toInt() ?? 0)} sold', style: VText.d(18, weight: FontWeight.w900)) else CoinAmount((r['earned'] as num?)?.toInt() ?? 0, size: 17),
                      if (by == 'sold') CoinAmount((r['earned'] as num?)?.toInt() ?? 0, size: 11) else Text('${fmt((r['sold'] as num?)?.toInt() ?? 0)} sold', style: VText.b(11, color: VColors.muted)),
                    ]),
                  ]),
                    ),
                  ]),
                ),
              ),
            ),
          ),
    ]);
  }
}

// ---------------------------------------------------------------- economy

class MarketEconomy extends StatefulWidget {
  const MarketEconomy({super.key});
  @override
  State<MarketEconomy> createState() => _MarketEconomyState();
}

class _MarketEconomyState extends State<MarketEconomy> {
  Map<String, dynamic>? eco;
  Map<String, int> market = const {};
  bool failed = false;
  /// 30.0: one list at a time, picked with sub-tabs.
  String sub = 'rarest';

  @override
  void initState() {
    super.initState();
    CardEconomy.instance.load();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = asMap(await _db.rpc('vw_economy', params: {'lim': 40}));
      final ids = [for (final x in [...asList(r['rarest']), ...asList(r['common'])]) if (x is Map) '${x['card']}'];
      final v = await marketValues(ids);
      if (mounted) {
        setState(() {
          eco = r;
          market = v;
        });
      }
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        final e = eco;
        if (failed) return const Panel(child: Muted('The economy couldn\'t load. Check your connection and pull to refresh.'));
        if (e == null) return const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()));
        final rarest = [for (final x in asList(e['rarest'])) if (x is Map) Map<String, dynamic>.from(x)];
        final common = [for (final x in asList(e['common'])) if (x is Map) Map<String, dynamic>.from(x)];
        // Risers and fallers among every card the community has.
        final pool = <String>{for (final x in [...rarest, ...common]) '${x['card']}', ...CardBook(s.data).cards.keys};
        final moves = [
          for (final id in pool)
            if (cardItem(s.catalog, id).known) (id, CardEconomy.instance.change(id)),
        ]..sort((a, b) => b.$2.compareTo(a.$2));
        final risers = moves.take(10).where((x) => x.$2 > 0).toList();
        final fallers = moves.reversed.take(10).where((x) => x.$2 < 0).toList();
        Widget stat(String label, String value, IconData icon, Color c) => Container(
              height: 78,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), gradient: LinearGradient(colors: [c.withValues(alpha: 0.16), VColors.panel]), border: Border.all(color: c.withValues(alpha: 0.35))),
              child: Row(children: [
                Icon(icon, color: c),
                const SizedBox(width: 10),
                Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [Text(value, style: VText.d(20, weight: FontWeight.w900)), Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(10, color: VColors.muted, weight: FontWeight.w700))])),
              ]),
            );
        Widget card(String id, {required String line}) {
          final it = cardItem(s.catalog, id);
          final mv = market[id];
          return CollectCard(
            item: it,
            big: it.kind.startsWith('tcg:'),
            count: CardBook(s.data).count(it.id),
            onTap: () => openCardViewer(context, [it], 0),
            footer: Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(10, color: VColors.gold, weight: FontWeight.w800)),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [CoinAmount(cardPrice(s.data, it), size: 12), const SizedBox(width: 4), ValueTrend(id: id, compact: true)]),
                if (mv != null) Text('sells for ${fmt(mv)}', style: VText.b(9, color: _blue)),
              ]),
            ),
          );
        }

        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // 27.1: an even grid (2 across on phones, 5 on wide screens).
          LayoutBuilder(builder: (context, box) {
            final cols = box.maxWidth >= 900 ? 5 : box.maxWidth >= 600 ? 3 : 2;
            final w = (box.maxWidth - (cols - 1) * 8) / cols;
            return Wrap(spacing: 8, runSpacing: 8, children: [for (final t in [
            stat('COLLECTORS', fmt((e['collectors'] as num?)?.toInt() ?? 0), Icons.groups_2_outlined, _blue),
            stat('DIFFERENT CARDS', fmt((e['distinct'] as num?)?.toInt() ?? 0), Icons.style, VColors.violet),
            stat('CARDS OWNED', fmt((e['copies'] as num?)?.toInt() ?? 0), Icons.inventory_2_outlined, VColors.gold),
            stat('ON THE MARKET', fmt((e['listed'] as num?)?.toInt() ?? 0), Icons.storefront, VColors.green),
            stat('SOLD THIS WEEK', fmt((e['sales7'] as num?)?.toInt() ?? 0), Icons.trending_up, VColors.red),
          ]) SizedBox(width: w, child: t)]);
          }),
          const SizedBox(height: 8),
          const Muted('Card values move every day: a slow drift for every card, pushed up by sales this week and down by lots of copies listed. Store prices, selling and vault prices all follow them.', size: 11),
          const SizedBox(height: 14),
          // 30.0: sub-tabs for the four lists.
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final t in [
                ('rarest', 'RAREST IN THE COMMUNITY', Icons.diamond, VColors.gold),
                ('risers', 'BIGGEST RISERS TODAY', Icons.trending_up, VColors.green),
                ('fallers', 'BIGGEST FALLERS TODAY', Icons.trending_down, VColors.red),
                ('common', 'MOST COLLECTED', Icons.groups, _blue),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    avatar: Icon(t.$3, size: 16, color: sub == t.$1 ? VColors.black : t.$4),
                    label: Text(t.$2),
                    selected: sub == t.$1,
                    showCheckmark: false,
                    selectedColor: t.$4,
                    side: BorderSide(color: sub == t.$1 ? t.$4 : VColors.line),
                    labelStyle: VText.b(12, weight: FontWeight.w900, color: sub == t.$1 ? VColors.black : VColors.text),
                    onSelected: (_) => setState(() => sub = t.$1),
                  ),
                ),
            ]),
          ),
          Builder(builder: (context) {
            final (title, note, icon, color, cards, empty) = switch (sub) {
              'risers' => ('BIGGEST RISERS TODAY', 'Values that went up the most since yesterday', Icons.trending_up, VColors.green, [for (final m in risers) card(m.$1, line: 'UP ${(m.$2 * 100).toStringAsFixed(1)}% TODAY')], 'No card went up today yet.'),
              'fallers' => ('BIGGEST FALLERS TODAY', 'Values that dropped the most since yesterday', Icons.trending_down, VColors.red, [for (final m in fallers) card(m.$1, line: 'DOWN ${(m.$2.abs() * 100).toStringAsFixed(1)}% TODAY')], 'No card went down today yet.'),
              'common' => ('MOST COLLECTED', 'The cards almost everyone has', Icons.groups, _blue, [for (final c in common.where((x) => cardItem(s.catalog, '${x['card']}').known)) card('${c['card']}', line: '${c['owners']} COLLECTORS · ${c['copies']} COPIES')], 'Nobody has collected a card yet.'),
              _ => ('RAREST IN THE COMMUNITY', 'Owned by the fewest collectors', Icons.diamond, VColors.gold, [
                  for (final r in rarest.where((x) => cardItem(s.catalog, '${x['card']}').known))
                    card('${r['card']}', line: (r['owners'] as num) == 1 ? 'ONLY 1 COLLECTOR · ${r['copies']} COP${(r['copies'] as num) == 1 ? 'Y' : 'IES'}' : '${r['owners']} COLLECTORS · ${r['copies']} COPIES'),
                ], 'Nobody has collected a card yet.'),
            };
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _header(title, note, icon, color),
              if (cards.isEmpty)
                Muted(empty)
              else
                GridView.count(
                  crossAxisCount: gridCols(context, 160, min: 2),
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                  childAspectRatio: 0.58,
                  children: cards,
                ),
            ]);
          }),
          const SizedBox(height: 10),
        ]);
      });
}

/// Today's value for a card page: price, change and its last 14 days.
class CardValueLine extends StatelessWidget {
  const CardValueLine({super.key, required this.item});
  final Item item;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return ListenableBuilder(
      listenable: CardEconomy.instance,
      builder: (context, _) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Text('Value today ', style: VText.b(13, color: VColors.muted)),
        CoinAmount(cardPrice(s.data, item), size: 15),
        const SizedBox(width: 8),
        ValueTrend(id: item.id),
      ]),
    );
  }
}


// ---------------------------------------------------------------- 27.9 history

String _when(Object? iso) {
  final t = DateTime.tryParse('${iso ?? ''}')?.toLocal();
  if (t == null) return '';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
}

/// What you sold and bought on the market (kept 30 days), and the cards that
/// made you the most.
class MarketHistory extends StatefulWidget {
  const MarketHistory({super.key});
  @override
  State<MarketHistory> createState() => _MarketHistoryState();
}

class _MarketHistoryState extends State<MarketHistory> {
  String side = 'sold', view = 'list', sort = 'newest', q = '', kind = '';
  final Map<String, List<Map<String, dynamic>>> rows = {};
  bool loading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (rows.containsKey(side)) return;
    setState(() => loading = true);
    try {
      final r = _list(await _db.rpc('vw_market_history_mine', params: {'kind': side}));
      if (mounted) setState(() => rows[side] = r);
    } catch (_) {
      if (mounted) setState(() => rows[side] = const []);
    }
    if (mounted) setState(() => loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final all = rows[side];
    final ql = q.toLowerCase();
    bool keep(Map x) {
      final it = cardItem(s.catalog, '${x['card']}');
      if (kind.isNotEmpty && !(kind == 'tcg' ? it.kind.startsWith('tcg:') : it.kind == kind)) return false;
      if (ql.isNotEmpty && !('${x['name']} ${x['who']}'.toLowerCase().contains(ql))) return false;
      return true;
    }

    final list = [for (final x in all ?? const <Map<String, dynamic>>[]) if (keep(x)) x];
    final total = list.fold<int>(0, (a, x) => a + ((x['price'] as num?)?.toInt() ?? 0));
    // Revenue by card (sold) or spend by card (bought).
    final byCard = <String, (String, int, int)>{};
    for (final x in list) {
      final id = '${x['card']}';
      final p = (x['price'] as num?)?.toInt() ?? 0;
      final cur = byCard[id];
      byCard[id] = ('${x['name']}', (cur?.$2 ?? 0) + p, (cur?.$3 ?? 0) + 1);
    }
    final ranked = byCard.entries.toList();
    if (view == 'list') {
      list.sort((a, b) => switch (sort) {
            'oldest' => '${a['at']}'.compareTo('${b['at']}'),
            'high' => ((b['price'] as num?) ?? 0).compareTo((a['price'] as num?) ?? 0),
            'low' => ((a['price'] as num?) ?? 0).compareTo((b['price'] as num?) ?? 0),
            _ => '${b['at']}'.compareTo('${a['at']}'),
          });
    }
    ranked.sort((a, b) => switch (sort) {
          'low' => a.value.$2.compareTo(b.value.$2),
          'count' => b.value.$3.compareTo(a.value.$3),
          _ => b.value.$2.compareTo(a.value.$2),
        });
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 8, runSpacing: 8, children: [
        SegmentedButton<String>(
          segments: const [ButtonSegment(value: 'sold', icon: Icon(Icons.sell_outlined), label: Text('WHAT I SOLD')), ButtonSegment(value: 'bought', icon: Icon(Icons.shopping_bag_outlined), label: Text('WHAT I BOUGHT'))],
          selected: {side},
          onSelectionChanged: (v) {
            setState(() => side = v.first);
            _load();
          },
        ),
        SegmentedButton<String>(
          segments: [const ButtonSegment(value: 'list', icon: Icon(Icons.receipt_long_outlined), label: Text('HISTORY')), ButtonSegment(value: 'rank', icon: const Icon(Icons.leaderboard_outlined), label: Text(side == 'sold' ? 'TOP EARNING CARDS' : 'TOP SPENT ON'))],
          selected: {view},
          onSelectionChanged: (v) => setState(() {
            view = v.first;
            sort = view == 'rank' ? 'high' : 'newest';
          }),
        ),
      ]),
      const SizedBox(height: 10),
      // Totals.
      Container(
        padding: const EdgeInsets.all(14),
        decoration: ShapeDecoration(
          gradient: LinearGradient(colors: [(side == 'sold' ? VColors.green : _blue).withValues(alpha: 0.18), VColors.panel]),
          shape: cutShape(cut: 10, side: BorderSide(color: (side == 'sold' ? VColors.green : _blue).withValues(alpha: 0.5))),
        ),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(side == 'sold' ? 'EARNED IN 30 DAYS' : 'SPENT IN 30 DAYS', style: VText.m(9)),
              CoinAmount(total, size: 22),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('${list.length}', style: VText.d(22, weight: FontWeight.w900)),
            Text(side == 'sold' ? 'CARDS SOLD' : 'CARDS BOUGHT', style: VText.m(9)),
          ]),
        ]),
      ),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search cards or players', isDense: true), onChanged: (v) => setState(() => q = v))),
        const SizedBox(width: 8),
        PopupMenuButton<String>(
          tooltip: 'Sort',
          icon: const Icon(Icons.sort),
          initialValue: sort,
          onSelected: (v) => setState(() => sort = v),
          itemBuilder: (_) => view == 'list'
              ? const [
                  PopupMenuItem(value: 'newest', child: Text('Newest first')),
                  PopupMenuItem(value: 'oldest', child: Text('Oldest first')),
                  PopupMenuItem(value: 'high', child: Text('Highest price')),
                  PopupMenuItem(value: 'low', child: Text('Lowest price')),
                ]
              : const [
                  PopupMenuItem(value: 'high', child: Text('Most WishCoins')),
                  PopupMenuItem(value: 'low', child: Text('Fewest WishCoins')),
                  PopupMenuItem(value: 'count', child: Text('Most times')),
                ],
        ),
      ]),
      const SizedBox(height: 6),
      SizedBox(
        height: 40,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          for (final k in const [('', 'All'), ('skins', 'Skins'), ('buddies', 'Buddies'), ('playercards', 'Cards'), ('sprays', 'Sprays'), ('playertitles', 'Titles'), ('flex', 'Flex'), ('tcg', 'Card games')])
            Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text(k.$2), selected: kind == k.$1, onSelected: (_) => setState(() => kind = k.$1))),
        ]),
      ),
      const SizedBox(height: 8),
      const Muted('History is kept for 30 days.', size: 11),
      const SizedBox(height: 8),
      if (all == null || loading && all.isEmpty)
        const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
      else if (list.isEmpty)
        Panel(child: Muted(side == 'sold' ? 'Nothing sold in the last 30 days.' : 'Nothing bought in the last 30 days.'))
      else if (view == 'list')
        for (final x in list)
          _historyRow(context, s, x)
      else
        for (final (i, e) in ranked.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Material(
              color: VColors.panel,
              shape: cutShape(cut: 8, side: BorderSide(color: i < 3 ? const [VColor(0xFFFFC23D), VColor(0xFFC9D3DD), VColor(0xFFD08A4B)][i] : VColors.line)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => openCardViewer(context, [cardItem(s.catalog, e.key)], 0),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Row(children: [
                    SizedBox(width: 36, child: Text('#${i + 1}', textAlign: TextAlign.center, style: VText.d(16, weight: FontWeight.w900, color: VColors.muted))),
                    SizedBox(width: 46, height: 64, child: CollectCard(item: cardItem(s.catalog, e.key))),
                    const SizedBox(width: 10),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(e.value.$1.isEmpty ? cardItem(s.catalog, e.key).name : e.value.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w800)),
                      Text('${e.value.$3} time${e.value.$3 == 1 ? '' : 's'}', style: VText.b(11, color: VColors.muted)),
                    ])),
                    CoinAmount(e.value.$2, size: 16),
                  ]),
                ),
              ),
            ),
          ),
    ]);
  }

  Widget _historyRow(BuildContext context, AppScope s, Map x) {
    final it = cardItem(s.catalog, '${x['card']}');
    final who = '${x['who'] ?? ''}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: VColors.panel,
        shape: cutShape(cut: 8, side: const BorderSide(color: VColors.line)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openCardViewer(context, [it], 0),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(children: [
              SizedBox(width: 46, height: 64, child: CollectCard(item: it)),
              const SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${x['name'] ?? ''}'.isEmpty ? it.name : '${x['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w800)),
                InkWell(
                  onTap: who.isEmpty ? null : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CollectorProfile(username: who))),
                  child: Text('${side == 'sold' ? 'to' : 'from'} @$who', style: VText.b(12, color: _blue, weight: FontWeight.w700)),
                ),
                Text(_when(x['at']), style: VText.m(9)),
              ])),
              CoinAmount((x['price'] as num?)?.toInt() ?? 0, size: 16),
            ]),
          ),
        ),
      ),
    );
  }
}

/// The last sales on the market, live (refreshed every 10 seconds while open;
/// the feed clears itself after 20 sales).
class MarketLive extends StatefulWidget {
  const MarketLive({super.key});
  @override
  State<MarketLive> createState() => _MarketLiveState();
}

class _MarketLiveState extends State<MarketLive> {
  List<Map<String, dynamic>>? rows;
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

  Future<void> _load() async {
    try {
      final r = _list(await _db.rpc('vw_market_live_feed'));
      if (mounted) setState(() => rows = r);
    } catch (_) {
      if (mounted) setState(() => rows ??= const []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final l = rows;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: VColors.red, shape: BoxShape.circle, boxShadow: [BoxShadow(color: VColors.red.withValues(alpha: 0.7), blurRadius: 8)])),
        const SizedBox(width: 8),
        Text('LIVE SALES', style: VText.d(18, weight: FontWeight.w900)),
        const Spacer(),
        Text('${l?.length ?? 0} / 20', style: VText.m(10)),
      ]),
      const SizedBox(height: 4),
      const Muted('Every sale on the market as it happens. The feed starts over after 20 sales.', size: 11),
      const SizedBox(height: 10),
      if (l == null)
        const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
      else if (l.isEmpty)
        const Panel(child: Muted('No sales yet in this round. They show here the moment they happen.'))
      else
        for (final x in l)
          Builder(builder: (context) {
            final it = cardItem(s.catalog, '${x['card']}');
            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Material(
                color: VColors.panel,
                shape: cutShape(cut: 8, side: BorderSide(color: _blue.withValues(alpha: 0.3))),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => openCardViewer(context, [it], 0),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Row(children: [
                      SizedBox(width: 46, height: 64, child: CollectCard(item: it)),
                      const SizedBox(width: 10),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${x['name'] ?? ''}'.isEmpty ? it.name : '${x['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w800)),
                        Text('@${x['seller']} → @${x['buyer']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, color: _blue, weight: FontWeight.w700)),
                        Text(_when(x['at']), style: VText.m(9)),
                      ])),
                      CoinAmount((x['price'] as num?)?.toInt() ?? 0, size: 16),
                    ]),
                  ),
                ),
              ),
            );
          }),
    ]);
  }
}
