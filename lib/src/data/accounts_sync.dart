// VALOWISH 37.0: keeps every signed-in Riot account on your profile current,
// not only the open one: its store, wallet, card, level, rank and last matches.
// One account at a time, with pauses, and only what is old, so Riot never
// counts it as too many requests.
import 'package:flutter/foundation.dart';

import '../platform/alerts.dart';
import '../riot/riot_client.dart';
import '../riot/riot_profile.dart';
import '../ui/profile_tools.dart' show weaponNameOf;
import '../ui/widgets.dart' show AppScope;
import 'account_progress.dart';
import 'identity.dart';
import 'json_util.dart';
import 'match_stats.dart';
import 'riot_live.dart';
import 'share_profile.dart';

class AccountsSync {
  AccountsSync._();
  static bool _busy = false;

  /// Something is being read right now.
  static final ValueNotifier<bool> reading = ValueNotifier(false);

  /// 38.0: "Refresh all accounts": which one is being read, out of how many.
  static final ValueNotifier<(int, int, String)?> progress = ValueNotifier(null);
  static DateTime? _asked;

  /// How long until all accounts can be read again by hand.
  static Duration get wait => _asked == null ? Duration.zero : const Duration(minutes: 10) - DateTime.now().difference(_asked!);
  static DateTime? _pause;

  /// What is old for an account: its store (every store day) and its stats.
  static ({bool store, bool stats, bool pass, bool extras, bool mastery}) stale(Map live, DateTime now, {bool watching = false}) {
    final st = asMap(live['store']);
    final ends = DateTime.tryParse('${st['dailyEnds'] ?? ''}');
    final at = DateTime.tryParse('${asMap(live['stats'])['at'] ?? ''}');
    final mastery = DateTime.tryParse('${live['masteryAt'] ?? ''}');
    final pass = DateTime.tryParse('${live['progressAt'] ?? ''}'), extras = DateTime.tryParse('${asMap(live['extras'])['at'] ?? ''}');
    // 42.1: while you look at your profile nothing on it gets old.
    bool old(DateTime? t, Duration usual, Duration seen) => t == null || now.difference(t) >= (watching ? seen : usual);
    final read = DateTime.tryParse('${live['storeAt'] ?? ''}');
    return (
      store: ends == null || !ends.isAfter(now) || watching && old(read, Duration.zero, const Duration(minutes: 30)),
      stats: old(at, const Duration(hours: 12), const Duration(minutes: 15)),
      // 42.0: the battle pass and missions twice a day, accessories once a week.
      pass: old(pass, const Duration(hours: 8), const Duration(minutes: 30)),
      extras: old(extras, const Duration(days: 7), const Duration(days: 2)),
      mastery: old(mastery, const Duration(hours: 12), const Duration(hours: 1)),
    );
  }

  /// [all]: everything, also what isn't old yet, because you asked. Answers what
  /// went wrong, or null.
  ///
  /// 42.1: on the website too, through the app on your phone or computer.
  static Future<String?> run(AppScope s, {bool all = false, bool watching = false}) async {
    if (_busy || s.cloud.user == null) return all && _busy ? 'Your accounts are being read right now.' : null;
    if (_pause != null && DateTime.now().isBefore(_pause!)) return 'Riot is busy. Try again in a few minutes.';
    _busy = true;
    reading.value = true;
    if (all) _asked = DateTime.now();
    try {
      await Identities.refresh(s, old: watching ? const Duration(minutes: 10) : null);
      final todo = [for (final a in s.riot.accounts) if (!a.needsSignIn && shareLiveFor(s.data, a.puuid)) a];
      for (final (i, a) in todo.indexed) {
        if (all) progress.value = (i + 1, todo.length, a.riotId);
        final open = s.riot.active?.puuid == a.puuid;
        final old = all ? (store: true, stats: true, pass: true, extras: true, mastery: true) : stale(asMap(asMap(s.data.root['riotLive'])[a.puuid]), DateTime.now(), watching: watching);
        // The open account's store is written as it loads.
        // Open, but its store is from before the reset.
        if (old.store && open && !all) {
          await s.riot.loadStore(s.data, s.catalog);
          _write(s, a, {'storeAt': DateTime.now().toUtc().toIso8601String()});
        }
        if (!(old.store && !open) && !old.stats && !old.pass && !old.extras && !old.mastery) continue;
        final f = open ? a : await s.riot.fresh(a);
        if (old.store && !open) {
          final st = await s.riot.peek(f, s.catalog);
          final w = s.riot.walletFor(a.puuid);
          _write(s, a, {
            'store': storeMap(st, s.catalog),
            'storeAt': DateTime.now().toUtc().toIso8601String(),
            if (w != null) 'wallet': {'vp': w.vp, 'kc': w.kingdom, 'rad': w.radianite},
          });
          // 42.1: and the skins it owns, like the open account's.
          try {
            final levels = await s.riot.client.ownedSkinLevels(f);
            _owned(s, a.puuid, {for (final l in levels) s.catalog.skinForLevel(l)}.whereType<String>().toList());
          } on RiotException {
            rethrow;
          } catch (_) {}
          // 39.0: a wishlist skin on another account is worth a notification.
          await AccountAlerts.instance.tell(s.data, s.catalog, a, st, main: false);
          await _rest(1500);
        }
        if (old.pass) {
          try {
            await s.content.ensureBattlePassData();
            await s.riot.currentActId(f);
            final cs = await s.riot.client.contracts(f);
            await _rest(700);
            final t = await s.riot.client.dailyTicket(f).then<List<int>?>((x) => x).catchError((_) => null);
            if (s.content.contracts.isNotEmpty) _write(s, a, {...progressMap(s.content, cs, t, s.riot.act), 'progressAt': DateTime.now().toUtc().toIso8601String()});
          } on RiotException {
            rethrow;
          } catch (_) {}
          await _rest(1200);
        }
        if (old.extras && s.riot.extrasFor != a.puuid) {
          final x = await s.riot.readExtras(f, s.catalog);
          _write(s, a, {'extras': {...packExtras(x), 'at': DateTime.now().toUtc().toIso8601String().substring(0, 10)}});
          await _rest(1200);
        }
        if (old.mastery) {
          try {
            final l = await ProfileApi(s.riot.client).mastery(f);
            _write(s, a, {'mastery': packMastery(l), 'masteryAt': DateTime.now().toUtc().toIso8601String()});
          } on RiotException {
            rethrow;
          } catch (_) {}
          await _rest(900);
        }
        if (old.stats) await refreshShareRiot(s, account: f, played: open ? null : await _matches(s, f));
        await _rest(4000);
      }
      return null;
    } catch (e) {
      // Riot is busy or offline: leave it alone for a while.
      debugPrint('VALOWISH accounts: $e');
      _pause = DateTime.now().add(kIsWeb ? const Duration(minutes: 2) : const Duration(minutes: 20));
      return 'Riot didn\'t answer. The accounts before it are up to date; try again in a while.';
    } finally {
      progress.value = null;
      _busy = false;
      reading.value = false;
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

  static void _owned(AppScope s, String puuid, List<String> skins) {
    final rp = s.data.root['riotProfiles'], p = rp is Map ? rp[puuid] : null, d = p is Map ? p['data'] : null;
    if (d is! Map || skins.isEmpty || s.riot.allowRiotEdits) return;
    final was = [for (final x in asList(d['owned'])) '$x'], next = <String>{...skins, ...was.where((x) => x.contains(':'))};
    if (next.length == was.toSet().length && next.containsAll(was)) return;
    d['owned'] = next.toList();
    s.data.save();
  }

  static void _write(AppScope s, RiotAccount a, Map<String, dynamic> part) {
    final all = Map<String, dynamic>.from(asMap(s.data.root['riotLive']));
    all[a.puuid] = {...asMap(all[a.puuid]), 'riotId': a.riotId, 'region': a.region, ...part, 'at': DateTime.now().toUtc().toIso8601String()};
    s.data.root['riotLive'] = all;
    s.data.save();
  }
}
