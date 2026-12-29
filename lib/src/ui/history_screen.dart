import 'package:flutter/material.dart';

import '../data/bridge.dart';
import '../engine/engine.dart' show fmt, kVerdicts;
import 'cosmetics.dart';
import 'skin_sheets.dart';
import 'theme.dart';
import 'widgets.dart';
import 'premium_tabs.dart';

/// Store reviews on its own page (Daily Store menu → Store reviews).
class StoreHistoryScreen extends StatelessWidget {
  const StoreHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('STORE REVIEWS')), body: const StoreReviewsView());
}

/// Store → Store reviews: every store you opened, day by day, with VALOWISH's
/// call on each offer, what you bought (mark it here) and whether you
/// reviewed the day, next to your track record.
class StoreReviewsView extends StatefulWidget {
  const StoreReviewsView({super.key});
  @override
  State<StoreReviewsView> createState() => _StoreReviewsViewState();
}

class _StoreReviewsViewState extends State<StoreReviewsView> {
  String status = 'all'; // all · reviewed · open · bought
  String store = 'all'; // all · daily · night · accessories
  final Set<String> closed = {};

  static const _stores = [
    ('all', 'ALL', Icons.dashboard_outlined, VColors.text),
    ('daily', 'DAILY STORE', Icons.storefront, VColors.red),
    ('night', 'NIGHT MARKET', Icons.nightlight_round, VColors.violet),
    ('accessories', 'ACCESSORIES', Icons.style_outlined, VColors.gold),
  ];

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final d = s.data;
      final checks = d.storeChecks;
      final purchases = d.purchases;
      Map<String, dynamic>? boughtFrom(String date, String id) {
        for (final r in purchases) {
          if (r['itemId'] == id && r['storeDate'] == date) return r;
        }
        return null;
      }

      List<String> daily(Map c) => (c['items'] as List? ?? const []).whereType<String>().where((x) => x.isNotEmpty).toList();
      List<Map<String, dynamic>> part(Map c, String k) => [for (final e in (c[k] as List? ?? const []).whereType<Map>()) Map<String, dynamic>.from(e)];
      int boughtOn(Map c) => [
            ...daily(c),
            for (final e in part(c, 'night')) '${e['id']}',
            for (final e in part(c, 'accessories')) '${e['id']}',
          ].where((id) => boughtFrom('${c['date']}', id) != null).length;

      // Track record over every reviewed day.
      var followed = 0, missed = 0, against = 0, calls = 0;
      for (final c in checks) {
        final recs = c['recs'];
        if (recs is! Map) continue;
        for (final id in daily(c)) {
          final rec = recs[id], good = rec == 'buy' || rec == 'high', b = boughtFrom('${c['date']}', id) != null;
          if (good) calls++;
          if (good && b) {
            followed++;
          } else if (good) {
            missed++;
          } else if (b) {
            against++;
          }
        }
      }
      final reviewed = checks.where((c) => c['reviewed'] != null).length;
      final followRate = calls == 0 ? null : followed / calls;

      final shown = checks.where((c) {
        if (status == 'reviewed' && c['reviewed'] == null) return false;
        if (status == 'open' && c['reviewed'] != null) return false;
        if (status == 'bought' && boughtOn(c) == 0) return false;
        if (store == 'daily' && daily(c).isEmpty) return false;
        if (store == 'night' && part(c, 'night').isEmpty) return false;
        if (store == 'accessories' && part(c, 'accessories').isEmpty) return false;
        return true;
      }).toList();
      final wide = MediaQuery.sizeOf(context).width >= 760;

      Widget stat(String value, String label, Color color) => Expanded(
            child: Container(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 9, side: BorderSide(color: color.withValues(alpha: 0.5)))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: VText.d(24, weight: FontWeight.w900, color: color))),
                Text(label, maxLines: 2, style: VText.m(8)),
              ]),
            ),
          );

      // One offer: art, name, edition, price, VALOWISH's call and BOUGHT IT.
      Widget offer(Map<String, dynamic> c, String id, String section, Map<String, dynamic>? e) {
        final it = s.catalog.item(id);
        final kc = (e?['kc'] as num?) ?? 0;
        final paid = (e?['price'] as num?);
        final rec = section == 'daily' && c['recs'] is Map ? (c['recs'] as Map)[id] as String? : null;
        final good = rec == 'buy' || rec == 'high';
        final record = boughtFrom('${c['date']}', id);
        final bought = record != null;
        final v = rec == null ? null : kVerdicts[rec];
        final col = itemColor(it);
        Future<void> buy() async {
          final price = paid ?? priceOf(d, it) ?? 0;
          if (d.owns(id)) {
            d.logOwnedPurchase(id, it.name, price, '${c['date']}', kc: kc, source: section);
            toast(context, 'Purchase recorded (VP unchanged: you already owned it)');
            return;
          }
          if (kc == 0 && d.vp < price &&
              !await confirm(context, title: 'VP BALANCE LOW', ok: 'BUY ANYWAY',
                  message: '${it.name} costs ${vpText(price)} and your tracked balance is ${vpText(d.vp)}. Record the purchase anyway?')) {
            return;
          }
          d.confirmPurchase(id, it.name, price, storeDate: '${c['date']}', kc: kc, source: section);
          if (context.mounted) toast(context, 'Purchased ${it.name}');
        }

        Future<void> undo() async {
          final ok = await confirm(context, title: 'UNDO THIS PURCHASE?', ok: 'UNDO PURCHASE',
              message: 'Takes it out of your Locker, adds the VP back and puts it back on the lists it was on.');
          if (ok) d.revertPurchase('${record!['id']}');
        }

        return Container(
          decoration: ShapeDecoration(
            shape: cutShape(cut: 10, side: BorderSide(color: bought ? VColors.green : col.withValues(alpha: 0.45), width: bought ? 1.5 : 1)),
            gradient: LinearGradient(colors: [Color.alphaBlend(col.withValues(alpha: 0.14), VColors.panel), VColors.panel2]),
          ),
          padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            InkWell(
              onTap: () => showSkin(context, id),
              child: Row(children: [
                SizedBox(width: 92, height: 42, child: Art(it, height: 42)),
                const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(it.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    EditionChip(it, size: 9),
                    kc > 0 ? Text('${fmt(kc)} KC', style: VText.d(12, color: VColors.gold)) : VpText(paid != null ? vpText(paid) : priceLabel(d, it), size: 12, color: VColors.gold),
                    if (e?['off'] != null) Text('−${e!['off']}%', style: VText.m(10, color: VColors.violet)),
                  ]),
                ])),
              ]),
            ),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(
                child: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  if (v != null) Badge2(v.label, Color(v.color), small: true),
                  if (bought && rec != null) Text(good ? 'FOLLOWED THE CALL' : 'AGAINST THE CALL', style: VText.m(8, color: good ? VColors.green : VColors.red)),
                  if (!bought && good) Text('SKIPPED A BUY CALL', style: VText.m(8, color: VColors.red)),
                ]),
              ),
              bought
                  ? InkWell(onTap: record['id'] == null ? null : undo, child: const Badge2('✓ BOUGHT', VColors.green, small: true))
                  : OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        foregroundColor: VColors.red,
                        side: const BorderSide(color: VColors.red),
                      ),
                      onPressed: buy,
                      icon: const Icon(Icons.shopping_bag_outlined, size: 16),
                      label: const Text('BOUGHT IT'),
                    ),
            ]),
          ]),
        );
      }

      // Two columns on wide screens, one on phones; tiles keep their natural height.
      Widget grid(List<Widget> tiles) => LayoutBuilder(builder: (context, box) {
            final cols = box.maxWidth >= 700 ? 2 : 1;
            final w = (box.maxWidth - 6 * (cols - 1)) / cols;
            return Wrap(spacing: 6, runSpacing: 6, children: [for (final t in tiles) SizedBox(width: w, child: t)]);
          });

      Widget day(Map<String, dynamic> c) {
        final date = '${c['date']}';
        final dt = DateTime.tryParse('${date}T12:00:00');
        final open = !closed.contains(date);
        final done = c['reviewed'] != null;
        final n = boughtOn(c);
        final offers = daily(c).length + part(c, 'night').length + part(c, 'accessories').length;
        const wd = ['MONDAY', 'TUESDAY', 'WEDNESDAY', 'THURSDAY', 'FRIDAY', 'SATURDAY', 'SUNDAY'];
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Container(
            decoration: ShapeDecoration(
              color: VColors.panel,
              shape: cutShape(cut: 14, side: BorderSide(color: done ? VColors.green.withValues(alpha: 0.5) : VColors.line)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              InkWell(
                onTap: () => setState(() => open ? closed.add(date) : closed.remove(date)),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                  child: Row(children: [
                    Container(width: 4, height: 40, color: done ? VColors.green : VColors.red),
                    const SizedBox(width: 10),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (dt != null) Text(wd[dt.weekday - 1], style: VText.m(9, color: done ? VColors.green : VColors.red)),
                      Text(date, style: VText.d(22, weight: FontWeight.w900)),
                      Text([
                        '$offers OFFER${offers == 1 ? '' : 'S'}',
                        if (n > 0) '$n BOUGHT',
                        if (done && c['preset'] != null) 'RULES: ${'${c['preset']}'.toUpperCase()}',
                      ].join(' · '), style: VText.m(9)),
                    ])),
                    done
                        ? OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(foregroundColor: VColors.green, side: const BorderSide(color: VColors.green), visualDensity: VisualDensity.compact),
                            onPressed: () => d.toggleReviewedOn(date, const {}, ''),
                            icon: const Icon(Icons.task_alt, size: 16),
                            label: const Text('REVIEWED'),
                          )
                        : FilledButton.icon(
                            style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                            onPressed: () {
                              final ev = runEngine(d, s.catalog, daily(c));
                              d.toggleReviewedOn(date, {for (final r in ev.results) r.id: r.verdict}, d.activePreset['name'] as String);
                            },
                            icon: const Icon(Icons.task_alt, size: 16),
                            label: const Text('MARK REVIEWED'),
                          ),
                    Icon(open ? Icons.expand_less : Icons.expand_more, color: VColors.muted),
                  ]),
                ),
              ),
              if (open)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if ((store == 'all' || store == 'daily') && daily(c).isNotEmpty) ...[
                      _section('DAILY STORE', VColors.red, Icons.storefront),
                      grid([for (final id in daily(c)) offer(c, id, 'daily', null)]),
                    ],
                    if ((store == 'all' || store == 'night') && part(c, 'night').isNotEmpty) ...[
                      _section('NIGHT MARKET', VColors.violet, Icons.nightlight_round),
                      grid([for (final e in part(c, 'night')) offer(c, '${e['id']}', 'night', e)]),
                    ],
                    if ((store == 'all' || store == 'accessories') && part(c, 'accessories').isNotEmpty) ...[
                      _section('ACCESSORIES', VColors.gold, Icons.style_outlined),
                      grid([for (final e in part(c, 'accessories')) offer(c, '${e['id']}', 'accessories', e)]),
                    ],
                  ]),
                ),
            ]),
          ),
        );
      }

      return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
        Row(children: [
          Text('// ', style: VText.m(11, color: VColors.red)),
          Expanded(child: Text('STORE REVIEWS', style: VText.d(24, weight: FontWeight.w900))),
          if (shown.isNotEmpty)
            TextButton(
              onPressed: () => setState(() => closed.length >= shown.length / 2 ? closed.clear() : closed.addAll([for (final c in shown) '${c['date']}'])),
              child: Text(closed.length >= shown.length / 2 ? 'OPEN ALL' : 'CLOSE ALL'),
            ),
        ]),
        const Muted('Each store you opened, with VALOWISH\'s call on every offer. Mark what you bought and review the day to keep your track record.', size: 11),
        const SizedBox(height: 10),
        Text('YOUR TRACK RECORD', style: VText.m(10, color: VColors.text)),
        const SizedBox(height: 6),
        Row(children: [
          stat('$followed', 'RECOMMENDED & BOUGHT', VColors.green),
          const SizedBox(width: 6),
          stat('$missed', 'RECOMMENDED, NOT BOUGHT', VColors.red),
          const SizedBox(width: 6),
          stat('$against', 'BOUGHT WITHOUT A BUY CALL', VColors.gold),
          if (wide) ...[const SizedBox(width: 6), stat('$reviewed / ${checks.length}', 'DAYS REVIEWED', VColors.text)],
        ]),
        if (followRate != null) ...[
          const SizedBox(height: 8),
          Row(children: [
            Text('BUY CALLS FOLLOWED ${(followRate * 100).round()}%', style: VText.m(9, color: VColors.text)),
            const SizedBox(width: 8),
            Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(2), child: LinearProgressIndicator(value: followRate, minHeight: 6, backgroundColor: VColors.line, color: VColors.green))),
          ]),
        ],
        const SizedBox(height: 12),
        Row(children: [
          for (var i = 0; i < _stores.length; i++) ...[
            if (i > 0) const SizedBox(width: 5),
            Expanded(
              child: InkWell(
                onTap: () => setState(() => store = _stores[i].$1),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6),
                  decoration: ShapeDecoration(
                    color: store == _stores[i].$1 ? _stores[i].$4.withValues(alpha: 0.16) : VColors.panel,
                    shape: cutShape(cut: 7, side: BorderSide(color: store == _stores[i].$1 ? _stores[i].$4 : VColors.line, width: store == _stores[i].$1 ? 1.5 : 1)),
                  ),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(_stores[i].$3, size: 16, color: store == _stores[i].$1 ? _stores[i].$4 : VColors.muted),
                    FittedBox(fit: BoxFit.scaleDown, child: Text(_stores[i].$2, style: VText.d(11, weight: FontWeight.w900, color: store == _stores[i].$1 ? VColors.text : VColors.muted))),
                  ]),
                ),
              ),
            ),
          ],
        ]),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 4, children: [
          for (final f in [('all', 'All days'), ('open', 'Not reviewed'), ('reviewed', 'Reviewed'), ('bought', 'With purchases')])
            PremiumChip(label: Text(f.$2), selected: status == f.$1, showCheckmark: false, onSelected: (_) => setState(() => status = f.$1)),
        ]),
        const SizedBox(height: 10),
        if (checks.isEmpty)
          const Panel(child: Muted('No stores yet. Each day you open your Daily Store, it shows up here to review.'))
        else if (shown.isEmpty)
          const Panel(child: Muted('No days match these filters.')),
        for (final c in shown.take(120)) day(c),
        const Muted('Store rotations are random: VALOWISH doesn\'t predict when a skin comes back. Every purchase, with undo: Store → Purchases.', size: 10),
      ]);
    });
  }
}

Widget _section(String title, Color color, IconData icon) => Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 6),
      child: Row(children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 6),
        Text(title, style: VText.m(10, color: color)),
        const SizedBox(width: 8),
        Expanded(child: Container(height: 1, color: color.withValues(alpha: 0.3))),
      ]),
    );
