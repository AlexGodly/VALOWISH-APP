// Esports: Champions, VCT events and team capsules — skins, bundles, cards,
// buddies, sprays and titles, with owned counts. The website's Esports page.
import 'package:flutter/material.dart';

import '../data/esports.dart';
import 'cosmetics.dart';
import 'insights.dart';
import 'skin_page.dart';
import 'theme.dart';
import 'widgets.dart';

void openEsports(BuildContext context) => Navigator.of(context).push(MaterialPageRoute(
      settings: const RouteSettings(name: 'Esports'),
      builder: (_) => const EsportsScreen(),
    ));

class EsportsScreen extends StatefulWidget {
  const EsportsScreen({super.key, this.embedded = false});
  /// Shown as a Discover tab (no back button, the dock stays reachable).
  final bool embedded;
  @override
  State<EsportsScreen> createState() => _EsportsScreenState();
}

class _EsportsScreenState extends State<EsportsScreen> {
  final Set<String> open = {};
  final BrowserPrefs prefs = BrowserPrefs();
  String q = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final c = AppScope.of(context).catalog;
      for (final k in kCompletionKinds) {
        c.ensure(k.$1).then((_) {
          if (mounted) setState(() {});
        }).catchError((_) {});
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final d = s.data;
      final groups = esportsGroups([for (final k in kCompletionKinds) ...s.catalog.kind(k.$1)])
          .where((g) => q.isEmpty || g.name.toLowerCase().contains(q) || g.items.any((x) => x.name.toLowerCase().contains(q)))
          .toList();
      final all = [for (final g in groups) ...g.items];
      final owned = all.where((x) => d.owns(x.id)).length;
      final loading = kCompletionKinds.any((k) => s.catalog.kind(k.$1).isEmpty);
      final names = {for (final k in kCompletionKinds) k.$1: k.$2.toUpperCase()};
      return Scaffold(
        appBar: AppBar(primary: !widget.embedded, automaticallyImplyLeading: !widget.embedded, title: const Text('ESPORTS')),
        body: CustomScrollView(slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Muted('Champions, VCT events and team capsules: skins, bundles, cards, buddies, sprays and titles.', size: 12),
                const SizedBox(height: 10),
                TextField(
                  decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search a team, event or item', isDense: true),
                  onChanged: (v) => setState(() => q = v.trim().toLowerCase()),
                ),
                const SizedBox(height: 10),
                if (all.isNotEmpty)
                  Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    CompletionBar(label: 'ALL ESPORTS ITEMS', owned: owned, total: all.length),
                    const Muted('Esports items are recognised by their names (Champions, VCT, team names), so a few may be missing or misgrouped.', size: 11),
                  ])),
                if (loading) const Padding(padding: EdgeInsets.all(12), child: Center(child: Muted('Loading the catalog…'))),
                if (!loading && groups.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: Muted('No esports items found.'))),
              ]),
            ),
          ),
          for (final g in groups) ...[
            SliverToBoxAdapter(child: _head(g, names, d.owns)),
            if (open.contains(g.name)) ...browserSlivers(context, items: g.items, prefs: prefs, onTap: (x) => openSkin(context, x.id), padding: const EdgeInsets.fromLTRB(12, 4, 12, 12)),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 120)),
        ]),
      );
    });
  }

  Widget _head(EsportsGroup g, Map<String, String> names, bool Function(String) owns) {
    final isOpen = open.contains(g.name);
    final got = g.items.where((x) => owns(x.id)).length;
    final kinds = <String, int>{};
    for (final x in g.items) {
      kinds[x.kind] = (kinds[x.kind] ?? 0) + 1;
    }
    final m = Milestone(got, g.items.length);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      child: Material(
        color: VColors.panel,
        shape: RoundedRectangleBorder(side: BorderSide(color: isOpen ? VColors.red.withValues(alpha: 0.6) : VColors.line), borderRadius: BorderRadius.circular(4)),
        child: InkWell(
          onTap: () => setState(() => isOpen ? open.remove(g.name) : open.add(g.name)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Icon(isOpen ? Icons.expand_more : Icons.chevron_right, color: VColors.muted),
                const SizedBox(width: 4),
                Expanded(child: Text(g.name.toUpperCase(), style: VText.d(17, weight: FontWeight.w900))),
                if (m.reached > 0) ...[MilestoneBadge(m.reached, mini: true), const SizedBox(width: 8)],
                Text('$got / ${g.items.length}', style: VText.m(11, color: VColors.text)),
              ]),
              Padding(
                padding: const EdgeInsets.only(left: 28, top: 2),
                child: Text(kinds.entries.map((e) => '${e.value} ${names[e.key] ?? e.key.toUpperCase()}').join(' · '), style: VText.m(9)),
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(value: g.items.isEmpty ? 0 : got / g.items.length, minHeight: 4, color: m.reached == 100 ? VColors.gold : VColors.red, backgroundColor: VColors.line),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
