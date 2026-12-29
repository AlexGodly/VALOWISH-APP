// Each Riot account's player card, title and level (7.0), read straight from
// Riot for every signed-in account and kept with that Riot profile, so the
// account switcher, My Info and profiles always show the right card and banner.
import 'dart:convert';

import '../riot/riot_client.dart';
import '../ui/my_gear_screen.dart' show gearSnapshotOf;
import '../ui/widgets.dart' show AppScope;
import 'json_util.dart';

class Identity {
  const Identity(this.card, this.title, this.level);
  final String card, title;
  final int level;
}

class Identities {
  static final Map<String, DateTime> _asked = {};

  /// Riot didn't answer for these: asked again after a while, not on every redraw.
  static final Map<String, DateTime> _failed = {};

  /// What we know for [puuid]: Riot's identity, then the My Gear snapshot.
  static Identity of(AppScope s, String puuid) {
    final p = asMap(s.data.riotProfiles[puuid]);
    final id = asMap(p['identity']);
    final gear = asMap(asMap(p['data'])['gearSnapshot']);
    String pick(String a, String b) => '${id[a] ?? ''}'.isNotEmpty ? '${id[a]}' : '${gear[b] ?? ''}';
    return Identity(pick('card', 'card').toLowerCase(), pick('title', 'title').toLowerCase(), _level(id['level']) ?? _level(gear['level']) ?? _level(asMap(asMap(asMap(s.data.root['riotLive'])[puuid])['gear'])['level']) ?? 0);
  }

  /// Riot answers 0 while a level is hidden in the game: that is no level.
  static int? _level(Object? v) => v is num && v > 0 ? v.toInt() : null;

  /// Reads every signed-in account's card, title and level from Riot (once per launch each).
  /// Once while the app is open, or again after [old] (your profile is open).
  static Future<void> refresh(AppScope s, {Duration? old}) async {
    for (final a in [...s.riot.accounts]) {
      final f0 = _failed[a.puuid];
      if (f0 != null && DateTime.now().difference(f0).inMinutes < 10) continue;
      final last = _asked[a.puuid];
      if (a.needsSignIn || last != null && (old == null || DateTime.now().difference(last) < old)) continue;
      _asked[a.puuid] = DateTime.now();
      try {
        final f = await s.riot.client.fresh(a);
        final lo = await s.riot.client.loadout(f);
        final i = (lo['Identity'] as Map?) ?? const {};
        var level = _level(i['AccountLevel']);
        if (level == null) {
          try {
            level = _level((await s.riot.client.accountXp(f)).level);
          } catch (_) {}
        }
        level ??= _level(asMap(asMap(s.data.riotProfiles[a.puuid])['identity'])['level']);
        final next = {
          'card': '${i['PlayerCardID'] ?? ''}'.toLowerCase(),
          'title': '${i['PlayerTitleID'] ?? ''}'.toLowerCase(),
          'level': level ?? 0,
        };
        final rp = s.data.root['riotProfiles'];
        if (rp is Map && rp[a.puuid] is Map) {
          final prof = rp[a.puuid] as Map;
          final old = asMap(prof['identity']);
          if (old['card'] != next['card'] || old['level'] != next['level'] || old['title'] != next['title']) {
            prof['identity'] = next;
            s.data.save();
          }
          // 42.0: what it has equipped too, so its profile shows it without
          // opening My Gear on that account.
          await s.catalog.ensure('skins');
          if (prof['data'] is Map && s.catalog.weaponList.length > 5) {
            final gear = gearSnapshotOf(s, lo), was = asMap(asMap(prof['data'])['gearSnapshot']);
            if (jsonEncode({...was}..remove('at')) != jsonEncode({...gear}..remove('at'))) {
              (prof['data'] as Map)['gearSnapshot'] = gear;
              s.data.save();
            }
          }
        }
      } catch (_) {
        _failed[a.puuid] = DateTime.now();
        _asked.remove(a.puuid);
      }
    }
  }
}
