// Collection tools the website has, in the app: tier lists, loadouts, savings
// goals and Bundle Reserve. Same data as the website (they sync both ways).
import 'package:flutter/material.dart';

import '../data/app_data.dart';
import '../data/bridge.dart';
import '../data/catalog.dart';
import '../data/json_util.dart';
import '../data/prices.dart';
import '../engine/engine.dart' show fmt, uid;
import '../riot/riot_client.dart' show RiotException;
import 'bundle_page.dart';
import 'loadout_tools.dart';
import 'collection_actions.dart';
import 'cosmetics.dart';
import 'skin_page.dart';
import 'loadout_picker.dart';
import 'theme.dart';
import 'widgets.dart';
import 'net_image.dart';

// ---------------------------------------------------------------- Goals

/// Savings goals (Plan): a VP target and how much you've put aside.
class GoalsPanel extends StatelessWidget {
  const GoalsPanel({super.key});
  @override
  Widget build(BuildContext context) {
    final d = AppScope.of(context).data;
    final goals = d.records('goals');
    void save(List<Map<String, dynamic>> g, String label) => d.setRecords('goals', g, label);
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('SAVINGS GOALS', style: VText.d(18, weight: FontWeight.w900))),
          TextButton.icon(
            icon: const Icon(Icons.add, size: 18),
            label: const Text('NEW GOAL'),
            onPressed: () async {
              final name = await askText(context, title: 'GOAL NAME', hint: 'Dream Vandal');
              if (name == null || name.trim().isEmpty || !context.mounted) return;
              final t = num.tryParse((await askText(context, title: 'VP TARGET', hint: '1775', number: true)) ?? '');
              if (t == null || t < 1) return;
              save([...goals, {'id': uid(), 'name': name.trim(), 'target': t, 'saved': 0}], 'Goal created');
            },
          ),
        ]),
        if (goals.isEmpty) const Muted('Create a VP savings goal to track your progress.', size: 12),
        for (final g in goals) ...[
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: Text('${g['name']}', style: VText.b(14, weight: FontWeight.w700))),
            Text('${fmt(g['saved'] as num? ?? 0)} / ${fmt(g['target'] as num? ?? 0)} VP', style: VText.m(11, color: VColors.text)),
            IconButton(
              tooltip: 'Delete goal',
              icon: const Icon(Icons.close, size: 18, color: VColors.muted),
              onPressed: () => save(goals.where((x) => x['id'] != g['id']).toList(), 'Goal deleted'),
            ),
          ]),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              minHeight: 6,
              backgroundColor: VColors.line,
              color: VColors.gold,
              value: ((g['saved'] as num? ?? 0) / ((g['target'] as num? ?? 1) == 0 ? 1 : (g['target'] as num? ?? 1))).clamp(0, 1).toDouble(),
            ),
          ),
          Builder(builder: (context) {
            // This goal's own quick adds (negative ones take VP away), plus a custom amount.
            final quick = [for (final x in asList(g['quick'])) if (x is num && x != 0) x];
            final amounts = quick.isEmpty ? const <num>[100, 500, 1000] : quick;
            final target = g['target'] as num? ?? 0;
            void addTo(num n) => save([
                  for (final x in goals) x['id'] == g['id'] ? {...x, 'saved': ((x['saved'] as num? ?? 0) + n).clamp(0, target)} : x,
                ], n < 0 ? 'Took ${fmt(-n)} VP away' : 'Added ${fmt(n)} VP');
            return Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              for (final n in amounts)
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(n < 0 ? '−${fmt(-n)}' : '+${fmt(n)}', style: TextStyle(color: n < 0 ? const Color(0xFFFF7B84) : VColors.gold)),
                  onPressed: () => addTo(n),
                ),
              ActionChip(
                visualDensity: VisualDensity.compact,
                avatar: const Icon(Icons.edit_outlined, size: 14),
                label: const Text('CUSTOM'),
                onPressed: () async {
                  final v = await askText(context, title: 'ADD OR TAKE AWAY (VP)', hint: 'e.g. 1375 or -500');
                  final n = num.tryParse((v ?? '').replaceAll(',', '').replaceAll(' ', '').replaceAll('−', '-'));
                  if (n != null && n != 0) addTo(n);
                },
              ),
              TextButton(
                onPressed: () async {
                  final v = num.tryParse((await askText(context, title: 'SAVED SO FAR (VP)', initial: '${g['saved'] ?? 0}', number: true)) ?? '');
                  if (v == null) return;
                  save([for (final x in goals) x['id'] == g['id'] ? {...x, 'saved': v.clamp(0, target)} : x], 'Goal updated');
                },
                child: const Text('SET'),
              ),
              IconButton(
                tooltip: 'Edit this goal\'s quick adds',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.tune, size: 18),
                onPressed: () async {
                  final v = await askText(context,
                      title: 'QUICK ADDS FOR ${'${g['name']}'.toUpperCase()}', initial: amounts.map((x) => '$x').join(', '), hint: 'Amounts separated by commas, e.g. 100, 500, -250');
                  if (v == null) return;
                  final list = [
                    for (final part in v.split(RegExp(r'[,;]+')))
                      if (num.tryParse(part.trim().replaceAll(' ', '').replaceAll('−', '-')) case final n? when n != 0) n,
                  ].take(10).toList();
                  Map<String, dynamic> withQuick(Map<String, dynamic> x) {
                    final m = {...x}..remove('quick');
                    if (list.isNotEmpty) m['quick'] = list;
                    return m;
                  }

                  save([for (final x in goals) x['id'] == g['id'] ? withQuick(x) : x], 'Quick adds saved');
                },
              ),
            ]);
          }),
        ],
      ]),
    );
  }
}

// ---------------------------------------------------------------- Bundle Reserve

class BundleReservePanel extends StatelessWidget {
  const BundleReservePanel({super.key});
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.data;
    s.catalog.ensure('bundles');
    final list = d.bundleReserve;
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('BUNDLE RESERVE', style: VText.d(18, weight: FontWeight.w900)),
        const Muted('Bundles you\'re saving up for. Add them from any bundle page.', size: 11),
        if (list.isEmpty) const Padding(padding: EdgeInsets.only(top: 8), child: Muted('Nothing reserved yet.', size: 12)),
        for (final r in list)
          Builder(builder: (context) {
            final b = s.catalog.item('${r['bundleId']}');
            final c = bundleContents(s, b);
            final ids = [for (final l in c.lines) l.item.id];
            final owned = ids.where(d.owns).length;
            return InkWell(
              onTap: () => openBundle(context, b.id),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(children: [
                  SizedBox(width: 110, height: 52, child: b.icon.isEmpty ? const SizedBox.shrink() : webImage(b.icon, fit: BoxFit.cover, cacheWidth: 400, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
                  const SizedBox(width: 10),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(b.known ? b.name : '${r['name']}', style: VText.b(14, weight: FontWeight.w700)),
                    Text([
                      if (c.price != null) '${fmt(c.price!)} VP',
                      if (ids.isNotEmpty) '$owned / ${ids.length} owned',
                    ].join(' · '), style: VText.m(10)),
                  ])),
                  IconButton(tooltip: 'Remove', icon: const Icon(Icons.close, size: 18, color: VColors.muted), onPressed: () => d.toggleReserve('${r['bundleId']}', '${r['name']}')),
                ]),
              ),
            );
          }),
      ]),
    );
  }
}

// ---------------------------------------------------------------- Tier lists

const _tierColors = ['#ff4655', '#f5955b', '#fad663', '#3fd18b', '#5a9fe2', '#b98cff', '#84909a'];
Color _hex(String h) => Color(int.tryParse('FF${h.replaceAll('#', '')}', radix: 16) ?? 0xFFE6C599);

List<Map<String, dynamic>> _defaultTiers() => [
      for (final (i, l) in const ['S', 'A', 'B', 'C', 'D'].indexed) {'label': l, 'color': _tierColors[i], 'items': <String>[]},
    ];

/// Collection → Tier lists: every list, and its editor.
class TierListsScreen extends StatelessWidget {
  const TierListsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final d = AppScope.of(context).data;
    final lists = d.records('tierLists');
    return Scaffold(
      appBar: AppBar(title: const Text('TIER LISTS')),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('NEW TIER LIST'),
        onPressed: () async {
          final name = await askText(context, title: 'TIER LIST NAME', hint: 'My skins');
          if (name == null || name.trim().isEmpty) return;
          final t = {'id': uid(), 'name': name.trim(), 'kinds': ['skins'], 'linkedToPriority': false, 'tiers': _defaultTiers()};
          d.setRecords('tierLists', [...lists, t], 'Tier list created');
          if (context.mounted) Navigator.of(context).push(MaterialPageRoute(builder: (_) => TierListEditor(id: '${t['id']}')));
        },
      ),
      body: lists.isEmpty
          ? const Center(child: Muted('No tier lists yet. Make one to rank your skins S to D.'))
          : ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 100), children: [
              for (final t in lists)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Panel(
                    padding: EdgeInsets.zero,
                    child: ListTile(
                      title: Text('${t['name']}', style: VText.d(18, weight: FontWeight.w800)),
                      subtitle: Text('${(t['tiers'] as List? ?? const []).fold<int>(0, (a, r) => a + ((r as Map)['items'] as List? ?? const []).length)} items', style: VText.m(10)),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => TierListEditor(id: '${t['id']}'))),
                    ),
                  ),
                ),
            ]),
    );
  }
}

class TierListEditor extends StatelessWidget {
  const TierListEditor({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.data;
    final lists = d.records('tierLists');
    final t = lists.where((x) => x['id'] == id).firstOrNullCompat;
    if (t == null) return Scaffold(appBar: AppBar(), body: const Center(child: Muted('This tier list was deleted.')));
    final tiers = [for (final r in (t['tiers'] as List? ?? const []).whereType<Map>()) Map<String, dynamic>.from(r)];
    void save(Map<String, dynamic> next, String label) => d.setRecords('tierLists', [for (final x in lists) x['id'] == id ? next : x], label);
    void setTiers(List<Map<String, dynamic>> n, String label) => save({...t, 'tiers': n}, label);
    List<String> itemsOf(Map r) => [for (final x in (r['items'] as List? ?? const [])) '$x'];
    // Bigger tiles on tablets and desktop so the list fills the screen.
    final w = MediaQuery.sizeOf(context).width;
    final big = w >= 1100 ? 1.9 : w >= 760 ? 1.45 : 1.0;

    return Scaffold(
      appBar: AppBar(title: Text('${t['name']}'.toUpperCase()), actions: [
        PopupMenuButton<String>(
          onSelected: (v) async {
            if (v == 'rename') {
              final n = await askText(context, title: 'RENAME', initial: '${t['name']}');
              if (n != null && n.trim().isNotEmpty) save({...t, 'name': n.trim()}, 'Tier list renamed');
            } else if (v == 'tier') {
              final n = await askText(context, title: 'NEW TIER', hint: 'S+');
              if (n != null && n.trim().isNotEmpty) {
                setTiers([...tiers, {'label': n.trim().length > 20 ? n.trim().substring(0, 20) : n.trim(), 'color': _tierColors[tiers.length % _tierColors.length], 'items': <String>[]}], 'Tier added');
              }
            } else if (v == 'delete') {
              if (await confirm(context, title: 'DELETE ${t['name']}?', ok: 'DELETE', message: 'Deletes this tier list. Your skins and lists stay.')) {
                d.setRecords('tierLists', lists.where((x) => x['id'] != id).toList(), 'Tier list deleted');
                if (context.mounted) Navigator.pop(context);
              }
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'rename', child: Text('Rename')),
            PopupMenuItem(value: 'tier', child: Text('Add a tier')),
            PopupMenuItem(value: 'delete', child: Text('Delete tier list')),
          ],
        ),
      ]),
      body: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 40), children: [
        const Muted('Tap + to add skins, buddies, cards, sprays, agents or anything else, several at once. Tap an item to move it, long-press to open it.', size: 11),
        const SizedBox(height: 8),
        for (var ti = 0; ti < tiers.length; ti++)
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            decoration: BoxDecoration(color: VColors.panel, border: Border.all(color: VColors.line)),
            child: IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                GestureDetector(
                  onTap: () async {
                    final n = await askText(context, title: 'TIER NAME', initial: '${tiers[ti]['label']}');
                    if (n == null) return;
                    if (n.trim().isEmpty) {
                      if (await confirm(context, title: 'REMOVE TIER?', ok: 'REMOVE', message: 'Its skins go back to unranked.')) {
                        setTiers([for (var i = 0; i < tiers.length; i++) if (i != ti) tiers[i]], 'Tier removed');
                      }
                      return;
                    }
                    setTiers([for (var i = 0; i < tiers.length; i++) i == ti ? {...tiers[i], 'label': n.trim()} : tiers[i]], 'Tier renamed');
                  },
                  child: Container(
                    width: 64 * big,
                    color: _hex('${tiers[ti]['color']}'),
                    alignment: Alignment.center,
                    child: Text('${tiers[ti]['label']}', textAlign: TextAlign.center, style: VText.d(24 * big, color: Colors.black, weight: FontWeight.w900)),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Wrap(spacing: 6, runSpacing: 6, children: [
                      for (final itemId in itemsOf(tiers[ti]))
                        GestureDetector(
                          onLongPress: () => openSkin(context, itemId),
                          child: PopupMenuButton<int>(
                            tooltip: s.catalog.item(itemId).name,
                            onSelected: (to) {
                              final next = [for (final r in tiers) {...r, 'items': itemsOf(r).where((x) => x != itemId).toList()}];
                              if (to >= 0) next[to] = {...next[to], 'items': [...itemsOf(next[to]), itemId]};
                              setTiers(next, to >= 0 ? 'Moved in tier list' : 'Removed from tier list');
                            },
                            itemBuilder: (_) => [
                              for (var i = 0; i < tiers.length; i++)
                                if (i != ti) PopupMenuItem(value: i, child: Text('Move to ${tiers[i]['label']}')),
                              const PopupMenuItem(value: -1, child: Text('Remove')),
                            ],
                            child: Container(
                              width: 96 * big,
                              height: 56 * big,
                              padding: const EdgeInsets.all(4),
                              decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 6, side: BorderSide(color: itemColor(s.catalog.item(itemId)).withValues(alpha: 0.6)))),
                              child: Column(children: [
                                Expanded(child: Art(s.catalog.item(itemId), height: 30 * big)),
                                Text(s.catalog.item(itemId).name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(9 * (big > 1 ? 1.25 : 1))),
                              ]),
                            ),
                          ),
                        ),
                      SizedBox(
                        width: 56 * big,
                        height: 56 * big,
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(padding: EdgeInsets.zero),
                          onPressed: () async {
                            // Any cosmetic type, many at once.
                            final picked = await pickItems(context, title: 'ADD TO ${tiers[ti]['label']}',
                                kinds: const ['skins', 'buddies', 'playercards', 'sprays', 'playertitles', 'flex', 'agents', 'bundles'],
                                already: {for (final r in tiers) ...itemsOf(r)});
                            if (picked == null || picked.isEmpty) return;
                            final next = [for (final r in tiers) {...r, 'items': itemsOf(r).where((x) => !picked.contains(x)).toList()}];
                            next[ti] = {...next[ti], 'items': [...itemsOf(next[ti]), ...picked]};
                            setTiers(next, 'Added ${picked.length} to tier list');
                          },
                          child: const Icon(Icons.add),
                        ),
                      ),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
      ]),
    );
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNullCompat {
    final it = iterator;
    return it.moveNext() ? it.current : null;
  }
}

// ---------------------------------------------------------------- Loadouts

/// Collection → Loadouts: a skin for every weapon (the website's Loadout Studio).
class LoadoutsScreen extends StatefulWidget {
  const LoadoutsScreen({super.key});
  @override
  State<LoadoutsScreen> createState() => _LoadoutsScreenState();
}

class _LoadoutsScreenState extends State<LoadoutsScreen> {
  String active = '';

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.data;
    final list = d.records('loadouts');
    final cur = list.where((l) => l['id'] == active).firstOrNullCompat ?? (list.isEmpty ? null : list.first);
    void save(List<Map<String, dynamic>> n, String label) => d.setRecords('loadouts', n, label);
    Future<void> create() async {
      final name = await askText(context, title: 'LOADOUT NAME', hint: 'Main loadout');
      if (name == null || name.trim().isEmpty) return;
      final l = {'id': uid(), 'name': name.trim(), 'items': <String, dynamic>{}};
      save([...list, l], 'Loadout created');
      setState(() => active = '${l['id']}');
    }

    final accountCard = AccountLoadoutCard(onSave: (equipped) async {
      final name = await askText(context, title: 'SAVE AS LOADOUT', initial: 'My account loadout');
      if (name == null || name.trim().isEmpty) return;
      final l = {'id': uid(), 'name': name.trim(), 'items': {...equipped}};
      save([...list, l], 'Loadout created');
      setState(() => active = '${l['id']}');
    });
    final items = cur == null ? const <String, dynamic>{} : Map<String, dynamic>.from(cur['items'] as Map? ?? const {});
    num total = 0, remaining = 0;
    for (final e in items.entries) {
      if (e.key.contains(':')) continue;
      final it = s.catalog.item('${e.value}');
      final p = priceOf(d, it) ?? 0;
      total += p;
      if (!d.owns(it.id)) remaining += p;
    }
    return Scaffold(
      appBar: AppBar(title: const Text('LOADOUTS'), actions: [
        IconButton(
          tooltip: 'Loadout randomizer',
          icon: const Icon(Icons.casino_outlined),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LoadoutRandomizer())),
        ),
        if (cur != null)
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'new') {
                await create();
              } else if (v == 'rename') {
                final n = await askText(context, title: 'RENAME', initial: '${cur['name']}');
                if (n != null && n.trim().isNotEmpty) save([for (final x in list) x['id'] == cur['id'] ? {...x, 'name': n.trim()} : x], 'Loadout renamed');
              } else if (v == 'copy') {
                final c = {...cur, 'id': uid(), 'name': '${cur['name']} Copy', 'items': {...items}};
                save([...list, c], 'Loadout duplicated');
                setState(() => active = '${c['id']}');
              } else if (v == 'delete') {
                if (await confirm(context, title: 'DELETE ${cur['name']}?', ok: 'DELETE', message: 'Only the loadout is removed.')) {
                  save(list.where((x) => x['id'] != cur['id']).toList(), 'Loadout deleted');
                }
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'new', child: Text('New loadout')),
              PopupMenuItem(value: 'rename', child: Text('Rename')),
              PopupMenuItem(value: 'copy', child: Text('Duplicate')),
              PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
      ]),
      body: cur == null
          ? ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
              if (riotLoadoutReady(s)) ...[accountCard, const SizedBox(height: 16)],
              const Muted('Pick a skin for every weapon and see what the whole set costs.'),
              const SizedBox(height: 12),
              FilledButton.icon(onPressed: create, icon: const Icon(Icons.add), label: const Text('NEW LOADOUT')),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LoadoutRandomizer())),
                icon: const Icon(Icons.casino_outlined),
                label: const Text('LOADOUT RANDOMIZER'),
              ),
            ])
          : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
              if (riotLoadoutReady(s)) ...[accountCard, const SizedBox(height: 16)],
              if (list.length > 1)
                SizedBox(
                  height: 40,
                  child: ListView(scrollDirection: Axis.horizontal, children: [
                    for (final l in list)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(label: Text('${l['name']}'), selected: l['id'] == cur['id'], onSelected: (_) => setState(() => active = '${l['id']}')),
                      ),
                  ]),
                ),
              Row(children: [
                Expanded(child: Text('${cur['name']}'.toUpperCase(), style: VText.d(26, weight: FontWeight.w900))),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text('${fmt(total)} VP', style: VText.d(20, color: VColors.gold)),
                  Text('${fmt(remaining)} VP STILL TO BUY', style: VText.m(9)),
                ]),
              ]),
              if (riotLoadoutReady(s) && items.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: FilledButton.icon(
                    onPressed: () async {
                      final ok = await confirm(context, title: 'EQUIP ${'${cur['name']}'.toUpperCase()}?', ok: 'EQUIP',
                          message: 'Puts this loadout\'s skins on ${s.riot.active!.riotId}. Skins you don\'t own are skipped; weapons left empty keep what they have.');
                      if (!ok) return;
                      try {
                        final msg = await applyToAccount(s, items);
                        if (context.mounted) toast(context, msg);
                      } catch (e) {
                        if (context.mounted) toast(context, e is RiotException ? e.message : 'Could not equip: $e');
                      }
                    },
                    icon: const Icon(Icons.upload),
                    label: const Text('EQUIP ON MY ACCOUNT'),
                  ),
                ),
              const SizedBox(height: 8),
              for (final w in s.catalog.weaponList)
                Builder(builder: (context) {
                  final id = items[w.name];
                  final it = id == null ? null : s.catalog.item('$id');
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Material(
                      color: VColors.panel,
                      shape: cutShape(cut: 8, side: BorderSide(color: it == null ? VColors.line : itemColor(it).withValues(alpha: 0.5))),
                      child: InkWell(
                        onTap: () async {
                          final picked = await pickLoadoutSkin(context, weapon: w.name, current: id == null ? null : '$id',
                              chroma: items['${w.name}:chroma'] == null ? null : '${items['${w.name}:chroma']}', level: (items['${w.name}:level'] as num?)?.toInt());
                          if (picked == null) return;
                          final next = {...items, w.name: picked.id}..remove('${w.name}:chroma')..remove('${w.name}:level');
                          if (picked.chroma != null) next['${w.name}:chroma'] = picked.chroma;
                          if (picked.level != null) next['${w.name}:level'] = picked.level;
                          save([for (final x in list) x['id'] == cur['id'] ? {...x, 'items': next} : x], 'Loadout updated');
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          child: Row(children: [
                            SizedBox(width: 90, child: Text(w.name.toUpperCase(), style: VText.d(15, color: VColors.muted, weight: FontWeight.w800))),
                            SizedBox(width: 110, height: 40, child: it == null
                                ? const Center(child: Icon(Icons.add, color: VColors.dim))
                                : Builder(builder: (context) {
                                    final ch = it.chromas.where((c) => c.id == '${items['${w.name}:chroma'] ?? ''}').firstOrNull;
                                    return ch != null && ch.render.isNotEmpty ? webImage(ch.render, height: 40, fit: BoxFit.contain, errorBuilder: (_, __, ___) => Art(it, height: 40)) : Art(it, height: 40);
                                  })),
                            const SizedBox(width: 10),
                            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(it?.name ?? 'Default', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w700)),
                              // Variants: pick the colour this loadout uses.
                              if (it != null && it.chromas.length > 1)
                                SizedBox(
                                  height: 26,
                                  child: ListView(scrollDirection: Axis.horizontal, children: [
                                    for (final (ci, ch) in it.chromas.indexed)
                                      Padding(
                                        padding: const EdgeInsets.only(right: 4, top: 2),
                                        child: InkWell(
                                          onTap: () => save([
                                            for (final x in list)
                                              x['id'] == cur['id'] ? {...x, 'items': ci == 0 ? ({...items}..remove('${w.name}:chroma')) : {...items, '${w.name}:chroma': ch.id}} : x,
                                          ], 'Variant changed'),
                                          child: Tooltip(
                                            message: ch.name,
                                            child: Container(
                                              width: 22,
                                              height: 22,
                                              decoration: BoxDecoration(
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                    color: (items['${w.name}:chroma'] ?? it.chromas.first.id) == ch.id ? VColors.red : VColors.line, width: 2),
                                              ),
                                              child: ClipOval(child: ch.swatch.isEmpty
                                                  ? Center(child: Text('${ci + 1}', style: VText.m(9)))
                                                  : webImage(ch.swatch, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Center(child: Text('${ci + 1}', style: VText.m(9))))),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ]),
                                ),
                              // Level: which upgrade this loadout equips (the highest you own if it's locked).
                              if (it != null && it.levels.length > 1)
                                SizedBox(
                                  height: 26,
                                  child: ListView(scrollDirection: Axis.horizontal, children: [
                                    for (var li = 0; li < it.levels.length; li++)
                                      Padding(
                                        padding: const EdgeInsets.only(right: 4, top: 2),
                                        child: ChoiceChip(
                                          visualDensity: VisualDensity.compact,
                                          labelPadding: const EdgeInsets.symmetric(horizontal: 2),
                                          label: Text(li == it.levels.length - 1 && items['${w.name}:level'] == null ? 'L${li + 1} · MAX' : 'L${li + 1}', style: VText.m(9)),
                                          selected: (items['${w.name}:level'] as num?)?.toInt() == li + 1 || (items['${w.name}:level'] == null && li == it.levels.length - 1),
                                          onSelected: (_) => save([
                                            for (final x in list)
                                              x['id'] == cur['id'] ? {...x, 'items': li == it.levels.length - 1 ? ({...items}..remove('${w.name}:level')) : {...items, '${w.name}:level': li + 1}} : x,
                                          ], 'Level changed'),
                                        ),
                                      ),
                                  ]),
                                ),
                            ])),
                            if (it != null) ...[
                              Text(d.owns(it.id) ? 'OWNED' : priceLabel(d, it), style: VText.m(10, color: d.owns(it.id) ? VColors.green : VColors.gold)),
                              IconButton(
                                tooltip: 'Back to default',
                                icon: const Icon(Icons.close, size: 16, color: VColors.muted),
                                onPressed: () => save([
                                  for (final x in list) x['id'] == cur['id'] ? {...x, 'items': {...items}..remove(w.name)} : x,
                                ], 'Loadout updated'),
                              ),
                            ],
                          ]),
                        ),
                      ),
                    ),
                  );
                }),
            ]),
    );
  }
}

// ---------------------------------------------------------------- Value and rarity

/// Locker summary: how many skins, what they're worth, and the split by edition.
/// Total skins, their worth in VP and the Radianite to max them all, with the in-game icons.
class TotalsRow extends StatelessWidget {
  const TotalsRow({super.key, required this.count, required this.vp, required this.rp, this.worthLabel = 'WORTH', this.noun = 'SKINS'});
  final int count;
  final num vp;
  final int? rp;
  final String worthLabel, noun;
  @override
  Widget build(BuildContext context) {
    Widget cell(String label, Widget value) => Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: value),
          Text(label, style: VText.m(8)),
        ]));
    return Row(children: [
      cell('TOTAL', Text('${fmt(count)} $noun', style: VText.d(18, weight: FontWeight.w900))),
      cell(worthLabel, CurrencyAmount(Currency.vp, vp, size: 18, color: VColors.gold)),
      Expanded(
        child: InkWell(
          onTap: () => showModalBottomSheet<void>(context: context, builder: (_) => const RpOptionsSheet()),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
                child: rp == null ? Text('—', style: VText.d(18, color: VColors.muted)) : CurrencyAmount(Currency.radianite, rp!, size: 18)),
            Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(child: Text(PriceBook.instance.rpVariants ? 'RADIANITE TO MAX' : 'RADIANITE · LEVELS ONLY', style: VText.m(8), overflow: TextOverflow.ellipsis)),
              const Icon(Icons.tune, size: 10, color: VColors.muted),
            ]),
          ]),
        ),
      ),
    ]);
  }
}

/// Radianite to max: with or without the variants.
class RpOptionsSheet extends StatelessWidget {
  const RpOptionsSheet({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: PriceBook.instance,
        builder: (context, _) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('RADIANITE TO MAX', style: VText.d(20, weight: FontWeight.w900)),
              const SizedBox(height: 4),
              const Muted('The Radianite needed to unlock every level of these skins. Levels and chromas you already unlocked on your Riot account aren\'t counted.', size: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: PriceBook.instance.rpVariants,
                onChanged: PriceBook.instance.setRpVariants,
                title: const Text('Include variants', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Count the colour variants (chromas) too, not only the levels', style: TextStyle(fontSize: 11, color: VColors.muted)),
              ),
            ]),
          ),
        ),
      );
}

class VaultSummary extends StatelessWidget {
  const VaultSummary({super.key, required this.items});
  final List<Item> items;
  @override
  Widget build(BuildContext context) {
    final d = AppScope.of(context).data;
    num worth = 0;
    final counts = <String, int>{};
    for (final it in items) {
      worth += priceOf(d, it) ?? 0;
      final e = it.editionInfo?.name ?? '';
      if (e.isNotEmpty) counts[e] = (counts[e] ?? 0) + 1;
    }
    final editions = kEditions.values.toList()..sort((a, b) => a.rank.compareTo(b.rank));
    final total = counts.values.fold<int>(0, (a, b) => a + b);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // Rebuilds on its own when the "include variants" switch changes, even
        // when the list above it is cached.
        ListenableBuilder(
          listenable: PriceBook.instance,
          builder: (context, _) => TotalsRow(
            count: items.length,
            vp: worth,
            rp: () {
              final s = AppScope.of(context);
              final have = s.data.isRiotProfile ? s.riot.ownedUpgrades : const <String>{};
              return items.fold<int>(0, (a, it) => a + (PriceBook.instance.rpToMax(it, have: have, variants: PriceBook.instance.rpVariants) ?? 0));
            }(),
            worthLabel: 'VAULT WORTH',
          ),
        ),
        if (total > 0) ...[
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: SizedBox(
              height: 8,
              child: Row(children: [
                for (final e in editions)
                  if ((counts[e.name] ?? 0) > 0) Expanded(flex: counts[e.name]!, child: Container(color: Color(e.color))),
              ]),
            ),
          ),
          const SizedBox(height: 3),
          Wrap(spacing: 10, children: [
            for (final e in editions)
              if ((counts[e.name] ?? 0) > 0) Text('${e.name.toUpperCase()} ${counts[e.name]}', style: VText.m(9, color: Color(e.color))),
          ]),
        ],
      ]),
    );
  }
}

/// ValoVault look for the Locker: skins grouped by weapon in big cards.
List<Widget> vaultLookSlivers(BuildContext context, List<Item> items, String weaponOrderKey) {
  final s = AppScope.of(context);
  final order = s.catalog.weapons;
  final groups = <String, List<Item>>{};
  for (final it in items) {
    groups.putIfAbsent(it.weapon.isEmpty ? 'Other' : it.weapon, () => []).add(it);
  }
  final keys = groups.keys.toList()..sort((a, b) => (order.indexOf(a) < 0 ? 999 : order.indexOf(a)).compareTo(order.indexOf(b) < 0 ? 999 : order.indexOf(b)));
  final wide = MediaQuery.sizeOf(context).width;
  final cols = wide >= 1100 ? 4 : wide >= 700 ? 3 : 2;
  return [
    for (final k in keys) ...[
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
          child: Text('${k.toUpperCase()}  ${groups[k]!.length}', style: VText.d(20, weight: FontWeight.w900)),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        sliver: SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, crossAxisSpacing: 8, mainAxisSpacing: 8, childAspectRatio: 1.05),
          itemCount: groups[k]!.length,
          itemBuilder: (c, i) => CosmeticCard(item: groups[k]![i], onTap: () => openSkin(context, groups[k]![i].id)),
        ),
      ),
    ],
    const SliverToBoxAdapter(child: SizedBox(height: 120)),
  ];
}

/// Notes on any item (skin page).
class NoteBox extends StatefulWidget {
  const NoteBox({super.key, required this.id, required this.data});
  final String id;
  final AppData data;
  @override
  State<NoteBox> createState() => _NoteBoxState();
}

class _NoteBoxState extends State<NoteBox> {
  late final TextEditingController _c = TextEditingController(text: widget.data.noteFor(widget.id));
  bool _dirty = false;
  @override
  void dispose() {
    if (_dirty) widget.data.setNote(widget.id, _c.text);
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _c,
      minLines: 2,
      maxLines: 6,
      onChanged: (_) => _dirty = true,
      onEditingComplete: () {
        widget.data.setNote(widget.id, _c.text);
        _dirty = false;
      },
      decoration: InputDecoration(
        hintText: 'Your notes (saved and synced)',
        suffixIcon: IconButton(
          tooltip: 'Save note',
          icon: const Icon(Icons.check),
          onPressed: () {
            widget.data.setNote(widget.id, _c.text);
            _dirty = false;
            FocusScope.of(context).unfocus();
            showAppToast('Note saved');
          },
        ),
      ),
    );
  }
}
