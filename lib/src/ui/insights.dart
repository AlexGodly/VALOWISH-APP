// Insights: collection completion (per category, weapon type and weapon, with
// an edition filter and milestones) and wishlist progress — the same numbers
// and settings as the website's Insights page (preferences.completionView).
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/app_data.dart';
import '../data/catalog.dart';
import '../data/json_util.dart';
import '../engine/engine.dart' show fmt;
import 'cosmetics.dart';
import 'skin_page.dart';
import 'theme.dart';
import 'widgets.dart';
import 'net_image.dart';
import 'bundle_page.dart' show ownsBundle;
import 'premium_tabs.dart';

const kMilestones = [10, 25, 50, 75, 100];

/// The categories counted in completion, in the website's order.
const kCompletionKinds = [
  ('skins', 'Weapon Skins'),
  ('bundles', 'Bundles'),
  ('playercards', 'Player Cards'),
  ('playertitles', 'Player Titles'),
  ('buddies', 'Gun Buddies'),
  ('sprays', 'Sprays'),
  ('flex', 'Flexes'),
];

class Milestone {
  Milestone(int owned, int total)
      : pct = total == 0 ? 0 : owned / total * 100,
        reached = 0,
        next = null,
        need = 0 {
    reached = kMilestones.where((m) => pct >= m).fold(0, (a, b) => b);
    next = kMilestones.where((m) => pct < m).firstOrNull;
    need = next == null || total == 0 ? 0 : math.max(1, (next! * total / 100 - 1e-9).ceil() - owned);
  }
  final double pct;
  int reached;
  int? next;
  int need;
}

String pctLabel(int owned, int total) {
  if (total == 0) return '0%';
  final p = owned / total * 100;
  return p > 0 && p < 1 ? '${p.toStringAsFixed(1)}%' : '${p.floor()}%';
}

/// The website's completionView preferences: edition filter, free standard skins.
class CompletionPrefs {
  CompletionPrefs(this.editions, this.includeDefaults);
  final List<String> editions;
  final bool includeDefaults;
  static CompletionPrefs of(AppData d) {
    final v = asMap(asMap(d.db['preferences'])['completionView']);
    return CompletionPrefs([for (final e in asList(v['editions'])) '$e'], v['includeDefaults'] == true);
  }

  void save(AppData d, {List<String>? editions, bool? includeDefaults}) {
    final prefs = asMap(d.db['preferences']);
    prefs['completionView'] = {
      ...asMap(prefs['completionView']),
      'editions': editions ?? this.editions,
      'includeDefaults': includeDefaults ?? this.includeDefaults,
    };
    d.db['preferences'] = prefs;
    d.save();
  }
}

class WeaponRow {
  WeaponRow(this.weapon, this.owned, this.total);
  final Weapon weapon;
  final int owned, total;
}

class TypeRow {
  TypeRow(this.key, this.label, this.weapons);
  final String key, label;
  final List<WeaponRow> weapons;
  int get owned => weapons.fold(0, (a, w) => a + w.owned);
  int get total => weapons.fold(0, (a, w) => a + w.total);
}

/// Edition name of a skin as the website filters it ("Unknown Edition" when unclassified).
String editionKey(Item x) => x.editionInfo?.name ?? (x.edition.isEmpty ? 'Unknown Edition' : x.edition);

/// Weapon-skin completion, grouped by weapon type, like the website's skinCompletion.
(List<TypeRow>, int, int) skinCompletion(AppData d, Catalog c, CompletionPrefs p) {
  final useDefaults = p.includeDefaults && p.editions.isEmpty;
  final byWeapon = <String, (int, int)>{};
  final hasDefault = <String>{};
  for (final x in c.kind('skins')) {
    if (x.isDefault) {
      hasDefault.add(x.weapon);
      continue;
    }
    if (p.editions.isNotEmpty && !p.editions.contains(editionKey(x))) continue;
    final r = byWeapon[x.weapon] ?? (0, 0);
    byWeapon[x.weapon] = (r.$1 + (d.owns(x.id) ? 1 : 0), r.$2 + 1);
  }
  if (useDefaults) {
    for (final w in hasDefault) {
      final r = byWeapon[w] ?? (0, 0);
      byWeapon[w] = (r.$1 + 1, r.$2 + 1);
    }
  }
  final weapons = [...c.weaponList]..sort((a, b) => a.order.compareTo(b.order));
  final types = <TypeRow>[];
  for (final key in kCategoryNames.keys) {
    final rows = [
      for (final w in weapons.where((w) => w.category == key))
        if ((byWeapon[w.name]?.$2 ?? 0) > 0) WeaponRow(w, byWeapon[w.name]!.$1, byWeapon[w.name]!.$2),
    ];
    if (rows.isNotEmpty) types.add(TypeRow(key, kCategoryNames[key]!.toUpperCase(), rows));
  }
  return (types, types.fold(0, (a, t) => a + t.owned), types.fold(0, (a, t) => a + t.total));
}

class MilestoneBadge extends StatelessWidget {
  const MilestoneBadge(this.reached, {super.key, this.mini = false});
  final int reached;
  final bool mini;
  @override
  Widget build(BuildContext context) {
    if (reached == 0) return const SizedBox.shrink();
    final c = switch (reached) { 100 => VColors.gold, 75 => const VColor(0xFFF5955B), 50 => const VColor(0xFFD1548D), 25 => const VColor(0xFF009587), _ => const VColor(0xFF5A9FE2) };
    return Container(
      padding: EdgeInsets.symmetric(horizontal: mini ? 6 : 8, vertical: mini ? 1 : 3),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.16), border: Border.all(color: c), borderRadius: BorderRadius.circular(3)),
      child: Text(reached == 100 ? (mini ? '★' : '★ COMPLETE') : (mini ? '$reached%' : '$reached% MILESTONE'), style: VText.m(mini ? 9 : 10, color: c)),
    );
  }
}

/// One completion bar: label, owned / total, %, milestone ticks and the next milestone.
class CompletionBar extends StatelessWidget {
  const CompletionBar({super.key, required this.label, required this.owned, required this.total, this.compact = false, this.icon = '', this.onTap});
  final String label, icon;
  final int owned, total;
  final bool compact;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final m = Milestone(owned, total);
    final done = m.reached == 100;
    final body = Padding(
      padding: EdgeInsets.symmetric(vertical: compact ? 5 : 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          if (icon.isNotEmpty) ...[
            SizedBox(width: 46, height: 16, child: webImage(icon, fit: BoxFit.contain, color: VColors.text, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
            const SizedBox(width: 8),
          ],
          Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(compact ? 10 : 11, color: VColors.text))),
          Text('${fmt(owned)} / ${fmt(total)}', style: VText.m(10)),
          const SizedBox(width: 6),
          Text(pctLabel(owned, total), style: VText.d(compact ? 13 : 15, color: done ? VColors.gold : VColors.red)),
        ]),
        const SizedBox(height: 5),
        LayoutBuilder(builder: (context, box) {
          return SizedBox(
            height: compact ? 6 : 9,
            child: Stack(children: [
              Positioned.fill(child: Container(decoration: BoxDecoration(color: VColors.line, borderRadius: BorderRadius.circular(2)))),
              FractionallySizedBox(
                widthFactor: (m.pct / 100).clamp(0, 1).toDouble(),
                child: Container(decoration: BoxDecoration(color: done ? VColors.gold : VColors.red, borderRadius: BorderRadius.circular(2))),
              ),
              for (final t in kMilestones.take(kMilestones.length - 1))
                Positioned(
                  left: box.maxWidth * t / 100 - 1,
                  top: 0,
                  bottom: 0,
                  child: Container(width: 2, color: m.pct >= t ? VColors.white.withValues(alpha: 0.7) : VColors.bg),
                ),
            ]),
          );
        }),
        if (!compact) ...[
          const SizedBox(height: 6),
          Row(children: [
            MilestoneBadge(m.reached),
            if (m.reached > 0) const SizedBox(width: 8),
            Expanded(
              child: Text(
                total == 0 ? 'Catalog loading…' : m.next != null ? '${fmt(m.need)} more for ${m.next}%' : 'Every item owned',
                style: VText.m(10),
              ),
            ),
          ]),
        ],
      ]),
    );
    return onTap == null ? body : InkWell(onTap: onTap, borderRadius: BorderRadius.circular(4), child: body);
  }
}

/// Skins you don't own yet, for a weapon or a whole weapon type ("browse missing").
class MissingSkinsScreen extends StatefulWidget {
  const MissingSkinsScreen({super.key, required this.title, required this.weapons});
  final String title;
  final Set<String> weapons;
  @override
  State<MissingSkinsScreen> createState() => _MissingSkinsScreenState();
}

class _MissingSkinsScreenState extends State<MissingSkinsScreen> {
  final BrowserPrefs prefs = BrowserPrefs();
  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final d = s.data;
      final cp = CompletionPrefs.of(d);
      final items = s.catalog
          .kind('skins')
          .where((x) => !x.isDefault && widget.weapons.contains(x.weapon) && !d.owns(x.id) && (cp.editions.isEmpty || cp.editions.contains(editionKey(x))))
          .toList();
      final shown = applyBrowser(items, prefs, d, weaponOrder: s.catalog.weapons);
      return Scaffold(
        appBar: AppBar(title: Text('MISSING · ${widget.title}'), actions: [
          IconButton(
            tooltip: 'Sort & filter',
            icon: const Icon(Icons.tune),
            onPressed: () async {
              await showFilterSheet(context, prefs, s.catalog.weaponList.where((w) => widget.weapons.contains(w.name)).toList());
              if (mounted) setState(() {});
            },
          ),
        ]),
        body: shown.isEmpty
            ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Muted('You own every skin here.')))
            : CustomScrollView(slivers: [
                SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 0), child: Muted('${shown.length} skins you don\'t own yet', size: 12))),
                ...browserSlivers(context, items: shown, prefs: prefs, onTap: (x) => openSkin(context, x.id)),
              ]),
      );
    });
  }
}

void openMissing(BuildContext context, String title, Set<String> weapons) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => MissingSkinsScreen(title: title, weapons: weapons)));

/// Collection completion: categories, then weapon skins by type and weapon.
class CompletionSection extends StatefulWidget {
  const CompletionSection({super.key});
  @override
  State<CompletionSection> createState() => _CompletionSectionState();
}

class _CompletionSectionState extends State<CompletionSection> {
  final Set<String> open = {};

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
      final p = CompletionPrefs.of(d);
      final (types, owned, total) = skinCompletion(d, s.catalog, p);
      final allEditions = {for (final x in s.catalog.kind('skins')) if (!x.isDefault) editionKey(x)}.toList()
        ..sort((a, b) => (editionNamed(a)?.rank ?? 9).compareTo(editionNamed(b)?.rank ?? 9));
      final (_, plainOwned, plainTotal) = skinCompletion(d, s.catalog, CompletionPrefs(const [], p.includeDefaults));
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Eyebrow('// COLLECTION COMPLETION'),
            Text('HOW MUCH OF VALORANT YOU OWN', style: VText.d(20, weight: FontWeight.w900)),
            const SizedBox(height: 4),
            const Muted('Owned items in your Locker compared with everything in the current catalog. Totals update by themselves when Riot adds new cosmetics.', size: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Count free standard skins'),
              value: p.includeDefaults,
              onChanged: (v) => p.save(d, includeDefaults: v),
            ),
            for (final k in kCompletionKinds)
              Builder(builder: (context) {
                if (k.$1 == 'skins') return CompletionBar(label: k.$2.toUpperCase(), owned: plainOwned, total: plainTotal);
                final items = s.catalog.kind(k.$1);
                // Bundles count when you own them (or all their skins).
                final owned = k.$1 == 'bundles' ? items.where((x) => ownsBundle(s, x)).length : items.where((x) => d.owns(x.id)).length;
                return CompletionBar(label: k.$2.toUpperCase(), owned: owned, total: items.length);
              }),
          ]),
        ),
        const SizedBox(height: 12),
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Eyebrow('// WEAPON SKINS'),
            Text('COMPLETION BY WEAPON TYPE', style: VText.d(20, weight: FontWeight.w900)),
            const SizedBox(height: 4),
            const Muted('Open a type to see every weapon. Tap a weapon to browse the skins you\'re missing.', size: 12),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final e in allEditions)
                PremiumChip(
                  label: Text(e == 'Unknown Edition' ? 'Unclassified' : e.replaceAll(RegExp(r'\s+Edition$', caseSensitive: false), '')),
                  selected: p.editions.contains(e),
                  avatar: editionNamed(e) == null ? null : webImage(editionNamed(e)!.icon, width: 16, height: 16, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                  onSelected: (v) => p.save(d, editions: v ? [...p.editions, e] : p.editions.where((x) => x != e).toList()),
                ),
            ]),
            if (p.editions.isNotEmpty && p.includeDefaults)
              const Padding(padding: EdgeInsets.only(top: 6), child: Muted('Standard skins have no edition, so they are not counted while an edition filter is on.', size: 11)),
            const SizedBox(height: 6),
            if (total == 0)
              const Padding(padding: EdgeInsets.all(16), child: Center(child: Muted('Loading weapon skins…')))
            else ...[
              CompletionBar(
                label: p.editions.isEmpty ? 'ALL WEAPON SKINS' : 'ALL WEAPON SKINS · ${p.editions.map((e) => e == 'Unknown Edition' ? 'UNCLASSIFIED' : e.replaceAll(RegExp(r'\s+Edition$', caseSensitive: false), '').toUpperCase()).join(' + ')}',
                owned: owned,
                total: total,
              ),
              for (final t in types) _type(context, t),
            ],
          ]),
        ),
      ]);
    });
  }

  Widget _type(BuildContext context, TypeRow t) {
    final isOpen = open.contains(t.key);
    final m = Milestone(t.owned, t.total);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(border: Border.all(color: isOpen ? VColors.red.withValues(alpha: 0.6) : VColors.line), borderRadius: BorderRadius.circular(4)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          onTap: () => setState(() => isOpen ? open.remove(t.key) : open.add(t.key)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Icon(isOpen ? Icons.expand_more : Icons.chevron_right, color: VColors.muted, size: 20),
                const SizedBox(width: 4),
                Expanded(child: Text(t.label, style: VText.d(16, weight: FontWeight.w900))),
                Text('${fmt(t.owned)} / ${fmt(t.total)} · ${pctLabel(t.owned, t.total)}', style: VText.m(10, color: VColors.text)),
                if (m.reached > 0) ...[const SizedBox(width: 6), MilestoneBadge(m.reached, mini: true)],
              ]),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(value: (m.pct / 100).clamp(0, 1).toDouble(), minHeight: 4, color: m.reached == 100 ? VColors.gold : VColors.red, backgroundColor: VColors.line),
              ),
            ]),
          ),
        ),
        if (isOpen)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final w in t.weapons)
                CompletionBar(
                  label: w.weapon.name.toUpperCase(),
                  owned: w.owned,
                  total: w.total,
                  icon: w.weapon.icon,
                  onTap: () => openMissing(context, w.weapon.name.toUpperCase(), {w.weapon.name}),
                ),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                onPressed: () => openMissing(context, t.label, {for (final w in t.weapons) w.weapon.name}),
                icon: const Icon(Icons.grid_view, size: 16),
                label: Text('BROWSE MISSING ${t.label}'),
              ),
            ]),
          ),
      ]),
    );
  }
}

/// Wishlist progress: every wishlisted item you own, overall, per category and per weapon.
class WishlistProgress extends StatelessWidget {
  const WishlistProgress({super.key});
  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final d = s.data;
      final all = [for (final id in d.wishlist) s.catalog.item(id)];
      if (all.isEmpty) return const SizedBox.shrink();
      bool has(Item x) => x.kind == 'bundles' ? ownsBundle(s, x) : d.owns(x.id);
      final got = all.where(has).length;
      final byKind = <String, (int, int)>{}, byWeapon = <String, (int, int)>{};
      for (final x in all) {
        final o = has(x) ? 1 : 0;
        final k = byKind[x.kind] ?? (0, 0);
        byKind[x.kind] = (k.$1 + o, k.$2 + 1);
        if (x.kind == 'skins' && x.weapon.isNotEmpty) {
          final w = byWeapon[x.weapon] ?? (0, 0);
          byWeapon[x.weapon] = (w.$1 + o, w.$2 + 1);
        }
      }
      final weapons = byWeapon.entries.toList()..sort((a, b) => b.value.$2.compareTo(a.value.$2) != 0 ? b.value.$2.compareTo(a.value.$2) : a.key.compareTo(b.key));
      final icons = {for (final w in s.catalog.weaponList) w.name: w.icon};
      final wide = MediaQuery.sizeOf(context).width >= 760;
      return Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Eyebrow('// WISHLIST PROGRESS'),
          Text('HOW MANY YOU\'VE GOT', style: VText.d(20, weight: FontWeight.w900)),
          const SizedBox(height: 4),
          const Muted('Tracks every item you\'ve wishlisted. "Got" means you own it, whatever the reason, not just purchases logged here.', size: 12),
          CompletionBar(label: 'ALL WISHLISTED ITEMS', owned: got, total: all.length),
          for (final k in kCompletionKinds)
            if (byKind[k.$1] != null) CompletionBar(label: k.$2.toUpperCase(), owned: byKind[k.$1]!.$1, total: byKind[k.$1]!.$2, compact: true),
          if (weapons.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Eyebrow('PER WEAPON'),
            Wrap(spacing: 16, children: [
              for (final e in weapons)
                SizedBox(
                  width: wide ? 300 : double.infinity,
                  child: CompletionBar(label: e.key.toUpperCase(), owned: e.value.$1, total: e.value.$2, compact: true, icon: icons[e.key] ?? ''),
                ),
            ]),
          ],
        ]),
      );
    });
  }
}

/// Home's short completion card: all weapon skins and the closest milestone.
class HomeCompletion extends StatelessWidget {
  const HomeCompletion({super.key, this.onOpen});
  final VoidCallback? onOpen;
  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final p = CompletionPrefs.of(s.data);
      final (types, owned, total) = skinCompletion(s.data, s.catalog, CompletionPrefs(const [], p.includeDefaults));
      if (total == 0) return const SizedBox.shrink();
      final next = [for (final t in types) (t, Milestone(t.owned, t.total))].where((x) => x.$2.next != null).toList()..sort((a, b) => a.$2.need.compareTo(b.$2.need));
      return Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Eyebrow('// COLLECTION COMPLETION'),
          Text('WEAPON SKIN COLLECTION', style: VText.d(18, weight: FontWeight.w900)),
          CompletionBar(label: 'ALL WEAPON SKINS', owned: owned, total: total),
          if (next.isNotEmpty)
            Text.rich(TextSpan(style: VText.b(13, color: VColors.muted), children: [
              const TextSpan(text: 'Closest milestone: '),
              TextSpan(text: next.first.$1.label, style: VText.b(13, color: VColors.text, weight: FontWeight.w800)),
              TextSpan(text: ' — ${fmt(next.first.$2.need)} more skin${next.first.$2.need == 1 ? '' : 's'} for ${next.first.$2.next}%'),
            ])),
          if (onOpen != null) Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: onOpen, icon: const Icon(Icons.insights, size: 18), label: const Text('SEE FULL COMPLETION'))),
        ]),
      );
    });
  }
}
