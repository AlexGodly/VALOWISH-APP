import 'package:flutter/material.dart';

import '../data/bridge.dart';
import '../data/catalog.dart';
import '../data/prices.dart';
import '../engine/engine.dart' show fmt;
import 'package:shared_preferences/shared_preferences.dart';

import 'collection_actions.dart';
import 'insights.dart';
import 'collection_tools.dart';
import 'cosmetics.dart';
import 'shell_tabs.dart';
import 'skin_page.dart';
import 'weapons_wishlist.dart';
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
    ('weapons', 'BY WEAPON', Icons.gps_fixed),
    ('owned', 'LOCKER', Icons.inventory_2_outlined),
    ('favorites', 'FAVORITES', Icons.star_border),
    ('priority', 'PRIORITY', Icons.format_list_numbered),
    ('browse', 'ALL SKINS', Icons.grid_view),
    ('extras', 'ACCESSORIES & AGENTS', Icons.style_outlined),
  ];

  static const _extraKinds = [
    ('playercards', 'PLAYER CARDS', Icons.badge_outlined, 'player card', 'player cards'),
    ('buddies', 'GUN BUDDIES', Icons.key_outlined, 'gun buddy', 'gun buddies'),
    ('sprays', 'SPRAYS', Icons.format_paint_outlined, 'spray', 'sprays'),
    ('playertitles', 'TITLES', Icons.title, 'title', 'titles'),
    ('flex', 'FLEX', Icons.sports_martial_arts_outlined, 'flex item', 'flex items'),
    ('agents', 'AGENTS', Icons.person_outline, 'agent', 'agents'),
  ];
  (String, String) get _noun {
    if (tab != 'extras') return ('skin', 'skins');
    final k = _extraKinds.firstWhere((k) => k.$1 == extraKind, orElse: () => _extraKinds.first);
    return (k.$4, k.$5);
  }
  String extraKind = 'playercards';
  bool vaultLook = false;

  BrowserPrefs get prefs => _prefs[tab] ??= BrowserPrefs();

  @override
  void initState() {
    super.initState();
    collectionJump.addListener(_jump);
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => vaultLook = p.getBool('valowish_vault_look') ?? false);
    });
    for (final t in _tabs) {
      BrowserPrefs.load('collection_${t.$1}').then((p) {
        if (mounted) setState(() => _prefs[t.$1] = p);
      });
    }
  }

  @override
  void dispose() {
    collectionJump.removeListener(_jump);
    super.dispose();
  }

  void _jump() {
    final t = collectionJump.value;
    if (t == null) return;
    collectionJump.value = null;
    if (_tabs.any((x) => x.$1 == t)) setState(() => tab = t);
  }

  void _setVaultLook(bool v) {
    setState(() => vaultLook = v);
    SharedPreferences.getInstance().then((p) => p.setBool('valowish_vault_look', v));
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
      if (tab == 'extras') {
        s.catalog.ensure(extraKind);
        if (d.isRiotProfile) s.riot.loadOwnedExtras(s.catalog);
      }
      final base = tab == 'weapons'
          ? <Item>[]
          : tab == 'extras'
          ? [
              for (final x in s.catalog.kind(extraKind))
                if (prefs.rotation != RotationFilter.owned || d.owns(x.id)) x,
            ]
          : tab == 'browse'
          ? s.catalog.kind('skins').where((x) => !x.isDefault).toList()
          : d.ids(tab).where((i) => !i.contains(':')).map(s.catalog.item).toList();
      final items = applyBrowser(base, tab == 'extras' ? (BrowserPrefs.fromJson(prefs.toJson())..rotation = RotationFilter.all) : prefs, d,
          query: q, weaponOrder: s.catalog.weapons);
      final reorder = tab == 'priority' && q.isEmpty && prefs.filterCount == 0 && prefs.rotation == RotationFilter.all && prefs.sort == SortBy.standard;
      final bottom = ShellTabs.bottom(context);
      ShellTabs.publish('Collection', !bottom ? const [] : [
        TabRowSpec([
          for (final t in _tabs)
            TabEntry(t.$1, t.$1 == 'extras' ? 'Accessories' : t.$2, t.$3,
                count: t.$1 == 'browse' || t.$1 == 'weapons' || t.$1 == 'extras' ? null : d.ids(t.$1).where((i) => !i.contains(':')).length),
          const TabEntry('tierlists', 'Tier lists', Icons.leaderboard_outlined, action: true),
          const TabEntry('loadouts', 'Loadouts', Icons.view_quilt_outlined, action: true),
        ], tab, (id) {
          if (id == 'tierlists' || id == 'loadouts') {
            Navigator.of(context).push(MaterialPageRoute(builder: (_) => id == 'tierlists' ? const TierListsScreen() : const LoadoutsScreen()));
          } else {
            setState(() => tab = id);
          }
        }),
        if (tab == 'extras')
          TabRowSpec([
            for (final k in _extraKinds) TabEntry(k.$1, k.$2, k.$3, count: s.catalog.has(k.$1) ? s.catalog.kind(k.$1).length : null),
          ], extraKind, (id) => setState(() => extraKind = id)),
      ]);
      final tools = Container(
        color: VColors.bg,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (tab == 'owned')
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Row(children: [
                Text('LOOK', style: VText.m(10)),
                const SizedBox(width: 8),
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(visualDensity: VisualDensity.compact),
                  segments: const [ButtonSegment(value: false, label: Text('DEFAULT')), ButtonSegment(value: true, label: Text('BY WEAPON'))],
                  selected: {vaultLook},
                  onSelectionChanged: (v) => _setVaultLook(v.first),
                ),
              ]),
            ),
          if (tab != 'weapons') BrowserBar(
            prefs: prefs,
            onChanged: _changed,
            count: items.length,
            hint: tab == 'browse' ? 'Search every skin' : tab == 'extras' ? 'Search ${_noun.$2}' : 'Search this list',
            skinsOnly: tab != 'extras',
            noun: _noun.$1,
            nouns: _noun.$2,
            onSearch: (v) => setState(() => q = v),
            weapons: s.catalog.weaponList,
          ),
        ]),
      );
      return CustomScrollView(slivers: [
        if (bottom) ...[
          // Phones: the tabs live above the dock; the search and filters
          // slide away when you scroll down and come back when you scroll up.
          SliverFloatingHeader(child: tools),
          if (tab == 'wishlist') const SliverToBoxAdapter(child: _WishlistSummary()),
          if (tab == 'owned') SliverToBoxAdapter(child: VaultSummary(items: items)),
        ] else ...[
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
                        label: Text(t.$1 == 'browse' || t.$1 == 'weapons' || t.$1 == 'extras' ? t.$2 : '${t.$2} · ${d.ids(t.$1).where((i) => !i.contains(':')).length}'),
                        selected: tab == t.$1,
                        onSelected: (_) => setState(() => tab = t.$1),
                      ),
                    ),
                  for (final tool in [('TIER LISTS', Icons.leaderboard_outlined, const TierListsScreen()), ('LOADOUTS', Icons.view_quilt_outlined, const LoadoutsScreen())])
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ActionChip(
                        visualDensity: VisualDensity.compact,
                        avatar: Icon(tool.$2, size: 16),
                        label: Text(tool.$1),
                        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => tool.$3)),
                      ),
                    ),
                ]),
              ),
              if (tab == 'extras')
                SizedBox(
                  height: 38,
                  child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(16, 4, 16, 0), children: [
                    for (final k in _extraKinds)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          visualDensity: VisualDensity.compact,
                          avatar: Icon(k.$3, size: 16, color: extraKind == k.$1 ? VColors.gold : VColors.muted),
                          label: Text('${k.$2}${s.catalog.has(k.$1) ? ' · ${s.catalog.kind(k.$1).length}' : ''}'),
                          selected: extraKind == k.$1,
                          onSelected: (_) => setState(() => extraKind = k.$1),
                        ),
                      ),
                  ]),
                ),
              if (tab == 'owned')
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: Row(children: [
                    Text('LOOK', style: VText.m(10)),
                    const SizedBox(width: 8),
                    SegmentedButton<bool>(
                      showSelectedIcon: false,
                      style: const ButtonStyle(visualDensity: VisualDensity.compact),
                      segments: const [ButtonSegment(value: false, label: Text('DEFAULT')), ButtonSegment(value: true, label: Text('BY WEAPON'))],
                      selected: {vaultLook},
                      onSelectionChanged: (v) => _setVaultLook(v.first),
                    ),
                  ]),
                ),
              if (tab != 'weapons') BrowserBar(
                prefs: prefs,
                onChanged: _changed,
                count: items.length,
                hint: tab == 'browse' ? 'Search every skin' : tab == 'extras' ? 'Search ${_noun.$2}' : 'Search this list',
                skinsOnly: tab != 'extras',
                noun: _noun.$1,
                nouns: _noun.$2,
                onSearch: (v) => setState(() => q = v),
                weapons: s.catalog.weaponList,
              ),
              if (tab == 'wishlist') const _WishlistSummary(),
              if (tab == 'owned') VaultSummary(items: items),
            ]),
          ),
        ),
        ],
        if (tab == 'weapons')
          ...weaponsWishlistSlivers(context)
        else if (tab == 'owned' && vaultLook && items.isNotEmpty)
          ...vaultLookSlivers(context, items, '')
        else if (tab == 'extras' && extraKind == 'playertitles' && items.isNotEmpty)
          SliverList.builder(itemCount: items.length, itemBuilder: (c, i) => CosmeticRow(item: items[i], onTap: () => openSkin(context, items[i].id)))
        else if (reorder)
          const _PriorityList()
        else if (items.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(child: Padding(padding: const EdgeInsets.all(24), child: Muted(
              !s.catalog.has('skins') && tab == 'browse'
                  ? (s.catalog.error ?? 'Loading skins…')
                  : base.isEmpty
                      ? (tab == 'extras' ? 'No ${_noun.$2} yet.' : 'Nothing here yet. Use ALL SKINS to find skins.')
                      : 'No ${_noun.$1} matches these filters.',
            ))),
          )
        else
          ...browserSlivers(context, items: items, prefs: prefs, onTap: (it) => openSkin(context, it.id),
              aspect: tab != 'extras' ? 1.0 : extraKind == 'playercards' ? 0.62 : extraKind == 'agents' ? 0.8 : 1.0),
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
    final left = d.wishlist.where((i) => !d.owns(i) && !i.contains(':')).toList();
    num cost = 0;
    var unknown = 0;
    int? rpMax = PriceBook.instance.rp.isEmpty ? null : 0;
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
      if (rpMax != null) rpMax += PriceBook.instance.rpToMax(it) ?? 0;
    }
    final need = cost - d.vp;
    final top = perWeapon.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return InkWell(
      onTap: () => setState(() => open = !open),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TotalsRow(count: d.wishlist.where((i) => !i.contains(':')).length, vp: cost, rp: rpMax, worthLabel: 'VP TO GET ALL'),
          Row(children: [
            Expanded(child: Text('${left.length} still to get${unknown > 0 ? ' · $unknown unpriced' : ''}', style: VText.m(9))),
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
            CompletionBar(label: 'WISHLIST PROGRESS', owned: d.wishlist.where(d.owns).length, total: d.wishlist.length, compact: true),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  showDragHandle: true,
                  builder: (c) => DraggableScrollableSheet(
                    expand: false,
                    initialChildSize: 0.8,
                    builder: (c, ctl) => ListView(controller: ctl, padding: const EdgeInsets.fromLTRB(16, 0, 16, 32), children: const [WishlistProgress()]),
                  ),
                ),
                icon: const Icon(Icons.insights, size: 16),
                label: const Text('PROGRESS BY CATEGORY AND WEAPON'),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}

class _PriorityList extends StatefulWidget {
  const _PriorityList();
  @override
  State<_PriorityList> createState() => _PriorityListState();
}

/// Priority: one line per skin (rank, full name, edition, price). Long-press
/// rows to pick several, then drag one of them or type a position to move them
/// all together. Tap the rank to type a new position.
class _PriorityListState extends State<_PriorityList> {
  final Set<String> picked = {};

  Future<int?> _askPosition(BuildContext context, int max, int now) async {
    final v = await askText(context, title: 'MOVE TO POSITION', initial: '$now', number: true, hint: '1 – $max');
    final n = int.tryParse((v ?? '').trim());
    if (n == null) return null;
    return n.clamp(1, max) - 1;
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.data;
    final ids = d.priority;
    picked.removeWhere((x) => !ids.contains(x));
    if (ids.isEmpty) {
      return const SliverFillRemaining(hasScrollBody: false, child: Center(child: Muted('Add skins to Priority from their page to rank them.')));
    }
    final group = [for (final x in ids) if (picked.contains(x)) x];
    final bar = picked.isEmpty
        ? Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Muted('Drag to reorder · tap a rank to type a position · long-press to pick several', size: 11),
          )
        : Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Panel(
              accent: VColors.red,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 4, children: [
                Text('${picked.length} PICKED', style: VText.d(15, weight: FontWeight.w900)),
                TextButton(onPressed: () => d.movePriorityGroup(group, 0), child: const Text('TOP')),
                TextButton(onPressed: () => d.movePriorityGroup(group, ids.length), child: const Text('BOTTOM')),
                TextButton(onPressed: () async {
                  final to = await _askPosition(context, ids.length - group.length + 1, ids.indexOf(group.first) + 1);
                  if (to != null) d.movePriorityGroup(group, to);
                }, child: const Text('POSITION…')),
                TextButton(onPressed: () {
                  undoable(d, 'Removed ${group.length} from Priority', () {
                    d.db['priority'] = ids.where((x) => !group.contains(x)).toList();
                    d.save();
                  });
                  setState(picked.clear);
                }, child: const Text('REMOVE')),
                IconButton(tooltip: 'Done', icon: const Icon(Icons.close, size: 18), onPressed: () => setState(picked.clear)),
              ]),
            ),
          );
    return SliverMainAxisGroup(slivers: [
      SliverToBoxAdapter(child: bar),
      SliverPadding(padding: const EdgeInsets.only(bottom: 120), sliver: SliverReorderableList(
      itemCount: ids.length,
      // onReorderItem gives the final position (onReorder would need it shifted by one).
      onReorderItem: (from, to) {
        // Dragging a picked row moves every picked row with it.
        if (picked.length > 1 && picked.contains(ids[from])) {
          final before = ids.take(to).where((x) => !picked.contains(x)).length;
          d.movePriorityGroup(group, before);
        } else {
          d.reorderPriority(from, to);
        }
      },
      // The dragged row is drawn in an overlay: give it a Material, or hovering it
      // with a mouse throws (and the drop never lands).
      proxyDecorator: (child, i, anim) => Material(color: Colors.transparent, elevation: 6, shadowColor: Colors.black, child: child),
      itemBuilder: (c, i) {
        final it = s.catalog.item(ids[i]);
        final e = it.editionInfo;
        final on = picked.contains(ids[i]);
        return Padding(
          key: ValueKey(ids[i]),
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: InkWell(
            onTap: picked.isNotEmpty ? () => setState(() => on ? picked.remove(ids[i]) : picked.add(ids[i])) : () => openSkin(context, ids[i]),
            onLongPress: () => setState(() => on ? picked.remove(ids[i]) : picked.add(ids[i])),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              decoration: BoxDecoration(
                color: on ? VColors.red.withValues(alpha: 0.14) : VColors.panel,
                border: Border(left: BorderSide(color: on ? VColors.red : (e == null ? VColors.line : Color(e.color)), width: 3)),
              ),
              child: Row(children: [
                InkWell(
                  onTap: () async {
                    final to = await _askPosition(context, ids.length, i + 1);
                    if (to != null) d.reorderPriority(i, to);
                  },
                  child: SizedBox(width: 44, child: Text('#${i + 1}', style: VText.d(16, color: VColors.red, weight: FontWeight.w900))),
                ),
                SizedBox(width: 64, height: 28, child: Art(it, height: 28)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text.rich(TextSpan(children: [
                    TextSpan(text: it.name, style: VText.b(13, weight: FontWeight.w700)),
                    if (e != null) TextSpan(text: '  ${e.name.toUpperCase()}', style: VText.m(9, color: Color(e.color))),
                    if (d.tiers[ids[i]] != null) TextSpan(text: '  ${d.tiers[ids[i]]!.toUpperCase()}', style: VText.m(9)),
                  ]), maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                Text(priceLabel(d, it), style: VText.m(11, color: VColors.gold)),
                ReorderableDragStartListener(index: i, child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.drag_handle, color: VColors.muted))),
              ]),
            ),
          ),
        );
      },
    )),
    ]);
  }
}
