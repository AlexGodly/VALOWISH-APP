// Store tabs: Daily Store, Bundles, Accessories and Night Market (Riot accounts),
// like Valo Shop Tracker, with VALOWISH's own bundle tools on top.
import 'dart:async';

import 'package:flutter/material.dart';
import '../data/tab_layout.dart';
import '../data/perf.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/catalog.dart';
import '../data/last_night_market.dart';
import '../engine/engine.dart' show fmt;
import '../riot/riot_client.dart';
import 'bundle_page.dart';
import 'cosmetics.dart';
import 'history_screen.dart' show StoreReviewsView;
import 'profile_screen.dart' show PurchasesView;
import 'profiles.dart';
import 'shell_tabs.dart';
import 'tab_host.dart';
import 'shop_history_screen.dart';
import 'riot_screens.dart';
import 'reveal_card.dart';
import 'skin_page.dart';
import 'esports_screen.dart';
import 'store_image.dart';
import '../data/store_prefs.dart';
import 'store_display.dart';
import 'ratings_view.dart' show RatingBadge;
import 'store_screen.dart';
import 'theme.dart';
import 'widgets.dart';
import 'wishcoin.dart' show wishCoins;
import '../data/card_book.dart' show CardBook;
import 'net_image.dart';

class StoreTabs extends StatefulWidget {
  const StoreTabs({super.key, this.only});

  /// 34.0: just this tab, shown on another page.
  final String? only;
  @override
  State<StoreTabs> createState() => _StoreTabsState();
}

class _StoreTabsState extends State<StoreTabs> {
  late String tab = widget.only ?? TabLayout.start('Store', 'daily');
  String _autoFor = '';

  @override
  void initState() {
    super.initState();
    LastNightMarket.instance.addListener(_changed);
    StorePrefs.instance.addListener(_changed);
  }

  @override
  void dispose() {
    LastNightMarket.instance.removeListener(_changed);
    StorePrefs.instance.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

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
      if (a != null && store != null && store.nightMarket.isNotEmpty) LastNightMarket.instance.remember(a.puuid, store);
      final live = store != null && store.nightMarket.isNotEmpty && (store.nightMarketSecondsLeft == null || store.left(store.nightMarketSecondsLeft!) > 0);
      final saved = a == null ? null : LastNightMarket.instance.of(a.puuid);
      // The tab stays while the market is open, while you're on it after it ends,
      // and always when "Always show the Night Market tab" is on.
      final showNight = live ||
          (store != null && store.nightMarket.isNotEmpty && tab == 'night') ||
          (StorePrefs.instance.on('night.alwaysTab') && (saved != null || store != null));
      final every = [
        ('daily', 'DAILY STORE', Icons.storefront),
        ('bundles', 'BUNDLES${store != null && store.bundles.isNotEmpty ? ' · ${store.bundles.length}' : ''}', Icons.inventory_2_outlined),
        ('accessories', 'ACCESSORIES', Icons.style_outlined),
        if (showNight) ('night', live ? 'NIGHT MARKET' : 'NIGHT MARKET · ENDED', Icons.nightlight_round),
        ('esports', 'ESPORTS', Icons.emoji_events_outlined),
        ('reviews', 'STORE REVIEWS', Icons.task_alt),
        ('history', 'STORE HISTORY', Icons.calendar_month),
        ('purchases', 'PURCHASES', Icons.receipt_long_outlined),
      ];
      final tabs = TabLayout.arrange(context, 'Store', every, (t) => TabInfo(t.$1, t.$2.split(' · ').first, t.$3), make: (t) => (t.id, t.label.toUpperCase(), t.icon));
      if (tab.contains(':') ? !tabs.any((t) => t.$1 == tab) : !every.any((t) => t.$1 == tab)) tab = widget.only == 'night' ? 'night' : 'daily';
      final bar = SizedBox(
        height: 44,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(16, 4, 16, 0), children: [
          for (final t in tabs)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                avatar: Icon(t.$3, size: 16, color: tab == t.$1 ? VColors.white : VColors.muted),
                showCheckmark: false,
                label: Text(t.$2),
                selected: tab == t.$1,
                selectedColor: t.$1 == 'night' ? VColors.violet.withValues(alpha: 0.35) : null,
                onSelected: (_) => setState(() => tab = t.$1),
              ),
            ),
        ]),
      );
      Widget body;
      if (tab.contains(':')) {
        body = TabHost(tab);
      } else if (tab == 'daily') {
        body = const StoreScreen();
      } else if (tab == 'esports') {
        body = const _EsportsTab();
      } else if (tab == 'history') {
        body = const ShopHistoryScreen(embedded: true);
      } else if (tab == 'reviews') {
        body = const StoreReviewsView();
      } else if (tab == 'purchases') {
        body = const PurchasesView();
      } else if (tab == 'night') {
        final current = store != null && store.nightMarket.isNotEmpty;
        final offers = current ? store.nightMarket : saved?.offers ?? const <StoreOffer>[];
        final ends = current && store.nightMarketSecondsLeft != null
            ? store.fetchedAt.add(Duration(seconds: store.nightMarketSecondsLeft!))
            : saved?.endsAt;
        body = _NightMarketTab(offers: offers, endsAt: ends, owner: a?.puuid ?? '');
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
        body = const SizedBox.shrink();
      }
      // 14.1.2: checking your real store earns a few WishCoins, once per refresh.
      if (store != null && a != null && (tab == 'daily' || tab == 'night' || tab == 'accessories')) {
        final t = tab;
        final day = DateTime.now().toUtc().toIso8601String().substring(0, 10);
        final (key, n, why) = switch (t) {
          'night' => store.nightMarket.isEmpty ? ('', 0, '') : ('${a.puuid}:night:${store.nightMarket.map((o) => o.itemId).join().hashCode}', CardBook.kNightCheckCoins, 'Checked the Night Market'),
          'accessories' => store.accessories.isEmpty ? ('', 0, '') : ('${a.puuid}:acc:${store.accessories.map((o) => o.item).join().hashCode}', CardBook.kAccessoryCheckCoins, 'Checked the accessory store'),
          _ => ('${a.puuid}:daily:$day', CardBook.kStoreCheckCoins, 'Checked the daily store'),
        };
        if (n > 0 && minigamesOn()) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!context.mounted) return;
            final got = CardBook(s.data).payStoreCheck(key, n, why);
            if (got > 0) toast(context, '+${wishCoins(got)} for checking your store');
          });
        }
      }
      if (widget.only != null) return body;
      if (ShellTabs.bottom(context)) {
        // Phones: the store tabs sit above the dock instead of on top.
        ShellTabs.publish('Store', [
          TabRowSpec([
            for (final x in tabs) TabEntry(x.$1, x.$2.split(' · ').first, x.$3,
                count: x.$1 == 'bundles' && store != null && store.bundles.isNotEmpty ? store.bundles.length : null,
                color: x.$1 == 'night' ? VColors.violet : null),
          ], tab, (id) => setState(() => tab = id)),
        ]);
        return body;
      }
      ShellTabs.publish('Store', const []);
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [bar, Expanded(child: body)]);
    });
  }
}

/// Esports: every VCT team and event collection, newest first, from the catalog.
class _EsportsTab extends StatelessWidget {
  const _EsportsTab();
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    s.catalog.ensure('bundles');
    final re = RegExp(r'\bVCT\b|Champions|Masters|Esports', caseSensitive: false);
    final list = s.catalog.kind('bundles').where((b) => re.hasMatch(b.name)).toList().reversed.toList();
    if (list.isEmpty) return const Center(child: Muted('Loading the esports collections…'));
    final w = MediaQuery.sizeOf(context).width;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
      Row(children: [
        Text('ESPORTS COLLECTIONS', style: VText.d(22, weight: FontWeight.w900)),
        const SizedBox(width: 8),
        TagChip('${list.length}', color: VColors.gold),
      ]),
      const SizedBox(height: 4),
      const Muted('Team and event bundles. Tap one for its skins and combined price.', size: 11),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(onPressed: () => openEsports(context), icon: const Icon(Icons.emoji_events_outlined, size: 16), label: const Text('EVERY ESPORTS ITEM, BY TEAM')),
      ),
      const SizedBox(height: 6),
      GridView.count(
        crossAxisCount: w >= 1100 ? 3 : w >= 700 ? 2 : 1,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 1.9,
        children: [
          for (final b in list)
            InkWell(
              onTap: () => openBundle(context, b.id),
              child: ClipPath(
                clipper: ShapeBorderClipper(shape: cutShape(cut: 14)),
                child: Stack(fit: StackFit.expand, children: [
                  Container(color: VColors.panel),
                  if ((b.hero.isNotEmpty ? b.hero : b.icon).isNotEmpty)
                    webImage(b.hero.isNotEmpty ? b.hero : b.icon, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                  const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
                      colors: [Colors.transparent, VColor(0xEE0F1419)], stops: [0.45, 1]))),
                  Positioned(left: 14, right: 14, bottom: 12, child: Row(children: [
                    Expanded(child: Text(b.name.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(20, weight: FontWeight.w900))),
                    const Icon(Icons.chevron_right, color: VColors.red),
                  ])),
                ]),
              ),
            ),
        ],
      ),
    ]);
  }
}

/// A text that refreshes itself every second (only this text rebuilds).
class TickText extends StatefulWidget {
  const TickText(this.text, {super.key, this.style});
  final String Function() text;
  final TextStyle? style;
  @override
  State<TickText> createState() => _TickTextState();
}

class _TickTextState extends State<TickText> {
  late final Timer _t = Timer.periodic(const Duration(seconds: 1), (_) {
    if (mounted) setState(() {});
  });
  @override
  void initState() {
    super.initState();
    _t;
  }

  @override
  void dispose() {
    _t.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(widget.text(), style: widget.style);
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
                    : webImage(item.icon, fit: BoxFit.cover, cacheWidth: 600, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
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
              if (item.icon.isNotEmpty) webImage(item.icon, fit: BoxFit.cover, cacheWidth: 1600, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
              const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
                  colors: [VColor(0x00080B10), VColor(0xE6080B10)]))),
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
                  color: const VColor(0xCC080B10),
                  child: IconButton(tooltip: 'Fold', visualDensity: VisualDensity.compact, onPressed: _toggle, icon: const Icon(Icons.expand_less, color: VColors.text)),
                ),
              ),
              Positioned(
                left: 12, top: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  color: const VColor(0xCC080B10),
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
            if (StorePrefs.instance.on('own.bundleExcl') && owned > 0 && owned < lines.length)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  'Without your $owned owned item${owned == 1 ? '' : 's'}: ${fmt(lines.where((l) => !d.owns(l.$1.id)).fold<int>(0, (a, l) => a + l.$2.price))} VP',
                  style: VText.b(13, color: VColors.text, weight: FontWeight.w700),
                ),
              ),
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

/// Accessories: this week's Kingdom Credits offers. Same Store Experience as
/// the Daily Store and Night Market: click to reveal (tap or scratch), reveal
/// all, progress, totals, balance preview and owned marks.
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
    return ListenableBuilder(
      listenable: StorePrefs.instance,
      builder: (context, _) {
        final sp = StorePrefs.instance;
        final offers = store.accessories;
        final owner = s.riot.active?.puuid ?? s.data.profileId;
        final scope = '$owner:accessories:${offers.map((o) => o.item).join().hashCode}';
        final tap = s.data.isRiotProfile && sp.revealFor('accessories');
        final keys = [for (var i = 0; i < offers.length; i++) '$i'];
        final revealed = keys.where((k) => sp.isRevealed(scope, k)).length;
        final hidden = tap && revealed < keys.length;
        bool owns(String? id) => id != null && (s.riot.ownedExtras.contains(id) || s.data.owns(id));
        num total = 0, toBuy = 0;
        for (final o in offers) {
          total += o.cost;
          if (!owns(s.catalog.idForRiot(o.kind, o.item))) toBuy += o.cost;
        }
        return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
          Row(children: [
            Text('THIS WEEK', style: VText.d(20, weight: FontWeight.w900)),
            const Spacer(),
            if (store.accessorySecondsLeft != null) Countdown(store: store, seconds: store.accessorySecondsLeft!),
            const StoreDisplayMenu(scope: 'accessories'),
            IconButton(
              tooltip: 'Share picture',
              icon: const Icon(Icons.add_photo_alternate_outlined),
              onPressed: () => chooseStoreImage(context, current: 'accessories'),
            ),
          ]),
          // Offers and their total, like the Daily Store's VP total.
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Wrap(spacing: 10, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('${offers.length} OFFER${offers.length == 1 ? '' : 'S'}', style: VText.m(11, color: VColors.text)),
              if (sp.on('store.total')) ...[
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('TOTAL ', style: VText.m(11)),
                  CurrencyAmount(Currency.kingdom, total, size: 15, color: VColors.gold),
                ]),
                if (sp.on('own.marks') && toBuy != total)
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Text('NOT OWNED ', style: VText.m(11)),
                    CurrencyAmount(Currency.kingdom, toBuy, size: 15, color: VColors.gold),
                  ]),
              ],
            ]),
          ),
          _ViewSwitch(
            prefKey: 'valowish_accessories_compact',
            builder: (context, compact, toggle) {
              final w = MediaQuery.sizeOf(context).width;
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  const Expanded(child: Muted('Paid with Kingdom Credits.', size: 11)),
                  if (hidden)
                    _RevealAllButton(onPressed: () => revealAll(scope, keys))
                  else if (tap)
                    IconButton(tooltip: 'Hide the cards again', icon: const Icon(Icons.replay, size: 18), onPressed: () => sp.hideAgain(scope)),
                  toggle,
                ]),
                if (tap) ...[
                  const SizedBox(height: 8),
                  RevealProgress(scope: scope, keys: keys, color: VColors.gold),
                ],
                const SizedBox(height: 10),
                GridView.count(
                  crossAxisCount: compact ? (w >= 900 ? 4 : 2) : (w >= 900 ? 2 : 1),
                  shrinkWrap: true,
                  clipBehavior: Clip.none,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisSpacing: compact ? 8 : 10,
                  mainAxisSpacing: compact ? 8 : 10,
                  childAspectRatio: compact ? 0.8 : 1.15,
                  children: [
                    for (var i = 0; i < offers.length; i++)
                      Builder(builder: (context) {
                        final o = offers[i];
                        final id = s.catalog.idForRiot(o.kind, o.item);
                        final it = id == null ? Item.unknown(o.item) : s.catalog.item(id);
                        final owned = owns(id);
                        final face = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Expanded(child: CosmeticCard(item: it, compact: compact, large: !compact, priceOverride: '${fmt(o.cost)} KC', onTap: id == null ? null : () => openSkin(context, id),
                              badges: [if (owned && sp.on('own.marks')) const TagChip('OWNED', color: VColors.green, filled: true)])),
                          if (id != null) _OfferMarks(id: id, scope: 'accessories', owned: owned),
                          BalanceAfter(price: o.cost, owned: owned, currency: Currency.kingdom),
                        ]);
                        if (!tap) return afterglow(it, face);
                        return RevealCard(scope: scope, cardKey: '$i', item: it, minHeight: 0, queue: keys, child: face);
                      }),
                  ],
                ),
              ]);
            },
          ),
        ]);
      },
    );
  }
}

/// The wished and rating marks of one offer (Night Market, Accessories), shown
/// under its card when the store's switches are on.
class _OfferMarks extends StatelessWidget {
  const _OfferMarks({required this.id, required this.scope, this.owned});
  final String id, scope;
  final bool? owned;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final sp = StorePrefs.instance;
    final own = owned ?? s.data.owns(id);
    final wished = !own && showWished(scope) && sp.on('wish.highlight') && s.data.wishlist.contains(id);
    final rate = sp.on('rate.show') && sp.on('rate.cards') && sp.on('rate.$scope');
    if (!wished && !rate) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (wished)
          Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.favorite, size: 13, color: VColors.red),
            const SizedBox(width: 3),
            Text('WISHED', style: VText.m(9, color: VColors.red)),
          ]),
        if (rate) RatingBadge(id, scope: scope),
      ]),
    );
  }
}

/// Night Market: cards start face down and turn over when tapped, like the game.
/// After it ends the tab shows it as ENDED, waiting for the next one.
class _NightMarketTab extends StatefulWidget {
  const _NightMarketTab({required this.offers, required this.endsAt, required this.owner});
  final List<StoreOffer> offers;
  final DateTime? endsAt;
  final String owner;
  @override
  State<_NightMarketTab> createState() => _NightMarketTabState();
}

class _NightMarketTabState extends State<_NightMarketTab> {
  Timer? _tick;
  bool _ended = false;
  String get scope => '${widget.owner}:night:${widget.offers.map((o) => o.itemId).join().hashCode}';

  @override
  void initState() {
    super.initState();
    // Only the countdown text ticks (the whole tab used to rebuild every second).
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      final e = widget.endsAt;
      if (mounted && e != null && e.difference(DateTime.now()).isNegative != _ended) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  String _left(Duration d) {
    String two(int v) => v.toString().padLeft(2, '0');
    final days = d.inDays, h = d.inHours % 24, m = d.inMinutes % 60, sec = d.inSeconds % 60;
    return days > 0 ? '${days}D ${two(h)}:${two(m)}:${two(sec)}' : '${two(h)}:${two(m)}:${two(sec)}';
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final night = widget.offers;
    final sp = StorePrefs.instance;
    final left = widget.endsAt?.difference(DateTime.now());
    final ended = left != null && left.isNegative;
    _ended = ended;
    final tap = sp.revealFor('night') && !ended;
    final keys = [for (var i = 0; i < night.length; i++) '$i'];
    final revealed = keys.where((k) => sp.isRevealed(scope, k)).length;
    final hidden = tap && revealed < keys.length;
    num full = 0, pay = 0;
    for (final o in night) {
      full += o.cost;
      pay += o.discountedCost ?? o.cost;
    }
    final w = MediaQuery.sizeOf(context).width;
    if (night.isEmpty) {
      return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: const [
        _NightBanner(title: 'NIGHT MARKET', sub: 'Waiting for the next Night Market', ended: true),
        SizedBox(height: 16),
        Muted('VALOWISH shows your Night Market here as soon as Riot opens it for your account.'),
      ]);
    }
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
      _NightBanner(
        title: 'NIGHT MARKET',
        sub: ended ? 'ENDED · Waiting for the next Night Market' : (left == null ? 'Your six discounted offers' : 'Ends in ${_left(left)}'),
        live: ended || widget.endsAt == null ? null : () => 'Ends in ${_left(widget.endsAt!.difference(DateTime.now()))}',
        ended: ended,
        stats: [
          ('YOU PAY', '${fmt(pay)} VP'),
          ('YOU SAVE', '${fmt(full - pay)} VP'),
          if (!ended && sp.revealFor('night')) ('REVEALED', '$revealed / ${keys.length}'),
        ],
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          const StoreDisplayMenu(scope: 'night', color: VColors.white),
          IconButton(
            tooltip: 'Night Market picture',
            icon: const Icon(Icons.add_photo_alternate_outlined, color: VColors.white),
            onPressed: () => chooseStoreImage(context, current: 'night'),
          ),
        ]),
      ),
      const SizedBox(height: 10),
      _ViewSwitch(prefKey: 'valowish_nightmarket_compact', builder: (context, compact, toggle) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          if (!ended && sp.revealFor('night'))
            const Spacer()
          else
            Expanded(child: Muted(ended ? 'These were your offers. A new Night Market brings six new ones.' : 'Click to reveal is off (Store Experience).', size: 11)),
          if (hidden)
            _RevealAllButton(onPressed: () => revealAll(scope, keys), night: true)
          else if (tap)
            IconButton(tooltip: 'Hide the cards again', icon: const Icon(Icons.replay, size: 18), onPressed: () => sp.hideAgain(scope)),
          toggle,
        ]),
        if (!ended && sp.revealFor('night')) ...[
          const SizedBox(height: 8),
          RevealProgress(scope: scope, keys: keys, color: VColors.violet),
        ],
        const SizedBox(height: 10),
        GridView.count(
          // Compact: all six offers on one phone screen (3 × 2).
          crossAxisCount: compact ? (w >= 700 ? 6 : 3) : (w >= 700 ? 3 : 2),
          shrinkWrap: true,
          clipBehavior: Clip.none,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          childAspectRatio: compact ? 0.52 : 0.66,
          children: [
            for (var i = 0; i < night.length; i++)
              Builder(builder: (context) {
                final o = night[i];
                final id = s.catalog.skinForLevel(o.itemId);
                final it = s.catalog.item(id ?? o.itemId);
                final face = Column(key: ValueKey('o$i'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(child: CosmeticCard(item: it, compact: compact, priceOverride: '${fmt(o.discountedCost ?? o.cost)} VP', onTap: id == null ? null : () => openSkin(context, id),
                      badges: [TagChip('−${o.discountPercent ?? 0}%', color: VColors.violet, filled: true)])),
                  // Wished and rating marks under the card, so they show in every view and size.
                  if (id != null) _OfferMarks(id: id, scope: 'night'),
                  const SizedBox(height: 4),
                  Text('was ${fmt(o.cost)} VP', textAlign: TextAlign.center, style: VText.b(11, color: VColors.muted).copyWith(decoration: TextDecoration.lineThrough)),
                  if (!compact && !ended) BalanceAfter(price: o.discountedCost ?? o.cost, owned: id != null && s.data.owns(id)),
                ]);
                if (ended) return Opacity(opacity: 0.6, child: face);
                if (!tap) return face;
                return RevealCard(scope: scope, cardKey: '$i', item: it, night: true, minHeight: 0, queue: keys, child: face);
              }),
          ],
        ),
      ])),
    ]);
  }
}

/// The Night Market's header: a violet night sky with a moon, the title, time
/// left (or ENDED) and the totals.
class _NightBanner extends StatelessWidget {
  const _NightBanner({required this.title, required this.sub, this.ended = false, this.stats = const [], this.trailing, this.live});
  final String title, sub;
  /// A text that refreshes every second on its own (the countdown).
  final String Function()? live;
  final bool ended;
  final List<(String, String)> stats;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: ShapeDecoration(
        shape: cutShape(cut: 14, side: BorderSide(color: VColors.violet.withValues(alpha: 0.7))),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: ended
            ? const [VColor(0xFF2A2238), VColor(0xFF14111C)]
            : const [VColor(0xFF4B2475), VColor(0xFF1C0F35), VColor(0xFF0D0819)]),
        shadows: ended ? const [] : [BoxShadow(color: VColors.violet.withValues(alpha: 0.3), blurRadius: 24)],
      ),
      child: Stack(children: [
        Positioned(right: 22, top: 14, child: Container(
          width: 34, height: 34,
          decoration: BoxDecoration(shape: BoxShape.circle, color: const VColor(0xFFFFE6B0).withValues(alpha: ended ? 0.25 : 0.9),
              boxShadow: [BoxShadow(color: const VColor(0xFFFFE6B0).withValues(alpha: ended ? 0.1 : 0.45), blurRadius: 26, spreadRadius: 4)]),
        )),
        for (final (x, y, r) in const [(0.08, 0.2, 1.6), (0.3, 0.12, 1.2), (0.55, 0.28, 1.8), (0.7, 0.1, 1.1), (0.45, 0.7, 1.0), (0.9, 0.75, 1.4)])
          Positioned.fill(child: Align(alignment: Alignment(x * 2 - 1, y * 2 - 1), child: Container(width: r * 2, height: r * 2, decoration: const BoxDecoration(shape: BoxShape.circle, color: VColors.white70)))),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.nightlight_round, color: VColor(0xFFFFE6B0), size: 18),
              const SizedBox(width: 8),
              Text(title, style: VText.d(26, color: VColors.white, weight: FontWeight.w900)),
              const Spacer(),
              if (trailing != null) trailing!,
              const SizedBox(width: 40),
            ]),
            live == null
                ? Text(sub, style: VText.m(11, color: ended ? VColors.amber : const VColor(0xFFE5D5FF)))
                : TickText(live!, style: VText.m(11, color: const VColor(0xFFE5D5FF))),
            if (stats.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(spacing: 18, runSpacing: 6, children: [
                for (final st in stats)
                  Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(st.$1, style: VText.m(8, color: const VColor(0xFFB9A6E0))),
                    Text(st.$2, style: VText.d(18, color: VColors.white, weight: FontWeight.w800)),
                  ]),
              ]),
            ],
          ]),
        ),
      ]),
    );
  }
}

/// "Reveal all": a glowing pill that turns every card over, one after another.
class _RevealAllButton extends StatelessWidget {
  const _RevealAllButton({required this.onPressed, this.night = false});
  final VoidCallback onPressed;
  final bool night;
  @override
  Widget build(BuildContext context) {
    final c = night ? VColors.violet : VColors.red;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: DecoratedBox(
        decoration: BoxDecoration(boxShadow: [BoxShadow(color: c.withValues(alpha: 0.45), blurRadius: 14)]),
        child: FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: c, foregroundColor: Colors.white, visualDensity: VisualDensity.compact),
          onPressed: onPressed,
          icon: const Icon(Icons.auto_awesome, size: 16),
          label: const Text('REVEAL ALL'),
        ),
      ),
    );
  }
}

/// The Daily Store's reveal all button, with the same look.
Widget revealAllButton(VoidCallback onPressed) => _RevealAllButton(onPressed: onPressed);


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
            style: viewToggleStyle(),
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


/// How many cards are revealed: one segment per card on its own line, with the count.
class RevealProgress extends StatelessWidget {
  const RevealProgress({super.key, required this.scope, required this.keys, required this.color});
  final String scope;
  final List<String> keys;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final sp = StorePrefs.instance;
    final n = keys.where((k) => sp.isRevealed(scope, k)).length;
    return Row(children: [
      Expanded(
        child: Row(children: [
          for (final (i, k) in keys.indexed) ...[
            if (i > 0) const SizedBox(width: 4),
            Expanded(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutCubic,
                height: 6,
                decoration: BoxDecoration(
                  color: sp.isRevealed(scope, k) ? color : VColors.line,
                  boxShadow: sp.isRevealed(scope, k) ? [BoxShadow(color: color.withValues(alpha: 0.55), blurRadius: 6)] : const [],
                ),
              ),
            ),
          ],
        ]),
      ),
      const SizedBox(width: 10),
      Text('$n / ${keys.length} REVEALED', style: VText.m(10, color: n == keys.length ? color : VColors.muted)),
    ]);
  }
}


/// The Grid / Detailed switch look: clear on the dark background.
ButtonStyle viewToggleStyle() => ButtonStyle(
      visualDensity: VisualDensity.compact,
      side: WidgetStateProperty.resolveWith((st) => BorderSide(color: st.contains(WidgetState.selected) ? VColors.red : VColors.lineHi, width: st.contains(WidgetState.selected) ? 1.5 : 1)),
      foregroundColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.selected) ? VColors.white : VColors.muted),
      iconColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.selected) ? VColors.white : VColors.muted),
      backgroundColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.selected) ? VColors.red : VColors.bg),
      overlayColor: WidgetStatePropertyAll(VColors.red.withValues(alpha: 0.15)),
    );

/// 14.0: the Night Market banner for other screens (Store draws).
Widget nightBanner({required String title, required String sub, List<(String, String)> stats = const [], Widget? trailing}) =>
    _NightBanner(title: title, sub: sub, stats: stats, trailing: trailing);
