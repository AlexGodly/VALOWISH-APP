// Bundle page: banner, real contents with each item's price (as Riot sold it),
// bundle price, owned/total progress and the bundle tools (Wishlist all, Mark
// all owned, Bundle Reserve, Add to plan).
import 'package:flutter/material.dart';

import '../data/bridge.dart';
import '../data/bundle_book.dart';
import '../data/catalog.dart';
import '../data/prices.dart';
import '../engine/engine.dart' show fmt;
import '../riot/riot_client.dart';
import '../data/json_util.dart';
import 'bundle_editor.dart';
import 'cosmetics.dart';
import 'skin_page.dart';
import 'theme.dart';
import 'widgets.dart';
import 'net_image.dart';
import 'premium_tabs.dart';

Future<void> openBundle(BuildContext context, String id) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => BundlePage(id: id.startsWith('bundles:') ? id : 'bundles:$id'), settings: const RouteSettings(name: 'Bundle')));

/// One line of a bundle: the item and its price.
class BundleLine {
  BundleLine(this.item, this.price, {this.basePrice, this.included = false});
  final Item item;
  final int? price, basePrice;
  /// Only in the bundle (shown as "Included").
  final bool included;
}

/// The contents of a bundle: Riot's own when VALOWISH has seen it in a store,
/// otherwise the items that share its name (marked unconfirmed).
({List<BundleLine> lines, int? price, int? baseTotal, bool confirmed, bool edited}) bundleContents(AppScope s, Item bundle, {bool own = true}) {
  final real = BundleBook.instance.of(bundle.id);
  // Your own contents and prices (Settings → Bundle editing) come first.
  final mine = own ? editedContents(s.data, bundle.id) : const <String>[];
  if (mine.isNotEmpty) {
    final e = bundleEdit(s.data, bundle.id);
    final prices = asMap(e['prices']);
    final free = {for (final x in asList(e['free'])) '$x'};
    final found = own ? bundleContents(s, bundle, own: false) : null;
    int? known(String id) {
      for (final l in found?.lines ?? const <BundleLine>[]) {
        if (l.item.id == id) return l.price ?? l.basePrice;
      }
      return null;
    }

    final lines = [
      for (final id in mine)
        BundleLine(s.catalog.item(id), (prices[id] as num?)?.round() ?? known(id) ?? priceOf(s.data, s.catalog.item(id))?.round(),
            basePrice: free.contains(id) ? ((prices[id] as num?)?.round() ?? known(id) ?? priceOf(s.data, s.catalog.item(id))?.round()) : null, included: free.contains(id)),
    ];
    return (lines: lines, price: found?.price, baseTotal: (e['base'] as num?)?.round() ?? found?.baseTotal, confirmed: true, edited: true);
  }
  if (real != null) {
    final lines = <BundleLine>[];
    for (final i in real.items) {
      final id = s.catalog.idForRiot(i.kind, i.item);
      if (id == null) continue;
      lines.add(BundleLine(s.catalog.item(id), i.price > 0 ? i.price : null, basePrice: i.basePrice > 0 ? i.basePrice : null, included: i.promo || i.price == 0));
    }
    return (lines: lines, price: real.price > 0 ? real.price : null, baseTotal: real.baseTotal > 0 ? real.baseTotal : null, confirmed: true, edited: false);
  }
  final themed = s.catalog.themedContents(bundle);
  // Not seen in a VALOWISH player's store yet: the items of its collection, the
  // real bundle price from the shared bundle price list, and what the items
  // cost one by one (so the discount shows). Accessories come with the bundle.
  final lines = [
    for (final it in themed)
      it.kind == 'skins'
          ? BundleLine(it, priceOf(s.data, it)?.round())
          : BundleLine(it, null, basePrice: priceOf(s.data, it)?.round(), included: true),
  ];
  final price = PriceBook.instance.bundlePrice(bundle.name);
  final base = lines.fold<int>(0, (a, l) => a + (l.included ? (l.basePrice ?? 0) : (l.price ?? 0)));
  return (
    lines: lines,
    price: price,
    baseTotal: price != null && base > price ? base : null,
    confirmed: false,
    edited: false,
  );
}

/// Do you own this bundle? Owned or bought as a bundle, or every one of its
/// weapon skins is in your Locker.
final Map<String, bool> _ownsMemo = {};
int _ownsSig = 0;
bool ownsBundle(AppScope s, Item bundle) {
  final d = s.data;
  // Remembered until your Locker, purchases, bundle edits or the bundle book change.
  final sig = Object.hash(d.owned.length, d.purchases.length, BundleBook.instance.known.length, s.catalog.kind('skins').length, d.db['bundleEdits'].hashCode);
  if (sig != _ownsSig) {
    _ownsSig = sig;
    _ownsMemo.clear();
  }
  return _ownsMemo.putIfAbsent(bundle.id, () {
    if (d.owns(bundle.id) || d.purchases.any((p) => p['itemId'] == bundle.id)) return true;
    final skins = bundleContents(s, bundle).lines.where((l) => l.item.kind == 'skins').toList();
    return skins.isNotEmpty && skins.every((l) => d.owns(l.item.id));
  });
}

class BundlePage extends StatelessWidget {
  const BundlePage({super.key, required this.id, this.live});
  final String id;
  /// The bundle as it's in the store right now (time left, discount).
  final FeaturedBundle? live;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: BundleBook.instance,
      builder: (context, _) => Live(builder: (context, s) {
        for (final k in const ['bundles', 'buddies', 'sprays', 'playercards', 'playertitles']) {
          s.catalog.ensure(k);
        }
        BundleBook.instance.load();
        final b = s.catalog.item(id);
        final d = s.data;
        final c = bundleContents(s, b);
        final skins = c.lines.where((l) => l.item.kind == 'skins').toList();
        final acc = c.lines.where((l) => l.item.kind != 'skins').toList();
        final ids = [for (final l in c.lines) l.item.id];
        final ownedCount = ids.where(d.owns).length;
        final custom = customPriceOf(d, b);
        final price = custom?.round() ?? c.price;
        final sum = c.lines.fold<int>(0, (a, l) => a + (l.price ?? 0));
        final width = MediaQuery.sizeOf(context).width;
        final bannerH = (width.clamp(320, 1200) / 1.78 + 56).clamp(220, 740).toDouble();
        final side = width > 1240 ? (width - 1200) / 2 : 16.0;
        final edition = skins.map((l) => l.item.editionInfo).whereType<Edition>().fold<Edition?>(null, (a, e) => a == null || e.rank > a.rank ? e : a);
        return Scaffold(
          backgroundColor: VColors.bg,
          body: CustomScrollView(slivers: [
            SliverAppBar(
              pinned: true,
              // Tall enough to show the whole banner (bundle art is about 16:9).
              expandedHeight: bannerH,
              backgroundColor: VColors.bg,
              title: Text(b.name.toUpperCase(), style: VText.d(18, weight: FontWeight.w900)),
              flexibleSpace: FlexibleSpaceBar(
                background: Stack(fit: StackFit.expand, children: [
                  if (b.icon.isNotEmpty) Opacity(opacity: 0.25, child: webImage(b.icon, fit: BoxFit.cover, cacheWidth: 800, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
                  if (b.icon.isNotEmpty)
                    Padding(padding: const EdgeInsets.only(top: 56), child: webImage(b.icon, fit: BoxFit.contain, cacheWidth: 1600, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
                  const Align(alignment: Alignment.bottomCenter, child: SizedBox(height: 40, width: double.infinity, child: DecoratedBox(decoration: BoxDecoration(
                      gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [VColor(0x00080B10), VColor(0xFF080B10)]))))),
                ]),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side, 4, side, 40),
              sliver: SliverList.list(children: [
                Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (edition != null)
                      Row(children: [
                        webImage(edition.icon, width: 16, height: 16, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                        const SizedBox(width: 4),
                        Text(edition.name.toUpperCase(), style: VText.m(11, color: Color(edition.color))),
                      ]),
                    Text(b.name.toUpperCase(), style: VText.d(width >= 900 ? 40 : 30, weight: FontWeight.w900)),
                  ])),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    if (c.baseTotal != null && price != null && c.baseTotal! > price)
                      Text('${fmt(c.baseTotal!)} VP', style: VText.b(12, color: VColors.muted).copyWith(decoration: TextDecoration.lineThrough)),
                    Text(price != null ? '${fmt(price)} VP' : (sum > 0 ? '${fmt(sum)} VP' : 'Price unknown'),
                        style: VText.d(24, color: price != null || sum > 0 ? VColors.gold : VColors.muted)),
                    if (price == null && sum > 0) Text('Items added up', style: VText.m(9)),
                    if (price != null && c.baseTotal != null && c.baseTotal! > price)
                      Text('−${((1 - price / c.baseTotal!) * 100).round()}% · save ${fmt(c.baseTotal! - price)} VP', style: VText.m(10, color: VColors.green)),
                    if (custom == null && price != null && !c.confirmed) Text('Price from the bundle list', style: VText.m(8)),
                    if (custom == null && c.confirmed && !c.edited) Text("RIOT'S OWN CONTENTS AND PRICES", style: VText.m(8, color: VColors.green)),
                  ]),
                ]),
                if (live != null) ...[
                  const SizedBox(height: 8),
                  Wrap(spacing: 6, children: [
                    if (live!.discount > 0) TagChip('−${live!.discount}%', color: VColors.red, filled: true),
                    TagChip('In the store now', color: VColors.green),
                  ]),
                ],
                if (c.edited) ...[
                  const SizedBox(height: 8),
                  const TagChip('Contents and prices edited by you', color: VColors.violet),
                ],
                if (bundleEditingOn(d)) ...[
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(42)),
                    onPressed: () => openBundleEditor(context, b, current: [for (final l in c.lines) (l.item.id, l.included ? l.basePrice : l.price, l.included)]),
                    icon: const Icon(Icons.edit_note),
                    label: Text(c.edited ? 'Edit bundle · edited' : 'Edit bundle'),
                  ),
                ],
                if (!c.confirmed && c.lines.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const Panel(child: Muted('Contents unconfirmed: these items share the bundle\'s name. VALOWISH records the exact contents and prices the first time this bundle is in a signed-in account\'s store.', size: 11)),
                ],
                const SizedBox(height: 12),
                if (ids.isNotEmpty) ...[
                  Row(children: [
                    Text('Collected', style: VText.m(10)),
                    const Spacer(),
                    Text('$ownedCount / ${ids.length}', style: VText.d(16, weight: FontWeight.w800)),
                  ]),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(value: ids.isEmpty ? 0 : ownedCount / ids.length, minHeight: 6, backgroundColor: VColors.line, color: VColors.green),
                  ),
                  const SizedBox(height: 12),
                ],
                Wrap(spacing: 8, runSpacing: 8, children: [
                  if (ids.isNotEmpty)
                    OutlinedButton.icon(
                      icon: const Icon(Icons.favorite_border, size: 18),
                      label: const Text('Wishlist all'),
                      onPressed: () {
                        final n = d.addAll('wishlist', ids.where((i) => !d.owns(i)));
                        toast(context, n == 0 ? 'Everything is already wishlisted or owned' : 'Added $n to your wishlist');
                      },
                    ),
                  if (ids.isNotEmpty && !lockerLocked(s))
                    OutlinedButton.icon(
                      icon: const Icon(Icons.check, size: 18),
                      label: const Text('Mark all owned'),
                      onPressed: () async {
                        if (!await confirm(context, title: 'Mark all owned?', message: 'Adds every item of ${b.name} to your Locker.', ok: 'Mark owned')) return;
                        final n = d.addAll('owned', ids);
                        if (context.mounted) toast(context, n == 0 ? 'You already own all of it' : 'Marked $n as owned');
                      },
                    ),
                  d.inReserve(b.id)
                      ? FilledButton.icon(icon: const Icon(Icons.savings, size: 18), label: const Text('In bundle reserve'), onPressed: () => d.toggleReserve(b.id, b.name))
                      : OutlinedButton.icon(icon: const Icon(Icons.savings_outlined, size: 18), label: const Text('Add to bundle reserve'), onPressed: () => d.toggleReserve(b.id, b.name)),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.playlist_add, size: 18),
                    label: const Text('Add to plan'),
                    onPressed: () {
                      final n = d.addToPlan([b.id]);
                      toast(context, n == 0 ? 'Already in your buying plan' : 'Added to your buying plan');
                    },
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.edit, size: 18),
                    label: Text(custom != null ? 'My price ${fmt(custom)}' : 'Set bundle price'),
                    onPressed: () async {
                      final v = await askText(context, title: 'Bundle price (VP)', initial: custom == null ? '' : '$custom', hint: 'Empty = real price', number: true);
                      if (v == null) return;
                      d.setCustomPrice(b.id, v.trim().isEmpty ? null : num.tryParse(v.trim()));
                    },
                  ),
                ]),
                if (skins.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  Text('${skins.length} skin${skins.length == 1 ? '' : 's'}', style: VText.d(18, weight: FontWeight.w900)),
                  const SizedBox(height: 8),
                  _grid(context, skins, 2, 1.05),
                ],
                if (acc.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  Text('${acc.length} accessor${acc.length == 1 ? 'y' : 'ies'}', style: VText.d(18, weight: FontWeight.w900)),
                  const SizedBox(height: 8),
                  _grid(context, acc, 2, 1.05),
                ],
                if (c.lines.isEmpty)
                  Padding(padding: const EdgeInsets.all(24), child: Center(child: Muted(bundleEditingOn(d)
                      ? 'VALOWISH doesn\'t know this bundle\'s contents yet. Tap EDIT BUNDLE to add them.'
                      : 'VALOWISH doesn\'t know this bundle\'s contents yet. Turn on Settings → Bundle editing to add them yourself.'))),
              ]),
            ),
          ]),
        );
      }),
    );
  }

  Widget _grid(BuildContext context, List<BundleLine> lines, int cols, double aspect) {
    return LayoutBuilder(builder: (context, box) {
      final n = box.maxWidth >= 1000 ? 4 : box.maxWidth >= 640 ? 3 : cols;
      return GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: n, crossAxisSpacing: 8, mainAxisSpacing: 8, childAspectRatio: aspect),
        itemCount: lines.length,
        itemBuilder: (c, i) {
          final l = lines[i];
          final label = l.included
              ? 'Included'
              : l.price != null
                  ? '${fmt(l.price!)} VP'
                  : null;
          return CosmeticCard(
            item: l.item,
            priceOverride: label,
            badges: [if (l.included && l.basePrice != null) TagChip('${fmt(l.basePrice!)} VP alone')],
            onTap: () => openSkin(context, l.item.id),
          );
        },
      );
    });
  }
}

/// The bundle's price for cards and lists: Riot's real one when known, else
/// "Price unknown" (bundles are always sold for VP).
String bundlePriceLabel(AppScope s, Item bundle) {
  final c = bundleContents(s, bundle);
  final custom = customPriceOf(s.data, bundle);
  final p = custom?.round() ?? c.price;
  if (p != null) return '${fmt(p)} VP';
  return 'Price unknown';
}

/// The discount of a bundle against buying its items one by one (0 when unknown).
int bundleDiscount(AppScope s, Item bundle) {
  final c = bundleContents(s, bundle);
  final p = customPriceOf(s.data, bundle)?.round() ?? c.price;
  final b = c.baseTotal;
  if (p == null || b == null || b <= p) return 0;
  return ((1 - p / b) * 100).round();
}

/// Collection → Bundles: every bundle you own part of, with how much of it you
/// own and its items (owned ones checked, the rest with their price).
class OwnedBundlesPage extends StatefulWidget {
  const OwnedBundlesPage({super.key});
  @override
  State<OwnedBundlesPage> createState() => _OwnedBundlesPageState();
}

class _OwnedBundlesPageState extends State<OwnedBundlesPage> {
  String q = '', show = 'started';

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      s.catalog.ensure('bundles');
      BundleBook.instance.load();
      final d = s.data;
      final rows = <(Item, List<BundleLine>, int)>[];
      for (final b in s.catalog.kind('bundles')) {
        if (q.isNotEmpty && !b.name.toLowerCase().contains(q)) continue;
        final lines = bundleContents(s, b).lines.where((l) => l.item.kind == 'skins').toList();
        if (lines.isEmpty) continue;
        final owned = lines.where((l) => d.owns(l.item.id)).length;
        if (show == 'started' && owned == 0) continue;
        if (show == 'complete' && owned < lines.length) continue;
        if (show == 'missing' && (owned == 0 || owned == lines.length)) continue;
        rows.add((b, lines, owned));
      }
      rows.sort((x, y) => (y.$3 / y.$2.length).compareTo(x.$3 / x.$2.length));
      return Scaffold(
        appBar: AppBar(title: Text('Bundles (${rows.length})')),
        body: ListView(padding: EdgeInsets.fromLTRB(16, 8, 16, 60 + MediaQuery.paddingOf(context).bottom), children: [
          TextField(
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search bundles', isDense: true),
            onChanged: (v) => setState(() => q = v.trim().toLowerCase()),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 6, children: [
            for (final o in const [('started', 'OWNED SOME'), ('missing', 'NOT COMPLETE'), ('complete', 'COMPLETE'), ('all', 'ALL')])
              PremiumChip(label: Text(o.$2), selected: show == o.$1, onSelected: (_) => setState(() => show = o.$1)),
          ]),
          const SizedBox(height: 10),
          if (rows.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Center(child: EmptyPlate('No bundles here.'))),
          for (final r in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Panel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  InkWell(
                    onTap: () => openBundle(context, r.$1.id),
                    child: Row(children: [
                      Expanded(child: Text(r.$1.name, style: VText.d(18, weight: FontWeight.w900))),
                      Text('${r.$3}/${r.$2.length}', style: VText.b(14, weight: FontWeight.w800)),
                    ]),
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(value: r.$3 / r.$2.length, minHeight: 6, color: r.$3 == r.$2.length ? VColors.gold : VColors.red, backgroundColor: VColors.line),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 96,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: r.$2.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (c, i) {
                        final l = r.$2[i];
                        final own = d.owns(l.item.id);
                        return InkWell(
                          onTap: () => openSkin(context, l.item.id),
                          child: SizedBox(
                            width: 120,
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Expanded(
                                child: Container(
                                  decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 8)),
                                  padding: const EdgeInsets.all(6),
                                  child: Stack(children: [
                                    Positioned.fill(child: Opacity(opacity: own ? 1 : 0.45, child: Art(l.item, height: 40))),
                                    Positioned(right: 0, top: 0, child: Icon(own ? Icons.check_circle : Icons.lock_outline, size: 16, color: own ? VColors.green : VColors.muted)),
                                  ]),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(l.item.weapon.isEmpty ? l.item.name : l.item.weapon, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, weight: FontWeight.w700)),
                              if (!own && (l.price ?? priceOf(d, l.item)) != null) Text('${fmt((l.price ?? priceOf(d, l.item))!)} VP', style: VText.b(11, color: VColors.gold)),
                            ]),
                          ),
                        );
                      },
                    ),
                  ),
                ]),
              ),
            ),
        ]),
      );
    });
  }
}
