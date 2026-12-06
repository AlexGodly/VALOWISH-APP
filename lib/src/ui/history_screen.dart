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
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Text('${c['date']}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                  const SizedBox(width: 10),
                  Expanded(child: Muted(c['reviewed'] != null ? 'REVIEWED${c['preset'] != null ? ' · ${c['preset']}' : ''}' : 'NOT REVIEWED', size: 10)),
                  // Any past store can be marked reviewed (or not), not only today's.
                  c['reviewed'] != null
                      ? TextButton.icon(
                          onPressed: () => d.toggleReviewedOn('${c['date']}', const {}, ''),
                          icon: const Icon(Icons.task_alt, size: 16, color: VColors.green),
                          label: const Text('REVIEWED'),
                        )
                      : OutlinedButton.icon(
                          onPressed: () {
                            final items = (c['items'] as List? ?? const []).whereType<String>().toList();
                            final ev = runEngine(d, s.catalog, items);
                            d.toggleReviewedOn('${c['date']}', {for (final r in ev.results) r.id: r.verdict}, d.activePreset['name'] as String);
                          },
                          icon: const Icon(Icons.task_alt, size: 16),
                          label: const Text('MARK REVIEWED'),
                        ),
                ]),
                const SizedBox(height: 6),
                for (final id in (c['items'] as List? ?? const []).whereType<String>().where((x) => x.isNotEmpty))
                  Builder(builder: (context) {
                    final it = s.catalog.item(id);
                    final rec = c['recs'] is Map ? (c['recs'] as Map)[id] as String? : null;
                    final good = rec == 'buy' || rec == 'high';
                    final bought = boughtFrom('${c['date']}', id) != null;
                    final v = rec == null ? null : kVerdicts[rec];
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 4, children: [
                        InkWell(
                          onTap: () => showSkin(context, id),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            SizedBox(width: 96, height: 40, child: Art(it, height: 40)),
                            const SizedBox(width: 8),
                            Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                              Text(it.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                              Row(mainAxisSize: MainAxisSize.min, children: [EditionChip(it, size: 9), const SizedBox(width: 6), Text(priceLabel(d, it), style: VText.m(10))]),
                            ]),
                          ]),
                        ),
                        if (v != null) Badge2(v.label, Color(v.color), small: true) else const Muted('—', size: 11),
                        if (bought) ...[
                          const Badge2('✓ BOUGHT', Color(0xFF508A87), small: true),
                          if (rec != null)
                            Text(good ? 'followed' : 'against the call',
                                style: TextStyle(fontSize: 11, color: good ? const Color(0xFF6FD27C) : const Color(0xFFFF7B84))),
                        ] else ...[
                          if (good) const Text('skipped a buy call', style: TextStyle(fontSize: 11, color: Color(0xFFFF7B84))),
                          TextButton(
                            onPressed: () async {
                              final price = priceOf(d, it) ?? 0;
                              if (d.owned.contains(id)) {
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
                            },
                            child: const Text('I BOUGHT THIS'),
                          ),
                        ],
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
