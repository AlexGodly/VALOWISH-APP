// Weapons Wishlist (ValoVault style): your wishlist grouped by weapon, filled in
// automatically from the active profile's wishlist. Each weapon shows how many
// skins you want and what they cost together; its page shows them as cards with
// "In shop today" and "Not in rotation" marks, plus every other skin to add.
import 'package:flutter/material.dart';

import '../data/bridge.dart';
import '../data/catalog.dart';
import '../data/discover_data.dart';
import '../data/prices.dart';
import '../engine/engine.dart' show fmt;
import 'cosmetics.dart';
import 'skin_page.dart';
import 'theme.dart';
import 'widgets.dart';
import 'net_image.dart';

/// Skins in today's store (entered or from Riot) and tonight's Night Market.
Set<String> inShopToday(AppScope s) {
  final out = s.data.storeSlots.where((x) => x.isNotEmpty).toSet();
  final st = s.riot.store;
  if (st != null && s.riot.storeFor == s.riot.active?.puuid) {
    for (final o in [...st.daily, ...st.nightMarket]) {
      final id = s.catalog.skinForLevel(o.itemId);
      if (id != null) out.add(id);
    }
  }
  return out;
}

/// The weapon list, as slivers for the Collection screen.
List<Widget> weaponsWishlistSlivers(BuildContext context) {
  final s = AppScope.of(context);
  final d = s.data;
  final wish = d.wishlist.where((i) => !i.contains(':') && !d.owns(i)).map(s.catalog.item).toList();
  final shop = inShopToday(s);
  final byWeapon = <String, List<Item>>{};
  for (final it in wish) {
    if (it.weapon.isNotEmpty) byWeapon.putIfAbsent(it.weapon, () => []).add(it);
  }
  // 11.2: the same weapon order as Discover's default view (by type, then the game's order).
  DiscoverData.instance.ensureWeapons();
  const types = ['Sidearm', 'SMG', 'Shotgun', 'Rifle', 'Sniper', 'Heavy', 'Melee'];
  final discover = [
    for (final t in types)
      for (final w in DiscoverData.instance.weapons)
        if (w.category == t) w.name.toLowerCase(),
  ];
  int rank(Weapon w) {
    final i = discover.indexOf(w.name.toLowerCase());
    if (i >= 0) return i;
    for (final (gi, g) in kWeaponGroups.indexed) {
      final j = g.$3.indexWhere((n) => n.toLowerCase() == w.name.toLowerCase());
      if (j >= 0) return 1000 + gi * 50 + j;
    }
    return 9999;
  }
  final weapons = [...s.catalog.weaponList]..sort((a, b) => rank(a).compareTo(rank(b)));
  final groups = <String, List<Weapon>>{};
  for (final w in weapons) {
    groups.putIfAbsent(w.category, () => []).add(w);
  }
  num total = 0;
  for (final it in wish) {
    total += priceOf(d, it) ?? 0;
  }
  final rows = <Widget>[
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Row(children: [
        Expanded(child: Text('${weapons.length} WEAPONS · ${wish.length} WISHLISTED', style: VText.m(11))),
        Text('${fmt(total)} VP', style: VText.d(18, color: VColors.gold)),
      ]),
    ),
  ];
  for (final g in groups.entries) {
    rows.add(Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      child: Text((kCategoryNames[g.key] ?? g.key).toUpperCase(), style: VText.d(18, color: VColors.muted, weight: FontWeight.w900)),
    ));
    for (final w in g.value) {
      final mine = byWeapon[w.name] ?? const <Item>[];
      final cost = mine.fold<num>(0, (a, it) => a + (priceOf(d, it) ?? 0));
      final hot = mine.where((it) => shop.contains(it.id)).length;
      rows.add(Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
        child: Material(
          color: mine.isEmpty ? VColors.panel2 : VColors.panel,
          shape: cutShape(cut: 10, side: BorderSide(color: hot > 0 ? VColors.green : VColors.line)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => WeaponWishlistPage(weapon: w.name), settings: const RouteSettings(name: 'Weapon wishlist'))),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(children: [
                SizedBox(
                  width: 110,
                  height: 40,
                  child: w.icon.isEmpty
                      ? const SizedBox.shrink()
                      : webImage(w.icon, fit: BoxFit.contain, color: mine.isEmpty ? VColors.dim : VColors.text, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                ),
                const SizedBox(width: 14),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(w.name.toUpperCase(), style: VText.d(20, weight: FontWeight.w900, color: mine.isEmpty ? VColors.muted : VColors.text)),
                  Text(mine.isEmpty ? 'Nothing wishlisted' : '${mine.length} wishlisted · ${fmt(cost)} VP', style: VText.b(12, color: VColors.muted)),
                ])),
                if (hot > 0) const TagChip('In shop today', color: VColors.green, filled: true),
                const Icon(Icons.chevron_right, color: VColors.muted),
              ]),
            ),
          ),
        ),
      ));
    }
  }
  rows.add(const SizedBox(height: 120));
  return [SliverList.list(children: rows)];
}

/// One weapon: the skins you want (cards), then every other skin to add.
class WeaponWishlistPage extends StatefulWidget {
  const WeaponWishlistPage({super.key, required this.weapon});
  final String weapon;
  @override
  State<WeaponWishlistPage> createState() => _WeaponWishlistPageState();
}

class _WeaponWishlistPageState extends State<WeaponWishlistPage> {
  BrowserPrefs prefs = BrowserPrefs();
  String q = '';

  @override
  void initState() {
    super.initState();
    BrowserPrefs.load('weapon_page').then((p) {
      if (mounted) setState(() => prefs = p);
    });
  }

  void _changed() {
    prefs.save('weapon_page');
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.data;
    final shop = inShopToday(s);
    final all = s.catalog.skinsOf(widget.weapon);
    final ordered = d.priorityForWeapon(widget.weapon, (i) => s.catalog.item(i).weapon);
    final mine = [
      ...ordered.where((i) => d.wishlist.contains(i)).map(s.catalog.item),
      ...d.wishlist.where((i) => !ordered.contains(i) && s.catalog.item(i).weapon == widget.weapon).map(s.catalog.item),
    ].where((it) => !d.owns(it.id)).toList();
    final rest = applyBrowser(all.where((it) => !d.wishlist.contains(it.id)).toList(), prefs, d, query: q, weaponOrder: s.catalog.weapons);
    final cost = mine.fold<num>(0, (a, it) => a + (priceOf(d, it) ?? 0));
    List<Widget> badges(Item it) => [
          if (shop.contains(it.id)) const TagChip('In shop today', color: VColors.green, filled: true),
          if (mine.isNotEmpty && it.id == mine.first.id) const TagChip('Favorite', color: VColors.gold),
        ];
    return Scaffold(
      appBar: AppBar(title: Text(widget.weapon.toUpperCase())),
      body: CustomScrollView(slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
            child: Row(children: [
              Expanded(child: Text('${mine.length} WISHLISTED · ${all.length} SKINS', style: VText.m(11))),
              Text('${fmt(cost)} VP', style: VText.d(18, color: VColors.gold)),
            ]),
          ),
        ),
        if (mine.isEmpty)
          const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(16), child: Muted('No skins of this weapon on your wishlist yet. Open any skin below and switch on "On your wishlist".')))
        else
          ...browserSlivers(context, items: mine, prefs: BrowserPrefs(columns: prefs.columns), onTap: (it) => openSkin(context, it.id), badges: badges,
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8)),
        if (mine.any((it) => PriceBook.instance.inRotation(it.id) == false))
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Muted('Skins marked Limited edition are not in the daily store rotation: they only come back in bundles or special sales.', size: 11),
            ),
          ),
        PinnedHeaderSliver(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(color: VColors.bg, padding: const EdgeInsets.fromLTRB(16, 10, 16, 0), child: Text('ADD MORE ${widget.weapon.toUpperCase()} SKINS', style: VText.d(18, weight: FontWeight.w900))),
            BrowserBar(prefs: prefs, onChanged: _changed, count: rest.length, hint: 'Search ${widget.weapon} skins', onSearch: (v) => setState(() => q = v),
                weapons: const []),
          ]),
        ),
        ...browserSlivers(context, items: rest, prefs: prefs, onTap: (it) => openSkin(context, it.id), badges: badges),
      ]),
    );
  }
}
