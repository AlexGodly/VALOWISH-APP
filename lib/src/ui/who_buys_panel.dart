// VALOWISH 39.0: "Who should buy it" on a skin's page.
import 'package:flutter/material.dart';

import '../data/catalog.dart' show Item;
import '../data/json_util.dart';
import '../data/prices.dart';
import '../data/shop_history.dart';
import '../data/who_buys.dart';
import '../engine/engine.dart' show fmt;
import 'card_deck.dart' show DeckTitle;
import 'net_image.dart';
import 'theme.dart';
import 'widgets.dart';

/// What is known about every account of yours for [it].
List<Buyer> buyersOf(AppScope s, Item it) {
  final d = s.data, live = asMap(d.root['riotLive']), today = utcDay(DateTime.now());
  final bundle = s.catalog.bundleFor(it)?.id ?? '';
  return [
    for (final e in d.riotProfiles.entries)
      () {
        final l = asMap(live[e.key]);
        var (where, price) = offerIn(asMap(l['store']), it.id, bundle: bundle);
        final ends = DateTime.tryParse('${asMap(l['store'])['dailyEnds'] ?? ''}');
        // Also the store this device saw today, for accounts that aren't on your profile.
        final day = ShopHistory.instance.on(e.key, today);
        if (where.isEmpty && day != null) {
          where = day.night.contains(it.id) ? 'night' : day.daily.contains(it.id) ? 'daily' : bundle.isNotEmpty && day.bundles.contains(bundle) ? 'bundle' : '';
          if (where == 'night') price = [for (final o in s.riot.storeFor == e.key ? s.riot.store?.nightMarket ?? const [] : const []) if (s.catalog.skinForLevel(o.itemId) == it.id) o.discountedCost ?? o.cost].firstOrNull;
        }
        return Buyer(
          puuid: e.key,
          name: '${asMap(e.value)['riotId'] ?? 'Riot account'}',
          owns: e.key == d.profileId ? d.owns(it.id) : asIds(d.profileData(e.key)['owned']).contains(it.id),
          where: where,
          price: price,
          vp: s.riot.walletFor(e.key)?.vp ?? (asMap(l['wallet'])['vp'] as num?)?.toInt(),
          known: day != null || ends != null && ends.isAfter(DateTime.now()),
        );
      }(),
  ];
}

class WhoBuysPanel extends StatelessWidget {
  const WhoBuysPanel({super.key, required this.item});
  final Item item;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (item.kind != 'skins' || s.data.riotProfiles.length < 2) return const SizedBox.shrink();
    for (final k in s.data.riotProfiles.keys) {
      ShopHistory.instance.load(k);
    }
    return ListenableBuilder(
      listenable: ShopHistory.instance,
      builder: (context, _) {
        final normal = PriceBook.instance.price(item.id), l = rankBuyers(buyersOf(s, item), normal: normal);
        final free = [for (final b in l) if (!b.owns) b];
        final best = free.isNotEmpty && free.first.offered ? free.first : null;
        String short(Buyer b) => b.name.split('#').first;
        final miss = best?.missing(normal);
        final sub = free.isEmpty
            ? 'Every account of yours has it'
            : best == null
                ? 'Not in any store of yours today'
                : miss == 0
                    ? '${short(best)} can buy it now'
                    : miss == null
                        ? 'In the store of ${short(best)}'
                        : '${short(best)} has it in store, ${fmt(miss)} VP short';
        return Padding(
          padding: const EdgeInsets.only(top: 18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            DeckTitle('WHO SHOULD BUY IT', icon: Icons.groups_outlined, color: VColors.green, sub: sub),
            for (final b in l) Padding(padding: const EdgeInsets.only(bottom: 8), child: _row(b, normal, b == best && miss == 0)),
          ]),
        );
      },
    );
  }

  Widget _row(Buyer b, num? normal, bool pick) {
    final miss = b.missing(normal);
    final c = b.owns ? const VColor(0xFF4FB8E8) : pick ? VColors.green : b.offered ? VColors.amber : VColors.muted;
    final (icon, state) = b.owns
        ? (Icons.check_circle_outline, 'Owns it')
        : switch (b.where) {
            'night' => (Icons.nightlight_round, 'In its Night Market'),
            'daily' => (Icons.storefront_outlined, 'In its store today'),
            'bundle' => (Icons.inventory_2_outlined, 'In the featured bundle'),
            _ => (Icons.schedule, b.known ? 'Not in its store today' : 'Store not read today'),
          };
    return Container(
      padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
      decoration: ShapeDecoration(color: pick ? VColors.green.withValues(alpha: 0.12) : VColors.panel, shape: cutShape(cut: 10, side: BorderSide(color: c.withValues(alpha: pick ? 0.9 : 0.4), width: pick ? 1.6 : 1))),
      child: Row(children: [
        Icon(icon, color: c, size: 24),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(b.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(17, weight: FontWeight.w800)),
            Text(b.offered && b.price != null ? '$state for ${fmt(b.price!.round())} VP' : state, style: VText.b(13, color: c == VColors.muted ? VColors.muted : c, weight: FontWeight.w600)),
          ]),
        ),
        const SizedBox(width: 10),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            if (b.vp != null) ...[webImage(currencyIconUrl(Currency.vp), width: 17, height: 17, errorBuilder: (_, __, ___) => const SizedBox.shrink()), const SizedBox(width: 5)],
            Text(b.vp == null ? 'VP unknown' : fmt(b.vp!), style: VText.d(17, weight: FontWeight.w900, color: b.vp == null ? VColors.muted : VColors.text)),
          ]),
          if (!b.owns && miss != null) Text(miss == 0 ? 'enough' : '${fmt(miss)} short', style: VText.b(12.5, weight: FontWeight.w700, color: miss == 0 ? VColors.green : VColors.amber)),
        ]),
      ]),
    );
  }
}
