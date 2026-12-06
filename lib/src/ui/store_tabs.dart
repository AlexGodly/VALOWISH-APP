// Store tabs: Daily Store, Bundles, Accessories and Night Market (Riot accounts),
// like Valo Shop Tracker, with VALOWISH's own bundle tools on top.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/catalog.dart';
import '../engine/engine.dart' show fmt;
import '../riot/riot_client.dart';
import 'bundle_page.dart';
import 'cosmetics.dart';
import 'profiles.dart';
import 'shell_tabs.dart';
import 'shop_history_screen.dart';
import 'riot_screens.dart';
import 'skin_page.dart';
import 'store_screen.dart';
import 'theme.dart';
import 'widgets.dart';

class StoreTabs extends StatefulWidget {
  const StoreTabs({super.key});
  @override
  State<StoreTabs> createState() => _StoreTabsState();
}

class _StoreTabsState extends State<StoreTabs> {
  String tab = 'daily';
  String _autoFor = '';

  /// Loads the Riot store once per account per store day (the store resets at 00:00 UTC).
  void _autoLoad(AppScope s) {
    final r = s.riot;
    final a = riotLive(s) ? r.active : null;
    if (a == null || a.needsSignIn || !r.autoLoad || r.busy) return;
    final now = DateTime.now().toUtc();
    final key = '${a.puuid}:${now.year}-${now.month}-${now.day}';
    final fresh = r.storeFor == a.puuid && r.store != null && r.store!.fetchedAt.toUtc().day == now.day;
    if (fresh || _autoFor == key) return;
    _autoFor = key;
    WidgetsBinding.instance.addPostFrameCallback((_) => r.loadStore(s.data, s.catalog));
  }

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      final r = s.riot;
      final a = riotLive(s) ? r.active : null;
      final store = a != null && r.storeFor == a.puuid ? r.store : null;
      _autoLoad(s);
      final tabs = [
        ('daily', 'DAILY STORE', Icons.storefront),
        ('bundles', 'BUNDLES${store != null && store.bundles.isNotEmpty ? ' · ${store.bundles.length}' : ''}', Icons.inventory_2_outlined),
        ('accessories', 'ACCESSORIES', Icons.style_outlined),
        if (store != null && store.nightMarket.isNotEmpty) ('night', 'NIGHT MARKET', Icons.nightlight_round),
      ];
      if (!tabs.any((t) => t.$1 == tab)) tab = 'daily';
      final bar = SizedBox(
        height: 44,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(16, 4, 16, 0), children: [
          for (final t in tabs)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                avatar: Icon(t.$3, size: 16, color: tab == t.$1 ? Colors.white : VColors.muted),
                showCheckmark: false,
                label: Text(t.$2),
                selected: tab == t.$1,
                selectedColor: t.$1 == 'night' ? VColors.violet.withValues(alpha: 0.35) : null,
                onSelected: (_) => setState(() => tab = t.$1),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: ActionChip(
              avatar: const Icon(Icons.calendar_month, size: 16),
              label: const Text('SHOP HISTORY'),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ShopHistoryScreen(), settings: const RouteSettings(name: 'Shop History'))),
            ),
          ),
        ]),
      );
      Widget body;
      if (tab == 'daily') {
        body = const StoreScreen();
      } else if (store == null) {
        body = ListView(padding: const EdgeInsets.all(16), children: [
          const RiotStorePanel(),
          const SizedBox(height: 16),
          Muted(tab == 'bundles'
              ? 'Featured bundles, their exact contents and prices come from your Riot store.'
              : 'Accessories and the Night Market come from your Riot store.'),
        ]);
      } else if (tab == 'bundles') {
        body = _BundlesTab(store: store);
      } else if (tab == 'accessories') {
        body = _AccessoriesTab(store: store);
      } else {
        body = _NightMarketTab(store: store, owner: a!.puuid);
      }
      if (ShellTabs.bottom(context)) {
        // Phones: the store tabs sit above the dock instead of on top.
        ShellTabs.publish('Store', [
          TabRowSpec([
            for (final x in tabs) TabEntry(x.$1, x.$2.split(' · ').first, x.$3,
                count: x.$1 == 'bundles' && store != null && store.bundles.isNotEmpty ? store.bundles.length : null,
                color: x.$1 == 'night' ? VColors.violet : null),
            const TabEntry('history', 'Shop History', Icons.calendar_month, action: true),
          ], tab, (id) {
            if (id == 'history') {
              Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ShopHistoryScreen(), settings: const RouteSettings(name: 'Shop History')));
            } else {
              setState(() => tab = id);
            }
          }),
        ]);
        return body;
      }
      ShellTabs.publish('Store', const []);
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [bar, Expanded(child: body)]);
    });
  }
}

/// A countdown that ticks every second.
class Countdown extends StatefulWidget {
  const Countdown({super.key, required this.store, required this.seconds, this.style});
  final Storefront store;
  final int seconds;
  final TextStyle? style;
  @override
  State<Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<Countdown> {
  Timer? _t;
  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.store.left(widget.seconds);
    if (left <= 0) return Text('ENDED', style: widget.style ?? VText.m(11));
    final dd = left ~/ 86400, h = (left % 86400) ~/ 3600, m = (left % 3600) ~/ 60, sec = left % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return Text('${dd > 0 ? '$dd day${dd == 1 ? '' : 's'} ' : ''}${two(h)}:${two(m)}:${two(sec)}', style: widget.style ?? VText.m(11, color: VColors.text));
  }
}

class _BundlesTab extends StatelessWidget {
  const _BundlesTab({required this.store});
  final Storefront store;
  @override
  Widget build(BuildContext context) {
    if (store.bundles.isEmpty) return const Center(child: Muted('No featured bundle in your store right now.'));
    final s = AppScope.of(context);
    for (final k in const ['bundles', 'buddies', 'sprays', 'playercards', 'playertitles']) {
      s.catalog.ensure(k);
    }
    final sale = store.bundles.where((b) => b.discount > 0).toList();
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
      if (sale.isNotEmpty)
        Panel(
          accent: VColors.red,
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            const Icon(Icons.local_offer, color: VColors.red),
            const SizedBox(width: 10),
            Expanded(child: Text('STORE SALE · UP TO −${sale.map((b) => b.discount).reduce((a, b) => a > b ? a : b)}%', style: VText.d(18, weight: FontWeight.w900))),
            Countdown(store: store, seconds: sale.first.secondsLeft),
          ]),
        ),
      for (final b in store.bundles)
        Padding(padding: const EdgeInsets.only(top: 12), child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 980), child: _FeaturedCard(store: store, bundle: b, startOpen: store.bundles.length == 1)))),
    ]);
  }
}

class _FeaturedCard extends StatefulWidget {
  const _FeaturedCard({required this.store, required this.bundle, this.startOpen = true});
  final Storefront store;
  final FeaturedBundle bundle;
  final bool startOpen;
  @override
  State<_FeaturedCard> createState() => _FeaturedCardState();
}

class _FeaturedCardState extends State<_FeaturedCard> {
  /// Folded or open, per bundle, while the bundle is in the store.
  static final Map<String, bool> _open = {};
  bool get open => _open[widget.bundle.id] ?? widget.startOpen;
  void _toggle() => setState(() => _open[widget.bundle.id] = !open);

  @override
  Widget build(BuildContext context) {
    final store = widget.store, bundle = widget.bundle;
    final s = AppScope.of(context);
    final d = s.data;
    final item = s.catalog.item('bundles:${bundle.id}');
    final vp = s.riot.wallet?.vp ?? d.vp;
    final short = bundle.price - vp;
    final lines = <(Item, BundleItem)>[
      for (final i in bundle.items)
        if (s.catalog.idForRiot(i.kind, i.item) != null) (s.catalog.item(s.catalog.idForRiot(i.kind, i.item)!), i),
    ];
    final owned = lines.where((l) => d.owns(l.$1.id)).length;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    if (!open) {
      // Folded: one banner row, so several bundles fit on a screen.
      return Panel(
        padding: EdgeInsets.zero,
        child: InkWell(
          onTap: _toggle,
          child: Row(children: [
            SizedBox(
              width: wide ? 200 : 128,
              child: AspectRatio(
                aspectRatio: 1.78,
                child: item.icon.isEmpty
                    ? const ColoredBox(color: VColors.raised)
                    : Image.network(item.icon, fit: BoxFit.cover, cacheWidth: 600, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(item.known ? item.name.toUpperCase() : 'FEATURED BUNDLE', maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.d(18, weight: FontWeight.w900)),
                  const SizedBox(height: 2),
                  Wrap(spacing: 10, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    CurrencyAmount(Currency.vp, bundle.price, size: 14, color: VColors.gold),
                    if (bundle.discount > 0) TagChip('−${bundle.discount}%', color: VColors.red, filled: true),
                    if (lines.isNotEmpty) Text('$owned/${lines.length} OWNED', style: VText.m(10, color: owned == lines.length ? VColors.green : VColors.muted)),
                    Countdown(store: store, seconds: bundle.secondsLeft),
                  ]),
                ]),
              ),
            ),
            const Padding(padding: EdgeInsets.only(right: 10), child: Icon(Icons.expand_more, color: VColors.muted)),
          ]),
        ),
      );
    }
    return Panel(
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => BundlePage(id: item.id, live: bundle))),
          child: AspectRatio(
            // The whole banner, like in the game (bundle art is about 16:9).
            aspectRatio: 1.78,
            child: Stack(fit: StackFit.expand, children: [
              if (item.icon.isNotEmpty) Image.network(item.icon, fit: BoxFit.cover, cacheWidth: 1600, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
              const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
                  colors: [Color(0x00080B10), Color(0xE6080B10)]))),
              Positioned(
                left: 12, right: 12, bottom: 10,
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Expanded(child: Text(item.known ? item.name.toUpperCase() : 'FEATURED BUNDLE', style: VText.d(26, weight: FontWeight.w900))),
                  if (bundle.discount > 0) TagChip('−${bundle.discount}%', color: VColors.red, filled: true),
                ]),
              ),
              Positioned(
                right: 6, top: 6,
                child: Material(
                  color: const Color(0xCC080B10),
                  child: IconButton(tooltip: 'Fold', visualDensity: VisualDensity.compact, onPressed: _toggle, icon: const Icon(Icons.expand_less, color: VColors.text)),
                ),
              ),
              Positioned(
                left: 12, top: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  color: const Color(0xCC080B10),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.timer_outlined, size: 14, color: VColors.muted),
                    const SizedBox(width: 4),
                    Countdown(store: store, seconds: bundle.secondsLeft),
                  ]),
                ),
              ),
            ]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              if (bundle.baseTotal > bundle.price)
                Padding(padding: const EdgeInsets.only(right: 8), child: Text('${fmt(bundle.baseTotal)} VP',
                    style: VText.b(13, color: VColors.muted).copyWith(decoration: TextDecoration.lineThrough))),
              Text('${fmt(bundle.price)} VP', style: VText.d(24, color: VColors.gold)),
              const Spacer(),
              Text('${bundle.items.length} ITEMS', style: VText.m(10)),
            ]),
            const SizedBox(height: 6),
            Text(short > 0 ? '${fmt(short)} VP short' : 'You have enough VP',
                style: VText.b(13, color: short > 0 ? VColors.amber : VColors.green, weight: FontWeight.w700)),
            if (lines.isNotEmpty) ...[
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(value: owned / lines.length, minHeight: 5, backgroundColor: VColors.line, color: VColors.green))),
                const SizedBox(width: 8),
                Text('$owned / ${lines.length} OWNED', style: VText.m(10)),
              ]),
            ],
            const SizedBox(height: 8),
            for (final l in lines)
              InkWell(
                onTap: () => openSkin(context, l.$1.id),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(children: [
                    SizedBox(width: wide ? 110 : 64, height: wide ? 64 : 40, child: Art(l.$1, height: wide ? 64 : 40)),
                    const SizedBox(width: 10),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(l.$1.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(wide ? 16 : 13, weight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      TagChip(kKindNames[l.$1.kind] ?? 'Item'),
                    ])),
                    if (l.$2.promo || l.$2.price == 0) ...[
                      if (l.$2.basePrice > 0)
                        Text('${fmt(l.$2.basePrice)} ', style: VText.b(11, color: VColors.muted).copyWith(decoration: TextDecoration.lineThrough)),
                      Text('Included', style: VText.d(14, color: VColors.green)),
                    ] else
                      Text('${fmt(l.$2.price)} VP', style: VText.d(14, color: VColors.gold)),
                    if (d.owns(l.$1.id)) const Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.check_circle, size: 16, color: VColors.green)),
                  ]),
                ),
              ),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton(
                onPressed: () {
                  final n = d.addAll('wishlist', lines.map((l) => l.$1.id).where((i) => !d.owns(i)));
                  toast(context, n == 0 ? 'Everything is already wishlisted or owned' : 'Added $n to your wishlist');
                },
                child: const Text('WISHLIST ALL'),
              ),
              d.inReserve(item.id)
                  ? FilledButton(onPressed: () => d.toggleReserve(item.id, item.name), child: const Text('IN BUNDLE RESERVE'))
                  : OutlinedButton(onPressed: () => d.toggleReserve(item.id, item.name), child: const Text('BUNDLE RESERVE')),
              OutlinedButton(
                onPressed: () {
                  final n = d.addToPlan([item.id]);
                  toast(context, n == 0 ? 'Already in your buying plan' : 'Added to your buying plan');
                },
                child: const Text('ADD TO PLAN'),
              ),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _AccessoriesTab extends StatelessWidget {
  const _AccessoriesTab({required this.store});
  final Storefront store;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    for (final k in const ['buddies', 'sprays', 'playercards', 'playertitles', 'flex']) {
      s.catalog.ensure(k);
    }
    // Mark the accessories this account already owns (bought in the game or here).
    s.riot.loadOwnedExtras(s.catalog);
    if (store.accessories.isEmpty) return const Center(child: Muted('Riot didn\'t send accessory offers for this account.'));
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
      Row(children: [
        Text('THIS WEEK', style: VText.d(20, weight: FontWeight.w900)),
        const Spacer(),
        if (store.accessorySecondsLeft != null) Countdown(store: store, seconds: store.accessorySecondsLeft!),
      ]),
      _ViewSwitch(
        prefKey: 'valowish_accessories_compact',
        builder: (context, compact, toggle) {
          final w = MediaQuery.sizeOf(context).width;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [const Expanded(child: Muted('Paid with Kingdom Credits.', size: 11)), toggle]),
            const SizedBox(height: 10),
            GridView.count(
              crossAxisCount: compact ? (w >= 900 ? 4 : 2) : (w >= 900 ? 2 : 1),
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: compact ? 8 : 10,
              mainAxisSpacing: compact ? 8 : 10,
              childAspectRatio: compact ? 1.0 : 1.35,
              children: [
                for (final o in store.accessories)
                  Builder(builder: (context) {
                    final id = s.catalog.idForRiot(o.kind, o.item);
                    final it = id == null ? Item.unknown(o.item) : s.catalog.item(id);
                    return CosmeticCard(item: it, compact: compact, large: !compact, priceOverride: '${fmt(o.cost)} KC', onTap: id == null ? null : () => openSkin(context, id));
                  }),
              ],
            ),
          ]);
        },
      ),
    ]);
  }
}

/// Night Market: cards start face down and flip when tapped, like the game.
class _NightMarketTab extends StatefulWidget {
  const _NightMarketTab({required this.store, required this.owner});
  final Storefront store;
  final String owner;
  @override
  State<_NightMarketTab> createState() => _NightMarketTabState();
}

class _NightMarketTabState extends State<_NightMarketTab> {
  static final Map<String, Set<int>> _flipped = {};
  Set<int> get flipped => _flipped.putIfAbsent('${widget.owner}:${widget.store.nightMarket.map((o) => o.itemId).join()}', () => {});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final night = widget.store.nightMarket;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
      Row(children: [
        Text('NIGHT MARKET', style: VText.d(24, color: VColors.violet, weight: FontWeight.w900)),
        const Spacer(),
        if (widget.store.nightMarketSecondsLeft != null) Countdown(store: widget.store, seconds: widget.store.nightMarketSecondsLeft!),
      ]),
      _ViewSwitch(prefKey: 'valowish_nightmarket_compact', builder: (context, compact, toggle) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        const Expanded(child: Muted('Tap a card to reveal it.', size: 11)),
        if (flipped.length < night.length)
          TextButton(onPressed: () => setState(() => flipped.addAll(List.generate(night.length, (i) => i))), child: const Text('REVEAL ALL')),
        toggle,
      ]),
      const SizedBox(height: 8),
      GridView.count(
        // Compact: all six offers on one phone screen (3 × 2).
        crossAxisCount: compact ? (MediaQuery.sizeOf(context).width >= 700 ? 6 : 3) : (MediaQuery.sizeOf(context).width >= 700 ? 3 : 2),
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
        childAspectRatio: compact ? 0.6 : 0.78,
        children: [
          for (var i = 0; i < night.length; i++)
            Builder(builder: (context) {
              final o = night[i];
              final id = s.catalog.skinForLevel(o.itemId);
              final it = s.catalog.item(id ?? o.itemId);
              final open = flipped.contains(i);
              return GestureDetector(
                onTap: () {
                  if (!open) {
                    setState(() => flipped.add(i));
                  } else if (id != null) {
                    openSkin(context, id);
                  }
                },
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 450),
                  transitionBuilder: (child, anim) => AnimatedBuilder(
                    animation: anim,
                    child: child,
                    builder: (c, w) => Transform(alignment: Alignment.center, transform: Matrix4.identity()..setEntry(3, 2, 0.001)..rotateY((1 - anim.value) * 1.5708), child: w),
                  ),
                  child: open
                      ? Column(key: ValueKey('o$i'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Expanded(child: CosmeticCard(item: it, compact: compact, priceOverride: '${fmt(o.discountedCost ?? o.cost)} VP', onTap: id == null ? null : () => openSkin(context, id),
                              badges: [TagChip('−${o.discountPercent ?? 0}%', color: VColors.violet, filled: true)])),
                          const SizedBox(height: 4),
                          Text('was ${fmt(o.cost)} VP', textAlign: TextAlign.center, style: VText.b(11, color: VColors.muted).copyWith(decoration: TextDecoration.lineThrough)),
                        ])
                      : Container(
                          key: ValueKey('c$i'),
                          decoration: ShapeDecoration(
                            shape: cutShape(cut: 12, side: const BorderSide(color: VColors.violet)),
                            gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF2A1A4A), Color(0xFF0E0A1C)]),
                          ),
                          child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.nightlight_round, color: VColors.violet, size: 40),
                            const SizedBox(height: 8),
                            Text('TAP TO REVEAL', style: VText.m(10, color: VColors.violet)),
                          ])),
                        ),
                ),
              );
            }),
        ],
      ),
      ])),
    ]);
  }
}


/// Compact (grid) or detailed view per store tab, remembered on the device.
/// Compact is the default on phones.
class _ViewPref {
  static final Map<String, ValueNotifier<bool?>> _m = {};
  static ValueNotifier<bool?> of(String key) => _m.putIfAbsent(key, () {
        final n = ValueNotifier<bool?>(null);
        SharedPreferences.getInstance().then((p) {
          final v = p.getBool(key);
          if (v != null) n.value = v;
        });
        return n;
      });
  static void set(String key, bool v) {
    of(key).value = v;
    SharedPreferences.getInstance().then((p) => p.setBool(key, v));
  }
}

/// The grid / detailed switch, plus the current choice.
class _ViewSwitch extends StatelessWidget {
  const _ViewSwitch({required this.prefKey, required this.builder});
  final String prefKey;
  final Widget Function(BuildContext context, bool compact, Widget toggle) builder;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool?>(
        valueListenable: _ViewPref.of(prefKey),
        builder: (context, v, _) {
          final compact = v ?? MediaQuery.sizeOf(context).width < 600;
          final toggle = SegmentedButton<bool>(
            showSelectedIcon: false,
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            segments: const [
              ButtonSegment(value: true, icon: Icon(Icons.grid_view, size: 18), tooltip: 'Compact: everything on one screen'),
              ButtonSegment(value: false, icon: Icon(Icons.view_agenda_outlined, size: 18), tooltip: 'Detailed'),
            ],
            selected: {compact},
            onSelectionChanged: (x) => _ViewPref.set(prefKey, x.first),
          );
          return builder(context, compact, toggle);
        },
      );
}
