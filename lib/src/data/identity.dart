// Each Riot account's player card, title and level (7.0), read straight from
// Riot for every signed-in account and kept with that Riot profile, so the
// account switcher, My Info and profiles always show the right card and banner.
import '../riot/riot_client.dart';
import '../ui/widgets.dart' show AppScope;
import 'json_util.dart';

class Identity {
  const Identity(this.card, this.title, this.level);
  final String card, title;
  final int level;
}

class Identities {
  static final Set<String> _asked = {};

  /// What we know for [puuid]: Riot's identity, then the My Gear snapshot.
  static Identity of(AppScope s, String puuid) {
    final p = asMap(s.data.riotProfiles[puuid]);
    final id = asMap(p['identity']);
    final gear = asMap(asMap(p['data'])['gearSnapshot']);
    String pick(String a, String b) => '${id[a] ?? ''}'.isNotEmpty ? '${id[a]}' : '${gear[b] ?? ''}';
    return Identity(pick('card', 'card').toLowerCase(), pick('title', 'title').toLowerCase(), (id['level'] as num?)?.toInt() ?? (gear['level'] as num?)?.toInt() ?? 0);
  }

  /// Reads every signed-in account's card, title and level from Riot (once per launch each).
  static Future<void> refresh(AppScope s) async {
    for (final a in [...s.riot.accounts]) {
      if (a.needsSignIn || !_asked.add(a.puuid)) continue;
      try {
        final lo = await s.riot.client.loadout(await s.riot.client.fresh(a));
        final i = (lo['Identity'] as Map?) ?? const {};
        final next = {
          'card': '${i['PlayerCardID'] ?? ''}'.toLowerCase(),
          'title': '${i['PlayerTitleID'] ?? ''}'.toLowerCase(),
          'level': (i['AccountLevel'] as num?)?.toInt() ?? 0,
        };
        final rp = s.data.root['riotProfiles'];
        if (rp is Map && rp[a.puuid] is Map) {
          final prof = rp[a.puuid] as Map;
          final old = asMap(prof['identity']);
          if (old['card'] != next['card'] || old['level'] != next['level'] || old['title'] != next['title']) {
            prof['identity'] = next;
            s.data.save();
          }
        }
      } catch (_) {
        _asked.remove(a.puuid);
      }
    }
  }
}
