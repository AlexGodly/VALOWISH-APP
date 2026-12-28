// Sorters and filters shared by the pickers (My Gear, Loadouts, bundle editor):
// sort by name, price or edition, and filter by edition, your lists and
// upgrades.
import 'package:flutter/material.dart';

import '../data/app_data.dart';
import '../data/bridge.dart';
import '../data/catalog.dart';
import 'cosmetics.dart' show itemHas;
import 'net_image.dart';
import 'theme.dart';
import 'premium_tabs.dart';

const List<(String, String)> kItemSorts = [
  ('name', 'NAME A–Z'),
  ('name-desc', 'NAME Z–A'),
  ('price-desc', 'PRICE HIGH → LOW'),
  ('price', 'PRICE LOW → HIGH'),
  ('edition-desc', 'RAREST FIRST'),
  ('edition', 'COMMONEST FIRST'),
];

/// Filters the pickers offer. Edition ids are kept in [editions].
class ItemFilter {
  ItemFilter({this.sort = 'name'});
  String sort;
  final Set<String> editions = {};
  /// owned · wishlist · favorites · variants · upgraded · equipped
  final Set<String> flags = {};

  bool get active => editions.isNotEmpty || flags.isNotEmpty;
  void clear() {
    editions.clear();
    flags.clear();
  }

  /// [upgraded] says whether you unlocked more than the base level of a skin.
  List<Item> apply(AppData d, Iterable<Item> items, {bool Function(Item)? upgraded, bool Function(Item)? equipped, String query = ''}) {
    final q = query.trim().toLowerCase();
    final out = items.where((it) {
      if (q.isNotEmpty && !'${it.name} ${it.weapon} ${it.edition}'.toLowerCase().contains(q)) return false;
      if (editions.isNotEmpty && !editions.contains(it.editionInfo?.name ?? '')) return false;
      if (flags.contains('owned') && !d.owns(it.id)) return false;
      if (flags.contains('wishlist') && !d.wishlist.contains(it.id)) return false;
      if (flags.contains('favorites') && !d.favorites.contains(it.id)) return false;
      if (flags.contains('variants') && it.chromas.length < 2) return false;
      if (flags.contains('upgraded') && !(upgraded?.call(it) ?? false)) return false;
      if (flags.contains('equipped') && !(equipped?.call(it) ?? false)) return false;
      if (flags.contains('hideUnknown') && itemHas(d, it, 'unknown')) return false;
      if (flags.contains('hideLimited') && itemHas(d, it, 'limited')) return false;
      if (flags.contains('hideBattlepass') && itemHas(d, it, 'battlepass')) return false;
      if (flags.contains('onlyBattlepass') && !itemHas(d, it, 'battlepass')) return false;
      if (flags.contains('onlyAgent') && !itemHas(d, it, 'agentskin')) return false;
      if (flags.contains('hideAgent') && itemHas(d, it, 'agentskin')) return false;
      return true;
    }).toList();
    num price(Item it) => priceOf(d, it) ?? -1;
    int rank(Item it) => it.editionInfo?.rank ?? -1;
    int byName(Item a, Item b) => a.name.toLowerCase().compareTo(b.name.toLowerCase());
    out.sort((a, b) {
      if (a.isDefault != b.isDefault) return a.isDefault ? -1 : 1;
      final r = switch (sort) {
        'name-desc' => byName(b, a),
        'price-desc' => price(b).compareTo(price(a)),
        'price' => (price(a) < 0 ? 1 << 30 : price(a)).compareTo(price(b) < 0 ? 1 << 30 : price(b)),
        'edition-desc' => rank(b).compareTo(rank(a)),
        'edition' => rank(a).compareTo(rank(b)),
        _ => byName(a, b),
      };
      return r != 0 ? r : byName(a, b);
    });
    return out;
  }
}

/// The sort menu and filter chips for a picker. [flags] lists the flag filters to offer.
class ItemFilterBar extends StatelessWidget {
  const ItemFilterBar({super.key, required this.filter, required this.items, required this.onChanged, this.flags = const ['owned', 'wishlist', 'favorites']});
  final ItemFilter filter;
  final Iterable<Item> items;
  final VoidCallback onChanged;
  final List<String> flags;

  static const _flagNames = {
    'owned': 'OWNED',
    'wishlist': 'WISHLIST',
    'favorites': 'FAVORITES',
    'variants': 'HAS VARIANTS',
    'upgraded': 'UPGRADED',
    'equipped': 'EQUIPPED',
    'hideUnknown': 'HIDE UNKNOWN PRICE',
    'hideLimited': 'HIDE LIMITED',
    'hideBattlepass': 'HIDE BATTLE PASS',
    'onlyBattlepass': 'BATTLE PASS ONLY',
    'onlyAgent': 'AGENT SKINS ONLY',
    'hideAgent': 'HIDE AGENT SKINS',
  };

  @override
  Widget build(BuildContext context) {
    final eds = <String, Edition>{};
    for (final it in items) {
      final e = it.editionInfo;
      if (e != null) eds[e.name] = e;
    }
    final editions = eds.values.toList()..sort((a, b) => b.rank.compareTo(a.rank));
    final sortName = kItemSorts.firstWhere((x) => x.$1 == filter.sort, orElse: () => kItemSorts.first).$2;
    return SizedBox(
      height: 40,
      child: ListView(scrollDirection: Axis.horizontal, children: [
        PopupMenuButton<String>(
          tooltip: 'Sort',
          onSelected: (v) {
            filter.sort = v;
            onChanged();
          },
          itemBuilder: (_) => [
            for (final o in kItemSorts)
              PopupMenuItem(value: o.$1, child: Row(children: [
                Icon(filter.sort == o.$1 ? Icons.radio_button_checked : Icons.radio_button_off, size: 16, color: filter.sort == o.$1 ? VColors.red : VColors.muted),
                const SizedBox(width: 8),
                Text(o.$2),
              ])),
          ],
          child: Chip(
            avatar: const Icon(Icons.sort, size: 16, color: VColors.red),
            label: Text(sortName),
            side: const BorderSide(color: VColors.red),
          ),
        ),
        const SizedBox(width: 6),
        // Every picker can hide skins with an unknown price, limited editions and battle pass items.
        for (final f in [...flags, 'hideUnknown', 'hideLimited', 'hideBattlepass', 'onlyBattlepass', 'hideAgent', 'onlyAgent'])
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: PremiumChip(
              label: Text(_flagNames[f] ?? f.toUpperCase()),
              selected: filter.flags.contains(f),
              onSelected: (v) {
                v ? filter.flags.add(f) : filter.flags.remove(f);
                onChanged();
              },
            ),
          ),
        if (editions.length > 1)
          for (final e in editions)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: PremiumChip(
                avatar: e.icon.isEmpty ? null : webImage(e.icon, width: 16, height: 16),
                label: Text(e.name.toUpperCase()),
                selected: filter.editions.contains(e.name),
                selectedColor: Color(e.color).withValues(alpha: 0.35),
                onSelected: (v) {
                  v ? filter.editions.add(e.name) : filter.editions.remove(e.name);
                  onChanged();
                },
              ),
            ),
        if (filter.active)
          TextButton.icon(
            onPressed: () {
              filter.clear();
              onChanged();
            },
            icon: const Icon(Icons.filter_alt_off, size: 16),
            label: const Text('CLEAR'),
          ),
      ]),
    );
  }
}

/// "12 of 40" under a filtered list.
Widget countLine(int shown, int total, String what) => Text(shown == total ? '$total ${what.toUpperCase()}' : '$shown OF $total ${what.toUpperCase()}', style: VText.m(10));
