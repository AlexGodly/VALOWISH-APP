// VALOWISH 42.0: one search, sorter and filter panel for the cosmetics on a
// profile: what someone owns, wants, rated or put in a list.
import 'package:flutter/material.dart';

import '../data/catalog.dart';
import '../data/prices.dart';
import '../engine/engine.dart' show fmt;
import 'cosmetics.dart' show itemColor;
import 'net_image.dart';
import 'premium_tabs.dart';
import 'theme.dart' hide editionColor;
import 'widgets.dart';

const _sorts = [
  ('list', 'As they ordered it', Icons.format_list_numbered),
  ('stars', 'Best rated', Icons.star),
  ('low', 'Lowest rated', Icons.star_border),
  ('edition', 'Best edition', Icons.diamond_outlined),
  ('price', 'Most expensive', Icons.trending_up),
  ('cheap', 'Cheapest', Icons.trending_down),
  ('weapon', 'By weapon', Icons.gps_fixed),
  ('name', 'A to Z', Icons.sort_by_alpha),
  ('za', 'Z to A', Icons.sort_by_alpha),
];
const _bands = [('b1', 'Under 1,000 VP', 0, 1000), ('b2', '1,000 to 1,999 VP', 1000, 2000), ('b3', '2,000 VP and up', 2000, 1 << 30)];

/// What is searched, filtered and sorted.
class ItemQuery {
  String q = '', sort = 'edition';

  /// '' everyone's, 'both' you have it too, 'missing' you don't.
  String mine = '';
  final Set<String> editions = {}, weapons = {}, bands = {};
  final Set<int> stars = {};

  int get active => editions.length + weapons.length + bands.length + stars.length + (mine.isEmpty ? 0 : 1);
  String get key => '$q $sort $mine ${editions.join()} ${weapons.join()} ${bands.join()} ${stars.join()}';

  void clear() {
    editions.clear();
    weapons.clear();
    bands.clear();
    stars.clear();
    mine = '';
  }

  void reset([String by = 'edition']) {
    clear();
    q = '';
    sort = by;
  }

  /// The ids that fit, in order. [rate]: how many stars one got.
  List<String> apply(AppScope s, List<String> ids, {num Function(String id)? rate}) {
    final words = q.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    num price(String x) => PriceBook.instance.price(x) ?? 0;
    final l = <(int, Item)>[
      for (final (i, id) in ids.indexed)
        if (s.catalog.item(id) case final it
            when words.every('${it.name} ${it.weapon} ${it.edition}'.toLowerCase().contains) &&
                (editions.isEmpty || editions.contains(it.edition)) &&
                (weapons.isEmpty || weapons.contains(it.weapon)) &&
                (bands.isEmpty || _bands.any((b) => bands.contains(b.$1) && price(id) >= b.$3 && price(id) < b.$4)) &&
                (stars.isEmpty || stars.contains((rate?.call(id) ?? 0).floor())) &&
                (mine.isEmpty || (mine == 'both') == has(s, id)))
          (i, it),
    ];
    int by(num a, num b) => a.compareTo(b);
    int edition(Item a, Item b) => by(b.editionInfo?.rank ?? -1, a.editionInfo?.rank ?? -1);
    final guns = {for (final (i, w) in s.catalog.weapons.indexed) w: i};
    l.sort((a, b) {
      final x = a.$2, y = b.$2;
      final c = switch (sort) {
        'list' => by(a.$1, b.$1),
        'stars' => by(rate?.call(y.id) ?? 0, rate?.call(x.id) ?? 0),
        'low' => by(rate?.call(x.id) ?? 0, rate?.call(y.id) ?? 0),
        'price' => by(price(y.id), price(x.id)),
        'cheap' => by(price(x.id) == 0 ? 1 << 30 : price(x.id), price(y.id) == 0 ? 1 << 30 : price(y.id)),
        'weapon' => by(guns[x.weapon] ?? 99, guns[y.weapon] ?? 99),
        'za' => y.name.compareTo(x.name),
        'name' => 0,
        _ => edition(x, y),
      };
      if (c != 0) return c;
      final e = sort == 'name' || sort == 'za' ? 0 : edition(x, y);
      return e != 0 ? e : x.name.compareTo(y.name);
    });
    return [for (final x in l) x.$2.id];
  }

  static bool has(AppScope s, String id) => s.data.owns(id) || s.riot.ownedExtras.contains(id);
}

/// The bar: search, sorter, filters, editions at hand, and what is on.
class ItemTools extends StatelessWidget {
  const ItemTools({super.key, required this.ids, required this.query, required this.onChanged, required this.shown, this.sorts = const ['edition', 'price', 'cheap', 'weapon', 'name', 'za'], this.rate, this.compare = false, this.hint = 'Search', this.color = VColors.red});
  final List<String> ids;
  final ItemQuery query;
  final VoidCallback onChanged;

  /// How many fit now.
  final int shown;
  final List<String> sorts;
  final num Function(String id)? rate;

  /// Someone else's items: offer what you both have, and what you don't.
  final bool compare;
  final String hint;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context), narrow = MediaQuery.sizeOf(context).width < 620, f = query;
    final eds = <String, int>{};
    for (final id in ids) {
      final e = s.catalog.item(id).edition;
      if (e.isNotEmpty) eds[e] = (eds[e] ?? 0) + 1;
    }
    final byRank = [for (final e in kEditions.values) if (eds.containsKey(e.name)) e]..sort((a, b) => b.rank.compareTo(a.rank));
    final now = _sorts.firstWhere((x) => x.$1 == f.sort, orElse: () => _sorts[3]);
    void flip<T>(Set<T> set, T v) {
      set.contains(v) ? set.remove(v) : set.add(v);
      onChanged();
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(10),
      decoration: ShapeDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [color.withValues(alpha: 0.1), VColors.panel]),
        shape: cutShape(cut: 12, side: const BorderSide(color: VColors.line)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: TextFormField(
              key: ValueKey('q $hint'),
              initialValue: f.q,
              onChanged: (v) {
                f.q = v;
                onChanged();
              },
              decoration: InputDecoration(prefixIcon: const Icon(Icons.search, size: 20), hintText: hint, isDense: true),
            ),
          ),
          const SizedBox(width: 8),
          PopupMenuButton<String>(
            tooltip: 'Sort: ${now.$2}',
            onSelected: (v) {
              f.sort = v;
              onChanged();
            },
            itemBuilder: (_) => [
              for (final x in _sorts)
                if (sorts.contains(x.$1))
                  PopupMenuItem(
                    value: x.$1,
                    child: Row(children: [
                      Icon(x.$3, size: 18, color: x.$1 == f.sort ? color : VColors.muted),
                      const SizedBox(width: 12),
                      Expanded(child: Text(x.$2, style: VText.b(14, weight: x.$1 == f.sort ? FontWeight.w800 : FontWeight.w500))),
                      if (x.$1 == f.sort) Icon(Icons.check, size: 17, color: color),
                    ]),
                  ),
            ],
            child: _Knob(icon: now.$3, label: narrow ? '' : now.$2, end: Icons.expand_more),
          ),
          const SizedBox(width: 8),
          InkWell(
            onTap: () => _sheet(context, byRank, eds),
            customBorder: cutShape(cut: 8),
            child: _Knob(icon: Icons.tune, label: narrow ? '' : 'Filters', on: f.active > 0, color: color, count: f.active),
          ),
        ]),
        if (byRank.length > 1 || compare) ...[
          const SizedBox(height: 9),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final e in byRank.length > 1 ? byRank : const <Edition>[])
                Padding(
                  padding: const EdgeInsets.only(right: 7),
                  child: PremiumChip(
                    avatar: webImage(e.icon, width: 18, height: 18),
                    label: Text('${e.name}  ${fmt(eds[e.name]!)}'),
                    selected: f.editions.contains(e.name),
                    selectedColor: Color(e.color),
                    onSelected: (_) => flip(f.editions, e.name),
                  ),
                ),
              if (compare)
                for (final (k, t, i) in const [('missing', 'You don\'t have', Icons.visibility_off_outlined), ('both', 'You have it too', Icons.people_outline)])
                  Padding(
                    padding: const EdgeInsets.only(right: 7),
                    child: PremiumChip(
                      avatar: Icon(i),
                      label: Text(t),
                      selected: f.mine == k,
                      selectedColor: VColors.green,
                      onSelected: (v) {
                        f.mine = v ? k : '';
                        onChanged();
                      },
                    ),
                  ),
            ]),
          ),
        ],
        if (f.active > 0) ...[
          const SizedBox(height: 9),
          Row(children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  Text('${fmt(shown)} of ${fmt(ids.length)}', style: VText.d(16, weight: FontWeight.w900)),
                  const SizedBox(width: 10),
                  for (final w in f.weapons) _On(w, () => flip(f.weapons, w)),
                  for (final b in _bands) if (f.bands.contains(b.$1)) _On(b.$2, () => flip(f.bands, b.$1)),
                  for (final n in f.stars) _On('$n star${n == 1 ? '' : 's'}', () => flip(f.stars, n)),
                ]),
              ),
            ),
            TextButton.icon(
              onPressed: () {
                f.clear();
                onChanged();
              },
              icon: const Icon(Icons.close, size: 17),
              label: const Text('Clear'),
            ),
          ]),
        ],
      ]),
    );
  }

  Future<void> _sheet(BuildContext context, List<Edition> eds, Map<String, int> counts) {
    final s = AppScope.of(context), f = query;
    final guns = <String, int>{};
    for (final id in ids) {
      final it = s.catalog.item(id);
      if (it.weapon.isNotEmpty) guns[it.weapon] = (guns[it.weapon] ?? 0) + 1;
    }
    final weapons = [for (final w in s.catalog.weaponList) if (guns.containsKey(w.name)) w];
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: VColors.bg,
      constraints: const BoxConstraints(maxWidth: 780),
      builder: (c) => StatefulBuilder(builder: (c, set) {
        void upd(VoidCallback x) {
          x();
          onChanged();
          set(() {});
        }

        void flip<T>(Set<T> on, T v) => upd(() => on.contains(v) ? on.remove(v) : on.add(v));
        Widget block(String t, IconData i, Widget child) => Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 11, side: const BorderSide(color: VColors.line))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [Icon(i, size: 18, color: color), const SizedBox(width: 9), Text(t, style: VText.d(18, weight: FontWeight.w900))]),
                const SizedBox(height: 11),
                child,
              ]),
            );
        final n = f.apply(s, ids, rate: rate).length;
        return FractionallySizedBox(
          heightFactor: 0.86,
          child: Column(children: [
            Container(
              padding: const EdgeInsets.fromLTRB(18, 16, 12, 14),
              decoration: BoxDecoration(gradient: LinearGradient(colors: [color.withValues(alpha: 0.25), VColors.bg]), border: const Border(bottom: BorderSide(color: VColors.line))),
              child: Row(children: [
                Expanded(child: Text('Filters', style: VText.d(27, weight: FontWeight.w900))),
                if (f.active > 0) TextButton(onPressed: () => upd(f.clear), child: const Text('Clear all')),
                const SizedBox(width: 6),
                FilledButton(onPressed: () => Navigator.pop(c), child: Text('Show ${fmt(n)}')),
              ]),
            ),
            Expanded(
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 30), children: [
                block('Order', Icons.sort, Wrap(spacing: 7, runSpacing: 7, children: [
                  for (final x in _sorts)
                    if (sorts.contains(x.$1)) PremiumChip(avatar: Icon(x.$3), label: Text(x.$2), selected: f.sort == x.$1, selectedColor: color, onSelected: (_) => upd(() => f.sort = x.$1)),
                ])),
                if (compare)
                  block('Next to your own collection', Icons.compare_arrows, Wrap(spacing: 7, runSpacing: 7, children: [
                    for (final (k, t) in const [('', 'Everything'), ('missing', 'You don\'t have'), ('both', 'You have it too')]) PremiumChip(label: Text(t), selected: f.mine == k, selectedColor: VColors.green, onSelected: (_) => upd(() => f.mine = k)),
                  ])),
                if (rate != null)
                  block('Stars', Icons.star_outline, Wrap(spacing: 7, runSpacing: 7, children: [
                    for (var n = 5; n >= 1; n--) PremiumChip(avatar: const Icon(Icons.star, color: VColors.gold), label: Text('$n'), selected: f.stars.contains(n), selectedColor: VColors.gold, onSelected: (_) => flip(f.stars, n)),
                  ])),
                if (eds.length > 1)
                  block('Edition', Icons.diamond_outlined, Wrap(spacing: 7, runSpacing: 7, children: [
                    for (final e in eds)
                      PremiumChip(avatar: webImage(e.icon, width: 18, height: 18), label: Text('${e.name}  ${fmt(counts[e.name]!)}'), selected: f.editions.contains(e.name), selectedColor: Color(e.color), onSelected: (_) => flip(f.editions, e.name)),
                  ])),
                if (weapons.isNotEmpty) ...[
                  block('Price', Icons.sell_outlined, Wrap(spacing: 7, runSpacing: 7, children: [
                    for (final b in _bands) PremiumChip(label: Text(b.$2), selected: f.bands.contains(b.$1), selectedColor: color, onSelected: (_) => flip(f.bands, b.$1)),
                  ])),
                  block('Weapon', Icons.gps_fixed, LayoutBuilder(builder: (context, box) {
                    final cols = (box.maxWidth / 132).floor().clamp(2, 6), w = (box.maxWidth - (cols - 1) * 8) / cols - 0.01;
                    return Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final g in weapons)
                        SizedBox(
                          width: w,
                          child: Material(
                            color: f.weapons.contains(g.name) ? color.withValues(alpha: 0.26) : VColors.panel2,
                            shape: cutShape(cut: 8, side: BorderSide(color: f.weapons.contains(g.name) ? color : VColors.line)),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () => flip(f.weapons, g.name),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(10, 10, 10, 9),
                                child: Column(children: [
                                  SizedBox(height: 30, child: webImage(g.icon, fit: BoxFit.contain, color: VColors.text, colorBlendMode: BlendMode.srcIn, errorBuilder: (_, __, ___) => const Icon(Icons.gps_fixed))),
                                  const SizedBox(height: 7),
                                  Row(children: [
                                    Expanded(child: Text(g.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w800))),
                                    Text('${guns[g.name]}', style: VText.b(12.5, weight: FontWeight.w700, color: VColors.muted)),
                                  ]),
                                ]),
                              ),
                            ),
                          ),
                        ),
                    ]);
                  })),
                ],
              ]),
            ),
          ]),
        );
      }),
    );
  }
}

/// A button of the bar.
class _Knob extends StatelessWidget {
  const _Knob({required this.icon, required this.label, this.on = false, this.color = VColors.red, this.count = 0, this.end});
  final IconData icon;
  final IconData? end;
  final String label;
  final bool on;
  final Color color;
  final int count;
  @override
  Widget build(BuildContext context) => Container(
        height: 46,
        padding: EdgeInsets.symmetric(horizontal: label.isEmpty ? 13 : 15),
        decoration: ShapeDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: on ? [color.withValues(alpha: 0.4), color.withValues(alpha: 0.18)] : const [VColors.panel2, VColors.panel]),
          shape: cutShape(cut: 8, side: BorderSide(color: on ? color : VColors.lineHi)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 19, color: VColors.text),
          if (label.isNotEmpty) ...[const SizedBox(width: 8), Text(label, style: VText.d(15, weight: FontWeight.w800))],
          if (count > 0) ...[const SizedBox(width: 8), TabCount(count)],
          if (end != null && label.isNotEmpty) ...[const SizedBox(width: 4), Icon(end, size: 18, color: VColors.muted)],
        ]),
      );
}

/// A filter that is on: a tap takes it off.
class _On extends StatelessWidget {
  const _On(this.label, this.off);
  final String label;
  final VoidCallback off;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 7),
        child: InkWell(
          onTap: off,
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 6, 7, 6),
            decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 6, side: const BorderSide(color: VColors.lineHi))),
            child: Row(mainAxisSize: MainAxisSize.min, children: [Text(label, style: VText.b(13, weight: FontWeight.w700)), const SizedBox(width: 6), const Icon(Icons.close, size: 15, color: VColors.muted)]),
          ),
        ),
      );
}

/// Stars as they were given, halves too.
class StarsLine extends StatelessWidget {
  const StarsLine(this.stars, {super.key, this.size = 16});
  final num stars;
  final double size;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 1; i <= 5; i++) Icon(stars >= i ? Icons.star : stars >= i - 0.5 ? Icons.star_half : Icons.star_border, size: size, color: VColors.gold),
      ]);
}

/// The first of a list, big: what someone wants most.
class TopPick extends StatelessWidget {
  const TopPick({super.key, required this.id, required this.title, required this.line, this.below, this.onTap});
  final String id, title, line;
  final Widget? below;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final it = AppScope.of(context).catalog.item(id), c = itemColor(it), wide = MediaQuery.sizeOf(context).width >= 700;
    final render = it.chromas.where((x) => x.render.isNotEmpty).firstOrNull?.render ?? it.icon;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        color: VColors.panel,
        shape: cutShape(cut: 14, side: BorderSide(color: c.withValues(alpha: 0.7))),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.centerLeft, end: Alignment.centerRight, colors: [VColors.panel, c.withValues(alpha: 0.34)])),
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.all(wide ? 20 : 15),
              child: Flex(direction: wide ? Axis.horizontal : Axis.vertical, crossAxisAlignment: wide ? CrossAxisAlignment.center : CrossAxisAlignment.stretch, children: [
                if (!wide) SizedBox(height: 96, child: webImage(render, fit: BoxFit.contain)),
                if (!wide) const SizedBox(height: 10),
                if (wide) Expanded(child: _words(it)) else _words(it),
                if (wide) SizedBox(width: 380, height: 130, child: webImage(render, fit: BoxFit.contain)),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _words(Item it) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text(title, style: VText.b(13, weight: FontWeight.w700, color: VColors.muted)),
        Text(it.known ? it.name : 'Loading…', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(29, weight: FontWeight.w900)),
        Text(line, style: VText.d(18, weight: FontWeight.w900, color: VColors.gold)),
        if (below != null) ...[const SizedBox(height: 10), below!],
      ]);
}
