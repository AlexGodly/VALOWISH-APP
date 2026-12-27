import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/app_data.dart';
import '../data/bridge.dart';
import '../data/json_util.dart';
import '../data/shop_history.dart';
import '../data/store_prefs.dart';
import '../engine/engine.dart';
import 'cosmetics.dart';
import 'history_screen.dart';
import 'riot_screens.dart';
import 'shop_history_screen.dart';
import 'skin_sheets.dart';
import 'store_experience.dart';
import 'store_image.dart';
import 'strategy_screen.dart';
import 'ratings_view.dart';
import 'reveal_card.dart';
import 'store_tabs.dart' show RevealProgress, revealAllButton, viewToggleStyle;
import 'theme.dart';
import 'widgets.dart';
import 'net_image.dart';

String resetCountdown() {
  final now = DateTime.now().toUtc();
  final next = DateTime.utc(now.year, now.month, now.day + 1);
  final m = next.difference(now).inMinutes;
  return '${m ~/ 60}h ${m % 60}m';
}

/// Daily Store: your offers, a recommendation for each, simulation and purchases.
class StoreScreen extends StatefulWidget {
  const StoreScreen({super.key});
  @override
  State<StoreScreen> createState() => _StoreScreenState();
}

class _StoreScreenState extends State<StoreScreen> {
  /// Compact: all 4 offers on one phone screen (2 × 2). Default on phones.
  bool? compact;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      final v = p.getBool('valowish_store_compact');
      if (mounted && v != null) setState(() => compact = v);
    });
  }

  void _setCompact(bool v) {
    setState(() => compact = v);
    SharedPreferences.getInstance().then((p) => p.setBool('valowish_store_compact', v));
  }

  @override
  Widget build(BuildContext context) {
    final phone = MediaQuery.sizeOf(context).width < 700;
    final small = compact ?? phone;
    return ListenableBuilder(listenable: StorePrefs.instance, builder: (context, _) => Live(builder: (context, s) {
      final d = s.data;
      final slots = d.storeSlots;
      final filled = slots.where((x) => x.isNotEmpty).toList();
      final ev = runEngine(d, s.catalog, slots);
      final byId = {for (final r in ev.results) r.id: r};
      final sp = StorePrefs.instance;
      final today = d.todayCheck;
      final reviewed = today?['reviewed'] != null;
      // No spoilers: while any offer is face down, no badges or recommendations.
      final hideRecs = _revealScope(s) != null && filled.any((id) => !sp.isRevealed(_revealScope(s)!, id));
      return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
        // Slim header: the offers come first.
        Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('TODAY · ${todayUtc()}${reviewed ? ' · REVIEWED' : ''}', style: VText.m(10)),
            Text('DAILY STORE', style: VText.d(small ? 24 : 32, weight: FontWeight.w900)),
          ])),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('RESETS IN', style: VText.m(9)),
            Text(resetCountdown(), style: VText.d(small ? 18 : 22, color: VColors.red, weight: FontWeight.w800)),
          ]),
          IconButton(
            tooltip: 'Share picture',
            icon: const Icon(Icons.add_photo_alternate_outlined),
            onPressed: () => chooseStoreImage(context),
          ),
          PopupMenuButton<int>(
            tooltip: 'Strategy, badges and history',
            icon: const Icon(Icons.tune),
            onSelected: (v) {
              if (v == 10) {
                sp.set(strategy: !sp.strategy);
              } else if (v == 11) {
                sp.set(badges: !sp.badges);
              } else if (v == 12) {
                StorePrefs.instance.put('rate.daily', !StorePrefs.instance.on('rate.daily'));
              } else if (v == 14) {
                StorePrefs.instance.put('prio.daily', !StorePrefs.instance.on('prio.daily'));
              } else if (v == 13) {
                StorePrefs.instance.put('wish.daily', !StorePrefs.instance.on('wish.daily'));
              } else if (v == 3) {
                openStoreExperience(context);
              } else {
                Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => v == 0 ? const StrategyScreen() : v == 1 ? const StrategyScreen(initialTab: 4) : const StoreHistoryScreen()));
              }
            },
            itemBuilder: (_) => [
              CheckedPopupMenuItem(value: 10, checked: sp.strategy, child: const Text('Strategy')),
              CheckedPopupMenuItem(value: 11, checked: sp.badges, enabled: sp.strategy, child: const Text('Badges on offers')),
              CheckedPopupMenuItem(value: 12, checked: StorePrefs.instance.on('rate.daily'), enabled: StorePrefs.instance.on('rate.show') && StorePrefs.instance.on('rate.cards'), child: const Text('Ratings on offers')),
              CheckedPopupMenuItem(value: 13, checked: StorePrefs.instance.on('wish.daily'), child: const Text('Wished items')),
              CheckedPopupMenuItem(value: 14, checked: StorePrefs.instance.on('prio.daily'), child: const Text('Priority rank on offers')),
              const PopupMenuDivider(),
              if (sp.strategy)
                PopupMenuItem(value: 0, child: ListTile(dense: true, leading: const Icon(Icons.tune), title: const Text('Purchase rules'),
                    subtitle: Text('Active: ${d.activePreset['name']}', style: VText.m(10)))),
              if (sp.strategy) const PopupMenuItem(value: 1, child: ListTile(dense: true, leading: Icon(Icons.flag_outlined), title: Text('Phases'))),
              const PopupMenuItem(value: 2, child: ListTile(dense: true, leading: Icon(Icons.history), title: Text('Store reviews'))),
              const PopupMenuItem(value: 3, child: ListTile(dense: true, leading: Icon(Icons.style_outlined), title: Text('Store Experience'))),
            ],
          ),
        ]),
        const SizedBox(height: 6),
        const RiotStorePanel(),
        if (_revealScope(s) != null && filled.any((id) => !sp.isRevealed(_revealScope(s)!, id))) const RevealTip(),
        // Offers and their total on their own line, so nothing covers them.
        Wrap(spacing: 10, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text('${filled.length} OFFER${filled.length == 1 ? '' : 'S'}', style: VText.m(11, color: VColors.text)),
          if (sp.on('store.total') && filled.isNotEmpty)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Text('TOTAL ', style: VText.m(11)),
              CurrencyAmount(Currency.vp, filled.fold<num>(0, (a, id) => a + (priceOf(d, s.catalog.item(id)) ?? 0)), size: 15, color: VColors.gold),
            ]),
        ]),
        const SizedBox(height: 8),
        // Reveal all on the left, the view switch on the right, both clearly visible.
        Row(children: [
          if (_revealScope(s) != null && filled.any((id) => !sp.isRevealed(_revealScope(s)!, id)))
            revealAllButton(() => revealAll(_revealScope(s)!, filled))
          else if (_revealScope(s) != null && filled.isNotEmpty)
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
              onPressed: () => sp.hideAgain(_revealScope(s)!),
              icon: const Icon(Icons.replay, size: 16),
              label: const Text('HIDE AGAIN'),
            ),
          const Spacer(),
          SegmentedButton<bool>(
            showSelectedIcon: false,
            style: viewToggleStyle(),
            segments: const [
              ButtonSegment(value: true, icon: Icon(Icons.grid_view, size: 18), tooltip: 'Compact: every offer on one screen'),
              ButtonSegment(value: false, icon: Icon(Icons.view_agenda_outlined, size: 18), tooltip: 'Detailed'),
            ],
            selected: {small},
            onSelectionChanged: (v) => _setCompact(v.first),
          ),
        ]),
        if (_revealScope(s) != null && filled.isNotEmpty) ...[
          const SizedBox(height: 8),
          RevealProgress(scope: _revealScope(s)!, keys: filled, color: VColors.red),
        ],
        const SizedBox(height: 8),
        LayoutBuilder(builder: (c, box) {
          // Compact is a 2 × 2 grid everywhere (on desktop too, kept to a
          // comfortable width); detailed puts the offers in one row on wide screens.
          final cols = small ? 2 : (box.maxWidth > 900 ? 4 : box.maxWidth > 560 ? 2 : 1);
          final gap = small ? 8.0 : 10.0;
          final width = small ? math.min(box.maxWidth, 820.0) : box.maxWidth;
          final w = (width - (cols - 1) * gap) / cols;
          return Center(
            child: SizedBox(
              width: width,
              child: Wrap(spacing: gap, runSpacing: gap, children: [
                for (var i = 0; i < slots.length; i++)
                  SizedBox(width: w, child: _revealable(s, i, slots[i], slots, _Slot(index: i, id: slots[i], rec: hideRecs ? null : byId[slots[i]], count: slots.length, compact: small))),
              ]),
            ),
          );
        }),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (slots.length < 8 && _canEditStore(s)) OutlinedButton.icon(onPressed: () => d.setTodayItems([...slots, '']), icon: const Icon(Icons.add, size: 18), label: const Text('OFFER SLOT')),
          if (filled.isNotEmpty)
            _ReviewButton(reviewed: reviewed, onPressed: () {
              d.markReviewed({for (final r in ev.results) r.id: r.verdict}, d.activePreset['name'] as String);
              toast(context, reviewed ? 'Marked as not reviewed' : 'Store reviewed — recommendations saved');
            }),
          if (filled.isNotEmpty && _canEditStore(s))
            OutlinedButton(onPressed: () async {
              if (await confirm(context, title: 'CLEAR TODAY?', message: 'Removes today\'s offers. Purchases you recorded stay.', ok: 'CLEAR')) {
                d.setTodayItems(['', '', '', '']);
              }
            }, child: const Text('CLEAR TODAY')),
        ]),
        if (filled.isNotEmpty) ...[
          const SizedBox(height: 20),
          // 12.0: no spoilers. While any offer is still face down, the
          // recommendations wait until the whole store is shown.
          if (sp.strategy)
            if (hideRecs)
              const _RecsWaiting()
            else
              _Recommendations(ev: ev),
        ],
      ]);
    }));
  }
}

class _ReviewButton extends StatelessWidget {
  const _ReviewButton({required this.reviewed, required this.onPressed});
  final bool reviewed;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => reviewed
      ? OutlinedButton.icon(onPressed: onPressed, icon: const Icon(Icons.task_alt, size: 18), label: const Text('REVIEWED'))
      : FilledButton.icon(onPressed: onPressed, icon: const Icon(Icons.task_alt, size: 18), label: const Text('MARK REVIEWED'));
}

/// Today's offers can be changed by hand on VALOWISH profiles, and on a Riot
/// profile only when "Edit Riot account data" is on (otherwise they're Riot's).
bool _canEditStore(AppScope s) => !s.data.isRiotProfile || s.riot.allowRiotEdits;

/// Click to reveal applies to a Riot profile's real store (on by default).
String? _revealScope(AppScope s) {
  if (!s.data.isRiotProfile || !StorePrefs.instance.revealFor('daily')) return null;
  final a = s.riot.active;
  if (a == null) return null;
  return '${a.puuid}:daily:${todayUtc()}';
}

/// One store offer, face down until tapped when click to reveal is on, with
/// the balance after buying it underneath.
Widget _revealable(AppScope s, int index, String id, List<String> all, Widget card) {
  if (id.isEmpty) return card;
  final scope = _revealScope(s);
  final it = s.catalog.item(id);
  final swatches = it.chromas.where((c) => c.swatch.isNotEmpty).toList();
  final body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
    card,
    // 17.0: the variants row keeps its space even with no variants, so cards
    // side by side stay the same height.
    if (StorePrefs.instance.on('own.chromas'))
      Container(
        height: 24,
        padding: const EdgeInsets.only(top: 4),
        child: swatches.length < 2 ? null : Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (final c in swatches.take(6))
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Tooltip(
                message: c.name,
                child: ClipOval(child: webImage(c.swatch, width: 16, height: 16, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox(width: 16, height: 16))),
              ),
            ),
        ]),
      ),
    BalanceAfter(price: priceOf(s.data, it), owned: s.data.owns(id)),
  ]);
  if (scope == null) return afterglow(it, body);
  return RevealCard(scope: scope, cardKey: id, item: it, queue: all.where((x) => x.isNotEmpty).toList(), child: body);
}

/// "Estimated balance" (you can afford it) or "Amount needed" under an offer.
class BalanceAfter extends StatelessWidget {
  const BalanceAfter({super.key, required this.price, this.owned = false, this.currency = Currency.vp});
  final num? price;
  final bool owned;
  final Currency currency;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (!StorePrefs.instance.on('own.balance') || owned || price == null || price == 0) return const SizedBox.shrink();
    final w = s.data.isRiotProfile ? s.riot.walletFor(s.data.profileId) : null;
    final num have = switch (currency) {
      Currency.vp => w?.vp ?? s.data.vp,
      Currency.kingdom => w?.kingdom ?? 0,
      Currency.radianite => w?.radianite ?? 0,
    };
    if (currency != Currency.vp && w == null) return const SizedBox.shrink();
    final left = have - price!;
    final ok = left >= 0;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: (ok ? VColors.panel2 : VColors.red.withValues(alpha: 0.12)),
          border: Border.all(color: ok ? VColors.line : VColors.red.withValues(alpha: 0.5)),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(children: [
          Icon(Icons.circle, size: 7, color: ok ? VColors.muted : VColors.red),
          const SizedBox(width: 6),
          Expanded(child: Text(ok ? 'BALANCE AFTER' : 'AMOUNT NEEDED', style: VText.m(9))),
          CurrencyAmount(currency, ok ? left : -left, size: 13, color: ok ? VColors.text : VColors.red),
        ]),
      ),
    );
  }
}

class _Slot extends StatelessWidget {
  const _Slot({required this.index, required this.id, required this.rec, required this.count, this.compact = false});
  final int index, count;
  final bool compact;
  final String id;
  final Recommendation? rec;

  Future<void> _pick(BuildContext context) async {
    final s = AppScope.of(context);
    final picked = await pickSkin(context, title: 'OFFER ${index + 1}');
    if (picked == null) return;
    final items = s.data.storeSlots;
    final dup = items.indexOf(picked);
    if (dup >= 0 && dup != index) items[dup] = '';
    items[index] = picked;
    s.data.setTodayItems(items);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.data;
    if (id.isEmpty && s.data.isRiotProfile && !_canEditStore(s)) {
      // A Riot profile fills its own store: while it loads, show a quiet
      // placeholder instead of "ADD OFFER" tiles that flash and vanish.
      return SizedBox(
        height: compact ? 120 : 140,
        child: Panel(child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (s.riot.busy || s.riot.store == null)
            const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
          else
            const Icon(Icons.hourglass_empty, color: VColors.muted, size: 22),
          const SizedBox(height: 6),
          Text(s.riot.busy || s.riot.store == null ? 'LOADING OFFER ${index + 1}' : 'NO OFFER', style: VText.m(10)),
        ]))),
      );
    }
    if (id.isEmpty) {
      return SizedBox(
        height: 120,
        child: Stack(children: [
          Positioned.fill(
            child: InkWell(
              onTap: _canEditStore(s) ? () => _pick(context) : null,
              child: Panel(child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.add, color: VColors.red, size: 28),
                const SizedBox(height: 4),
                Text('ADD OFFER ${index + 1}', style: VText.d(18, weight: FontWeight.w800, spacing: 1.2)),
                Text('PICK IT FROM THE CATALOG', style: VText.m(10)),
              ]))),
            ),
          ),
          if (count > 1)
            Positioned(top: 4, right: 4, child: IconButton(tooltip: 'Remove this slot', icon: const Icon(Icons.close, size: 18), onPressed: () {
              final items = d.storeSlots..removeAt(index);
              d.setTodayItems(items);
            })),
        ]),
      );
    }
    final it = s.catalog.item(id);
    final sp = StorePrefs.instance;
    final owned = d.owns(id);
    final wished = d.wishlist.contains(id);
    final highlight = (wished || d.priority.contains(id)) && sp.on('wish.highlight') && sp.on('wish.daily');
    Widget act(IconData icon, String tip, VoidCallback onTap, {Color? color}) => IconButton(
          tooltip: tip,
          visualDensity: VisualDensity.compact,
          onPressed: onTap,
          icon: Icon(icon, size: 19, color: color ?? VColors.muted),
        );
    if (compact) {
      // 17.0: a bigger picture, with room for the badge above it.
      return SkinCard(
        item: it,
        height: 104,
        price: priceLabel(d, it),
        badge: rec == null || !StorePrefs.instance.showBadges ? null : Badge2(rec!.label, Color(rec!.color), small: true),
        wanted: highlight,
        owned: owned && sp.on('own.marks'),
        onTap: () => showSkin(context, id),
        footer: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
         // The rating on its own line, so it never sits on top of the edition name.
         Align(alignment: Alignment.centerLeft, child: RatingBadge(id, scope: 'daily')),
         if (sp.on('prio.daily') && d.priority.contains(id))
           Text('PRIORITY #${d.priority.indexOf(id) + 1}', style: VText.b(10, weight: FontWeight.w900, color: VColors.gold)),
         Row(children: [
          Expanded(child: EditionChip(it, size: 10)),
          SizedBox(
            width: 30,
            height: 30,
            child: owned && !_canEditStore(s) ? null : PopupMenuButton<String>(
              padding: EdgeInsets.zero,
              tooltip: 'Actions',
              icon: const Icon(Icons.more_horiz, size: 18, color: VColors.muted),
              onSelected: (v) {
                switch (v) {
                  case 'wish':
                    d.toggle('wishlist', id);
                  case 'sim':
                    showSimulation(context, id);
                  case 'buy':
                    buyFromStore(context, id);
                  case 'change':
                    _pick(context);
                  default:
                    final items = d.storeSlots;
                    items[index] = '';
                    d.setTodayItems(items);
                }
              },
              itemBuilder: (_) => [
                if (!owned) PopupMenuItem(value: 'wish', child: Text(wished ? 'Remove from wishlist' : 'Add to wishlist')),
                if (!owned) const PopupMenuItem(value: 'sim', child: Text('Simulate buy vs. skip')),
                if (!owned) const PopupMenuItem(value: 'buy', child: Text('I bought this')),
                if (_canEditStore(s)) const PopupMenuItem(value: 'change', child: Text('Change offer')),
                if (_canEditStore(s)) const PopupMenuItem(value: 'clear', child: Text('Remove offer')),
              ],
            ),
          ),
        ]),
        ]),
      );
    }
    return SkinCard(
      item: it,
      price: priceLabel(d, it),
      badge: rec == null || !StorePrefs.instance.showBadges ? null : Badge2(rec!.label, Color(rec!.color), small: true),
      wanted: highlight,
      owned: owned && sp.on('own.marks'),
      onTap: () => showSkin(context, id),
      footer: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
       if (sp.on('wish.lastSeen')) _SeenLine(id: id),
       // Edition with its icon and full name on its own line, so it never gets cut off.
       Row(children: [
        EditionChip(it, size: 11),
        const SizedBox(width: 8),
        Flexible(child: Text([it.weapon, if (rec?.rank != null) 'RANK #${rec!.rank}', if (sp.on('prio.daily') && d.priority.contains(id)) 'PRIORITY #${d.priority.indexOf(id) + 1}'].join(' · ').toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(10))),
       ]),
       // Fixed height so every card keeps the same size, with or without buttons.
       SizedBox(height: 40, child: Row(children: [
        RatingBadge(id, scope: 'daily'),
        const Spacer(),
        if (!owned) ...[
          act(wished ? Icons.favorite : Icons.favorite_border, wished ? 'Remove from wishlist' : 'Add to wishlist', () => d.toggle('wishlist', id),
              color: wished ? VColors.red : null),
          act(Icons.compare_arrows, 'Simulate buy vs. skip', () => showSimulation(context, id)),
          act(Icons.shopping_bag_outlined, 'I bought this', () => buyFromStore(context, id)),
        ],
        if (_canEditStore(s)) PopupMenuButton<String>(
          tooltip: 'More',
          icon: const Icon(Icons.more_vert, size: 19, color: VColors.muted),
          onSelected: (v) {
            if (v == 'change') {
              _pick(context);
            } else {
              final items = d.storeSlots;
              items[index] = '';
              d.setTodayItems(items);
            }
          },
          itemBuilder: (_) => const [PopupMenuItem(value: 'change', child: Text('Change offer')), PopupMenuItem(value: 'clear', child: Text('Remove offer'))],
        ),
       ])),
      ]),
    );
  }
}

/// "Seen 4 times · last Nov 28" from the Shop History of the Riot account.
class _SeenLine extends StatelessWidget {
  const _SeenLine({required this.id});
  final String id;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final a = s.data.isRiotProfile ? s.riot.active : null;
    if (a == null) return const SizedBox.shrink();
    ShopHistory.instance.load(a.puuid);
    final seen = ShopHistory.instance.seen(a.puuid, id, before: todayUtc());
    final waited = StorePrefs.instance.on('wish.daysWaited') && s.data.wishlist.contains(id) ? wishedDays(s.data, id) : null;
    final wait = waited == null ? '' : ' · WISHED ${waited == 0 ? 'TODAY' : '$waited DAY${waited == 1 ? '' : 'S'} AGO'}';
    if (seen.count == 0) return Text('FIRST TIME IN YOUR STORE$wait', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(9, color: VColors.green));
    return Text('SEEN ${seen.count}× BEFORE · LAST ${niceDay(seen.last!).toUpperCase()}$wait', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(9));
  }
}

/// Days since a skin was last added to the wishlist (from your history), or null.
int? wishedDays(AppData d, String id) {
  for (final h in asList(d.db['history'])) {
    if (h is Map && h['type'] == 'wishlist' && h['skinId'] == id && '${h['label']}'.startsWith('Added')) {
      final t = DateTime.tryParse('${h['time']}');
      return t == null ? null : DateTime.now().difference(t).inDays;
    }
  }
  return null;
}

/// First time the store opens face down: where to change it.
class RevealTip extends StatelessWidget {
  const RevealTip({super.key});
  @override
  Widget build(BuildContext context) {
    final sp = StorePrefs.instance;
    if (!sp.on('tip.reveal')) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Panel(
        accent: VColors.gold,
        child: Row(children: [
          const Icon(Icons.lightbulb_outline, color: VColors.gold),
          const SizedBox(width: 10),
          const Expanded(child: Text('Your cards start face down: tap one to reveal it. You can change this, scratch them instead, or open them one by one in Store Experience.')),
          TextButton(onPressed: () {
            sp.put('tip.reveal', false);
            openStoreExperience(context);
          }, child: const Text('SETTINGS')),
          TextButton(onPressed: () => sp.put('tip.reveal', false), child: const Text('GOT IT')),
        ]),
      ),
    );
  }
}

/// Records a purchase from today's store (with the recommendations at that moment).
Future<void> buyFromStore(BuildContext context, String id) async {
  final s = AppScope.of(context);
  final d = s.data;
  final it = s.catalog.item(id);
  final price = priceOf(d, it) ?? 0;
  if (d.vp < price &&
      !await confirm(context, title: 'VP BALANCE LOW', message: '${it.name} costs ${vpText(price)} and your tracked balance is ${vpText(d.vp)}. Record the purchase anyway?', ok: 'BUY ANYWAY')) {
    return;
  }
  final ev = runEngine(d, s.catalog, d.storeSlots);
  d.confirmPurchase(id, it.name, price, storeDate: todayUtc(), recsBefore: {for (final r in ev.results) r.id: r.verdict});
  if (context.mounted) toast(context, 'Purchased ${it.name}');
}

class _RecsWaiting extends StatelessWidget {
  const _RecsWaiting();
  @override
  Widget build(BuildContext context) => Panel(
        child: Row(children: [
          const Icon(Icons.visibility_off_outlined, color: VColors.muted),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Recommendations are waiting', style: VText.b(15, weight: FontWeight.w800)),
              const SizedBox(height: 2),
              const Muted('They show up once every offer is revealed, so nothing gets spoiled.'),
            ]),
          ),
        ]),
      );
}

class _Recommendations extends StatelessWidget {
  const _Recommendations({required this.ev});
  final Evaluation ev;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final act = ev.phase.active;
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Eyebrow('recommendations · ${ev.preset['name']}')),
          TextButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const StrategyScreen())), child: const Text('TUNE RULES')),
        ]),
        const SizedBox(height: 4),
        Heading(ev.day.label, size: 34, color: Color(ev.day.color)),
        const SizedBox(height: 4),
        Muted([
          ev.buys.isNotEmpty ? '${ev.buys.length} offer${ev.buys.length == 1 ? '' : 's'} worth buying · ${vpText(ev.total)}' : 'Nothing here is a clear buy under your rules.',
          s.data.vp > 0 ? '${vpText(s.data.vp)} tracked' : 'VP balance not set',
          if (act != null) 'Phase: ${act.name}',
        ].join(' · ')),
        if (ev.warnings.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: const VColor(0x14E6A817), border: Border.all(color: const VColor(0x66E6A817))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final w in ev.warnings) Text('⚠ $w', style: const TextStyle(color: VColor(0xFFF2D79C), fontSize: 12)),
            ]),
          ),
        ],
        const SizedBox(height: 12),
        for (final r in ev.results) ...[
          _RecRow(r: r),
          const SizedBox(height: 8),
        ],
      ]),
    );
  }
}

class _RecRow extends StatelessWidget {
  const _RecRow({required this.r});
  final Recommendation r;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final it = s.catalog.item(r.id);
    final dim = r.verdict == 'owned' || r.verdict == 'notwish';
    return Opacity(
      opacity: dim ? 0.75 : 1,
      child: Container(
        decoration: BoxDecoration(color: VColors.panel2, border: Border(left: BorderSide(color: Color(r.color), width: 3))),
        padding: const EdgeInsets.all(10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            SizedBox(width: 72, child: Art(it, height: 36)),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(it.name, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
              Muted([it.weapon, if (r.price != null) vpText(r.price), if (r.rank != null) 'rank #${r.rank}'].join(' · '), size: 11),
            ])),
            Badge2(r.label, Color(r.color)),
          ]),
          const SizedBox(height: 6),
          for (final reason in r.reasons)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('•  ', style: TextStyle(color: VColors.red)),
                Expanded(child: Text(reason, style: const TextStyle(fontSize: 12, color: VColor(0xFFC4CCD2), height: 1.4))),
              ]),
            ),
          if (!s.data.owns(r.id))
            Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => showSimulation(context, r.id), child: const Text('SIMULATE'))),
        ]),
      ),
    );
  }
}

/// Buy vs. skip, before anything changes.
Future<void> showSimulation(BuildContext context, String id) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: VColors.bg,
    builder: (c) => FractionallySizedBox(
      heightFactor: 0.9,
      child: Live(builder: (context, s) {
        final d = s.data;
        final sim = simulate(d.activePreset, buildContext(d, s.catalog, d.storeSlots), id);
        final a0 = sim.before.active, a1 = sim.after.active;
        int left(PhaseInfo info, PhaseState? ph) => ph == null ? 0 : (info.list.where((x) => x.id == ph.id).firstOrNone?.remaining.length ?? 0);
        final phaseBuy = a0 == null
            ? 'No active phase'
            : a1?.id != a0.id
                ? '“${a0.name}” completes${a1 != null ? ' → “${a1.name}” starts' : ' — every phase done'}'
                : '“${a0.name}”: ${left(sim.before, a0)} → ${left(sim.after, a0)} left';
        Widget col(String title, List<(String, String)> rows, {Color? accent}) => Expanded(
              child: Panel(accent: accent, padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1)),
                const SizedBox(height: 8),
                for (final r in rows) ...[Muted(r.$1.toUpperCase(), size: 10), Text(r.$2, style: const TextStyle(fontSize: 13)), const SizedBox(height: 6)],
              ])),
            );
        final owned = d.owns(id);
        return ListView(padding: const EdgeInsets.all(16), children: [
          Row(children: [const Expanded(child: Eyebrow('simulation · nothing changes until you confirm')), IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close))]),
          Heading('Buy ${sim.item.name} or skip it?', size: 22),
          Muted('Engine says: ${sim.verdict?.label ?? '—'}'),
          const SizedBox(height: 12),
          IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            col('IF YOU BUY', [('VP', '${fmt(sim.vpBefore)} → ${fmt(sim.vpAfter)}'), ('Skins still wanted', '${sim.wantedLeft0} → ${sim.wantedLeft1}'), ('Phase', phaseBuy)], accent: const VColor(0xFF3FA34D)),
            const SizedBox(width: 10),
            col('IF YOU SKIP', [('VP', '${fmt(sim.vpBefore)} (kept)'), ('Skins still wanted', '${sim.wantedLeft0}'), ('Phase', a0 == null ? 'No active phase' : '“${a0.name}”: ${left(sim.before, a0)} left')]),
          ])),
          if (sim.higherLost.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('⚠ Buying this means you could no longer afford ${sim.higherLost.map((t) => '${t.name} (#${t.rank}, ${vpText(t.price)})').join(', ')} — ranked higher.',
                style: const TextStyle(color: VColor(0xFFF2D79C), fontSize: 12)),
          ],
          if (sim.targets.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Text('YOUR NEXT TARGETS — AFFORDABLE?', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1)),
            const SizedBox(height: 6),
            Table(columnWidths: const {0: FixedColumnWidth(34), 2: FixedColumnWidth(70), 3: FixedColumnWidth(48), 4: FixedColumnWidth(48)}, children: [
              const TableRow(children: [Muted('#', size: 10), Muted('SKIN', size: 10), Muted('VP', size: 10), Muted('NOW', size: 10), Muted('AFTER', size: 10)]),
              for (final t in sim.targets)
                TableRow(children: [
                  Text('${t.rank}'),
                  Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text(t.price == null ? '?' : fmt(t.price!)),
                  _yes(t.now),
                  _yes(t.after),
                ]),
            ]),
          ],
          if (sim.others.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Text('OTHER OFFERS AFTER THIS PURCHASE', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1)),
            for (final o in sim.others) Muted('${o.name}: ${o.before ?? '—'}${o.changed ? ' → ${o.after}' : ' (no change)'}'),
          ],
          const SizedBox(height: 18),
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('SKIP IT'))),
            const SizedBox(width: 10),
            Expanded(child: FilledButton(onPressed: owned ? null : () async {
              await buyFromStore(context, id);
              if (context.mounted) Navigator.pop(context);
            }, child: const Text('CONFIRM PURCHASE'))),
          ]),
        ]);
      }),
    ),
  );
}

Widget _yes(bool? v) => v == null
    ? const Text('?')
    : Text(v ? 'YES' : 'NO', style: TextStyle(fontWeight: FontWeight.w800, color: v ? const VColor(0xFF6FD27C) : const VColor(0xFFFF7B84)));
