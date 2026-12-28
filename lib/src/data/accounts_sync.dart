// VALOWISH 37.0: keeps every signed-in Riot account on your profile current,
// not only the open one: its store, wallet, card, level, rank and last matches.
// One account at a time, with pauses, and only what is old, so Riot never
// counts it as too many requests.
import 'package:flutter/foundation.dart';

import '../riot/riot_client.dart';
import '../riot/riot_profile.dart';
import '../ui/profile_tools.dart' show weaponNameOf;
import '../ui/widgets.dart' show AppScope;
import 'identity.dart';
import 'json_util.dart';
import 'match_stats.dart';
import 'riot_live.dart';
import 'share_profile.dart';

class AccountsSync {
  AccountsSync._();
  static bool _busy = false;
  static DateTime? _pause;

  /// What is old for an account: its store (every store day) and its stats.
  static ({bool store, bool stats}) stale(Map live, DateTime now) {
    final st = asMap(live['store']);
    final ends = DateTime.tryParse('${st['dailyEnds'] ?? ''}');
    final at = DateTime.tryParse('${asMap(live['stats'])['at'] ?? ''}');
    return (store: ends == null || !ends.isAfter(now), stats: at == null || now.difference(at).inHours >= 12);
  }

  static Future<void> run(AppScope s) async {
    if (kIsWeb || _busy || s.cloud.user == null) return;
    if (_pause != null && DateTime.now().isBefore(_pause!)) return;
    _busy = true;
    try {
      await Identities.refresh(s);
      for (final a in [...s.riot.accounts]) {
        if (a.needsSignIn || !shareLiveFor(s.data, a.puuid)) continue;
        final open = s.riot.active?.puuid == a.puuid;
        final old = stale(asMap(asMap(s.data.root['riotLive'])[a.puuid]), DateTime.now());
        // The open account's store is written as it loads.
        if (!(old.store && !open) && !old.stats) continue;
        final f = open ? a : await s.riot.fresh(a);
        if (old.store && !open) {
          final st = await s.riot.peek(f, s.catalog);
          final w = s.riot.walletFor(a.puuid);
          _write(s, a, {
            'store': storeMap(st, s.catalog),
            if (w != null) 'wallet': {'vp': w.vp, 'kc': w.kingdom, 'rad': w.radianite},
          });
          await _rest(1500);
        }
        if (old.stats) await refreshShareRiot(s, account: f, played: open ? null : await _matches(s, f));
        await _rest(4000);
      }
    } catch (e) {
      // Riot is busy or offline: leave it alone for a while.
      debugPrint('VALOWISH accounts: $e');
      _pause = DateTime.now().add(const Duration(minutes: 20));
    } finally {
      _busy = false;
    }
  }

  static Future<void> _rest(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

  static Future<List<MyMatch>> _matches(AppScope s, RiotAccount a) async {
    await s.content.ensureMatchData();
    final out = <MyMatch>[];
    for (final id in await ProfileApi(s.riot.client).matchIds(a, a.puuid, count: 6)) {
      final m = MyMatch.of(MatchDetail.fromJson(await s.riot.client.matchJson(a, id)), a.puuid, weaponName: (x) => weaponNameOf(s, x));
      if (m != null) out.add(m);
      await _rest(900);
    }
    return out;
  }

  static void _write(AppScope s, RiotAccount a, Map<String, dynamic> part) {
    final all = Map<String, dynamic>.from(asMap(s.data.root['riotLive']));
    all[a.puuid] = {...asMap(all[a.puuid]), 'riotId': a.riotId, 'region': a.region, ...part, 'at': DateTime.now().toUtc().toIso8601String()};
    s.data.root['riotLive'] = all;
    s.data.save();
  }
}
