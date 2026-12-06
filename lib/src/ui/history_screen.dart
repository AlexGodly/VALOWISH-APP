import 'package:flutter/material.dart';

import '../data/bridge.dart';
import '../engine/engine.dart' show kVerdicts;
import 'cosmetics.dart';
import 'skin_sheets.dart';
import 'theme.dart';
import 'widgets.dart';

/// Past stores: what was recommended next to what you actually bought.
class StoreHistoryScreen extends StatelessWidget {
  const StoreHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('STORE HISTORY')),
      body: Live(builder: (context, s) {
        final d = s.data;
        final checks = d.storeChecks;
        final purchases = d.purchases;
        Map<String, dynamic>? boughtFrom(String date, String id) {
          for (final r in purchases) {
            if (r['itemId'] == id && r['storeDate'] == date) return r;
          }
          return null;
        }

        var followed = 0, missed = 0, against = 0;
        for (final c in checks) {
          final recs = c['recs'];
          if (recs is! Map) continue;
          for (final id in (c['items'] as List? ?? const []).whereType<String>().where((x) => x.isNotEmpty)) {
            final rec = recs[id], good = rec == 'buy' || rec == 'high', b = boughtFrom('${c['date']}', id) != null;
            if (good && b) {
              followed++;
            } else if (good) {
              missed++;
            } else if (b) {
              against++;
            }
          }
        }
        Widget stat(int n, String label) => Expanded(
              child: Panel(padding: const EdgeInsets.all(10), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('$n', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
                Muted(label, size: 9),
              ])),
            );
        return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 40), children: [
          const Eyebrow('recommendations vs. what you did'),
          const SizedBox(height: 8),
          Row(children: [
            stat(followed, 'RECOMMENDED & BOUGHT'),
            const SizedBox(width: 6),
            stat(missed, 'RECOMMENDED, NOT BOUGHT'),
            const SizedBox(width: 6),
            stat(against, 'BOUGHT WITHOUT A BUY CALL'),
          ]),
          const SizedBox(height: 6),
          const Muted('Recommendations are saved when you mark a store as reviewed or buy from it. Store rotations are random — VALOWISH doesn\'t predict when a skin comes back.', size: 11),
          const SizedBox(height: 16),
          Eyebrow('previous stores · ${checks.length}'),
          const SizedBox(height: 8),
          if (checks.isEmpty) const Muted('No stores logged yet.'),
          for (final c in checks) ...[
            Panel(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                // One status per day: a single button that shows it and toggles it.
                Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${c['date']}', style: VText.d(20, weight: FontWeight.w900)),
                    if (c['reviewed'] != null && c['preset'] != null) Text('Rules: ${c['preset']}', style: VText.m(10)),
                  ])),
                  c['reviewed'] != null
                      ? OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(foregroundColor: VColors.green, side: const BorderSide(color: VColors.green), visualDensity: VisualDensity.compact),
                          onPressed: () => d.toggleReviewedOn('${c['date']}', const {}, ''),
                          icon: const Icon(Icons.task_alt, size: 16),
                          label: const Text('REVIEWED'),
                        )
                      : OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                          onPressed: () {
                            final items = (c['items'] as List? ?? const []).whereType<String>().toList();
                            final ev = runEngine(d, s.catalog, items);
                            d.toggleReviewedOn('${c['date']}', {for (final r in ev.results) r.id: r.verdict}, d.activePreset['name'] as String);
                          },
                          icon: const Icon(Icons.task_alt, size: 16),
                          label: const Text('MARK REVIEWED'),
                        ),
                ]),
                const SizedBox(height: 4),
                for (final id in (c['items'] as List? ?? const []).whereType<String>().where((x) => x.isNotEmpty))
                  Builder(builder: (context) {
                    final it = s.catalog.item(id);
                    final rec = c['recs'] is Map ? (c['recs'] as Map)[id] as String? : null;
                    final good = rec == 'buy' || rec == 'high';
                    final record = boughtFrom('${c['date']}', id);
                    final bought = record != null;
                    final v = rec == null ? null : kVerdicts[rec];
                    Future<void> buy() async {
                      final price = priceOf(d, it) ?? 0;
                      if (d.owns(id)) {
                        d.logOwnedPurchase(id, it.name, price, '${c['date']}');
                        toast(context, 'Purchase recorded (VP unchanged — you already owned it)');
                        return;
                      }
                      if (d.vp < price &&
                          !await confirm(context, title: 'VP BALANCE LOW', ok: 'BUY ANYWAY',
                              message: '${it.name} costs ${vpText(price)} and your tracked balance is ${vpText(d.vp)}. Record the purchase anyway?')) {
                        return;
                      }
                      d.confirmPurchase(id, it.name, price, storeDate: '${c['date']}');
                      if (context.mounted) toast(context, 'Purchased ${it.name}');
                    }

                    Future<void> undo() async {
                      final ok = await confirm(context, title: 'UNDO THIS PURCHASE?', ok: 'UNDO PURCHASE',
                          message: 'Takes it out of your Locker, adds the VP back and puts it back on the lists it was on.');
                      if (ok) d.revertPurchase('${record!['id']}');
                    }

                    return Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: const BoxDecoration(border: Border(top: BorderSide(color: VColors.line))),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        InkWell(
                          onTap: () => showSkin(context, id),
                          child: Row(children: [
                            SizedBox(width: 88, height: 40, child: Art(it, height: 40)),
                            const SizedBox(width: 10),
                            // Long names wrap inside the card instead of running off it.
                            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(it.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(15, weight: FontWeight.w700)),
                              const SizedBox(height: 2),
                              Row(children: [
                                EditionChip(it, size: 9),
                                const SizedBox(width: 8),
                                Flexible(child: VpText(priceLabel(d, it), size: 12, color: VColors.gold)),
                              ]),
                            ])),
                            const SizedBox(width: 8),
                            bought
                                ? InkWell(
                                    onTap: record!['id'] == null ? null : undo,
                                    child: const Badge2('✓ BOUGHT', VColors.green, small: true),
                                  )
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
                        ),
                        if (v != null || (bought && rec != null) || (!bought && good))
                          Padding(
                            padding: const EdgeInsets.only(top: 6, left: 98),
                            child: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                              if (v != null) Badge2(v.label, Color(v.color), small: true),
                              if (bought && rec != null)
                                Text(good ? 'followed the call' : 'against the call', style: VText.b(11, color: good ? VColors.green : VColors.red)),
                              if (!bought && good) Text('skipped a buy call', style: VText.b(11, color: VColors.red)),
                            ]),
                          ),
                      ]),
                    );
                  }),
              ]),
            ),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 4),
          const Center(child: Text('Full purchase list with undo: Profile tab', style: TextStyle(color: VColors.muted, fontSize: 11))),
        ]);
      }),
    );
  }
}
