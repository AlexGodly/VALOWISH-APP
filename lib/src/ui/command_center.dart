// Command Center: your collection at a glance at the top of Discover — the
// website's home (stats, next acquisition, recent activity, completion).
import 'package:flutter/material.dart';

import '../data/bridge.dart';
import '../engine/engine.dart' show fmt;
import 'activity_history.dart';
import 'insights.dart';
import 'plan_screen.dart' show planJump;
import 'shell_tabs.dart';
import 'skin_page.dart';
import 'theme.dart';
import 'widgets.dart';

class CommandCenter extends StatelessWidget {
  const CommandCenter({super.key});
  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final d = s.data;
      final wide = MediaQuery.sizeOf(context).width >= 840;
      final stats = [('WISHLIST', d.wishlist.length), ('LOCKER', d.owned.length), ('PRIORITY', d.priority.length), ('FAVORITES', d.favorites.length)];
      final next = d.priority.where((id) => !d.owns(id)).firstOrNull;
      final nextItem = next == null ? null : s.catalog.item(next);
      final recent = d.history.take(3).toList();
      Widget statTile((String, int) e) => Panel(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(e.$1, style: VText.m(9)),
              Text(fmt(e.$2), style: VText.d(26, weight: FontWeight.w900)),
              Text('TRACKED ITEMS', style: VText.m(8)),
            ]),
          );
      final nextPanel = Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Eyebrow('// NEXT OPERATION'),
          Text('YOUR NEXT ACQUISITION', style: VText.d(18, weight: FontWeight.w900)),
          const SizedBox(height: 8),
          if (nextItem == null)
            const Muted('No priority targets yet. Start building your dream arsenal.', size: 12)
          else
            InkWell(
              onTap: () => openSkin(context, nextItem.id),
              child: Row(children: [
                SizedBox(width: 90, height: 40, child: Art(nextItem, height: 40)),
                const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(nextItem.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w800)),
                  Text('PRIORITY #${d.priority.indexOf(nextItem.id) + 1} · ${priceLabel(d, nextItem)}', style: VText.m(10)),
                ])),
              ]),
            ),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            OutlinedButton.icon(onPressed: () {
              collectionJump.value = 'priority';
              shellGo.value = 3;
            }, icon: const Icon(Icons.format_list_numbered, size: 18), label: const Text('OPEN PRIORITY')),
            OutlinedButton.icon(onPressed: () {
              planJump.value = (tab: 'simulator', need: null);
              shellGo.value = 5;
            }, icon: const Icon(Icons.science_outlined, size: 18), label: const Text('BUYING SIMULATOR')),
          ]),
        ]),
      );
      final recentPanel = Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Eyebrow('// SYSTEM ACTIVITY'),
          Text('RECENT OPERATIONS', style: VText.d(18, weight: FontWeight.w900)),
          const SizedBox(height: 6),
          if (recent.isEmpty) const Muted('Your activity log is empty.', size: 12),
          for (final h in recent)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                Expanded(child: Text('${h['label'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w700))),
                Text('${DateTime.tryParse('${h['time']}')?.toLocal() ?? ''}'.split(' ').first, style: VText.m(9)),
              ]),
            ),
          const SizedBox(height: 6),
          Align(alignment: Alignment.centerLeft, child: OutlinedButton.icon(onPressed: () => openActivityHistory(context), icon: const Icon(Icons.history, size: 18), label: const Text('VIEW HISTORY'))),
        ]),
      );
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Expanded(child: Eyebrow('01 / COLLECTION INTELLIGENCE')),
          Text('LIVE PERSONAL STATS', style: VText.m(9)),
        ]),
        const SizedBox(height: 6),
        if (wide)
          Row(children: [for (final (i, e) in stats.indexed) ...[if (i > 0) const SizedBox(width: 8), Expanded(child: statTile(e))]])
        else
          Column(children: [
            Row(children: [Expanded(child: statTile(stats[0])), const SizedBox(width: 8), Expanded(child: statTile(stats[1]))]),
            const SizedBox(height: 8),
            Row(children: [Expanded(child: statTile(stats[2])), const SizedBox(width: 8), Expanded(child: statTile(stats[3]))]),
          ]),
        const SizedBox(height: 10),
        if (wide)
          IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(child: nextPanel), const SizedBox(width: 10), Expanded(child: recentPanel)]))
        else ...[nextPanel, const SizedBox(height: 10), recentPanel],
        const SizedBox(height: 10),
        HomeCompletion(onOpen: () {
          planJump.value = (tab: 'insights', need: null);
          shellGo.value = 5;
        }),
      ]);
    });
  }
}
