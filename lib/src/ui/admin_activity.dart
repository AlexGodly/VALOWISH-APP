// VALOWISH 42.0, Admin: what people are doing, what admins changed, and the
// market with everyone's WishCoins. All of it is read from what is already
// there when an admin looks; only the last 300 things admins did are written down.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/json_util.dart';
import '../data/tcg_book.dart' show cardItem;
import '../engine/engine.dart' show fmt;
import 'card_deck.dart' show DeckTitle;
import 'card_shop.dart' show CoinAmount;
import 'net_image.dart';
import 'notices_screen.dart' show agoText;
import 'person.dart' show openPerson;
import 'premium_tabs.dart';
import 'profile_parts.dart' show ProfileRows, ProfileTile, TileGrid;
import 'theme.dart';
import 'vw_badges.dart' show BadgeDefs;
import 'widgets.dart';

SupabaseClient get _db => Supabase.instance.client;
String _err(Object e) => e is PostgrestException ? e.message : 'That didn\'t go through. Check your connection and try again.';
int _n(Object? v) => (v as num?)?.toInt() ?? 0;

/// Bars over some days: how many people joined, how many cards were sold.
class DayBars extends StatelessWidget {
  const DayBars(this.days, {super.key, this.color = VColors.red, this.height = 92, required this.what});
  final List<int> days;
  final Color color;
  final double height;

  /// 'joined', 'sold'.
  final String what;
  @override
  Widget build(BuildContext context) {
    final most = days.fold(1, (m, x) => x > m ? x : m), today = DateTime.now();
    String day(int i) {
      final d = today.subtract(Duration(days: days.length - 1 - i));
      return '${d.day}/${d.month}';
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        height: height,
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (final (i, n) in days.indexed)
            Expanded(
              child: Tooltip(
                message: '${day(i)}: $n $what',
                child: Container(
                  height: n == 0 ? 3 : 8 + (height - 8) * n / most,
                  margin: EdgeInsets.only(right: i == days.length - 1 ? 0 : 3),
                  decoration: BoxDecoration(
                    color: n == 0 ? VColors.line : null,
                    gradient: n == 0 ? null : LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [color, color.withValues(alpha: 0.35)]),
                  ),
                ),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 6),
      Row(children: [Expanded(child: Text(day(0), style: VText.b(12, color: VColors.muted))), Text('Most in a day: $most', style: VText.b(12, color: VColors.muted)), Expanded(child: Text('Today', textAlign: TextAlign.end, style: VText.b(12, color: VColors.muted)))]),
    ]);
  }
}

/// What people do and what admins did, newest first.
class ActivityAdminTab extends StatefulWidget {
  const ActivityAdminTab({super.key});
  @override
  State<ActivityAdminTab> createState() => _ActivityAdminTabState();
}

class _ActivityAdminTabState extends State<ActivityAdminTab> {
  String tab = 'people', kind = '', q = '';
  List<Map>? feed, log;
  String? error;

  static const kinds = {
    'join': ('New users', Icons.person_add_alt, VColors.green),
    'code': ('Codes', Icons.redeem, VColors.violet),
    'claim': ('Drops', Icons.campaign_outlined, VColors.gold),
    'badge': ('Badges', Icons.military_tech_outlined, VColors.amber),
    'sale': ('Market buys', Icons.shopping_bag_outlined, VColor(0xFF4FB8E8)),
    'list': ('Listings', Icons.sell_outlined, VColor(0xFF4FB8E8)),
  };

  @override
  void initState() {
    super.initState();
    BadgeDefs.instance.load();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await _db.rpc(tab == 'people' ? 'vw_admin_feed' : 'vw_admin_logs');
      if (!mounted) return;
      final l = [for (final x in asList(r)) if (x is Map) x];
      setState(() {
        tab == 'people' ? feed = l : log = l;
        error = null;
      });
    } catch (e) {
      if (mounted) setState(() => error = _err(e));
    }
  }

  String _say(Map x) => switch ('${x['k']}') {
        'join' => 'joined VALOWISH',
        'code' => 'redeemed ${x['t']}',
        'claim' => 'claimed "${x['t']}"',
        'badge' => 'got the badge ${BadgeDefs.instance.nameOf('${x['t']}')}',
        'sale' => 'bought ${x['t']} for ${fmt(_n(x['n']))} WishCoins',
        _ => 'is selling ${x['t']} for ${fmt(_n(x['n']))} WishCoins',
      };

  @override
  Widget build(BuildContext context) {
    final people = tab == 'people', all = people ? feed : log, ql = q.trim().toLowerCase();
    final l = [
      for (final x in all ?? const <Map>[])
        if ((kind.isEmpty || !people || x['k'] == kind) && (ql.isEmpty || (people ? '${x['u']} ${_say(x)}' : '${x['by']} ${x['what']}').toLowerCase().contains(ql))) x,
    ];
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 60), children: [
        PremiumTabs(
          const [PTab('people', 'What people do', Icons.groups_outlined), PTab('admins', 'What admins did', Icons.admin_panel_settings_outlined)],
          value: tab,
          sub: true,
          onChanged: (v) {
            setState(() {
              tab = v;
              q = '';
            });
            _load();
          },
        ),
        const SizedBox(height: 10),
        TextField(key: ValueKey(tab), onChanged: (v) => setState(() => q = v), decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: people ? 'Search a user, a code, a card' : 'Search what was changed', isDense: true)),
        if (people) ...[
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              PremiumChip(label: const Text('Everything'), selected: kind.isEmpty, onSelected: (_) => setState(() => kind = '')),
              for (final e in kinds.entries)
                Padding(padding: const EdgeInsets.only(left: 7), child: PremiumChip(avatar: Icon(e.value.$2), label: Text(e.value.$1), selected: kind == e.key, selectedColor: e.value.$3, onSelected: (_) => setState(() => kind = kind == e.key ? '' : e.key))),
            ]),
          ),
        ],
        const SizedBox(height: 14),
        if (error != null) Panel(accent: VColors.red, child: Row(children: [Expanded(child: Text(error!)), TextButton(onPressed: _load, child: const Text('TRY AGAIN'))]))
        else if (all == null) const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))
        else if (l.isEmpty) Padding(padding: const EdgeInsets.all(26), child: Center(child: Muted(all.isNotEmpty ? 'Nothing matches.' : people ? 'Nothing happened yet.' : 'Nothing yet. From version 42 on, what admins change is written down here.')))
        else
          ProfileRows([
            for (final x in l)
              InkWell(
                onTap: () => openPerson(context, '${people ? x['u'] : x['by']}'),
                child: Row(children: [
                  Icon(people ? kinds['${x['k']}']?.$2 ?? Icons.circle : Icons.admin_panel_settings_outlined, size: 22, color: people ? kinds['${x['k']}']?.$3 ?? VColors.muted : VColors.red),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Text.rich(TextSpan(children: [
                      TextSpan(text: '@${people ? x['u'] : x['by']}  ', style: VText.b(14, weight: FontWeight.w900)),
                      TextSpan(text: people ? _say(x) : '${x['what']}', style: VText.b(14)),
                    ])),
                  ),
                  const SizedBox(width: 10),
                  Text(agoText(DateTime.tryParse('${x['at']}')?.toLocal() ?? DateTime.now()), style: VText.b(12.5, color: VColors.muted)),
                ]),
              ),
          ]),
      ]),
    );
  }
}

/// WishCoins, sales, and every card on the market.
class MarketAdminTab extends StatefulWidget {
  const MarketAdminTab({super.key});
  @override
  State<MarketAdminTab> createState() => _MarketAdminTabState();
}

class _MarketAdminTabState extends State<MarketAdminTab> {
  Map? c;
  List<Map>? l;
  int total = 0;
  String q = '', sort = 'new';
  String? error;
  Timer? _soon;
  int _req = 0;

  @override
  void initState() {
    super.initState();
    _load();
    _list();
  }

  @override
  void dispose() {
    _soon?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await _db.rpc('vw_admin_coins');
      if (mounted) setState(() => c = asMap(r));
    } catch (e) {
      if (mounted) setState(() => error = _err(e));
    }
  }

  Future<void> _list({bool more = false}) async {
    final n = ++_req;
    try {
      final r = asMap(await _db.rpc('vw_admin_listings', params: {'q': q.trim(), 'sort': sort, 'lim': 40, 'off': more ? l?.length ?? 0 : 0}));
      if (!mounted || n != _req) return;
      setState(() {
        final got = [for (final x in asList(r['l'])) if (x is Map) x];
        l = more ? [...?l, ...got] : got;
        total = _n(r['n']);
      });
    } catch (e) {
      if (mounted && n == _req) {
        setState(() {
          l ??= const [];
          error = _err(e);
        });
      }
    }
  }

  Future<void> _down(Map x) async {
    final why = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('Take down ${'${x['name']}'.toUpperCase()}?'),
        content: SizedBox(
          width: 400,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('The card goes back to @${x['u']} with a message.', style: VText.b(14)),
            const SizedBox(height: 12),
            TextField(controller: why, maxLength: 120, decoration: const InputDecoration(labelText: 'Why (they see it)')),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('CANCEL')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('TAKE IT DOWN'))],
      ),
    );
    final text = why.text;
    why.dispose();
    if (ok != true) return;
    try {
      await _db.rpc('vw_admin_unlist', params: {'listing': x['id'], 'why': text});
      if (!mounted) return;
      setState(() {
        l?.remove(x);
        total--;
      });
      toast(context, 'Taken down. @${x['u']} has the card back.');
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context), top = [for (final x in asList(c?['top'])) asMap(x)];
    String say(String k) => c == null ? '…' : fmt(_n(c![k]));
    return RefreshIndicator(
      onRefresh: () => Future.wait([_load(), _list()]),
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 60), children: [
        if (error != null) Panel(accent: VColors.red, child: Text(error!)),
        const DeckTitle('WISHCOINS', icon: Icons.toll, color: VColors.gold),
        TileGrid([
          ProfileTile('All WishCoins', ProfileTile.number(say('total')), icon: Icons.toll, color: VColors.gold),
          ProfileTile('Players with some', ProfileTile.number(say('holders')), icon: Icons.people_outline, color: VColors.gold),
          ProfileTile('Half have more than', ProfileTile.number(say('half')), icon: Icons.balance, color: VColors.gold),
          ProfileTile('Moved in 7 days', ProfileTile.number(say('moved')), icon: Icons.swap_horiz, color: const VColor(0xFF4FB8E8)),
        ], phone: 2, tablet: 4, wide: 4),
        const SizedBox(height: 14),
        LayoutBuilder(builder: (context, box) {
          final a = Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Richest players', style: VText.d(18, weight: FontWeight.w900)),
              const SizedBox(height: 6),
              if (top.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Muted('Nobody yet.')),
              for (final (i, x) in top.indexed)
                InkWell(
                  onTap: () => openPerson(context, '${x['u']}'),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(children: [
                      SizedBox(width: 28, child: Text('${i + 1}', style: VText.d(17, weight: FontWeight.w900, color: i < 3 ? VColors.gold : VColors.muted))),
                      Expanded(child: Text('@${x['u']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w700))),
                      CoinAmount(_n(x['c']), size: 14),
                    ]),
                  ),
                ),
            ]),
          );
          final b = Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Cards sold in 14 days', style: VText.d(18, weight: FontWeight.w900)),
              const SizedBox(height: 12),
              DayBars([for (final x in asList(c?['days'])) _n(x)], color: const VColor(0xFF4FB8E8), what: 'sold', height: 130),
              const SizedBox(height: 12),
              Text('${say('sales')} sold in 7 days, ${say('listed')} for sale now for ${say('asked')} WishCoins together.', style: VText.b(13.5, color: VColors.muted)),
            ]),
          );
          if (box.maxWidth < 760) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [b, const SizedBox(height: 10), a]);
          return IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(child: a), const SizedBox(width: 10), Expanded(child: b)]));
        }),
        const SizedBox(height: 22),
        DeckTitle('FOR SALE NOW', icon: Icons.storefront, color: const VColor(0xFF4FB8E8), sub: l == null ? '' : '${fmt(total)} listing${total == 1 ? '' : 's'}. Take one down and its seller gets the card back.'),
        TextField(
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search a card or a seller', isDense: true),
          onChanged: (v) {
            q = v;
            _soon?.cancel();
            _soon = Timer(const Duration(milliseconds: 450), _list);
          },
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 7, children: [
          for (final (k, t) in const [('new', 'Newest'), ('price', 'Most WishCoins'), ('cheap', 'Fewest WishCoins')])
            PremiumChip(
              label: Text(t),
              selected: sort == k,
              onSelected: (_) {
                setState(() => sort = k);
                _list();
              },
            ),
        ]),
        const SizedBox(height: 12),
        if (l == null)
          const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))
        else if (l!.isEmpty)
          const Padding(padding: EdgeInsets.all(26), child: Center(child: Muted('Nothing for sale matches.')))
        else
          ProfileRows([
            for (final x in l!)
              Row(children: [
                SizedBox(width: 74, height: 46, child: Builder(builder: (_) {
                  final it = cardItem(s.catalog, '${x['card']}');
                  return it.icon.isEmpty ? const Icon(Icons.style_outlined, color: VColors.muted) : webImage(it.icon, fit: BoxFit.contain);
                })),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${x['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(14.5, weight: FontWeight.w800)),
                    Text('@${x['u']}, ${agoText(DateTime.tryParse('${x['at']}')?.toLocal() ?? DateTime.now())}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, color: VColors.muted)),
                  ]),
                ),
                CoinAmount(_n(x['price']), size: 15),
                IconButton(tooltip: 'Take it down', onPressed: () => _down(x), icon: const Icon(Icons.remove_shopping_cart_outlined, size: 20, color: VColors.red)),
              ]),
          ]),
        if (l != null && l!.length < total) Padding(padding: const EdgeInsets.only(top: 12), child: OutlinedButton(onPressed: () => _list(more: true), child: Text('Show more (${fmt(total - l!.length)} left)'))),
      ]),
    );
  }
}
