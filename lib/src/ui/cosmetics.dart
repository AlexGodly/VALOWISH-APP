// Building blocks for every list of cosmetics: edition chips, cards in four
// view modes, the filter sheet, the sort menu and the rotation chips.
import 'dart:convert';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/app_data.dart';
import '../data/bridge.dart';
import '../data/catalog.dart';
import '../data/pass_book.dart';
import '../data/prices.dart';
import 'collection_actions.dart';
import 'theme.dart';
import 'widgets.dart';
import 'net_image.dart';
import 'premium_tabs.dart';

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
      webImage(e.icon, width: size + 5, height: size + 5, errorBuilder: (_, __, ___) => Icon(Icons.diamond, size: size + 3, color: c)),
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
        child: Text(label.toUpperCase(), style: VText.m(9, color: filled ? VColors.black : color, spacing: 0.8)),
      );
}

enum ViewMode { grid, large, list, gallery }

enum RotationFilter { all, owned, inRotation, notInRotation }

enum SortBy { standard, name, weapon, price, edition, priority, radianite, variants }

/// What one list remembers: view mode, grid size, sort, filters.
class BrowserPrefs {
  BrowserPrefs({this.mode = ViewMode.grid, this.columns = 0, this.sort = SortBy.standard, this.ascending = true,
      Set<String>? weapons, Set<String>? editions, this.rotation = RotationFilter.all, Set<String>? show, Set<String>? hide,
      Set<String>? collections, this.minPrice, this.maxPrice})
      : weapons = weapons ?? {},
        collections = collections ?? {},
        editions = editions ?? {},
        show = show ?? {},
        hide = hide ?? {};
  ViewMode mode;
  int columns;
  SortBy sort;
  bool ascending;
  Set<String> weapons, editions;
  /// Status filters (see [kStatusFlags]): only items with every [show] flag,
  /// and none with a [hide] flag.
  Set<String> show, hide;
  RotationFilter rotation;
  /// Collections (Prime, Reaver…) and a VP price range.
  Set<String> collections;
  int? minPrice, maxPrice;

  int get filterCount => weapons.length + editions.length + show.length + hide.length + collections.length + (minPrice != null || maxPrice != null ? 1 : 0);

  Map<String, dynamic> toJson() => {'mode': mode.name, 'columns': columns, 'sort': sort.name, 'asc': ascending,
        'weapons': weapons.toList(), 'editions': editions.toList(), 'rotation': rotation.name, 'show': show.toList(), 'hide': hide.toList(),
        'collections': collections.toList(), if (minPrice != null) 'min': minPrice, if (maxPrice != null) 'max': maxPrice};
  static BrowserPrefs fromJson(Map j) => BrowserPrefs(
        mode: ViewMode.values.firstWhere((m) => m.name == j['mode'], orElse: () => ViewMode.grid),
        columns: ((j['columns'] as num?)?.toInt() ?? 0).clamp(0, 8),
        sort: SortBy.values.firstWhere((m) => m.name == j['sort'], orElse: () => SortBy.standard),
        ascending: j['asc'] != false,
        weapons: {for (final w in (j['weapons'] as List? ?? const [])) '$w'},
        editions: {for (final e in (j['editions'] as List? ?? const [])) '$e'},
        rotation: RotationFilter.values.firstWhere((m) => m.name == j['rotation'], orElse: () => RotationFilter.all),
        show: {for (final e in (j['show'] as List? ?? const [])) '$e'},
        hide: {for (final e in (j['hide'] as List? ?? const [])) '$e'},
        collections: {for (final e in (j['collections'] as List? ?? const [])) '$e'},
        minPrice: (j['min'] as num?)?.toInt(),
        maxPrice: (j['max'] as num?)?.toInt(),
      );

  static Future<BrowserPrefs> load(String key, {ViewMode mode = ViewMode.grid, int columns = 0}) async {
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

/// Status filters: "Show only" or "Hide" each of these.
const Map<String, String> kStatusFlags = {
  'owned': 'Owned',
  'wishlist': 'Wishlist',
  'priority': 'Priority',
  'favorite': 'Favorites',
  'rotation': 'In rotation',
  'variants': 'Has variants',
  'levels': 'Upgradable',
  'priced': 'Has a price',
  'note': 'Has a note',
  'default': 'Default skins',
  'unknown': 'Unknown price',
  'limited': 'Limited editions',
  'battlepass': 'Battle pass items',
  'agentskin': 'Agent skins',
};

Availability _avail(Item x) => PriceBook.instance.availability(x, passOf: PassBook.instance.passOf, agentOf: PassBook.instance.agentOf, passesKnown: PassBook.instance.loaded);

bool itemHas(AppData d, Item x, String flag) => switch (flag) {
      'owned' => d.owns(x.id),
      'wishlist' => d.wishlist.contains(x.id),
      'priority' => d.priority.contains(x.id),
      'favorite' => d.favorites.contains(x.id),
      'rotation' => PriceBook.instance.inRotation(x.id) == true,
      'variants' => x.chromas.length > 1,
      'levels' => x.levels.length > 1,
      'priced' => priceOf(d, x) != null,
      'note' => d.noteFor(x.id).isNotEmpty,
      'default' => x.isDefault,
      // Unknown means a store skin nobody knows the price of (not battle pass, limited or standard skins).
      'unknown' => x.kind == 'skins' && priceOf(d, x) == null && _avail(x) == Availability.store,
      'limited' => x.kind == 'skins' && _avail(x) == Availability.limited,
      'battlepass' => PassBook.instance.passOf(x.id) != null,
      'agentskin' => PassBook.instance.agentOf(x.id) != null,
      _ => false,
    };

/// Filters, rotation and sorting applied to a list of skins.
/// A skin's collection: its name without the weapon ("Prime Vandal" → "Prime").
String collectionOf(Item x) {
  if (x.kind != 'skins' || x.weapon.isEmpty) return '';
  final n = x.name.trim();
  if (n.toLowerCase().endsWith(' ${x.weapon.toLowerCase()}')) return n.substring(0, n.length - x.weapon.length).trim();
  final parts = n.split(' ');
  return parts.length > 1 ? parts.sublist(0, parts.length - 1).join(' ') : n;
}

List<Item> applyBrowser(List<Item> items, BrowserPrefs p, AppData d, {String query = '', List<String>? weaponOrder}) {
  final q = query.trim().toLowerCase();
  final book = PriceBook.instance;
  final out = items.where((x) {
    if (q.isNotEmpty && !'${x.name} ${x.weapon} ${x.edition}'.toLowerCase().contains(q)) return false;
    if (p.weapons.isNotEmpty && !p.weapons.contains(x.weapon)) return false;
    if (p.editions.isNotEmpty && !p.editions.contains(x.edition)) return false;
    if (p.collections.isNotEmpty && !p.collections.contains(collectionOf(x))) return false;
    if (p.minPrice != null || p.maxPrice != null) {
      final v = priceOf(d, x);
      if (v == null) return false;
      if (p.minPrice != null && v < p.minPrice!) return false;
      if (p.maxPrice != null && v > p.maxPrice!) return false;
    }
    for (final f in p.show) {
      if (!itemHas(d, x, f)) return false;
    }
    for (final f in p.hide) {
      if (itemHas(d, x, f)) return false;
    }
    switch (p.rotation) {
      case RotationFilter.all:
        return true;
      case RotationFilter.owned:
        return d.owns(x.id);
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
    case SortBy.edition:
      out.sort((a, b) => (a.editionInfo?.rank ?? -1).compareTo(b.editionInfo?.rank ?? -1));
    case SortBy.priority:
      final prio = d.priority;
      int rank(Item x) => prio.contains(x.id) ? prio.indexOf(x.id) : 1 << 30;
      out.sort((a, b) => rank(a).compareTo(rank(b)));
    case SortBy.radianite:
      out.sort((a, b) => (book.rpToMax(a) ?? -1).compareTo(book.rpToMax(b) ?? -1));
    case SortBy.variants:
      out.sort((a, b) => a.chromas.length.compareTo(b.chromas.length));
  }
  return p.ascending || p.sort == SortBy.standard ? out : out.reversed.toList();
}

/// One cosmetic as a card. [large] is the wide one-per-row layout.
class CosmeticCard extends StatelessWidget {
  const CosmeticCard({super.key, required this.item, this.onTap, this.onLongPress, this.large = false, this.compact = false, this.badges = const [], this.priceOverride});
  final Item item;
  final VoidCallback? onTap, onLongPress;
  final bool large, compact;
  final List<Widget> badges;
  final String? priceOverride;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.data;
    final c = itemColor(item);
    final owned = d.owns(item.id);
    final wanted = d.wishlist.contains(item.id);
    final av = item.kind == 'skins' ? _avail(item) : Availability.accessory;
    final limited = av == Availability.limited;
    final pass = PassBook.instance.passOf(item.id) != null;
    final price = priceOverride ?? priceLabel(d, item);
    // The label already says it when there's no price: no duplicate badge then.
    final label = price == 'Limited edition' || price == 'Battle pass skin' || price == 'Not sold' || price.endsWith("'s weapon");
    return LayoutBuilder(builder: (context, box) {
      final tiny = !large && box.maxWidth < 120;
      final small = !large && box.maxWidth < 170;
      return Material(
        color: Colors.transparent,
        shape: cutShape(cut: tiny ? 8 : 12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          onSecondaryTap: onLongPress,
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
                // 18.0.1: small cards still show their badges (the Priority rank).
                if (tiny && badges.isNotEmpty) Wrap(spacing: 2, runSpacing: 2, children: badges),
                if (!tiny)
                  Row(children: [
                    Flexible(child: EditionChip(item, size: small ? 9 : 10, iconOnly: box.maxWidth < 130)),
                    const Spacer(),
                    if (large && item.weapon.isNotEmpty) TagChip(item.weapon),
                    if (wanted) Padding(padding: const EdgeInsets.only(left: 4), child: Icon(Icons.favorite, color: VColors.red, size: small ? 14 : 16)),
                  ]),
                // The art takes whatever room the card has, so big cards (desktop) get big art.
                Expanded(child: Padding(
                  padding: EdgeInsets.symmetric(vertical: tiny ? 2 : 6),
                  child: LayoutBuilder(builder: (c, b) => Center(child: Art(item, height: b.maxHeight.isFinite ? b.maxHeight : 80))),
                )),
                if (!tiny && (owned || ((limited || pass) && !label) || badges.isNotEmpty))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Wrap(spacing: 4, runSpacing: 4, children: [
                      if (owned) const TagChip('Owned', color: VColors.green),
                      if (limited && !label) const TagChip('Limited edition', color: VColors.violet),
                      if (pass && !label) const TagChip('Battle pass', color: VColors.green),
                      ...badges,
                    ]),
                  ),
                // Full names: up to two lines instead of cutting them off.
                if (!tiny || box.maxWidth >= 90)
                  Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis,
                      style: VText.d(tiny ? 12 : (large ? 22 : (box.maxWidth / 14).clamp(13, 19).toDouble()), weight: FontWeight.w800, height: 1.05)),
                // Where it comes from (battle pass, an agent, limited…) on its own line, in full.
                if (label && !tiny)
                  Text(price, maxLines: 2, style: VText.m(10, color: VColors.violet)),
                Row(children: [
                  if (!tiny && item.weapon.isNotEmpty && !large)
                    Expanded(child: Text(item.weapon, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(11, color: VColors.muted)))
                  else if (!tiny && item.kind != 'skins')
                    Expanded(child: Text(kKindNames[item.kind] ?? '', style: VText.b(11, color: VColors.muted)))
                  else
                    const Spacer(),
                  if (!label || tiny) Flexible(
                      child: Text(price, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.right,
                          style: VText.d(tiny ? 11 : (box.maxWidth / 16).clamp(13, 17).toDouble(), color: price.endsWith('VP') || price.endsWith('KC') || price == 'Included' ? VColors.gold : label ? VColors.violet : VColors.dim, weight: FontWeight.w700))),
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
  const CosmeticRow({super.key, required this.item, this.onTap, this.onLongPress, this.trailing, this.badges = const []});
  final Item item;
  final List<Widget> badges;
  final VoidCallback? onTap, onLongPress;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    final d = AppScope.of(context).data;
    final owned = d.owns(item.id), wanted = d.wishlist.contains(item.id);
    final c = itemColor(item);
    final wide = MediaQuery.sizeOf(context).width >= 900;
    return Dismissible(
      key: ValueKey('row-${item.id}'),
      confirmDismiss: (dir) async {
        if (dir == DismissDirection.startToEnd) {
          d.toggle('wishlist', item.id);
          showAppToast(wanted ? 'Removed from wishlist' : 'Added to wishlist');
        } else if (lockerLocked(AppScope.of(context))) {
          showAppToast(kLockerLockedMessage);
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
        onLongPress: onLongPress,
        onSecondaryTap: onLongPress,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(color: VColors.panel, border: Border(left: BorderSide(color: c, width: 3), bottom: const BorderSide(color: VColors.line))),
          child: Row(children: [
            if (badges.isNotEmpty) Padding(padding: const EdgeInsets.only(right: 8), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [for (final b in badges) Padding(padding: const EdgeInsets.only(bottom: 2), child: b)])),
            SizedBox(width: wide ? 130 : 84, child: Art(item, height: wide ? 52 : 34)),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(wide ? 16 : 14, weight: FontWeight.w700)),
              Row(children: [
                EditionChip(item, size: 9, iconOnly: true),
                const SizedBox(width: 4),
                Flexible(child: Text([if (item.weapon.isNotEmpty) item.weapon else kKindNames[item.kind] ?? '', priceLabel(d, item)].where((x) => x.isNotEmpty).join(' · '),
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
      this.showRotation = true, this.showFilters = true, this.weapons = const [], this.extra, this.skinsOnly = true, this.noun = 'skin', this.nouns = 'skins'});
  /// False for accessories and agents: no daily-store rotation chips.
  final bool skinsOnly;
  /// What the list holds ("skin"/"skins", "spray"/"sprays", "agent"/"agents"…).
  final String noun, nouns;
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
  static const _rotationIcons = {
    RotationFilter.all: Icons.apps,
    RotationFilter.owned: Icons.check_circle_outline,
    RotationFilter.inRotation: Icons.autorenew,
    RotationFilter.notInRotation: Icons.block,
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
                  decoration: InputDecoration(hintText: '$hint · $count', prefixIcon: const Icon(Icons.search, size: 20), isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 8)),
                ),
              ),
            )
          else
            Expanded(child: Text('$count result${count == 1 ? '' : 's'}', style: VText.m(11))),
          const SizedBox(width: 4),
          // All / Owned / In rotation / Not in rotation, folded into one button.
          if (showRotation)
            PopupMenuButton<RotationFilter>(
              tooltip: '${_rotationLabels[prefs.rotation]}: ${skinsOnly ? _rotationHelp[prefs.rotation] : prefs.rotation == RotationFilter.owned ? 'only what you own' : 'everything'}',
              initialValue: prefs.rotation,
              icon: Icon(_rotationIcons[prefs.rotation], color: prefs.rotation == RotationFilter.all ? null : VColors.red),
              onSelected: (r) {
                prefs.rotation = r;
                onChanged();
              },
              itemBuilder: (_) => [
                for (final r in RotationFilter.values)
                  if ((rotationKnown && skinsOnly) || r == RotationFilter.all || r == RotationFilter.owned)
                    PopupMenuItem(
                      value: r,
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(_rotationIcons[r], color: prefs.rotation == r ? VColors.red : null),
                        title: Text(_rotationLabels[r]!),
                        subtitle: skinsOnly ? Text(_rotationHelp[r]!, style: const TextStyle(fontSize: 11)) : null,
                      ),
                    ),
              ],
            ),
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
                  await showFilterSheet(context, prefs, weapons, skins: skinsOnly);
                  onChanged();
                },
              ),
            ),
        ]),
        if (extra != null) extra!,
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
          CheckedPopupMenuItem<Object>(value: 0, checked: prefs.columns == 0, child: const Text('Auto (fill the width)')),
          for (final c in const [1, 2, 3, 4, 5, 6, 7, 8])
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
  static const _names = kSortNames;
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

const Map<SortBy, String> kSortNames = {
  SortBy.standard: 'Default order', SortBy.name: 'Name', SortBy.weapon: 'Weapon', SortBy.price: 'Price', SortBy.edition: 'Tier',
  SortBy.priority: 'Priority rank', SortBy.radianite: 'Radianite to max', SortBy.variants: 'Number of variants',
};

const Map<String, String> kCategoryNames = {
  'sidearms': 'Sidearms', 'smgs': 'SMGs', 'shotguns': 'Shotguns', 'rifles': 'Rifles', 'snipers': 'Snipers',
  'machineguns': 'Heavy', 'melee': 'Melee', 'other': 'Other',
};

/// Sort, status (show only / hide), weapon and tier filters in one compact
/// sheet, with Reset and Apply. [sort] off hides the sort part.
/// 11.0.2: a weapon to pick in filters, as its picture with the name under it, so
/// you can find it at a glance. [weapon] null is "All".
class WeaponPick extends StatelessWidget {
  const WeaponPick({super.key, required this.weapon, required this.selected, required this.onTap, this.label});
  final Weapon? weapon;
  final bool selected;
  final VoidCallback onTap;
  final String? label;
  @override
  Widget build(BuildContext context) {
    final w = weapon;
    return Tooltip(
      message: label ?? w?.name ?? 'All weapons',
      child: Material(
        color: selected ? VColors.red.withValues(alpha: 0.18) : VColors.panel2,
        shape: cutShape(cut: 6, side: BorderSide(color: selected ? VColors.red : VColors.line, width: selected ? 1.6 : 1)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 92,
            height: 56,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 6, 4),
              child: Column(children: [
                Expanded(
                  child: w == null || w.icon.isEmpty
                      ? Icon(w == null ? Icons.apps : Icons.gps_fixed, size: 20, color: selected ? VColors.white : VColors.muted)
                      : ColorFiltered(
                          colorFilter: ColorFilter.mode(selected ? VColors.white : const VColor(0xFFB8BFC6), BlendMode.srcIn),
                          child: webImage(w.icon, fit: BoxFit.contain),
                        ),
                ),
                const SizedBox(height: 3),
                Text((label ?? w?.name ?? 'All').toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: VText.m(8.5, color: selected ? VColors.white : VColors.muted, spacing: 0.8)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// A sideways row of weapon pictures with "All" first, for filters (names in [names]).
class WeaponPickRow extends StatelessWidget {
  const WeaponPickRow({super.key, required this.names, required this.value, required this.onChanged, this.allLabel = 'All'});
  final List<String> names;
  final String value;
  final ValueChanged<String> onChanged;
  final String allLabel;
  @override
  Widget build(BuildContext context) {
    final byName = {for (final w in AppScope.of(context).catalog.weaponList) w.name: w};
    return SizedBox(
      height: 60,
      child: ListView(scrollDirection: Axis.horizontal, children: [
        Padding(padding: const EdgeInsets.only(right: 6), child: WeaponPick(weapon: null, label: allLabel, selected: value.isEmpty, onTap: () => onChanged(''))),
        for (final n in names)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: WeaponPick(weapon: byName[n] ?? Weapon(id: n, name: n, category: ''), selected: value == n, onTap: () => onChanged(n)),
          ),
      ]),
    );
  }
}

Future<void> showFilterSheet(BuildContext context, BrowserPrefs prefs, List<Weapon> weapons, {bool sort = true, bool skins = true}) {
  final w = Set.of(prefs.weapons), e = Set.of(prefs.editions), show = Set.of(prefs.show), hide = Set.of(prefs.hide), cols = Set.of(prefs.collections);
  int? minP = prefs.minPrice, maxP = prefs.maxPrice;
  var colQuery = '';
  final allCollections = skins
      ? ({for (final x in AppScope.of(context).catalog.kind('skins')) if (!x.isDefault) collectionOf(x)}..remove('')).toList()
      : <String>[];
  allCollections.sort();
  var by = prefs.sort;
  var asc = prefs.ascending;
  final wide = MediaQuery.sizeOf(context).width >= 760;
  Widget content(BuildContext c) => StatefulBuilder(builder: (c, set) {
        final groups = <String, List<Weapon>>{};
        for (final x in weapons) {
          groups.putIfAbsent(x.category, () => []).add(x);
        }
        Widget chip(String label, bool on, VoidCallback tap, {Widget? icon, Color color = VColors.red}) => PremiumChip(
              avatar: icon,
              label: Text(label),
              selected: on,
              showCheckmark: false,
              selectedColor: color.withValues(alpha: 0.22),
              side: BorderSide(color: on ? color : VColors.line),
              visualDensity: VisualDensity.compact,
              onSelected: (_) => tap(),
            );
        // Tap cycles: off → show only → hide → off.
        Widget status(String flag, String label) {
          final st = show.contains(flag) ? 1 : hide.contains(flag) ? 2 : 0;
          return PremiumChip(
            avatar: Icon(st == 1 ? Icons.check : st == 2 ? Icons.block : Icons.circle_outlined, size: 15,
                color: st == 1 ? VColors.green : st == 2 ? VColors.red : VColors.muted),
            label: Text(st == 2 ? 'Hide $label' : st == 1 ? 'Only $label' : label),
            selected: st != 0,
            showCheckmark: false,
            selectedColor: (st == 1 ? VColors.green : VColors.red).withValues(alpha: 0.18),
            side: BorderSide(color: st == 1 ? VColors.green : st == 2 ? VColors.red : VColors.line),
            visualDensity: VisualDensity.compact,
            onSelected: (_) => set(() {
              if (st == 0) {
                show.add(flag);
              } else if (st == 1) {
                show.remove(flag);
                hide.add(flag);
              } else {
                hide.remove(flag);
              }
            }),
          );
        }
        final n = w.length + e.length + show.length + hide.length + cols.length + (minP != null || maxP != null ? 1 : 0);
        return FractionallySizedBox(
          heightFactor: wide ? 1 : 0.86,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
              child: Row(children: [
                Expanded(child: Text('Sort & filter', style: VText.d(22, weight: FontWeight.w900))),
                IconButton(onPressed: () => Navigator.pop(c), icon: const Icon(Icons.close)),
              ]),
            ),
            Expanded(
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 12), children: [
                if (sort) ...[
                  const Eyebrow('sort'),
                  const SizedBox(height: 6),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final m in SortBy.values)
                      if (skins || const [SortBy.standard, SortBy.name, SortBy.priority].contains(m)) chip(kSortNames[m]!, by == m, () => set(() => by = m)),
                    chip(asc ? 'Ascending' : 'Descending', true, () => set(() => asc = !asc), icon: Icon(asc ? Icons.arrow_upward : Icons.arrow_downward, size: 15), color: VColors.gold),
                  ]),
                  const SizedBox(height: 14),
                ],
                const Eyebrow('show only / hide'),
                const SizedBox(height: 2),
                Text('Tap once for "only", twice to hide, three times to clear.', style: VText.b(11, color: VColors.muted)),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final f in kStatusFlags.entries)
                    if (skins || const ['owned', 'wishlist', 'priority', 'favorite', 'note'].contains(f.key)) status(f.key, f.value),
                ]),
                if (skins && weapons.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  const Eyebrow('weapon'),
                  for (final g in groups.entries) ...[
                    Padding(padding: const EdgeInsets.only(top: 8, bottom: 4), child: Text(kCategoryNames[g.key] ?? g.key, style: VText.b(11, color: VColors.muted))),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      for (final x in g.value)
                        WeaponPick(weapon: x, selected: w.contains(x.name), onTap: () => set(() => w.contains(x.name) ? w.remove(x.name) : w.add(x.name))),
                    ]),
                  ],
                ],
                if (skins) ...[
                  const SizedBox(height: 14),
                  const Eyebrow('tier'),
                  const SizedBox(height: 6),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final ed in kEditions.values)
                      chip(ed.name, e.contains(ed.name), () => set(() => e.contains(ed.name) ? e.remove(ed.name) : e.add(ed.name)), color: Color(ed.color),
                          icon: webImage(ed.icon, width: 16, height: 16, errorBuilder: (_, __, ___) => Icon(Icons.diamond, size: 14, color: Color(ed.color)))),
                  ]),
                  const SizedBox(height: 14),
                  const Eyebrow('price (vp)'),
                  Row(children: [
                    Expanded(child: TextFormField(
                      initialValue: minP?.toString() ?? '',
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'From', isDense: true),
                      onChanged: (v) => set(() => minP = int.tryParse(v.trim())),
                    )),
                    const SizedBox(width: 10),
                    Expanded(child: TextFormField(
                      initialValue: maxP?.toString() ?? '',
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'To', isDense: true),
                      onChanged: (v) => set(() => maxP = int.tryParse(v.trim())),
                    )),
                  ]),
                  const SizedBox(height: 14),
                  const Eyebrow('collection'),
                  TextField(
                    decoration: const InputDecoration(prefixIcon: Icon(Icons.search, size: 18), hintText: 'Prime, Reaver, Glitchpop…', isDense: true),
                    onChanged: (v) => set(() => colQuery = v.trim().toLowerCase()),
                  ),
                  const SizedBox(height: 6),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final c in cols) chip(c, true, () => set(() => cols.remove(c))),
                    for (final c in allCollections.where((c) => !cols.contains(c) && (colQuery.isEmpty || c.toLowerCase().contains(colQuery))).take(colQuery.isEmpty ? 12 : 40))
                      chip(c, false, () => set(() => cols.add(c))),
                  ]),
                ],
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
                        show.clear();
                        hide.clear();
                        cols.clear();
                        minP = null;
                        maxP = null;
                        by = SortBy.standard;
                        asc = true;
                      }), child: const Text('Reset'))),
                  const SizedBox(width: 10),
                  Expanded(child: FilledButton(onPressed: () {
                    prefs.weapons = w;
                    prefs.editions = e;
                    prefs.show = show;
                    prefs.hide = hide;
                    prefs.collections = cols;
                    prefs.minPrice = minP;
                    prefs.maxPrice = maxP;
                    prefs.sort = by;
                    prefs.ascending = asc;
                    Navigator.pop(c);
                  }, child: Text('Apply${n > 0 ? ' ($n)' : ''}'))),
                ]),
              ),
            ),
          ]),
        );
      });
  if (wide) {
    return showDialog(
      context: context,
      builder: (c) => Dialog(
        backgroundColor: VColors.bg,
        shape: cutShape(cut: 16, side: const BorderSide(color: VColors.line)),
        child: ConstrainedBox(constraints: BoxConstraints(maxWidth: 760, maxHeight: MediaQuery.sizeOf(context).height * 0.86), child: content(c)),
      ),
    );
  }
  return showModalBottomSheet(context: context, isScrollControlled: true, backgroundColor: VColors.bg, builder: content);
}

/// The list itself, in the chosen view mode. Returns slivers for a CustomScrollView.
List<Widget> browserSlivers(BuildContext context, {required List<Item> items, required BrowserPrefs prefs, required void Function(Item) onTap,
    double aspect = 1.0, EdgeInsets padding = const EdgeInsets.fromLTRB(12, 8, 12, 120), List<Widget> Function(Item)? badges}) {
  if (items.isEmpty) return const [];
  final wide = MediaQuery.sizeOf(context).width;
  // Long-press: the item menu (or select it); taps select while selecting.
  Selection.instance.visible = items;
  final userTap = onTap;
  onTap = (it) => Selection.instance.tap(context, it, userTap);
  void hold(Item it) => Selection.instance.hold(context, it);
  Widget pick(Item it, Widget child) => Selectable(id: it.id, child: child);
  switch (prefs.mode) {
    case ViewMode.list:
      return [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(0, padding.top, 0, padding.bottom),
          sliver: SliverList.builder(itemCount: items.length, itemBuilder: (c, i) => pick(items[i], CosmeticRow(item: items[i], onTap: () => onTap(items[i]), onLongPress: () => hold(items[i]), badges: badges?.call(items[i]) ?? const []))),
        ),
      ];
    case ViewMode.large:
      return [
        SliverPadding(
          padding: padding,
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 560, mainAxisExtent: 210, crossAxisSpacing: 8, mainAxisSpacing: 8),
            itemCount: items.length,
            itemBuilder: (c, i) => pick(items[i], CosmeticCard(item: items[i], large: true, onTap: () => onTap(items[i]), onLongPress: () => hold(items[i]), badges: badges?.call(items[i]) ?? const [])),
          ),
        ),
      ];
    case ViewMode.gallery:
      return [SliverToBoxAdapter(child: _Gallery(items: items, onTap: onTap, badges: badges))];
    case ViewMode.grid:
      // "N per row" means exactly N on every screen. Auto fills the width
      // with cards about 200 wide, so desktop uses all its space.
      final SliverGridDelegate grid = prefs.columns > 0
          ? SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: prefs.columns, crossAxisSpacing: 6, mainAxisSpacing: 6, childAspectRatio: aspect)
          : SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: wide >= 700 ? 220 : 190, crossAxisSpacing: 6, mainAxisSpacing: 6, childAspectRatio: aspect);
      return [
        SliverPadding(
          padding: padding,
          sliver: SliverGrid.builder(
            gridDelegate: grid,
            itemCount: items.length,
            itemBuilder: (c, i) => pick(items[i], CosmeticCard(item: items[i], onTap: () => onTap(items[i]), onLongPress: () => hold(items[i]), badges: badges?.call(items[i]) ?? const [])),
          ),
        ),
      ];
  }
}

/// Full-width swipeable art. Works with a mouse too: drag, scroll wheel, arrow buttons or ← →.
class _Gallery extends StatefulWidget {
  const _Gallery({required this.items, required this.onTap, this.badges});
  final List<Item> items;
  final void Function(Item) onTap;
  final List<Widget> Function(Item)? badges;
  @override
  State<_Gallery> createState() => _GalleryState();
}

class _GalleryState extends State<_Gallery> {
  late final PageController _c;
  int page = 0;

  @override
  void initState() {
    super.initState();
    _c = PageController(viewportFraction: 0.86);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _go(int d) {
    final n = (page + d).clamp(0, widget.items.length - 1);
    _c.animateToPage(n, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.sizeOf(context).height * 0.62;
    return Focus(
      autofocus: false,
      onKeyEvent: (_, e) {
        if (e is! KeyDownEvent) return KeyEventResult.ignored;
        if (e.logicalKey == LogicalKeyboardKey.arrowRight) {
          _go(1);
          return KeyEventResult.handled;
        }
        if (e.logicalKey == LogicalKeyboardKey.arrowLeft) {
          _go(-1);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: SizedBox(
        height: h,
        child: Stack(children: [
          ScrollConfiguration(
            behavior: ScrollConfiguration.of(context).copyWith(dragDevices: PointerDeviceKind.values.toSet()),
            child: PageView.builder(
              controller: _c,
              onPageChanged: (i) => setState(() => page = i),
              itemCount: widget.items.length,
              itemBuilder: (c, i) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                child: CosmeticCard(item: widget.items[i], large: true, onTap: () => widget.onTap(widget.items[i]), badges: widget.badges?.call(widget.items[i]) ?? const []),
              ),
            ),
          ),
          if (page > 0)
            Positioned(left: 4, top: h / 2 - 24, child: IconButton.filledTonal(onPressed: () => _go(-1), icon: const Icon(Icons.chevron_left))),
          if (page < widget.items.length - 1)
            Positioned(right: 4, top: h / 2 - 24, child: IconButton.filledTonal(onPressed: () => _go(1), icon: const Icon(Icons.chevron_right))),
          Positioned(bottom: 0, left: 0, right: 0, child: Center(child: Text('${page + 1} / ${widget.items.length}', style: VText.m(10)))),
        ]),
      ),
    );
  }
}
