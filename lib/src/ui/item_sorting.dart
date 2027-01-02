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
import 'widgets.dart' show AppScope;

/// Filters the pickers offer. Edition ids are kept in [editions].
class ItemFilter {
  ItemFilter({this.sort = 'name'});
  String sort;
  final Set<String> editions = {};
  /// owned · wishlist · favorites · variants · upgraded · equipped
  final Set<String> flags = {};

  bool get active => editions.isNotEmpty || flags.isNotEmpty;
  int get count => editions.length + flags.length;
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

/// The filters of a picker: one panel with the order, what to show, editions and
/// special items (42.1). Closed, it shows what is on, one tap to take each off.
class ItemFilterBar extends StatefulWidget {
  const ItemFilterBar({super.key, required this.filter, required this.items, required this.onChanged, this.flags = const ['owned', 'wishlist', 'favorites'], this.open});
  final ItemFilter filter;
  final Iterable<Item> items;
  final VoidCallback onChanged;
  final List<String> flags;

  /// Opened by the page (My Gear's filter button). Null: it has its own button.
  final bool? open;

  @override
  State<ItemFilterBar> createState() => _ItemFilterBarState();
}

const _green = VColor(0xFF3DD68C), _blue = VColor(0xFF4FB8E8);

const _flagLooks = <String, (String, IconData, Color)>{
  'owned': ('Owned', Icons.inventory_2_outlined, _green),
  'equipped': ('Equipped', Icons.check_circle_outline, _green),
  'variants': ('Has variants', Icons.palette_outlined, VColors.violet),
  'upgraded': ('Upgraded', Icons.keyboard_double_arrow_up, _blue),
  'wishlist': ('Wishlist', Icons.favorite_border, VColors.red),
  'favorites': ('Favorites', Icons.star_border, VColors.gold),
  'onlyBattlepass': ('Battle pass only', Icons.military_tech_outlined, VColors.amber),
  'hideBattlepass': ('No battle pass', Icons.military_tech_outlined, VColors.amber),
  'onlyAgent': ('Agent skins only', Icons.person_outline, VColors.violet),
  'hideAgent': ('No agent skins', Icons.person_outline, VColors.violet),
  'hideLimited': ('No limited', Icons.hourglass_empty, VColors.red),
  'hideUnknown': ('Known prices', Icons.help_outline, VColors.muted),
};

const _sorts = [('name', 'Name', Icons.sort_by_alpha), ('price', 'Price', Icons.sell_outlined), ('edition', 'Rarity', Icons.diamond_outlined)];

class _ItemFilterBarState extends State<ItemFilterBar> {
  bool _mine = false;
  ItemFilter get f => widget.filter;

  void _do(VoidCallback change) {
    setState(change);
    widget.onChanged();
  }

  // Which special kinds there are, worked out once for a list.
  int _seenLen = -1;
  Set<String> _special = {};
  Set<String> _kinds(BuildContext context) {
    if (widget.items.length != _seenLen) {
      final d = AppScope.of(context).data;
      _seenLen = widget.items.length;
      _special = {
        for (final k in const ['battlepass', 'agentskin', 'limited', 'unknown'])
          if (widget.items.any((x) => itemHas(d, x, k))) k,
      };
    }
    return _special;
  }

  /// First tap: the best first for price and rarity, A to Z for names. Again: the other way.
  void _sort(String k) => _do(() => f.sort = f.sort == '$k-desc' ? k : f.sort == k ? '$k-desc' : k == 'name' ? k : '$k-desc');

  String _order() => switch (f.sort) {
        'name-desc' => 'Z to A',
        'price' => 'Cheapest first',
        'price-desc' => 'Most expensive first',
        'edition' => 'Most common first',
        'edition-desc' => 'Rarest first',
        _ => 'A to Z',
      };

  @override
  Widget build(BuildContext context) {
    final own = widget.open == null, open = widget.open ?? _mine;
    final eds = <String, Edition>{}, counts = <String, int>{};
    for (final it in widget.items) {
      final e = it.editionInfo;
      if (e == null) continue;
      eds[e.name] = e;
      counts[e.name] = (counts[e.name] ?? 0) + 1;
    }
    final editions = eds.values.toList()..sort((a, b) => b.rank.compareTo(a.rank));
    return AnimatedSize(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        if (own)
          Row(children: [
            FilterButton(on: _mine, count: f.count, label: true, onTap: () => setState(() => _mine = !_mine)),
            const SizedBox(width: 10),
            Expanded(child: Text(_order(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, color: VColors.muted))),
          ]),
        if (open) Padding(padding: EdgeInsets.only(top: own ? 8 : 0), child: _panel(context, editions, counts)) else if (f.active) Padding(padding: EdgeInsets.only(top: own ? 8 : 0), child: _pills(eds)),
      ]),
    );
  }

  /// What is on, while the panel is closed.
  Widget _pills(Map<String, Edition> eds) {
    Widget pill(String label, Color c, Widget lead, VoidCallback off) => Material(
          color: Colors.transparent,
          shape: cutShape(cut: 6, side: BorderSide(color: c.withValues(alpha: 0.65))),
          clipBehavior: Clip.antiAlias,
          child: Ink(
            color: c.withValues(alpha: 0.16),
            child: InkWell(
              onTap: off,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  lead,
                  const SizedBox(width: 6),
                  Text(label, style: VText.b(12.5, weight: FontWeight.w800)),
                  const SizedBox(width: 6),
                  const Icon(Icons.close, size: 14, color: VColors.muted),
                ]),
              ),
            ),
          ),
        );
    return Wrap(spacing: 7, runSpacing: 7, children: [
      for (final k in f.flags.toList())
        if (_flagLooks[k] case final x?) pill(x.$1, x.$3, Icon(x.$2, size: 15, color: x.$3), () => _do(() => f.flags.remove(k))),
      for (final k in f.editions.toList())
        pill(k, Color(eds[k]?.color ?? 0xFFFF4655), (eds[k]?.icon ?? '').isEmpty ? const Icon(Icons.diamond_outlined, size: 15) : webImage(eds[k]!.icon, width: 15, height: 15), () => _do(() => f.editions.remove(k))),
    ]);
  }

  Widget _panel(BuildContext context, List<Edition> editions, Map<String, int> counts) {
    final kinds = _kinds(context);
    Widget title(String t, [String sub = '']) => Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 9),
          child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Text(t, style: VText.d(16, weight: FontWeight.w900)),
            if (sub.isNotEmpty) ...[const SizedBox(width: 8), Flexible(child: Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, color: VColors.muted)))],
          ]),
        );
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
      decoration: ShapeDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [VColors.red.withValues(alpha: 0.1), VColors.panel, VColors.panel]),
        shape: cutShape(cut: 13, side: BorderSide(color: VColors.red.withValues(alpha: 0.35))),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.tune, size: 19, color: VColors.red),
          const SizedBox(width: 9),
          Text('Filters', style: VText.d(20, weight: FontWeight.w900)),
          if (f.active) ...[const SizedBox(width: 9), _Count(f.count)],
          const Spacer(),
          if (f.active) TextButton.icon(onPressed: () => _do(f.clear), icon: const Icon(Icons.restart_alt, size: 17), label: const Text('Reset')) else const SizedBox(height: 36),
        ]),
        title('Order', _order()),
        Row(children: [
          for (final (i, o) in _sorts.indexed) ...[
            if (i > 0) const SizedBox(width: 7),
            Expanded(child: _sortTile(o)),
          ],
        ]),
        title('Show only'),
        Wrap(spacing: 7, runSpacing: 7, children: [
          for (final k in widget.flags)
            if (_flagLooks[k] case final x?)
              PremiumChip(
                avatar: Icon(x.$2),
                label: Text(x.$1),
                selected: f.flags.contains(k),
                selectedColor: x.$3,
                onSelected: (v) => _do(() => v ? f.flags.add(k) : f.flags.remove(k)),
              ),
        ]),
        if (editions.length > 1) ...[
          title('Edition', f.editions.isEmpty ? 'All of them' : '${f.editions.length} picked'),
          LayoutBuilder(builder: (context, box) {
            final per = box.maxWidth >= 560 ? editions.length.clamp(2, 5) : box.maxWidth >= 330 ? 3 : 2, w = (box.maxWidth - 7 * (per - 1)) / per - 0.01;
            return Wrap(spacing: 7, runSpacing: 7, children: [for (final e in editions) SizedBox(width: w, child: _edition(e, counts[e.name] ?? 0))]);
          }),
        ],
        if (kinds.isNotEmpty) ...[
          title('Special items'),
          for (final (k, label, icon, only, hide) in const [
            ('battlepass', 'Battle pass', Icons.military_tech_outlined, 'onlyBattlepass', 'hideBattlepass'),
            ('agentskin', 'Agent skins', Icons.person_outline, 'onlyAgent', 'hideAgent'),
            ('limited', 'Limited', Icons.hourglass_empty, '', 'hideLimited'),
            ('unknown', 'Unknown price', Icons.help_outline, '', 'hideUnknown'),
          ])
            if (kinds.contains(k)) Padding(padding: const EdgeInsets.only(bottom: 7), child: _three(label, icon, only, hide)),
        ],
      ]),
    );
  }

  Widget _sortTile((String, String, IconData) o) {
    final on = f.sort == o.$1 || f.sort == '${o.$1}-desc', up = f.sort == o.$1;
    return Semantics(
      button: true,
      selected: on,
      child: Material(
        color: Colors.transparent,
        shape: cutShape(cut: 8, side: BorderSide(color: on ? VColors.red : VColors.lineHi)),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: on ? [VColors.red.withValues(alpha: 0.42), VColors.red.withValues(alpha: 0.14)] : const [VColors.panel2, VColors.panel])),
          child: InkWell(
            onTap: () => _sort(o.$1),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 11),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(o.$3, size: 17, color: on ? VColors.text : VColors.muted),
                  const SizedBox(width: 7),
                  Text(o.$2, style: VText.d(15, weight: FontWeight.w900, color: on ? VColors.text : VColors.muted)),
                  if (on) ...[const SizedBox(width: 5), Icon(up ? Icons.arrow_upward : Icons.arrow_downward, size: 15)],
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _edition(Edition e, int n) {
    final on = f.editions.contains(e.name), c = Color(e.color);
    return Semantics(
      button: true,
      selected: on,
      child: Material(
        color: Colors.transparent,
        shape: cutShape(cut: 9, side: BorderSide(color: on ? c : c.withValues(alpha: 0.3), width: on ? 1.6 : 1)),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.withValues(alpha: on ? 0.42 : 0.12), on ? c.withValues(alpha: 0.12) : VColors.panel])),
          child: InkWell(
            onTap: () => _do(() => on ? f.editions.remove(e.name) : f.editions.add(e.name)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
              child: Row(children: [
                if (e.icon.isNotEmpty) webImage(e.icon, width: 22, height: 22) else Icon(Icons.diamond_outlined, size: 20, color: c),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(14, weight: FontWeight.w900)),
                    Text('$n', style: VText.b(12, color: VColors.muted)),
                  ]),
                ),
                if (on) Icon(Icons.check, size: 16, color: c),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  /// All of them, only these, or none of these.
  Widget _three(String label, IconData icon, String only, String hide) {
    final now = f.flags.contains(only) ? only : f.flags.contains(hide) ? hide : '';
    Widget part(String t, String v) {
      final on = now == v, c = v == hide ? VColors.red : _green;
      return Semantics(
        button: true,
        selected: on,
        child: InkWell(
          onTap: () => _do(() {
            f.flags
              ..remove(only)
              ..remove(hide);
            if (v.isNotEmpty) f.flags.add(v);
          }),
          child: Container(
            constraints: const BoxConstraints(minWidth: 52),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            color: !on ? Colors.transparent : v.isEmpty ? VColors.lineHi : c.withValues(alpha: 0.32),
            child: Text(t, style: VText.b(12.5, weight: FontWeight.w800, color: on ? VColors.text : VColors.muted)),
          ),
        ),
      );
    }

    return Row(children: [
      Icon(icon, size: 18, color: now.isEmpty ? VColors.muted : VColors.text),
      const SizedBox(width: 9),
      Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13.5, weight: FontWeight.w700))),
      Material(
        color: VColors.panel2,
        shape: cutShape(cut: 6, side: const BorderSide(color: VColors.lineHi)),
        clipBehavior: Clip.antiAlias,
        child: IntrinsicHeight(child: Row(mainAxisSize: MainAxisSize.min, children: [part('Show', ''), if (only.isNotEmpty) part('Only', only), part('Hide', hide)])),
      ),
    ]);
  }
}

class _Count extends StatelessWidget {
  const _Count(this.n);
  final int n;
  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minWidth: 22),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        alignment: Alignment.center,
        decoration: ShapeDecoration(color: VColors.red, shape: cutShape(cut: 5)),
        child: Text('$n', style: VText.d(13, weight: FontWeight.w900, color: Colors.white)),
      );
}

/// Opens the filters and says how many are on.
class FilterButton extends StatelessWidget {
  const FilterButton({super.key, required this.on, required this.count, required this.onTap, this.label = false});
  final bool on, label;
  final int count;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final lit = on || count > 0;
    return Tooltip(
      message: 'Filters',
      child: Semantics(
        button: true,
        selected: on,
        child: Material(
          color: Colors.transparent,
          shape: cutShape(cut: 9, side: BorderSide(color: lit ? VColors.red : VColors.lineHi)),
          clipBehavior: Clip.antiAlias,
          child: Ink(
            decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: lit ? [VColors.red.withValues(alpha: on ? 0.5 : 0.28), VColors.red.withValues(alpha: 0.12)] : const [VColors.panel2, VColors.panel])),
            child: InkWell(
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44, minWidth: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(Icons.tune, size: 20, color: lit ? VColors.text : VColors.muted),
                    if (label) ...[const SizedBox(width: 8), Text('Filters', style: VText.d(15, weight: FontWeight.w900))],
                    if (count > 0) ...[const SizedBox(width: 8), _Count(count)],
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "12 of 40" under a filtered list.
Widget countLine(int shown, int total, String what) => Text(shown == total ? '$total ${what.toUpperCase()}' : '$shown of $total ${what.toUpperCase()}', style: VText.m(10));
