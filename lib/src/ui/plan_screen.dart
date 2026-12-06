import 'package:flutter/material.dart';

import '../data/bridge.dart';
import '../engine/engine.dart' show fmt;
import 'collection_tools.dart';
import 'theme.dart';
import 'widgets.dart';

/// Your VP and how far it goes down your Priority list.
class PlanScreen extends StatelessWidget {
  const PlanScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final d = s.data;
      final targets = [...d.priority, ...d.wishlist.where((i) => !d.priority.contains(i))]
          .where((i) => !i.contains(':') && !d.owned.contains(i))
          .toList();
      num running = 0;
      var affordable = 0;
      final rows = <Widget>[];
      for (var i = 0; i < targets.length; i++) {
        final it = s.catalog.item(targets[i]);
        final p = priceOf(d, it) ?? 0;
        running += p;
        final ok = d.vp > 0 && running <= d.vp;
        if (ok) affordable = i + 1;
        if (i < 30) {
          rows.add(Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Panel(
              accent: ok ? const Color(0xFF3FA34D) : null,
              padding: const EdgeInsets.all(8),
              child: Row(children: [
                SizedBox(width: 34, child: Text('#${i + 1}', style: const TextStyle(fontWeight: FontWeight.w900, color: VColors.red))),
                SizedBox(width: 76, child: Art(it, height: 32)),
                const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(it.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
                  Muted('${vpText(p)} · ${fmt(running)} VP total so far', size: 11),
                ])),
                if (ok) const Icon(Icons.check, color: Color(0xFF6FD27C), size: 18),
              ]),
            ),
          ));
        }
      }
      return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
        const ScreenTitle('Plan', eyebrow: 'purchase planner'),
        Panel(
          child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Muted('TRACKED BALANCE', size: 10),
              VpText(vpText(d.vp), size: 38, color: VColors.gold),
              Muted(d.vp <= 0
                  ? 'Enter your VP to see what you can afford.'
                  : affordable == 0
                      ? 'Not enough for your #1 yet.'
                      : 'Covers your top $affordable target${affordable == 1 ? '' : 's'}.'),
            ])),
            FilledButton(
              onPressed: () async {
                final v = await askText(context, title: 'VP BALANCE', initial: d.vp > 0 ? fmt(d.vp).replaceAll(',', '') : '', number: true, hint: 'e.g. 4250');
                if (v == null) return;
                final n = num.tryParse(v.replaceAll(',', '').trim());
                if (n == null || n < 0) {
                  if (context.mounted) toast(context, 'Enter a valid VP balance');
                  return;
                }
                d.setVp(n);
              },
              child: const Text('EDIT'),
            ),
          ]),
        ),
        const SizedBox(height: 16),
        Muted('Order: your Priority list first, then the rest of your Wishlist. ${targets.length} skin${targets.length == 1 ? '' : 's'} to get · ${vpText(running)} in total.'),
        const SizedBox(height: 10),
        if (rows.isEmpty) const Muted('Add skins to your Wishlist or Priority in Collection.') else ...rows,
        if (targets.length > 30) Muted('…and ${targets.length - 30} more.'),
        const SizedBox(height: 16),
        const GoalsPanel(),
        const SizedBox(height: 12),
        const BundleReservePanel(),
      ]);
    });
  }
}
