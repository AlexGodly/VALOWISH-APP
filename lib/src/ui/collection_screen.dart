import 'package:flutter/material.dart';

import '../data/bridge.dart';
import '../data/catalog.dart';
import '../engine/engine.dart' show fmt;
import 'skin_sheets.dart';
import 'theme.dart';
import 'widgets.dart';

/// Wishlist, Locker, Favorites, Priority and the full skin catalog.
class CollectionScreen extends StatefulWidget {
  const CollectionScreen({super.key});
  @override
  State<CollectionScreen> createState() => _CollectionScreenState();
}

class _CollectionScreenState extends State<CollectionScreen> {
  String tab = 'wishlist';
  String q = '';
  String weapon = '';

  static const _tabs = [('wishlist', 'WISHLIST'), ('owned', 'LOCKER'), ('favorites', 'FAVORITES'), ('priority', 'PRIORITY'), ('browse', 'BROWSE')];

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      s.catalog.ensure('skins');
      final d = s.data;
      final query = q.trim().toLowerCase();
      bool match(Item x) => (weapon.isEmpty || x.weapon == weapon) && (query.isEmpty || '${x.name} ${x.weapon}'.toLowerCase().contains(query));
      final List<Item> items = tab == 'browse'
          ? s.catalog.kind('skins').where((x) => !x.isDefault && match(x)).toList()
          : d.ids(tab).where((i) => !i.contains(':')).map(s.catalog.item).where(match).toList();
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          height: 46,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
            for (final t in _tabs)
              Padding(
                padding: const EdgeInsets.only(right: 6, top: 6),
                child: ChoiceChip(
                  label: Text(t.$1 == 'browse' ? t.$2 : '${t.$2} · ${d.ids(t.$1).length}'),
                  selected: tab == t.$1,
                  onSelected: (_) => setState(() => tab = t.$1),
                ),
              ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Row(children: [
            Expanded(child: TextField(decoration: const InputDecoration(hintText: 'Search skins', prefixIcon: Icon(Icons.search), isDense: true),
                onChanged: (v) => setState(() => q = v))),
            const SizedBox(width: 8),
            DropdownButton<String>(
              value: weapon,
              items: [const DropdownMenuItem(value: '', child: Text('ALL WEAPONS')), for (final w in s.catalog.weapons) DropdownMenuItem(value: w, child: Text(w.toUpperCase()))],
              onChanged: (v) => setState(() => weapon = v ?? ''),
            ),
          ]),
        ),
        if (tab == 'wishlist') Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 0), child: _WishlistSummary()),
        const SizedBox(height: 8),
        Expanded(
          child: tab == 'priority' && query.isEmpty && weapon.isEmpty
              ? _PriorityList()
              : items.isEmpty
                  ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Muted(
                      !s.catalog.has('skins') && tab == 'browse'
                          ? (s.catalog.error ?? 'Loading skins…')
                          : tab == 'browse'
                              ? 'No skin matches that.'
                              : 'Nothing here yet. Use BROWSE to find skins.',
                    )))
                  : GridView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 260, mainAxisExtent: 150, crossAxisSpacing: 8, mainAxisSpacing: 8),
                      itemCount: tab == 'browse' ? items.length.clamp(0, 300) : items.length,
                      itemBuilder: (c, i) => _Tile(item: items[i]),
                    ),
        ),
      ]);
    });
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.item});
  final Item item;
  @override
  Widget build(BuildContext context) {
    final d = AppScope.of(context).data;
    final owned = d.owned.contains(item.id), wish = d.wishlist.contains(item.id);
    return InkWell(
      onTap: () => showSkin(context, item.id),
      child: Panel(
        padding: const EdgeInsets.all(8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Center(child: Art(item, height: 70))),
          Row(children: [
            Expanded(child: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800))),
            if (wish) const Icon(Icons.favorite, size: 14, color: VColors.red),
            if (owned) const Padding(padding: EdgeInsets.only(left: 4), child: Icon(Icons.check_circle, size: 14, color: Color(0xFF508A87))),
          ]),
          Muted('${item.weapon}${item.edition.isNotEmpty ? ' · ${item.edition}' : ''}', size: 11),
        ]),
      ),
    );
  }
}

class _WishlistSummary extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.data;
    final left = d.wishlist.where((i) => !d.owned.contains(i)).toList();
    num cost = 0;
    final perWeapon = <String, int>{};
    for (final id in left) {
      final it = s.catalog.item(id);
      cost += priceOf(d, it) ?? 0;
      if (it.weapon.isNotEmpty) perWeapon[it.weapon] = (perWeapon[it.weapon] ?? 0) + 1;
    }
    final need = cost - d.vp;
    final top = perWeapon.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return Panel(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${left.length} SKIN${left.length == 1 ? '' : 'S'} TO GET · ${vpText(cost)}', style: const TextStyle(fontWeight: FontWeight.w900, letterSpacing: 0.8)),
        Muted(d.vp <= 0 ? 'Set your VP balance in Plan to see how far you are.' : need > 0 ? 'You need ${fmt(need)} more VP for all of it.' : 'Your VP covers the whole wishlist.'),
        if (top.isNotEmpty) ...[
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [for (final e in top.take(8)) Chip(label: Text('${e.key.toUpperCase()} · ${e.value}'), visualDensity: VisualDensity.compact)]),
        ],
      ]),
    );
  }
}

class _PriorityList extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.data;
    final ids = d.priority;
    if (ids.isEmpty) return const Center(child: Muted('Add skins to Priority from their details to rank them.'));
    return ReorderableListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      itemCount: ids.length,
      onReorder: (from, to) => d.reorderPriority(from, to > from ? to - 1 : to),
      itemBuilder: (c, i) {
        final it = s.catalog.item(ids[i]);
        return Padding(
          key: ValueKey(ids[i]),
          padding: const EdgeInsets.only(bottom: 6),
          child: InkWell(
            onTap: () => showSkin(context, ids[i]),
            child: Panel(padding: const EdgeInsets.all(8), child: Row(children: [
              SizedBox(width: 34, child: Text('#${i + 1}', style: const TextStyle(fontWeight: FontWeight.w900, color: VColors.red))),
              SizedBox(width: 80, child: Art(it, height: 34)),
              const SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(it.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
                Muted('${it.weapon} · ${vpText(priceOf(d, it))}${d.tiers[ids[i]] != null ? ' · ${d.tiers[ids[i]]!.toUpperCase()}' : ''}', size: 11),
              ])),
              const Icon(Icons.drag_handle, color: VColors.muted),
            ])),
          ),
        );
      },
    );
  }
}
