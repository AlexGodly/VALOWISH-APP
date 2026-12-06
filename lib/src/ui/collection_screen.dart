import 'package:flutter/material.dart';

import '../data/bridge.dart';
import '../engine/engine.dart' show fmt;
import 'cosmetics.dart';
import 'skin_page.dart';
import 'theme.dart';
import 'widgets.dart';

/// Wishlist, Locker, Favorites, Priority and the full skin catalog, with search,
/// rotation chips, filters, sorting and four view modes. The skins start near the
/// top of the screen: the title collapses and the tools stay in one sticky bar.
class CollectionScreen extends StatefulWidget {
  const CollectionScreen({super.key});
  @override
  State<CollectionScreen> createState() => _CollectionScreenState();
}

class _CollectionScreenState extends State<CollectionScreen> {
  String tab = 'wishlist';
  String q = '';
  final Map<String, BrowserPrefs> _prefs = {};

  static const _tabs = [
    ('wishlist', 'WISHLIST', Icons.favorite_border),
    ('owned', 'LOCKER', Icons.inventory_2_outlined),
    ('favorites', 'FAVORITES', Icons.star_border),
    ('priority', 'PRIORITY', Icons.format_list_numbered),
    ('browse', 'ALL SKINS', Icons.grid_view),
  ];

  BrowserPrefs get prefs => _prefs[tab] ??= BrowserPrefs(columns: 2);

  @override
  void initState() {
    super.initState();
    for (final t in _tabs) {
      BrowserPrefs.load('collection_${t.$1}').then((p) {
        if (mounted) setState(() => _prefs[t.$1] = p);
      });
    }
  }

  void _changed() {
    prefs.save('collection_$tab');
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      s.catalog.ensure('skins');
      final d = s.data;
      final base = tab == 'browse'
          ? s.catalog.kind('skins').where((x) => !x.isDefault).toList()
          : d.ids(tab).where((i) => !i.contains(':')).map(s.catalog.item).toList();
      final items = applyBrowser(base, prefs, d, query: q, weaponOrder: s.catalog.weapons);
      final reorder = tab == 'priority' && q.isEmpty && prefs.filterCount == 0 && prefs.rotation == RotationFilter.all && prefs.sort == SortBy.standard;
      return CustomScrollView(slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Row(children: [
              Text('COLLECTION', style: VText.d(28, weight: FontWeight.w900)),
              const Spacer(),
              Text('${d.owned.length} OWNED · ${d.wishlist.length} WANTED', style: VText.m(10)),
            ]),
          ),
        ),
        PinnedHeaderSliver(
          child: Container(
            color: VColors.bg,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(
                height: 40,
                child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(16, 4, 16, 0), children: [
                  for (final t in _tabs)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        avatar: Icon(t.$3, size: 16, color: tab == t.$1 ? Colors.white : VColors.muted),
                        showCheckmark: false,
                        label: Text(t.$1 == 'browse' ? t.$2 : '${t.$2} · ${d.ids(t.$1).where((i) => !i.contains(':')).length}'),
                        selected: tab == t.$1,
                        onSelected: (_) => setState(() => tab = t.$1),
                      ),
                    ),
                ]),
              ),
              BrowserBar(
                prefs: prefs,
                onChanged: _changed,
                count: items.length,
                hint: tab == 'browse' ? 'Search every skin' : 'Search this list',
                onSearch: (v) => setState(() => q = v),
                weapons: s.catalog.weaponList,
              ),
              if (tab == 'wishlist') const _WishlistSummary(),
            ]),
          ),
        ),
        if (reorder)
          const _PriorityList()
        else if (items.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(child: Padding(padding: const EdgeInsets.all(24), child: Muted(
              !s.catalog.has('skins') && tab == 'browse'
                  ? (s.catalog.error ?? 'Loading skins…')
                  : base.isEmpty
                      ? 'Nothing here yet. Use ALL SKINS to find skins.'
                      : 'No skin matches these filters.',
            ))),
          )
        else
          ...browserSlivers(context, items: items, prefs: prefs, onTap: (it) => openSkin(context, it.id), aspect: 1.0),
      ]);
    });
  }
}

class _WishlistSummary extends StatefulWidget {
  const _WishlistSummary();
  @override
  State<_WishlistSummary> createState() => _WishlistSummaryState();
}

/// One compact line ("267 to get · 415,500 VP"); tap for the breakdown.
class _WishlistSummaryState extends State<_WishlistSummary> {
  bool open = false;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.data;
    final left = d.wishlist.where((i) => !d.owned.contains(i) && !i.contains(':')).toList();
    num cost = 0;
    var unknown = 0;
    final perWeapon = <String, int>{};
    for (final id in left) {
      final it = s.catalog.item(id);
      final p = priceOf(d, it);
      if (p == null) {
        unknown++;
      } else {
        cost += p;
      }
      if (it.weapon.isNotEmpty) perWeapon[it.weapon] = (perWeapon[it.weapon] ?? 0) + 1;
    }
    final need = cost - d.vp;
    final top = perWeapon.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return InkWell(
      onTap: () => setState(() => open = !open),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text('${left.length} TO GET · ${fmt(cost)} VP${unknown > 0 ? ' + $unknown unpriced' : ''}',
                style: VText.d(14, weight: FontWeight.w800), maxLines: 1, overflow: TextOverflow.ellipsis)),
            Text(d.vp <= 0 ? '' : need > 0 ? 'NEED ${fmt(need)}' : 'COVERED', style: VText.m(10, color: need > 0 ? VColors.amber : VColors.green)),
            Icon(open ? Icons.expand_less : Icons.expand_more, size: 18, color: VColors.muted),
          ]),
          if (open) ...[
            Muted(d.vp <= 0 ? 'Set your VP balance in Plan to see how far you are.' : need > 0 ? 'You need ${fmt(need)} more VP for all of it.' : 'Your VP covers the whole wishlist.', size: 11),
            const SizedBox(height: 4),
            SizedBox(
              height: 30,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final e in top) Padding(padding: const EdgeInsets.only(right: 6), child: TagChip('${e.key} · ${e.value}')),
              ]),
            ),
          ],
        ]),
      ),
    );
  }
}

class _PriorityList extends StatelessWidget {
  const _PriorityList();
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.data;
    final ids = d.priority;
    if (ids.isEmpty) {
      return const SliverFillRemaining(hasScrollBody: false, child: Center(child: Muted('Add skins to Priority from their page to rank them.')));
    }
    return SliverPadding(padding: const EdgeInsets.only(bottom: 120), sliver: SliverReorderableList(
      itemCount: ids.length,
      // onReorderItem gives the final position (onReorder would need it shifted by one).
      onReorderItem: (from, to) => d.reorderPriority(from, to),
      // The dragged row is drawn in an overlay: give it a Material, or hovering it
      // with a mouse throws (and the drop never lands).
      proxyDecorator: (child, i, anim) => Material(color: Colors.transparent, elevation: 6, shadowColor: Colors.black, child: child),
      itemBuilder: (c, i) {
        final it = s.catalog.item(ids[i]);
        return Padding(
          key: ValueKey(ids[i]),
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: InkWell(
            onTap: () => openSkin(context, ids[i]),
            child: Panel(padding: const EdgeInsets.all(8), child: Row(children: [
              SizedBox(width: 34, child: Text('#${i + 1}', style: const TextStyle(fontWeight: FontWeight.w900, color: VColors.red))),
              SizedBox(width: 80, child: Art(it, height: 34)),
              const SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(it.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
                Muted('${it.weapon} · ${priceLabel(d, it)}${d.tiers[ids[i]] != null ? ' · ${d.tiers[ids[i]]!.toUpperCase()}' : ''}', size: 11),
              ])),
              // A sure way to reorder too (no dragging needed).
              PopupMenuButton<int>(
                tooltip: 'Move',
                icon: const Icon(Icons.swap_vert, color: VColors.muted),
                onSelected: (to) => d.reorderPriority(i, to),
                itemBuilder: (_) => [
                  if (i > 0) const PopupMenuItem(value: 0, child: Text('Move to top')),
                  if (i > 0) PopupMenuItem(value: i - 1, child: const Text('Move up')),
                  if (i < ids.length - 1) PopupMenuItem(value: i + 1, child: const Text('Move down')),
                  if (i < ids.length - 1) PopupMenuItem(value: ids.length - 1, child: const Text('Move to bottom')),
                ],
              ),
              ReorderableDragStartListener(index: i, child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.drag_handle, color: VColors.muted))),
            ])),
          ),
        );
      },
    ));
  }
}
