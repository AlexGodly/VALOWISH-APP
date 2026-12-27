// VALOWISH 34.0: one way to look through cards everywhere: the same search,
// sorters, quick filters and filter panel in collector profiles, trades, gifts
// and selling.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/card_book.dart';
import '../data/card_economy.dart';
import '../data/catalog.dart';
import '../data/tcg_book.dart';
import '../engine/engine.dart' show fmt;
import 'card_shop.dart';
import 'theme.dart' hide editionColor;
import 'widgets.dart';

const kDeckSorts = [
  ('rarity', 'Rarest first', Icons.auto_awesome),
  ('price', 'Most WishCoins', Icons.trending_up),
  ('cheap', 'Fewest WishCoins', Icons.trending_down),
  ('copies', 'Most copies', Icons.copy_all),
  ('common', 'Most common first', Icons.layers_outlined),
  ('name', 'Name', Icons.sort_by_alpha),
];
const kDeckBands = [('low', 'Under 1,000', 0, 1000), ('mid', '1,000 to 5,000', 1000, 5000), ('high', '5,000 to 15,000', 5000, 15000), ('top', '15,000 and up', 15000, 1 << 30)];

/// A card's kind as the tabs name it. Skins are saved by their bare uuid.
String deckKindOf(String id) => id.startsWith('tcg:') ? 'tcg:${tcgGameOf(id)}' : (id.contains(':') ? id.split(':').first : 'skins');

String deckKindName(String k) => k == ''
    ? 'All cards'
    : k == 'val'
        ? 'All VALORANT'
        : k.startsWith('tcg:')
            ? (tcgGame(k.substring(4))?.name ?? k.substring(4))
            : (kCardKinds.where((x) => x.$1 == k).firstOrNull?.$2 ?? k);

IconData deckKindIcon(String k) => switch (k) {
      '' => Icons.dashboard_outlined,
      'val' => Icons.gps_fixed,
      'skins' => Icons.gps_not_fixed,
      'buddies' => Icons.key_outlined,
      'playercards' => Icons.badge_outlined,
      'sprays' => Icons.format_paint_outlined,
      'playertitles' => Icons.title,
      'flex' => Icons.sports_martial_arts_outlined,
      _ => Icons.style_outlined,
    };

/// What's searched, filtered and sorted.
class DeckFilter {
  DeckFilter({this.kind = '', this.sort = 'rarity', this.show = ''});
  String q = '', kind, sort, trend = '';

  /// A quick filter: 'dupes', 'missing' (you don't have it) or 'both'.
  String show;
  Set<String> weapons = {}, editions = {}, sets = {}, rarities = {}, bands = {};

  int get active => weapons.length + editions.length + sets.length + rarities.length + bands.length + (trend.isEmpty ? 0 : 1);
  void clear() {
    weapons = {};
    editions = {};
    sets = {};
    rarities = {};
    bands = {};
    trend = '';
  }

  String get key => '$q|$kind|$sort|$show|$trend|${weapons.join(',')}|${editions.join(',')}|${sets.join(',')}|${rarities.join(',')}|${bands.join(',')}';

  bool inKind(String id) => kind.isEmpty || (kind == 'val' ? !id.startsWith('tcg:') : deckKindOf(id) == kind);

  /// The cards of [counts] that fit, in order. [mine]: what you have, for the
  /// quick filters on someone else's cards.
  List<Item> apply(AppScope s, Map<String, int> counts, {Map<String, int>? mine}) {
    final ql = q.trim().toLowerCase();
    final keyed = <(Item, num, String)>[];
    for (final e in counts.entries) {
      final id = e.key;
      if (e.value <= 0 || !inKind(id)) continue;
      if (show == 'dupes' && e.value < 2) continue;
      if (show == 'missing' && (mine?[id] ?? 0) > 0) continue;
      if (show == 'both' && (mine?[id] ?? 0) == 0) continue;
      final tcg = id.startsWith('tcg:');
      if (tcg && !TcgBook.instance.loaded(tcgGameOf(id))) continue;
      final it = cardItem(s.catalog, id);
      if (!it.known) continue;
      if (ql.isNotEmpty && !it.name.toLowerCase().contains(ql)) continue;
      if (!tcg) {
        if (weapons.isNotEmpty && !weapons.contains(it.weapon)) continue;
        if (editions.isNotEmpty && !editions.contains(it.edition)) continue;
      } else {
        if (sets.isNotEmpty && !sets.contains(it.theme)) continue;
        if (rarities.isNotEmpty && !rarities.contains(it.tierName)) continue;
      }
      final needPrice = bands.isNotEmpty || sort == 'price' || sort == 'cheap';
      final price = needPrice ? cardPrice(s.data, it) : 0;
      if (bands.isNotEmpty && !kDeckBands.any((b) => bands.contains(b.$1) && price >= b.$3 && price < b.$4)) continue;
      if (trend.isNotEmpty) {
        final ch = CardEconomy.instance.change(id);
        if (trend == 'up' ? ch <= 0 : ch >= 0) continue;
      }
      num rank() => tcg ? TcgBook.instance.tier(id) : (it.editionInfo?.rank ?? 0);
      keyed.add((it, switch (sort) { 'price' => -price, 'cheap' => price, 'copies' => -e.value, 'common' => rank(), 'name' => 0, _ => -rank() }, it.name));
    }
    keyed.sort((a, b) => a.$2 != b.$2 ? a.$2.compareTo(b.$2) : a.$3.compareTo(b.$3));
    return [for (final k in keyed) k.$1];
  }
}

/// A small angular button: sort, filters, view.
class DeckPill extends StatelessWidget {
  const DeckPill({super.key, required this.icon, required this.label, this.onTap, this.on = false, this.color = VColors.red, this.compact = false});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool on, compact;
  final Color color;
  @override
  Widget build(BuildContext context) => Tooltip(
        message: label,
        child: Material(
          color: on ? color.withValues(alpha: 0.2) : VColors.panel,
          shape: cutShape(cut: 7, side: BorderSide(color: on ? color : VColors.lineHi)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: compact ? 11 : 13, vertical: 11),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 18, color: on ? color : VColors.text),
                if (!compact) ...[const SizedBox(width: 7), Text(label.toUpperCase(), maxLines: 1, style: VText.d(13, weight: FontWeight.w800, color: on ? color : VColors.text))],
              ]),
            ),
          ),
        ),
      );
}

/// Search, sorter, filters, card kinds and quick filters.
class DeckBar extends StatelessWidget {
  const DeckBar({super.key, required this.f, required this.counts, required this.onChanged, this.quick = const [], this.color = VColors.red, this.trailing, this.extraSorts = const []});
  final DeckFilter f;
  final Map<String, int> counts;
  final VoidCallback onChanged;

  /// Quick filters: id, name, icon, how many.
  final List<(String, String, IconData, int)> quick;
  final Color color;
  final Widget? trailing;
  final List<(String, String, IconData)> extraSorts;

  @override
  Widget build(BuildContext context) {
    final kinds = <String, int>{};
    for (final id in counts.keys) {
      final k = deckKindOf(id);
      kinds[k] = (kinds[k] ?? 0) + 1;
    }
    final games = [for (final k in kinds.keys) if (k.startsWith('tcg:')) k]..sort((a, b) => deckKindName(a).compareTo(deckKindName(b)));
    final val = [for (final k in kCardKinds) if (kinds.containsKey(k.$1)) k.$1];
    final valCount = val.fold<int>(0, (a, k) => a + kinds[k]!);
    final tabs = ['', if (games.isNotEmpty && val.length > 1) 'val', ...val, ...games];
    final narrow = MediaQuery.sizeOf(context).width < 520;
    final sorts = [...extraSorts, ...kDeckSorts];
    final sort = sorts.where((x) => x.$1 == f.sort).firstOrNull ?? kDeckSorts.first;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: TextFormField(
            initialValue: f.q,
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search, size: 20), hintText: 'Search cards', isDense: true),
            onChanged: (v) {
              f.q = v;
              onChanged();
            },
          ),
        ),
        const SizedBox(width: 8),
        PopupMenuButton<String>(
          tooltip: 'Sort: ${sort.$2}',
          initialValue: f.sort,
          onSelected: (v) {
            f.sort = v;
            onChanged();
          },
          itemBuilder: (_) => [
            for (final x in sorts)
              PopupMenuItem(
                value: x.$1,
                child: Row(children: [
                  Icon(x.$3, size: 18, color: x.$1 == f.sort ? color : VColors.muted),
                  const SizedBox(width: 12),
                  Text(x.$2, style: VText.b(14, weight: x.$1 == f.sort ? FontWeight.w800 : FontWeight.w500, color: x.$1 == f.sort ? color : VColors.text)),
                ]),
              ),
          ],
          child: IgnorePointer(child: DeckPill(icon: Icons.sort, label: sort.$2, compact: narrow, onTap: () {})),
        ),
        const SizedBox(width: 8),
        DeckPill(
          icon: Icons.tune,
          label: f.active == 0 ? 'Filters' : 'Filters · ${f.active}',
          compact: narrow && f.active == 0,
          on: f.active > 0,
          color: color,
          onTap: () => _sheet(context),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
      ]),
      const SizedBox(height: 10),
      SizedBox(
        height: 52,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: tabs.length,
          separatorBuilder: (_, __) => const SizedBox(width: 6),
          itemBuilder: (context, i) {
            final k = tabs[i];
            final on = f.kind == k;
            final c = k.isEmpty ? color : cardGameColor(k);
            final n = k.isEmpty ? counts.length : k == 'val' ? valCount : kinds[k]!;
            return Material(
              color: Colors.transparent,
              shape: cutShape(cut: 8, side: BorderSide(color: on ? c : VColors.line, width: on ? 1.6 : 1)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () {
                  f.kind = k;
                  // A set or a weapon of another kind would hide everything.
                  f.weapons = {};
                  f.sets = {};
                  f.rarities = {};
                  if (k.startsWith('tcg:')) {
                    f.editions = {};
                    TcgBook.instance.ensure(k.substring(4));
                  }
                  onChanged();
                },
                child: Ink(
                  decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.withValues(alpha: on ? 0.38 : 0.14), VColors.panel])),
                  padding: const EdgeInsets.fromLTRB(11, 6, 14, 6),
                  child: Row(children: [
                    Icon(deckKindIcon(k), size: 18, color: on ? VColors.text : c),
                    const SizedBox(width: 9),
                    Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(deckKindName(k).toUpperCase(), style: VText.d(13, weight: FontWeight.w900)),
                      const SizedBox(height: 2),
                      Text(fmt(n), style: VText.b(11, weight: FontWeight.w700, height: 1, color: VColors.muted)),
                    ]),
                  ]),
                ),
              ),
            );
          },
        ),
      ),
      if (quick.isNotEmpty) ...[
        const SizedBox(height: 8),
        SizedBox(
          height: 36,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final x in quick)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: FilterChip(
                  visualDensity: VisualDensity.compact,
                  avatar: Icon(x.$3, size: 15, color: f.show == x.$1 ? VColors.green : VColors.muted),
                  showCheckmark: false,
                  label: Text('${x.$2} ${fmt(x.$4)}'),
                  selected: f.show == x.$1,
                  selectedColor: VColors.green.withValues(alpha: 0.22),
                  side: BorderSide(color: f.show == x.$1 ? VColors.green : VColors.line),
                  onSelected: (v) {
                    f.show = v ? x.$1 : '';
                    onChanged();
                  },
                ),
              ),
          ]),
        ),
      ],
      if (f.active > 0) ...[
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final (set, put) in [(f.editions, (Set<String> v) => f.editions = v), (f.weapons, (Set<String> v) => f.weapons = v), (f.sets, (Set<String> v) => f.sets = v), (f.rarities, (Set<String> v) => f.rarities = v), (f.bands, (Set<String> v) => f.bands = v)])
            for (final x in set)
              InputChip(
                visualDensity: VisualDensity.compact,
                label: Text(kDeckBands.where((b) => b.$1 == x).firstOrNull?.$2 ?? x),
                onDeleted: () {
                  put({...set}..remove(x));
                  onChanged();
                },
              ),
          if (f.trend.isNotEmpty)
            InputChip(
              visualDensity: VisualDensity.compact,
              label: Text(f.trend == 'up' ? 'Rising today' : 'Falling today'),
              onDeleted: () {
                f.trend = '';
                onChanged();
              },
            ),
          ActionChip(
            visualDensity: VisualDensity.compact,
            avatar: const Icon(Icons.clear_all, size: 16),
            label: const Text('CLEAR'),
            onPressed: () {
              f.clear();
              onChanged();
            },
          ),
        ]),
      ],
    ]);
  }

  Future<void> _sheet(BuildContext context) {
    final s = AppScope.of(context);
    final weapons = <String>{}, editions = <String>{}, sets = <String>{}, rarities = <String>{};
    for (final id in counts.keys) {
      if (!f.inKind(id)) continue;
      final tcg = id.startsWith('tcg:');
      if (tcg && (!f.kind.startsWith('tcg:') || !TcgBook.instance.loaded(tcgGameOf(id)))) continue;
      final it = cardItem(s.catalog, id);
      if (!it.known) continue;
      if (tcg) {
        if (it.theme.isNotEmpty) sets.add(it.theme);
        if (it.tierName.isNotEmpty) rarities.add(it.tierName);
      } else if (it.kind == 'skins') {
        if (it.weapon.isNotEmpty) weapons.add(it.weapon);
        if (it.edition.isNotEmpty) editions.add(it.edition);
      }
    }
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: VColors.bg,
      constraints: const BoxConstraints(maxWidth: 760),
      builder: (c) => StatefulBuilder(builder: (c, set) {
        void upd(VoidCallback x) {
          x();
          onChanged();
          set(() {});
        }

        Widget block(String t, IconData i, List<Widget> chips) => Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 11, side: const BorderSide(color: VColors.line))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [Icon(i, size: 18, color: color), const SizedBox(width: 9), Text(t, style: VText.d(17, weight: FontWeight.w900))]),
                const SizedBox(height: 10),
                Wrap(spacing: 6, runSpacing: 6, children: chips),
              ]),
            );
        List<Widget> multi(Set<String> on, Iterable<String> all, void Function(Set<String>) put, {Color Function(String)? tint}) => [
              for (final x in all)
                FilterChip(
                  showCheckmark: tint == null,
                  avatar: tint == null ? null : CircleAvatar(radius: 5, backgroundColor: tint(x)),
                  label: Text(x),
                  selected: on.contains(x),
                  selectedColor: (tint?.call(x) ?? color).withValues(alpha: 0.28),
                  side: BorderSide(color: on.contains(x) ? (tint?.call(x) ?? color) : VColors.line),
                  onSelected: (v) => upd(() => put(v ? {...on, x} : ({...on}..remove(x)))),
                ),
            ];
        List<String> sorted(Set<String> x) => x.toList()..sort();
        return FractionallySizedBox(
          heightFactor: 0.86,
          child: Column(children: [
            Container(
              padding: const EdgeInsets.fromLTRB(18, 16, 12, 14),
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [color.withValues(alpha: 0.25), VColors.bg]),
                border: const Border(bottom: BorderSide(color: VColors.line)),
              ),
              child: Row(children: [
                Expanded(child: Text('FILTERS', style: VText.d(26, weight: FontWeight.w900))),
                if (f.active > 0) TextButton(onPressed: () => upd(f.clear), child: const Text('CLEAR ALL')),
                const SizedBox(width: 6),
                FilledButton(onPressed: () => Navigator.pop(c), child: const Text('DONE')),
              ]),
            ),
            Expanded(
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 30), children: [
                block('Sort', Icons.sort, [
                  for (final x in [...extraSorts, ...kDeckSorts]) ChoiceChip(label: Text(x.$2), selected: f.sort == x.$1, onSelected: (_) => upd(() => f.sort = x.$1)),
                ]),
                block('Value', Icons.toll, [
                  for (final b in kDeckBands) FilterChip(label: Text(b.$2), selected: f.bands.contains(b.$1), onSelected: (v) => upd(() => f.bands = v ? {...f.bands, b.$1} : ({...f.bands}..remove(b.$1)))),
                ]),
                block('Today\'s market', Icons.query_stats, [
                  ChoiceChip(avatar: const Icon(Icons.trending_up, size: 16, color: VColors.green), label: const Text('Rising'), selected: f.trend == 'up', onSelected: (v) => upd(() => f.trend = v ? 'up' : '')),
                  ChoiceChip(avatar: const Icon(Icons.trending_down, size: 16, color: VColors.red), label: const Text('Falling'), selected: f.trend == 'down', onSelected: (v) => upd(() => f.trend = v ? 'down' : '')),
                ]),
                if (editions.isNotEmpty) block('Skin edition', Icons.diamond_outlined, multi(f.editions, kPackOdds.keys.where(editions.contains), (x) => f.editions = x, tint: editionColor)),
                if (weapons.isNotEmpty) block('Weapon', Icons.gps_fixed, multi(f.weapons, sorted(weapons), (x) => f.weapons = x)),
                if (rarities.isNotEmpty) block('Rarity', Icons.auto_awesome, multi(f.rarities, sorted(rarities), (x) => f.rarities = x)),
                if (sets.isNotEmpty) block('Set', Icons.layers_outlined, multi(f.sets, sorted(sets), (x) => f.sets = x)),
                if (editions.isEmpty && rarities.isEmpty) const Muted('Pick a card game first for its sets and rarities.', size: 12),
              ]),
            ),
          ]),
        );
      }),
    );
  }
}

/// A section title: an icon plate, the name, a line about it and an action.
class DeckTitle extends StatelessWidget {
  const DeckTitle(this.title, {super.key, required this.icon, this.color = VColors.gold, this.sub = '', this.trailing});
  final String title, sub;
  final IconData icon;
  final Color color;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(children: [
          Container(
            width: 38,
            height: 38,
            decoration: ShapeDecoration(
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [color.withValues(alpha: 0.45), color.withValues(alpha: 0.1)]),
              shape: cutShape(cut: 9, side: BorderSide(color: color.withValues(alpha: 0.7))),
            ),
            child: Icon(icon, size: 20, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(21, weight: FontWeight.w900)),
              if (sub.isNotEmpty) Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(12, color: VColors.muted)),
            ]),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        ]),
      );
}

/// Scroll, pages or a book.
class DeckViews extends StatelessWidget {
  const DeckViews({super.key, required this.view, required this.onView});
  final String view;
  final ValueChanged<String> onView;
  @override
  Widget build(BuildContext context) => SegmentedButton<String>(
        showSelectedIcon: false,
        style: SegmentedButton.styleFrom(visualDensity: VisualDensity.compact, selectedBackgroundColor: VColors.gold.withValues(alpha: 0.24), selectedForegroundColor: VColors.gold)
            .copyWith(iconColor: WidgetStateProperty.resolveWith((x) => x.contains(WidgetState.selected) ? VColors.gold : VColors.muted)),
        segments: const [
          ButtonSegment(value: 'scroll', icon: Icon(Icons.grid_view, size: 16), label: Text('SCROLL')),
          ButtonSegment(value: 'pages', icon: Icon(Icons.auto_awesome_mosaic_outlined, size: 16), label: Text('PAGES')),
          ButtonSegment(value: 'book', icon: Icon(Icons.menu_book, size: 16), label: Text('BOOK')),
        ],
        selected: {view},
        onSelectionChanged: (v) => onView(v.first),
      );
}

/// WishCoins to add: type it, or tap an amount.
class CoinField extends StatelessWidget {
  const CoinField({super.key, required this.c, required this.onChanged, this.max, this.color = VColors.gold, this.label = 'WishCoins'});
  final TextEditingController c;
  final VoidCallback onChanged;
  final int? max;
  final Color color;
  final String label;

  static int read(TextEditingController c) => int.tryParse(c.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

  @override
  Widget build(BuildContext context) {
    final n = read(c);
    void put(int v) {
      c.text = v <= 0 ? '' : '${max == null ? v : math.min(v, max!)}';
      onChanged();
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
        controller: c,
        keyboardType: TextInputType.number,
        onChanged: (_) => onChanged(),
        style: VText.d(22, weight: FontWeight.w900, color: color),
        decoration: InputDecoration(
          isDense: true,
          hintText: '0',
          labelText: max == null ? label : '$label · you have ${fmt(max!)}',
          prefixIcon: const Padding(padding: EdgeInsets.all(10), child: Icon(Icons.toll, size: 20)),
          suffixIcon: n == 0 ? null : IconButton(tooltip: 'Clear', icon: const Icon(Icons.close, size: 18), onPressed: () => put(0)),
          errorText: max != null && n > max! ? 'You have ${fmt(max!)}' : null,
        ),
      ),
      const SizedBox(height: 8),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final x in const [1000, 5000, 10000, 50000]) ActionChip(visualDensity: VisualDensity.compact, label: Text('+${fmt(x)}'), onPressed: max != null && max! < x ? null : () => put(n + x)),
        if (max != null && max! > 0) ActionChip(visualDensity: VisualDensity.compact, label: const Text('HALF'), onPressed: () => put(max! ~/ 2)),
      ]),
    ]);
  }
}
