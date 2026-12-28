// Discover → Battle passes: every battle pass and event pass VALORANT has had,
// what each one gives (skins, buddies, cards, sprays, titles) and how much of
// it you own. The same numbers count in Insights.
import 'package:flutter/material.dart';

import '../data/catalog.dart';
import '../data/game_content.dart';
import '../data/pass_book.dart';
import '../engine/engine.dart' show fmt;
import 'cosmetics.dart';
import 'net_image.dart';
import 'skin_page.dart';
import 'theme.dart';
import 'widgets.dart';
import 'premium_tabs.dart';

/// Items of a pass that are in the catalog (ones not loaded yet are skipped).
List<Item> passItems(AppScope s, ContractDef p) => [for (final id in PassBook.instance.itemsOf(p)) if (s.catalog.item(id).known) s.catalog.item(id)];

/// Picture for a pass: its first skin, else its first card.
String passArt(List<Item> items) {
  for (final k in const ['skins', 'playercards', 'buddies', 'sprays']) {
    for (final x in items) {
      if (x.kind == k && (x.hero.isNotEmpty || x.icon.isNotEmpty)) return k == 'playercards' && x.hero.isNotEmpty ? x.hero : x.icon;
    }
  }
  return '';
}

void _ensureKinds(AppScope s) {
  for (final k in const ['buddies', 'playercards', 'sprays', 'playertitles']) {
    s.catalog.ensure(k);
  }
  s.content.ensurePasses().then((_) => PassBook.instance.set(s.content.contracts, s.catalog, agents: s.content.agentNames));
}

/// One pass as a card: art, name, owned / total and a bar.
class PassCard extends StatelessWidget {
  const PassCard({super.key, required this.pass});
  final ContractDef pass;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final items = passItems(s, pass);
    final owned = items.where((x) => s.data.owns(x.id)).length;
    final art = passArt(items);
    final event = pass.relationType == 'Event';
    final color = event ? VColors.violet : VColors.green;
    return Panel(
      padding: EdgeInsets.zero,
      accent: color,
      child: InkWell(
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PassPage(pass: pass))),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: art.isEmpty ? Icon(Icons.military_tech_outlined, color: color, size: 40) : webImage(art, fit: BoxFit.contain, cacheWidth: 400, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
            const SizedBox(height: 6),
            Text(PassBook.label(pass).toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(14, weight: FontWeight.w800)),
            Row(children: [
              Text(event ? 'EVENT PASS' : 'BATTLE PASS', style: VText.m(9, color: color)),
              const Spacer(),
              Text('${fmt(owned)} / ${fmt(items.length)}', style: VText.m(10, color: VColors.text)),
            ]),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(value: items.isEmpty ? 0 : owned / items.length, minHeight: 3, color: owned == items.length && items.isNotEmpty ? VColors.gold : color, backgroundColor: VColors.line),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Every pass, newest first, with filters for battle passes and event passes.
class BattlePassesPage extends StatefulWidget {
  const BattlePassesPage({super.key});
  @override
  State<BattlePassesPage> createState() => _BattlePassesPageState();
}

class _BattlePassesPageState extends State<BattlePassesPage> {
  String type = 'all';
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('BATTLE PASSES')),
      body: ListenableBuilder(
        listenable: PassBook.instance,
        builder: (context, _) => Live(builder: (context, s) {
          _ensureKinds(s);
          final all = PassBook.instance.passes.reversed.where((p) => type == 'all' || (type == 'event') == (p.relationType == 'Event')).toList();
          final width = MediaQuery.sizeOf(context).width;
          final cols = width > 1200 ? 5 : width > 900 ? 4 : width > 600 ? 3 : 2;
          return CustomScrollView(slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              sliver: SliverToBoxAdapter(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Muted('Every battle pass and event pass, with everything it gives and how much of it you own. Battle pass items count in Insights.', size: 12),
                  const SizedBox(height: 8),
                  Wrap(spacing: 6, children: [
                    for (final t in const [('all', 'ALL'), ('season', 'BATTLE PASSES'), ('event', 'EVENT PASSES')])
                      PremiumChip(label: Text(t.$2), selected: type == t.$1, onSelected: (_) => setState(() => type = t.$1)),
                  ]),
                ]),
              ),
            ),
            if (all.isEmpty)
              const SliverFillRemaining(child: Center(child: Muted('Loading battle passes…')))
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
                sliver: SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 0.95),
                  itemCount: all.length,
                  itemBuilder: (c, i) => PassCard(pass: all[i]),
                ),
              ),
          ]);
        }),
      ),
    );
  }
}

/// One pass: everything it gives, grouped by kind, with owned marks.
class PassPage extends StatelessWidget {
  const PassPage({super.key, required this.pass});
  final ContractDef pass;
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(PassBook.label(pass).toUpperCase())),
      body: ListenableBuilder(
        listenable: PassBook.instance,
        builder: (context, _) => Live(builder: (context, s) {
          _ensureKinds(s);
          final items = passItems(s, pass);
          final owned = items.where((x) => s.data.owns(x.id)).length;
          final width = MediaQuery.sizeOf(context).width;
          final cols = width > 1200 ? 6 : width > 900 ? 5 : width > 600 ? 4 : 2;
          const groups = [('skins', 'WEAPON SKINS'), ('buddies', 'GUN BUDDIES'), ('playercards', 'PLAYER CARDS'), ('sprays', 'SPRAYS'), ('playertitles', 'TITLES')];
          return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
            Row(children: [
              Expanded(child: StatTile('${fmt(items.length)}', 'ITEMS')),
              const SizedBox(width: 8),
              Expanded(child: StatTile('${fmt(owned)}', 'OWNED', color: VColors.green)),
              const SizedBox(width: 8),
              Expanded(child: StatTile(items.isEmpty ? '—' : '${(100 * owned / items.length).round()}%', 'COMPLETE', color: VColors.gold)),
            ]),
            const SizedBox(height: 8),
            Muted(pass.relationType == 'Event' ? 'An event pass: its rewards were only available while the event ran.' : 'A battle pass (1,000 VP for the premium track). Its skins are never sold in the store.', size: 12),
            for (final g in groups)
              if (items.any((x) => x.kind == g.$1)) ...[
                const SizedBox(height: 16),
                Text('${g.$2} · ${items.where((x) => x.kind == g.$1).length}', style: VText.d(18, weight: FontWeight.w900)),
                const SizedBox(height: 8),
                GridView.count(
                  crossAxisCount: cols,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: g.$1 == 'skins' ? 1.25 : 0.95,
                  children: [for (final x in items.where((x) => x.kind == g.$1)) CosmeticCard(item: x, onTap: () => openSkin(context, x.id))],
                ),
              ],
          ]);
        }),
      ),
    );
  }
}

/// Insights: battle pass items owned, passes completed and the closest ones.
class PassInsights extends StatelessWidget {
  const PassInsights({super.key});
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: PassBook.instance,
      builder: (context, _) => Live(builder: (context, s) {
        _ensureKinds(s);
        final passes = PassBook.instance.passes;
        if (passes.isEmpty) return const SizedBox.shrink();
        var total = 0, owned = 0, done = 0;
        final rows = <(ContractDef, int, int)>[];
        for (final p in passes) {
          final items = passItems(s, p);
          final o = items.where((x) => s.data.owns(x.id)).length;
          total += items.length;
          owned += o;
          if (items.isNotEmpty && o == items.length) done++;
          if (items.isNotEmpty) rows.add((p, o, items.length));
        }
        rows.sort((a, b) => (b.$2 / b.$3).compareTo(a.$2 / a.$3));
        return Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Eyebrow('// BATTLE PASSES'),
            Text('BATTLE PASS COLLECTION', style: VText.d(20, weight: FontWeight.w900)),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: StatTile('${fmt(owned)} / ${fmt(total)}', 'ITEMS OWNED')),
              const SizedBox(width: 8),
              Expanded(child: StatTile('$done / ${passes.length}', 'PASSES COMPLETE', color: VColors.gold)),
              const SizedBox(width: 8),
              Expanded(child: StatTile(total == 0 ? '—' : '${(100 * owned / total).round()}%', 'COMPLETION', color: VColors.green)),
            ]),
            const SizedBox(height: 8),
            CompletionBarLite(label: 'ALL BATTLE PASS ITEMS', owned: owned, total: total),
            for (final r in rows.take(5)) CompletionBarLite(label: PassBook.label(r.$1).toUpperCase(), owned: r.$2, total: r.$3, onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PassPage(pass: r.$1)))),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BattlePassesPage())), child: const Text('ALL BATTLE PASSES')),
            ),
          ]),
        );
      }),
    );
  }
}

/// A slim labelled bar (owned / total).
class CompletionBarLite extends StatelessWidget {
  const CompletionBarLite({super.key, required this.label, required this.owned, required this.total, this.onTap});
  final String label;
  final int owned, total;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(14, weight: FontWeight.w800))),
              Text('${fmt(owned)} / ${fmt(total)}', style: VText.m(10, color: VColors.text)),
            ]),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(value: total == 0 ? 0 : owned / total, minHeight: 4, color: total > 0 && owned == total ? VColors.gold : VColors.green, backgroundColor: VColors.line),
            ),
          ]),
        ),
      );
}
