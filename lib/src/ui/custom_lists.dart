// My Lists: your own named lists of any cosmetics, besides the wishlist
// (synced as `customLists`, the same on the website). Also the "Add to
// Custom" sheet a skin page opens: a list, a loadout, a gear preset or a
// buying plan.
import 'package:flutter/material.dart';
import 'share_links.dart' show shareListLink;

import '../data/app_data.dart';
import '../data/bridge.dart';
import '../data/catalog.dart';
import '../data/json_util.dart';
import '../engine/engine.dart' show fmt, uid;
import 'collection_actions.dart' show pickItems, undoable;
import 'cosmetics.dart';
import 'item_sorting.dart';
import 'loadout_picker.dart';
import 'my_gear_screen.dart' show gearPresets, setGearPresets;
import 'skin_page.dart';
import 'theme.dart';
import 'widgets.dart';

List<Map<String, dynamic>> customLists(AppData d) => d.records('customLists');
void saveCustomLists(AppData d, List<Map<String, dynamic>> list, String label) => d.setRecords('customLists', list, label);

Future<String?> _newList(BuildContext context, AppData d, {List<String> items = const []}) async {
  final name = await askText(context, title: 'New list', hint: 'e.g. Next to buy, Clean skins');
  if (name == null || name.trim().isEmpty) return null;
  final l = {'id': uid(), 'name': name.trim(), 'items': items, 'at': DateTime.now().toUtc().toIso8601String()};
  saveCustomLists(d, [...customLists(d), l], 'List created');
  return '${l['id']}';
}

class CustomListsScreen extends StatefulWidget {
  const CustomListsScreen({super.key, this.open});
  final String? open;
  @override
  State<CustomListsScreen> createState() => _CustomListsScreenState();
}

class _CustomListsScreenState extends State<CustomListsScreen> {
  late String active = widget.open ?? '';
  String q = '';
  final ItemFilter filter = ItemFilter(sort: 'name');

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final d = s.data;
      for (final k in const ['skins', 'buddies', 'playercards', 'sprays', 'playertitles', 'flex', 'bundles']) {
        s.catalog.ensure(k);
      }
      final lists = customLists(d);
      final cur = lists.where((l) => l['id'] == active).firstOrNull;
      if (cur == null) {
        return Scaffold(
          backgroundColor: VColors.bg,
          appBar: AppBar(title: const Text('My lists')),
          floatingActionButton: aboveDock(context, FloatingActionButton.extended(
            onPressed: () async {
              final id = await _newList(context, d);
              if (id != null) setState(() => active = id);
            },
            icon: const Icon(Icons.add),
            label: const Text('New list'),
          )),
          body: lists.isEmpty
              ? const Center(child: Padding(padding: EdgeInsets.all(30), child: Muted('Make your own lists of skins and accessories: "Next to buy", "Clean skins", a gift list… Add to them from any skin page with Add to Custom.')))
              : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
                  for (final l in lists)
                    Builder(builder: (context) {
                      final ids = [for (final x in asList(l['items'])) '$x'];
                      final items = ids.map(s.catalog.item).toList();
                      final total = items.fold<num>(0, (a, it) => a + (d.owns(it.id) ? 0 : (priceOf(d, it) ?? 0)));
                      final owned = items.where((it) => d.owns(it.id)).length;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Material(
                          color: VColors.panel,
                          shape: cutShape(cut: 10, side: const BorderSide(color: VColors.line)),
                          child: InkWell(
                            onTap: () => setState(() => active = '${l['id']}'),
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Row(children: [
                                SizedBox(
                                  width: 120,
                                  height: 54,
                                  child: Stack(children: [
                                    for (final (i, it) in items.take(3).indexed)
                                      Positioned(left: i * 22.0, top: 0, bottom: 0, width: 70, child: Art(it, height: 50)),
                                    if (items.isEmpty) const Center(child: Icon(Icons.playlist_add, color: VColors.dim)),
                                  ]),
                                ),
                                const SizedBox(width: 10),
                                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text('${l['name']}'.toUpperCase(), style: VText.d(18, weight: FontWeight.w900)),
                                  Text('${items.length} item${items.length == 1 ? '' : 's'} · $owned owned · ${fmt(total)} VP to buy', style: VText.m(9)),
                                ])),
                                const Icon(Icons.chevron_right, color: VColors.muted),
                              ]),
                            ),
                          ),
                        ),
                      );
                    }),
                ]),
        );
      }
      final ids = [for (final x in asList(cur['items'])) '$x'];
      final all = ids.map(s.catalog.item).toList();
      final shown = filter.apply(d, all, query: q);
      final total = all.fold<num>(0, (a, it) => a + (priceOf(d, it) ?? 0));
      final left = all.fold<num>(0, (a, it) => a + (d.owns(it.id) ? 0 : (priceOf(d, it) ?? 0)));
      void saveItems(List<String> next, String label) => saveCustomLists(d, [for (final l in lists) l['id'] == cur['id'] ? {...l, 'items': next} : l], label);
      return PopScope(
        canPop: widget.open != null,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) setState(() => active = '');
        },
        child: Scaffold(
          backgroundColor: VColors.bg,
          appBar: AppBar(title: Text('${cur['name']}'.toUpperCase()), actions: [
            IconButton(tooltip: 'Share a link to this list', icon: const Icon(Icons.link), onPressed: () => shareListLink(context, kind: 'list', ref: '${cur['id']}', name: '${cur['name']}')),
            PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'rename') {
                  final n = await askText(context, title: 'Rename list', initial: '${cur['name']}');
                  if (n != null && n.trim().isNotEmpty) saveCustomLists(d, [for (final l in lists) l['id'] == cur['id'] ? {...l, 'name': n.trim()} : l], 'List renamed');
                } else if (v == 'wish') {
                  final n = d.addAll('wishlist', ids.where((i) => !d.owns(i)));
                  if (context.mounted) toast(context, n == 0 ? 'Already wishlisted or owned' : 'Added $n to your wishlist');
                } else if (v == 'plan') {
                  final n = d.addToPlan(ids.where((i) => !d.owns(i)));
                  if (context.mounted) toast(context, n == 0 ? 'Already in your buying plan' : 'Added $n to your buying plan');
                } else if (v == 'delete') {
                  if (await confirm(context, title: 'Delete ${'${cur['name']}'.toUpperCase()}?', message: 'Only the list is removed, not the items.', ok: 'Delete', danger: true)) {
                    saveCustomLists(d, lists.where((l) => l['id'] != cur['id']).toList(), 'List deleted');
                    setState(() => active = '');
                  }
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'rename', child: Text('Rename')),
                PopupMenuItem(value: 'wish', child: Text('Wishlist everything')),
                PopupMenuItem(value: 'plan', child: Text('Add everything to a buying plan')),
                PopupMenuItem(value: 'delete', child: Text('Delete list')),
              ],
            ),
          ]),
          floatingActionButton: aboveDock(context, FloatingActionButton.extended(
            onPressed: () async {
              final picked = await pickItems(context, title: 'Add to ${'${cur['name']}'.toUpperCase()}', kinds: const ['skins', 'buddies', 'playercards', 'sprays', 'playertitles', 'flex', 'bundles'], already: ids.toSet());
              if (picked == null || picked.isEmpty) return;
              saveItems([...ids, ...picked.where((x) => !ids.contains(x))], 'Added ${picked.length}');
            },
            icon: const Icon(Icons.add),
            label: const Text('Add items'),
          )),
          body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
            Row(children: [
              Expanded(child: StatTile('${all.length}', 'ITEMS')),
              const SizedBox(width: 8),
              Expanded(child: StatTile('${all.where((it) => d.owns(it.id)).length}', 'OWNED', color: VColors.green)),
              const SizedBox(width: 8),
              Expanded(child: StatTile('${fmt(total)} VP', 'ALL OF IT', color: VColors.gold)),
              const SizedBox(width: 8),
              Expanded(child: StatTile('${fmt(left)} VP', 'STILL TO BUY')),
            ]),
            const SizedBox(height: 10),
            TextField(decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search, size: 18), hintText: 'Search this list'), onChanged: (v) => setState(() => q = v)),
            const SizedBox(height: 6),
            ItemFilterBar(filter: filter, items: all, onChanged: () => setState(() {}), flags: const ['owned', 'wishlist', 'favorites']),
            const SizedBox(height: 4),
            countLine(shown.length, all.length, 'items'),
            const SizedBox(height: 8),
            if (all.isEmpty) const Padding(padding: EdgeInsets.all(30), child: Center(child: Muted('Empty list. Tap Add items, or use Add to Custom on a skin page.'))),
            LayoutBuilder(builder: (context, box) {
              final n = box.maxWidth >= 1000 ? 5 : box.maxWidth >= 640 ? 3 : 2;
              return GridView.count(
                crossAxisCount: n,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
                childAspectRatio: 1.0,
                children: [
                  for (final it in shown)
                    Stack(children: [
                      Positioned.fill(child: CosmeticCard(item: it, onTap: () => openSkin(context, it.id))),
                      Positioned(
                        top: 2,
                        right: 2,
                        child: IconButton(
                          tooltip: 'Remove from list',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.close, size: 16, color: VColors.muted),
                          onPressed: () => undoable(d, 'Removed ${it.name}', () => saveItems([for (final x in ids) if (x != it.id) x], 'Removed from list')),
                        ),
                      ),
                    ]),
                ],
              );
            }),
          ]),
        ),
      );
    });
  }
}

// ---------------------------------------------------------------- Add to Custom

/// The skin page's "Add to Custom": a list, a loadout, a gear preset or a buying plan.
Future<void> showAddToCustom(BuildContext context, Item it, {String? chroma}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => FractionallySizedBox(heightFactor: 0.8, child: _AddToCustom(item: it, chroma: chroma)),
  );
}

class _AddToCustom extends StatelessWidget {
  const _AddToCustom({required this.item, this.chroma});
  final Item item;
  final String? chroma;

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final d = s.data;
      final it = item;
      final weaponSkin = it.kind == 'skins' && it.weapon.isNotEmpty && !it.isDefault;
      final lists = customLists(d);
      final loadouts = d.records('loadouts');
      final presets = weaponSkin ? gearPresets(s) : const <Map<String, dynamic>>[];
      final plans = d.records('buyingPlans');
      Widget head(String t, String sub) => Padding(
            padding: const EdgeInsets.fromLTRB(4, 14, 4, 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t, style: VText.d(16, weight: FontWeight.w900)),
              Text(sub, style: VText.m(9)),
            ]),
          );
      Widget row(IconData icon, String title, String sub, bool on, VoidCallback tap) => ListTile(
            dense: true,
            leading: Icon(on ? Icons.check_circle : icon, color: on ? VColors.green : VColors.muted),
            title: Text(title, style: VText.b(14, weight: FontWeight.w700)),
            subtitle: Text(sub, style: VText.m(9)),
            trailing: on ? Text('Added', style: VText.m(9, color: VColors.green)) : const Icon(Icons.add, color: VColors.red),
            onTap: tap,
          );
      Widget create(String label, VoidCallback tap) => Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(onPressed: tap, icon: const Icon(Icons.add, size: 18), label: Text(label)),
          );

      Future<void> toLoadout(Map<String, dynamic>? l) async {
        final items = l == null ? <String, dynamic>{} : asMap(l['items']);
        final same = items[it.weapon] == it.id && items['${it.weapon}:chroma'] != null;
        final pick = await pickLoadoutSkin(context, weapon: it.weapon, current: it.id, chroma: same ? '${items['${it.weapon}:chroma']}' : chroma,
            level: items[it.weapon] == it.id ? (items['${it.weapon}:level'] as num?)?.toInt() : null, action: l == null ? 'CREATE LOADOUT' : 'Put in ${'${l['name']}'.toUpperCase()}', allowSame: true);
        if (pick == null || !context.mounted) return;
        final next = {...items, it.weapon: pick.id}..remove('${it.weapon}:chroma')..remove('${it.weapon}:level');
        if (pick.chroma != null) next['${it.weapon}:chroma'] = pick.chroma;
        if (pick.level != null) next['${it.weapon}:level'] = pick.level;
        if (l == null) {
          final name = await askText(context, title: 'New loadout', hint: 'Main loadout');
          if (name == null || name.trim().isEmpty) return;
          d.setRecords('loadouts', [...loadouts, {'id': uid(), 'name': name.trim(), 'items': next}], 'Loadout created');
        } else {
          d.setRecords('loadouts', [for (final x in loadouts) x['id'] == l['id'] ? {...x, 'items': next} : x], 'Loadout updated');
        }
        showAppToast('${s.catalog.item(pick.id).name} is in ${l == null ? 'your new loadout' : l['name']}');
      }

      Future<void> toPreset(Map<String, dynamic>? p) async {
        final pick = await pickLoadoutSkin(context, weapon: it.weapon, current: it.id, chroma: chroma, action: p == null ? 'CREATE PRESET' : 'Put in ${'${p['name']}'.toUpperCase()}', allowSame: true);
        if (pick == null || !context.mounted) return;
        final sk = s.catalog.item(pick.id);
        final lv = sk.levels.isEmpty ? '' : sk.levels[(pick.level ?? sk.levels.length) - 1].toLowerCase();
        final ch = pick.chroma ?? (sk.chromas.isEmpty ? '' : sk.chromas.first.id);
        final gun = {'skin': sk.id.toLowerCase(), 'level': lv, 'chroma': ch.toLowerCase()};
        final list = gearPresets(s);
        if (p == null) {
          final name = await askText(context, title: 'New preset', initial: 'Preset ${list.length + 1}');
          if (name == null || name.trim().isEmpty) return;
          setGearPresets(s, [...list, {'id': uid(), 'name': name.trim(), 'at': DateTime.now().toUtc().toIso8601String(), 'card': '', 'title': '', 'sprays': <dynamic>[], 'guns': {sk.weaponId.toLowerCase(): gun}}]);
        } else {
          setGearPresets(s, [for (final x in list) x['id'] == p['id'] ? {...x, 'guns': {...asMap(x['guns']), sk.weaponId.toLowerCase(): gun}} : x]);
        }
        showAppToast('${sk.name} is in ${p == null ? 'your new preset' : p['name']}');
      }

      return ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 30), children: [
        ListTile(
          leading: SizedBox(width: 72, child: Art(it, height: 32)),
          title: Text('Add ${it.name.toUpperCase()} to…', style: VText.d(18, weight: FontWeight.w900)),
          subtitle: Text(priceLabel(d, it), style: VText.m(10, color: VColors.gold)),
        ),
        head('MY LISTS', 'Your own lists of anything'),
        for (final l in lists)
          Builder(builder: (context) {
            final ids = [for (final x in asList(l['items'])) '$x'];
            final on = ids.contains(it.id);
            return row(Icons.playlist_add, '${l['name']}', '${ids.length} items', on, () {
              saveCustomLists(d, [for (final x in lists) x['id'] == l['id'] ? {...x, 'items': on ? [for (final i in ids) if (i != it.id) i] : [...ids, it.id]} : x], on ? 'Removed from ${l['name']}' : 'Added to ${l['name']}');
            });
          }),
        create('NEW LIST WITH THIS', () async {
          final id = await _newList(context, d, items: [it.id]);
          if (id != null) showAppToast('List created with ${it.name}');
        }),
        if (weaponSkin) ...[
          head('LOADOUTS', 'Pick the variant and level, then it goes on the ${it.weapon}'),
          for (final l in loadouts)
            row(Icons.view_quilt_outlined, '${l['name']}', asMap(l['items'])[it.weapon] == null ? '${it.weapon}: default' : '${it.weapon}: ${s.catalog.item('${asMap(l['items'])[it.weapon]}').name}',
                asMap(l['items'])[it.weapon] == it.id, () => toLoadout(l)),
          create('NEW LOADOUT WITH THIS', () => toLoadout(null)),
          head('GEAR PRESETS', 'My Gear presets you can equip on your Riot account'),
          for (final p in presets)
            row(Icons.checkroom, '${p['name']}', '${asMap(p['guns']).length} weapons', '${asMap(asMap(p['guns'])[it.weaponId.toLowerCase()])['skin'] ?? ''}' == it.id.toLowerCase(), () => toPreset(p)),
          create('NEW PRESET WITH THIS', () => toPreset(null)),
        ],
        head('BUYING PLANS', 'Plan what you buy and when'),
        for (final p in plans)
          Builder(builder: (context) {
            final ids = [for (final x in asList(p['items'])) '$x'];
            final on = ids.contains(it.id);
            return row(Icons.science_outlined, '${p['name'] ?? 'Plan'}', '${ids.length} items', on, () {
              d.setRecords('buyingPlans', [for (final x in plans) x['id'] == p['id'] ? {...x, 'items': on ? [for (final i in ids) if (i != it.id) i] : [...ids, it.id]} : x], on ? 'Removed from plan' : 'Added to plan');
            });
          }),
        if (plans.isEmpty)
          create('ADD TO A NEW BUYING PLAN', () {
            final n = d.addToPlan([it.id]);
            showAppToast(n == 0 ? 'Already in your buying plan' : 'Added to your buying plan');
          }),
        create('ADD TO PLAN WITH MY OWN PRICE', () async {
          final v = await askText(context, title: 'My price for ${it.name.toUpperCase()} (VP)', initial: '${customPriceOf(d, it) ?? priceOf(d, it) ?? ''}', number: true, hint: 'Used in plans and totals');
          if (v == null) return;
          final n = num.tryParse(v.replaceAll(',', '').trim());
          if (n != null && n >= 0) d.setCustomPrice(it.id, n);
          d.addToPlan([it.id]);
          showAppToast('Added to your buying plan${n == null ? '' : ' at ${fmt(n)} VP'}');
        }),
      ]);
    });
  }
}
