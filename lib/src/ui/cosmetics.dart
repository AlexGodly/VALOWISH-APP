// Building blocks for every list of cosmetics: edition chips, cards in four
// view modes, the filter sheet, the sort menu and the rotation chips.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/app_data.dart';
import '../data/bridge.dart';
import '../data/catalog.dart';
import '../data/prices.dart';
import 'theme.dart';
import 'widgets.dart';

Color itemColor(Item it) {
  final e = it.editionInfo;
  return e != null ? Color(e.color) : editionColor(it.edition);
}

const Map<String, String> kKindNames = {
  'skins': 'Skin', 'buddies': 'Gun Buddy', 'sprays': 'Spray', 'playercards': 'Player Card', 'playertitles': 'Title',
  'flex': 'Flex', 'bundles': 'Bundle',
};

/// Edition icon and name in the edition's color.
class EditionChip extends StatelessWidget {
  const EditionChip(this.item, {super.key, this.size = 11, this.iconOnly = false});
  final Item item;
  final double size;
  final bool iconOnly;
  @override
  Widget build(BuildContext context) {
    final e = item.editionInfo;
    if (e == null) return const SizedBox.shrink();
    final c = Color(e.color);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Image.network(e.icon, width: size + 5, height: size + 5, errorBuilder: (_, __, ___) => Icon(Icons.diamond, size: size + 3, color: c)),
      if (!iconOnly) ...[
        const SizedBox(width: 4),
        Text(e.name.toUpperCase(), style: VText.m(size, color: c, spacing: 1)),
      ],
    ]);
  }
}

/// A small label chip (Owned, Limited edition, In shop today…).
class TagChip extends StatelessWidget {
  const TagChip(this.label, {super.key, this.color = VColors.muted, this.filled = false});
  final String label;
  final Color color;
  final bool filled;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: ShapeDecoration(
          color: filled ? color : color.withValues(alpha: 0.14),
          shape: cutShape(cut: 4, side: BorderSide(color: color.withValues(alpha: 0.5))),
        ),
        child: Text(label.toUpperCase(), style: VText.m(9, color: filled ? Colors.black : color, spacing: 0.8)),
      );
}

enum ViewMode { grid, large, list, gallery }

enum RotationFilter { all, owned, inRotation, notInRotation }

enum SortBy { standard, name, weapon, price }

/// What one list remembers: view mode, grid size, sort, filters.
class BrowserPrefs {
  BrowserPrefs({this.mode = ViewMode.grid, this.columns = 2, this.sort = SortBy.standard, this.ascending = true,
      Set<String>? weapons, Set<String>? editions, this.rotation = RotationFilter.all})
      : weapons = weapons ?? {},
        editions = editions ?? {};
  ViewMode mode;
  int columns;
  SortBy sort;
  bool ascending;
  Set<String> weapons, editions;
  RotationFilter rotation;

  int get filterCount => weapons.length + editions.length;

  Map<String, dynamic> toJson() => {'mode': mode.name, 'columns': columns, 'sort': sort.name, 'asc': ascending,
        'weapons': weapons.toList(), 'editions': editions.toList(), 'rotation': rotation.name};
  static BrowserPrefs fromJson(Map j) => BrowserPrefs(
        mode: ViewMode.values.firstWhere((m) => m.name == j['mode'], orElse: () => ViewMode.grid),
        columns: ((j['columns'] as num?)?.toInt() ?? 2).clamp(1, 8),
        sort: SortBy.values.firstWhere((m) => m.name == j['sort'], orElse: () => SortBy.standard),
        ascending: j['asc'] != false,
        weapons: {for (final w in (j['weapons'] as List? ?? const [])) '$w'},
        editions: {for (final e in (j['editions'] as List? ?? const [])) '$e'},
        rotation: RotationFilter.values.firstWhere((m) => m.name == j['rotation'], orElse: () => RotationFilter.all),
      );

  static Future<BrowserPrefs> load(String key, {ViewMode mode = ViewMode.grid, int columns = 2}) async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString('valowish_browser_$key');
      if (raw != null) return fromJson(jsonDecode(raw) as Map);
    } catch (_) {}
    return BrowserPrefs(mode: mode, columns: columns);
  }

  Future<void> save(String key) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString('valowish_browser_$key', jsonEncode(toJson()));
    } catch (_) {}
  }
}

/// Filters, rotation and sorting applied to a list of skins.
List<Item> applyBrowser(List<Item> items, BrowserPrefs p, AppData d, {String query = '', List<String>? weaponOrder}) {
  final q = query.trim().toLowerCase();
  final book = PriceBook.instance;
  final out = items.where((x) {
    if (q.isNotEmpty && !'${x.name} ${x.weapon} ${x.edition}'.toLowerCase().contains(q)) return false;
    if (p.weapons.isNotEmpty && !p.weapons.contains(x.weapon)) return false;
    if (p.editions.isNotEmpty && !p.editions.contains(x.edition)) return false;
    switch (p.rotation) {
      case RotationFilter.all:
        return true;
      case RotationFilter.owned:
        return d.owned.contains(x.id);
      case RotationFilter.inRotation:
        return book.inRotation(x.id) == true;
      case RotationFilter.notInRotation:
        return book.inRotation(x.id) == false;
    }
  }).toList();
  int byPrice(Item a, Item b) => (priceOf(d, a) ?? -1).compareTo(priceOf(d, b) ?? -1);
  int byWeapon(Item a, Item b) {
    final o = weaponOrder ?? const [];
    final c = o.indexOf(a.weapon).compareTo(o.indexOf(b.weapon));
    return c != 0 ? c : a.name.compareTo(b.name);
  }
  switch (p.sort) {
    case SortBy.standard:
      break;
    case SortBy.name:
      out.sort((a, b) => a.name.compareTo(b.name));
    case SortBy.weapon:
      out.sort(byWeapon);
    case SortBy.price:
      out.sort(byPrice);
  }
  return p.ascending || p.sort == SortBy.standard ? out : out.reversed.toList();
}

/// One cosmetic as a card. [large] is the wide one-per-row layout.
class CosmeticCard extends StatelessWidget {
  const CosmeticCard({super.key, required this.item, this.onTap, this.large = false, this.compact = false, this.badges = const [], this.priceOverride});
  final Item item;
  final VoidCallback? onTap;
  final bool large, compact;
  final List<Widget> badges;
  final String? priceOverride;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.data;
    final c = itemColor(item);
    final owned = d.owned.contains(item.id);
    final wanted = d.wishlist.contains(item.id);
    final limited = item.kind == 'skins' && PriceBook.instance.inRotation(item.id) == false;
    final price = priceOverride ?? priceLabel(d, item);
    return LayoutBuilder(builder: (context, box) {
      final tiny = !large && box.maxWidth < 120;
      final small = !large && box.maxWidth < 170;
      return Material(
        color: Colors.transparent,
        shape: cutShape(cut: tiny ? 8 : 12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Ink(
            decoration: ShapeDecoration(
              shape: cutShape(cut: tiny ? 8 : 12, side: BorderSide(color: c.withValues(alpha: 0.4))),
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [
                Color.alphaBlend(c.withValues(alpha: 0.34), VColors.panel),
                Color.alphaBlend(c.withValues(alpha: 0.08), VColors.panel2),
              ]),
            ),
            child: Padding(
              padding: EdgeInsets.all(tiny ? 6 : 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (!tiny)
                  Row(children: [
                    Flexible(child: EditionChip(item, size: small ? 9 : 10, iconOnly: small)),
                    const Spacer(),
                    if (large && item.weapon.isNotEmpty) TagChip(item.weapon),
                    if (wanted) Padding(padding: const EdgeInsets.only(left: 4), child: Icon(Icons.favorite, color: VColors.red, size: small ? 14 : 16)),
                  ]),
                Expanded(child: Padding(padding: EdgeInsets.symmetric(vertical: tiny ? 2 : 6), child: Center(child: Art(item, height: large ? 110 : (tiny ? 40 : 70))))),
                if (!tiny && (owned || limited || badges.isNotEmpty))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Wrap(spacing: 4, runSpacing: 4, children: [
                      if (owned) const TagChip('Owned', color: VColors.green),
                      if (limited) const TagChip('Limited edition', color: VColors.violet),
                      ...badges,
                    ]),
                  ),
                if (!tiny || box.maxWidth >= 90)
                  Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(tiny ? 12 : (large ? 20 : 15), weight: FontWeight.w800)),
                Row(children: [
                  if (!tiny && item.weapon.isNotEmpty && !large)
                    Expanded(child: Text(item.weapon, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(11, color: VColors.muted)))
                  else if (!tiny && item.kind != 'skins')
                    Expanded(child: Text(kKindNames[item.kind] ?? '', style: VText.b(11, color: VColors.muted)))
                  else
                    const Spacer(),
                  Text(price, style: VText.d(tiny ? 11 : 14, color: price.endsWith('VP') ? VColors.gold : VColors.dim, weight: FontWeight.w700)),
                ]),
              ]),
            ),
          ),
        ),
      );
    });
  }
}

/// One cosmetic as a compact row; swipe right to wishlist, left to mark owned.
class CosmeticRow extends StatelessWidget {
  const CosmeticRow({super.key, required this.item, this.onTap, this.trailing});
  final Item item;
  final VoidCallback? onTap;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    final d = AppScope.of(context).data;
    final owned = d.owned.contains(item.id), wanted = d.wishlist.contains(item.id);
    final c = itemColor(item);
    return Dismissible(
      key: ValueKey('row-${item.id}'),
      confirmDismiss: (dir) async {
        if (dir == DismissDirection.startToEnd) {
          d.toggle('wishlist', item.id);
          showAppToast(wanted ? 'Removed from wishlist' : 'Added to wishlist');
        } else {
          d.toggle('owned', item.id);
          showAppToast(owned ? 'Removed from Locker' : 'Marked owned');
        }
        return false;
      },
      background: Container(alignment: Alignment.centerLeft, padding: const EdgeInsets.only(left: 18), color: VColors.red.withValues(alpha: 0.25),
          child: const Icon(Icons.favorite, color: VColors.red)),
      secondaryBackground: Container(alignment: Alignment.centerRight, padding: const EdgeInsets.only(right: 18), color: VColors.green.withValues(alpha: 0.2),
          child: const Icon(Icons.check, color: VColors.green)),
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(color: VColors.panel, border: Border(left: BorderSide(color: c, width: 3), bottom: const BorderSide(color: VColors.line))),
          child: Row(children: [
            SizedBox(width: 84, child: Art(item, height: 34)),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w700)),
              Row(children: [
                EditionChip(item, size: 9, iconOnly: true),
                const SizedBox(width: 4),
                Flexible(child: Text([if (item.weapon.isNotEmpty) item.weapon else kKindNames[item.kind] ?? '', priceLabel(d, item)].join(' · '),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(11, color: VColors.muted))),
              ]),
            ])),
            if (owned) const Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.check_circle, color: VColors.green, size: 18)),
            trailing ??
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: wanted ? 'Remove from wishlist' : 'Wishlist',
                  icon: Icon(wanted ? Icons.favorite : Icons.favorite_border, color: VColors.red, size: 20),
                  onPressed: () => d.toggle('wishlist', item.id),
                ),
          ]),
        ),
      ),
    );
  }
}

/// The bar above every list: search, result count, view switch, sort and filters.
class BrowserBar extends StatelessWidget {
  const BrowserBar({super.key, required this.prefs, required this.onChanged, required this.count, this.onSearch, this.hint = 'Search',
      this.showRotation = true, this.showFilters = true, this.weapons = const [], this.extra});
  final BrowserPrefs prefs;
  final VoidCallback onChanged;
  final int count;
  final ValueChanged<String>? onSearch;
  final String hint;
  final bool showRotation, showFilters;
  final List<Weapon> weapons;
  final Widget? extra;

  static const _rotationLabels = {
    RotationFilter.all: 'All',
    RotationFilter.owned: 'Owned',
    RotationFilter.inRotation: 'In rotation',
    RotationFilter.notInRotation: 'Not in rotation',
  };
  static const _rotationHelp = {
    RotationFilter.all: 'Every skin.',
    RotationFilter.owned: 'Skins in your Locker.',
    RotationFilter.inRotation: 'Skins eligible for the daily store.',
    RotationFilter.notInRotation: 'Excluded from the daily store. Separate sales or rewards may still be available.',
  };

  @override
  Widget build(BuildContext context) {
    final rotationKnown = PriceBook.instance.rotationKnown;
    return Container(
      color: VColors.bg.withValues(alpha: 0.96),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          if (onSearch != null)
            Expanded(
              child: SizedBox(
                height: 40,
                child: TextField(
                  onChanged: onSearch,
                  decoration: InputDecoration(hintText: hint, prefixIcon: const Icon(Icons.search, size: 20), isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 8)),
                ),
              ),
            )
          else
            Expanded(child: Text('$count RESULT${count == 1 ? '' : 'S'}', style: VText.m(11))),
          const SizedBox(width: 4),
          _ViewSwitch(prefs: prefs, onChanged: onChanged),
          _SortButton(prefs: prefs, onChanged: onChanged),
          if (showFilters)
            Badge(
              isLabelVisible: prefs.filterCount > 0,
              label: Text('${prefs.filterCount}'),
              backgroundColor: VColors.red,
              child: IconButton(
                tooltip: 'Filters',
                icon: const Icon(Icons.tune),
                onPressed: () async {
                  await showFilterSheet(context, prefs, weapons);
                  onChanged();
                },
              ),
            ),
        ]),
        if (extra != null) extra!,
        if (showRotation) ...[
          const SizedBox(height: 4),
          SizedBox(
            height: 34,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final r in RotationFilter.values)
                if (rotationKnown || r == RotationFilter.all || r == RotationFilter.owned)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(_rotationLabels[r]!),
                      selected: prefs.rotation == r,
                      onSelected: (_) {
                        prefs.rotation = r;
                        onChanged();
                      },
                    ),
                  ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              '$count result${count == 1 ? '' : 's'} · ${_rotationHelp[prefs.rotation]}'
              '${rotationKnown ? '' : ' Sign in with Riot to see which skins rotate in the daily store.'}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: VText.b(11, color: VColors.muted),
            ),
          ),
        ],
      ]),
    );
  }
}

class _ViewSwitch extends StatelessWidget {
  const _ViewSwitch({required this.prefs, required this.onChanged});
  final BrowserPrefs prefs;
  final VoidCallback onChanged;
  static const _icons = {ViewMode.grid: Icons.grid_view, ViewMode.large: Icons.view_agenda_outlined, ViewMode.list: Icons.view_list, ViewMode.gallery: Icons.photo_library_outlined};
  static const _names = {ViewMode.grid: 'Grid', ViewMode.large: 'Large cards', ViewMode.list: 'List', ViewMode.gallery: 'Gallery'};
  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<Object>(
      tooltip: 'View',
      icon: Icon(_icons[prefs.mode]),
      onSelected: (v) {
        if (v is ViewMode) prefs.mode = v;
        if (v is int) prefs.columns = v;
        onChanged();
      },
      itemBuilder: (_) => [
        for (final m in ViewMode.values)
          CheckedPopupMenuItem<Object>(value: m, checked: prefs.mode == m, child: Row(children: [Icon(_icons[m], size: 18), const SizedBox(width: 8), Text(_names[m]!)])),
        if (prefs.mode == ViewMode.grid) ...[
          const PopupMenuDivider(),
          for (final c in const [1, 2, 3, 4, 5, 6])
            CheckedPopupMenuItem<Object>(value: c, checked: prefs.columns == c, child: Text('$c per row')),
        ],
      ],
    );
  }
}

class _SortButton extends StatelessWidget {
  const _SortButton({required this.prefs, required this.onChanged});
  final BrowserPrefs prefs;
  final VoidCallback onChanged;
  static const _names = {SortBy.standard: 'Default order', SortBy.name: 'By name', SortBy.weapon: 'By weapon', SortBy.price: 'By price'};
  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<Object>(
      tooltip: 'Sort',
      icon: const Icon(Icons.swap_vert),
      onSelected: (v) {
        if (v is SortBy) prefs.sort = v;
        if (v is bool) prefs.ascending = v;
        onChanged();
      },
      itemBuilder: (_) => [
        for (final m in SortBy.values) CheckedPopupMenuItem<Object>(value: m, checked: prefs.sort == m, child: Text(_names[m]!)),
        const PopupMenuDivider(),
        CheckedPopupMenuItem<Object>(value: true, checked: prefs.ascending, child: const Text('Ascending')),
        CheckedPopupMenuItem<Object>(value: false, checked: !prefs.ascending, child: const Text('Descending')),
      ],
    );
  }
}

const Map<String, String> kCategoryNames = {
  'sidearms': 'Sidearms', 'smgs': 'SMGs', 'shotguns': 'Shotguns', 'rifles': 'Rifles', 'snipers': 'Snipers',
  'machineguns': 'Heavy', 'melee': 'Melee', 'other': 'Other',
};

/// Weapon type and tier filters (multi-select), with Reset and Apply.
Future<void> showFilterSheet(BuildContext context, BrowserPrefs prefs, List<Weapon> weapons) {
  final w = Set.of(prefs.weapons), e = Set.of(prefs.editions);
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: VColors.bg,
    builder: (c) => StatefulBuilder(builder: (c, set) {
      final groups = <String, List<Weapon>>{};
      for (final x in weapons) {
        groups.putIfAbsent(x.category, () => []).add(x);
      }
      Widget tile(String label, bool on, VoidCallback tap, {Widget? icon, Color color = VColors.red}) => InkWell(
            onTap: tap,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              decoration: ShapeDecoration(
                color: on ? color.withValues(alpha: 0.18) : VColors.panel,
                shape: cutShape(cut: 6, side: BorderSide(color: on ? color : VColors.line)),
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (icon != null) SizedBox(height: 26, child: icon),
                const SizedBox(height: 4),
                Text(label.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(10, color: on ? VColors.text : VColors.muted, spacing: 0.8)),
              ]),
            ),
          );
      return FractionallySizedBox(
        heightFactor: 0.88,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
            child: Row(children: [
              Expanded(child: Text('FILTERS', style: VText.d(24, weight: FontWeight.w900))),
              IconButton(onPressed: () => Navigator.pop(c), icon: const Icon(Icons.close)),
            ]),
          ),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
              const Eyebrow('weapon type'),
              for (final g in groups.entries) ...[
                Padding(padding: const EdgeInsets.only(top: 10, bottom: 6), child: Text(kCategoryNames[g.key] ?? g.key, style: VText.b(12, color: VColors.muted))),
                GridView.count(
                  crossAxisCount: 3,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 6,
                  crossAxisSpacing: 6,
                  childAspectRatio: 1.9,
                  children: [
                    for (final x in g.value)
                      tile(x.name, w.contains(x.name), () => set(() => w.contains(x.name) ? w.remove(x.name) : w.add(x.name)),
                          icon: x.icon.isEmpty ? null : Image.network(x.icon, fit: BoxFit.contain, color: VColors.text, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              const Eyebrow('tier'),
              const SizedBox(height: 8),
              GridView.count(
                crossAxisCount: 3,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 6,
                crossAxisSpacing: 6,
                childAspectRatio: 1.9,
                children: [
                  for (final ed in kEditions.values)
                    tile(ed.name, e.contains(ed.name), () => set(() => e.contains(ed.name) ? e.remove(ed.name) : e.add(ed.name)),
                        color: Color(ed.color), icon: Image.network(ed.icon, errorBuilder: (_, __, ___) => Icon(Icons.diamond, color: Color(ed.color)))),
                ],
              ),
            ]),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Row(children: [
                Expanded(child: OutlinedButton(onPressed: () => set(() {
                      w.clear();
                      e.clear();
                    }), child: const Text('RESET'))),
                const SizedBox(width: 10),
                Expanded(child: FilledButton(onPressed: () {
                  prefs.weapons = w;
                  prefs.editions = e;
                  Navigator.pop(c);
                }, child: Text('APPLY${w.length + e.length > 0 ? ' (${w.length + e.length})' : ''}'))),
              ]),
            ),
          ),
        ]),
      );
    }),
  );
}

/// The list itself, in the chosen view mode. Returns slivers for a CustomScrollView.
List<Widget> browserSlivers(BuildContext context, {required List<Item> items, required BrowserPrefs prefs, required void Function(Item) onTap,
    double aspect = 1.0, EdgeInsets padding = const EdgeInsets.fromLTRB(12, 8, 12, 120), List<Widget> Function(Item)? badges}) {
  if (items.isEmpty) return const [];
  final wide = MediaQuery.sizeOf(context).width;
  switch (prefs.mode) {
    case ViewMode.list:
      return [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(0, padding.top, 0, padding.bottom),
          sliver: SliverList.builder(itemCount: items.length, itemBuilder: (c, i) => CosmeticRow(item: items[i], onTap: () => onTap(items[i]))),
        ),
      ];
    case ViewMode.large:
      return [
        SliverPadding(
          padding: padding,
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 560, mainAxisExtent: 210, crossAxisSpacing: 8, mainAxisSpacing: 8),
            itemCount: items.length,
            itemBuilder: (c, i) => CosmeticCard(item: items[i], large: true, onTap: () => onTap(items[i]), badges: badges?.call(items[i]) ?? const []),
          ),
        ),
      ];
    case ViewMode.gallery:
      return [
        SliverToBoxAdapter(
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.62,
            child: PageView.builder(
              controller: PageController(viewportFraction: 0.88),
              itemCount: items.length,
              itemBuilder: (c, i) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                child: CosmeticCard(item: items[i], large: true, onTap: () => onTap(items[i]), badges: badges?.call(items[i]) ?? const []),
              ),
            ),
          ),
        ),
      ];
    case ViewMode.grid:
      // More columns fit on tablets and desktop.
      final cols = (prefs.columns * (wide >= 1100 ? 2 : wide >= 700 ? 1.5 : 1)).round().clamp(1, 12);
      return [
        SliverPadding(
          padding: padding,
          sliver: SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, crossAxisSpacing: 6, mainAxisSpacing: 6, childAspectRatio: aspect),
            itemCount: items.length,
            itemBuilder: (c, i) => CosmeticCard(item: items[i], onTap: () => onTap(items[i]), badges: badges?.call(items[i]) ?? const []),
          ),
        ),
      ];
  }
}
