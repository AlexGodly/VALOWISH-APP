// What your Riot account looks like right now (6.0), for your public profile
// link: today's stores, wallet, battle pass and missions, store calendar, rank
// and stats. One small entry per Riot account in your synced data
// (root['riotLive'][puuid]), overwritten in place when it changes — never
// copied or stacked up. The link reads it live with everything else.
import 'dart:convert';

import '../riot/riot_accounts.dart';
import '../riot/riot_client.dart' show Storefront;
import 'app_data.dart';
import 'catalog.dart';
import 'game_content.dart';
import 'json_util.dart';
import 'share_profile.dart' show shareLiveFor;
import 'shop_history.dart';

/// A store the way your profile keeps it.
Map<String, dynamic> storeMap(Storefront st, Catalog catalog) {
  String? skin(String level) => catalog.skinForLevel(level);
  return {
        'day': DateTime.now().toUtc().toIso8601String().substring(0, 10),
        'daily': [
          for (final o in st.daily)
            if (skin(o.itemId) != null) {'id': skin(o.itemId), 'price': o.cost},
        ],
        'dailyEnds': DateTime.now().toUtc().add(Duration(seconds: st.left(st.dailySecondsLeft))).toIso8601String(),
        'night': [
          for (final o in st.nightMarket)
            if (skin(o.itemId) != null) {'id': skin(o.itemId), 'price': o.discountedCost ?? o.cost, 'base': o.cost, 'off': o.discountPercent ?? 0},
        ],
        if ((st.nightMarketSecondsLeft ?? 0) > 0) 'nightEnds': st.fetchedAt.toUtc().add(Duration(seconds: st.nightMarketSecondsLeft!)).toIso8601String(),
        'accessories': [
          for (final o in st.accessories)
            if (catalog.idForRiot(o.kind, o.item) != null) {'id': catalog.idForRiot(o.kind, o.item), 'price': o.cost},
        ],
        'bundles': [
          for (final b in st.bundles) {'id': 'bundles:${b.id.toLowerCase()}', 'price': b.price, 'base': b.baseTotal, 'off': b.discount},
        ],
      };
}

class RiotLiveWriter {
  RiotLiveWriter(this.data, this.catalog, this.riot, this.content);
  final AppData data;
  final Catalog catalog;
  final RiotAccounts riot;
  final GameContent content;
  final Map<String, String> _last = {};

  /// Called whenever the Riot side changes; writes only when something did.
  void update() {
    final a = riot.active;
    // Only while something public reads it (your profile link or this account's
    // own page): nothing is written otherwise.
    if (a == null || !shareLiveFor(data, a.puuid)) return;
    final live = Map<String, dynamic>.from(asMap(asMap(data.root['riotLive'])[a.puuid]));
    final next = <String, dynamic>{...live, 'riotId': a.riotId, 'region': a.region};
    final st = riot.storeFor == a.puuid ? riot.store : null;
    if (st != null) next['store'] = storeMap(st, catalog);
    final w = riot.walletFor(a.puuid) ?? riot.wallet;
    if (w != null) next['wallet'] = {'vp': w.vp, 'kc': w.kingdom, 'rad': w.radianite};
    final cs = riot.contractsState;
    if (cs != null) {
      final passes = [
        for (final c in cs.contracts)
          if (content.contract(c.contractId) case final def? when def.relationType == 'Season' || def.relationType == 'Event')
            {'name': def.name, 'level': c.level, 'levels': def.levels.length, 'xp': c.xpTowardNext, 'event': def.relationType == 'Event'},
      ];
      if (passes.isNotEmpty) next['passes'] = passes;
      next['missions'] = [
        for (final m in cs.missions)
          {
            'title': content.missions[m.id.toLowerCase()]?.title ?? 'Mission',
            'type': content.missions[m.id.toLowerCase()]?.type ?? '',
            'progress': m.progress,
            'target': content.missions[m.id.toLowerCase()]?.target ?? 0,
            'xp': content.missions[m.id.toLowerCase()]?.xp ?? 0,
            'done': m.complete,
          },
      ];
    }
    // Store calendar: the last 45 store days this device saw.
    final days = ShopHistory.instance.days(a.puuid).take(45).toList();
    if (days.isNotEmpty) {
      next['calendar'] = [
        for (final d in days) {'day': d.date, 'daily': d.daily, if (d.night.isNotEmpty) 'night': d.night},
      ];
    }
    final gear = asMap(data.profileData(a.puuid)['gearSnapshot']);
    if (gear.isNotEmpty) next['gear'] = {if (gear['level'] is num && (gear['level'] as num) > 0) 'level': gear['level'], 'card': gear['card'], 'title': gear['title']};
    final sig = jsonEncode({...next}..remove('at'));
    if (_last[a.puuid] == sig || jsonEncode({...live}..remove('at')) == sig) {
      _last[a.puuid] = sig;
      return;
    }
    _last[a.puuid] = sig;
    next['at'] = DateTime.now().toUtc().toIso8601String();
    final all = Map<String, dynamic>.from(asMap(data.root['riotLive']));
    all[a.puuid] = next;
    data.root['riotLive'] = all;
    data.save();
  }
}
