// 14.0: Store draws. Draw a Daily Store or a Night Market from every skin in
// the game, with the same look and reveal as the real ones. Draws are saved
// (synced as `storeDraws`, the last 60) so you can open them again.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/app_data.dart';
import '../data/bridge.dart';
import '../data/catalog.dart';
import '../data/json_util.dart';
import '../data/store_prefs.dart';
import '../engine/engine.dart' show fmt, uid;
import 'cosmetics.dart';
import 'reveal_card.dart';
import 'skin_page.dart';
import 'store_tabs.dart' show RevealProgress, nightBanner, revealAllButton;
import 'theme.dart';
import 'widgets.dart';
import 'premium_tabs.dart';

const _editions = ['Select', 'Deluxe', 'Premium', 'Exclusive', 'Ultra'];

List<Map<String, dynamic>> storeDraws(AppData d) => [for (final x in asList(d.db['storeDraws'])) if (x is Map) Map<String, dynamic>.from(x)];
void _saveDraws(AppData d, List<Map<String, dynamic>> l) {
  d.db['storeDraws'] = l.take(60).toList();
  d.save();
}

class StoreDrawsScreen extends StatefulWidget {
  const StoreDrawsScreen({super.key, this.embedded = false});
  final bool embedded;
  @override
  State<StoreDrawsScreen> createState() => _StoreDrawsScreenState();
}

class _StoreDrawsScreenState extends State<StoreDrawsScreen> {
  String kind = 'daily', pool = 'all';
  final Set<String> editions = {..._editions};
  String? openId;

  List<Item> _pool(AppScope s) {
    final d = s.data;
    return s.catalog.kind('skins').where((x) {
      if (x.isDefault || !x.known || x.weapon.isEmpty) return false;
      if (x.edition.isEmpty || !editions.contains(x.edition.replaceAll(RegExp(r'\s*Edition$', caseSensitive: false), ''))) return false;
      final p = priceOf(d, x);
      if (p == null || p <= 0) return false;
      if (pool == 'wishlist' && !d.wishlist.contains(x.id)) return false;
      if (pool == 'notOwned' && d.owns(x.id)) return false;
      return true;
    }).toList();
  }

  void _draw(AppScope s) {
    final p = _pool(s)..shuffle();
    final n = kind == 'night' ? 6 : 4;
    if (p.length < n) {
      toast(context, 'Not enough skins match these filters for a ${kind == 'night' ? 'Night Market' : 'Daily Store'}');
      return;
    }
    final rnd = math.Random();
    // Only one skin per weapon in a draw, like the game tends to do.
    final picked = <Item>[];
    for (final x in p) {
      if (picked.any((y) => y.weapon == x.weapon)) continue;
      picked.add(x);
      if (picked.length == n) break;
    }
    if (picked.length < n) picked.addAll(p.where((x) => !picked.contains(x)).take(n - picked.length));
    final draw = {
      'id': uid(),
      'kind': kind,
      'items': [for (final x in picked) x.id],
      if (kind == 'night') 'off': [for (var i = 0; i < n; i++) 10 + rnd.nextInt(40)],
      'at': DateTime.now().toUtc().toIso8601String(),
    };
    _saveDraws(s.data, [draw, ...storeDraws(s.data)]);
    setState(() => openId = '${draw['id']}');
  }

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      s.catalog.ensure('skins');
      final draws = storeDraws(s.data);
      final open = draws.where((x) => x['id'] == openId).firstOrNull ?? (openId == null ? null : draws.firstOrNull);
      final body = ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
        Row(children: [
          Expanded(child: Text('STORE DRAWS', style: VText.d(28, weight: FontWeight.w900))),
          IconButton(tooltip: 'Filters', icon: Badge(isLabelVisible: pool != 'all' || editions.length < 5, smallSize: 8, child: const Icon(Icons.tune)), onPressed: () => _filters(s)),
        ]),
        const Muted('Draw a store from every skin in the game and reveal it card by card, just like the real one. Nothing is bought.', size: 12),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: _modeTile('daily', 'DAILY STORE', '4 offers', Icons.storefront, VColors.red)),
          const SizedBox(width: 10),
          Expanded(child: _modeTile('night', 'NIGHT MARKET', '6 discounted', Icons.nightlight_round, VColors.violet)),
        ]),
        const SizedBox(height: 10),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: kind == 'night' ? VColors.violet : VColors.red, padding: const EdgeInsets.symmetric(vertical: 16)),
          onPressed: s.catalog.kind('skins').isEmpty ? null : () => _draw(s),
          icon: const Icon(Icons.casino_outlined),
          label: Text(kind == 'night' ? 'DRAW A NIGHT MARKET' : 'DRAW A DAILY STORE'),
        ),
        const SizedBox(height: 4),
        Center(child: Muted('${_pool(s).length} skins in the draw${pool == 'all' ? '' : pool == 'wishlist' ? ' (your wishlist)' : ' (not owned)'}', size: 11)),
        if (open != null) ...[const SizedBox(height: 16), _DrawView(draw: open)],
        if (draws.isNotEmpty) ...[
          const SizedBox(height: 20),
          Row(children: [
            Expanded(child: Text('YOUR DRAWS · ${draws.length}', style: VText.m(10))),
            TextButton(
              onPressed: () async {
                if (await confirm(context, title: 'CLEAR YOUR DRAWS?', message: 'Removes every saved draw.', ok: 'CLEAR', danger: true)) {
                  _saveDraws(s.data, []);
                  setState(() => openId = null);
                }
              },
              child: const Text('CLEAR'),
            ),
          ]),
          ..._stats(s, draws),
          const SizedBox(height: 8),
          for (final d in draws.take(30)) _historyRow(s, d),
        ],
      ]);
      if (widget.embedded) return body;
      return Scaffold(appBar: AppBar(title: const Text('STORE DRAWS')), body: body);
    });
  }

  Widget _modeTile(String k, String t, String sub, IconData icon, Color c) => Material(
        color: kind == k ? c.withValues(alpha: 0.18) : VColors.panel,
        shape: cutShape(cut: 10, side: BorderSide(color: kind == k ? c : VColors.line, width: kind == k ? 2 : 1)),
        child: InkWell(
          onTap: () => setState(() => kind = k),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Icon(icon, color: c),
              const SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t, style: VText.d(16, weight: FontWeight.w900)),
                Text(sub, style: VText.m(9)),
              ])),
            ]),
          ),
        ),
      );

  num _value(AppScope s, Map d) {
    final items = [for (final x in asList(d['items'])) '$x'];
    final off = [for (final x in asList(d['off'])) (x as num?) ?? 0];
    num t = 0;
    for (var i = 0; i < items.length; i++) {
      final p = priceOf(s.data, s.catalog.item(items[i])) ?? 0;
      t += i < off.length ? (p * (100 - off[i]) / 100).round() : p;
    }
    return t;
  }

  List<Widget> _stats(AppScope s, List<Map<String, dynamic>> draws) {
    final best = draws.reduce((a, b) => _value(s, a) >= _value(s, b) ? a : b);
    final wished = draws.fold<int>(0, (n, d) => n + asList(d['items']).where((x) => s.data.wishlist.contains('$x')).length);
    final night = draws.where((d) => d['kind'] == 'night').length;
    Widget stat(String v, String k) => Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(v, style: VText.d(20, weight: FontWeight.w900)), Text(k, style: VText.m(8))]));
    return [
      Panel(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          stat('${draws.length - night} / $night', 'DAILY / NIGHT'),
          stat('${fmt(_value(s, best))} VP', 'BIGGEST DRAW'),
          stat('$wished', 'WISHLIST HITS'),
        ]),
      ),
    ];
  }

  Widget _historyRow(AppScope s, Map<String, dynamic> d) {
    final items = [for (final x in asList(d['items'])) s.catalog.item('$x')];
    final night = d['kind'] == 'night';
    final on = d['id'] == openId;
    final t = DateTime.tryParse('${d['at']}')?.toLocal();
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: on ? (night ? VColors.violet : VColors.red).withValues(alpha: 0.12) : VColors.panel,
        shape: cutShape(cut: 8, side: BorderSide(color: on ? (night ? VColors.violet : VColors.red) : VColors.line)),
        child: InkWell(
          onTap: () => setState(() => openId = '${d['id']}'),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(children: [
              Icon(night ? Icons.nightlight_round : Icons.storefront, size: 18, color: night ? VColors.violet : VColors.red),
              const SizedBox(width: 8),
              for (final it in items.take(6)) Padding(padding: const EdgeInsets.only(right: 4), child: SizedBox(width: 40, height: 22, child: Art(it, height: 22))),
              const Spacer(),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text('${fmt(_value(s, d))} VP', style: VText.b(12, weight: FontWeight.w800, color: VColors.gold)),
                if (t != null) Text('${t.day}/${t.month} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}', style: VText.m(8)),
              ]),
            ]),
          ),
        ),
      ),
    );
  }

  Future<void> _filters(AppScope s) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: VColors.panel,
      builder: (c) => StatefulBuilder(
        builder: (c, setS) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('WHAT CAN BE DRAWN', style: VText.d(20, weight: FontWeight.w900)),
              const SizedBox(height: 10),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final x in const [('all', 'Every skin'), ('wishlist', 'My wishlist'), ('notOwned', 'Not owned')])
                  PremiumChip(label: Text(x.$2), selected: pool == x.$1, onSelected: (_) {
                    setS(() {});
                    setState(() => pool = x.$1);
                  }),
              ]),
              const SizedBox(height: 12),
              Text('EDITIONS', style: VText.m(10)),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final e in _editions)
                  PremiumChip(label: Text(e), selected: editions.contains(e), onSelected: (v) {
                    setS(() {});
                    setState(() => v ? editions.add(e) : (editions.length > 1 ? editions.remove(e) : null));
                  }),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

/// One draw, shown like the real store: face-down cards to reveal one by one.
class _DrawView extends StatelessWidget {
  const _DrawView({required this.draw});
  final Map<String, dynamic> draw;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return ListenableBuilder(
      listenable: StorePrefs.instance,
      builder: (context, _) {
        final night = draw['kind'] == 'night';
        final items = [for (final x in asList(draw['items'])) '$x'];
        final off = [for (final x in asList(draw['off'])) (x as num?)?.toInt() ?? 0];
        final scope = 'draw:${draw['id']}';
        final keys = [for (var i = 0; i < items.length; i++) '$i'];
        final sp = StorePrefs.instance;
        final revealed = keys.where((k) => sp.isRevealed(scope, k)).length;
        num full = 0, pay = 0;
        for (var i = 0; i < items.length; i++) {
          final p = priceOf(s.data, s.catalog.item(items[i])) ?? 0;
          full += p;
          pay += night && i < off.length ? (p * (100 - off[i]) / 100).round() : p;
        }
        final w = MediaQuery.sizeOf(context).width;
        final color = night ? VColors.violet : VColors.red;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (night)
            nightBanner(title: 'NIGHT MARKET', sub: 'A drawn Night Market · six discounted offers', stats: [
              ('YOU PAY', '${fmt(pay)} VP'),
              ('YOU SAVE', '${fmt(full - pay)} VP'),
              ('REVEALED', '$revealed / ${keys.length}'),
            ])
          else
            Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('DRAWN STORE', style: VText.m(10)),
                Text('DAILY STORE', style: VText.d(28, weight: FontWeight.w900)),
              ])),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text('TOTAL', style: VText.m(9)),
                Text('${fmt(full)} VP', style: VText.d(20, color: VColors.gold, weight: FontWeight.w800)),
              ]),
            ]),
          const SizedBox(height: 10),
          Row(children: [
            if (revealed < keys.length)
              revealAllButton(() => revealAll(scope, keys))
            else
              OutlinedButton.icon(onPressed: () => sp.hideAgain(scope), icon: const Icon(Icons.replay, size: 16), label: const Text('HIDE AGAIN')),
          ]),
          const SizedBox(height: 8),
          RevealProgress(scope: scope, keys: keys, color: color),
          const SizedBox(height: 10),
          GridView.count(
            crossAxisCount: night ? (w >= 700 ? 3 : 2) : (w >= 900 ? 4 : 2),
            shrinkWrap: true,
            clipBehavior: Clip.none,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            childAspectRatio: night ? 0.62 : 0.72,
            children: [
              for (var i = 0; i < items.length; i++)
                Builder(builder: (context) {
                  final it = s.catalog.item(items[i]);
                  final p = priceOf(s.data, it) ?? 0;
                  final price = night && i < off.length ? (p * (100 - off[i]) / 100).round() : p;
                  final wished = s.data.wishlist.contains(it.id);
                  final face = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Expanded(
                      child: CosmeticCard(
                        item: it,
                        priceOverride: '${fmt(price)} VP',
                        onTap: () => openSkin(context, it.id),
                        badges: [if (night && i < off.length) TagChip('−${off[i]}%', color: VColors.violet, filled: true)],
                      ),
                    ),
                    if (night) Text('was ${fmt(p)} VP', textAlign: TextAlign.center, style: VText.b(11, color: VColors.muted).copyWith(decoration: TextDecoration.lineThrough)),
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      if (s.data.owns(it.id))
                        const Padding(padding: EdgeInsets.all(8), child: Badge2('Owned', VColors.green, small: true))
                      else
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: wished ? 'Remove from wishlist' : 'Add to wishlist',
                          icon: Icon(wished ? Icons.favorite : Icons.favorite_border, size: 18, color: wished ? VColors.red : VColors.muted),
                          onPressed: () => s.data.toggle('wishlist', it.id),
                        ),
                    ]),
                  ]);
                  return RevealCard(scope: scope, cardKey: '$i', item: it, night: night, minHeight: 0, queue: keys, child: face);
                }),
            ],
          ),
        ]);
      },
    );
  }
}
