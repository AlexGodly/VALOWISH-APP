// Public profile link (4.0). No copy of your data elsewhere: the public page is
// read from your own synced VALOWISH data (root['share']), and only the parts
// you switch on are published, through one read-only database function.
//
// root['share'] = {
//   on: bool, id: 'abc123…', profile: '<riot puuid>',
//   sections: {riotId, level, rank, ranked, combat, premier, value, loadout, more},
//   riot: {…last Riot snapshot, refreshed by the app…},
//   public: {…only the switched-on sections, what the link shows…},
// }
import 'dart:math' as math;

import '../riot/riot_profile.dart';
import '../ui/widgets.dart' show AppScope;
import '../ui/profile_tools.dart' show myMatches, rankName;
import 'app_data.dart';
import 'bridge.dart';
import 'json_util.dart';
import 'match_stats.dart' show MyMatch;

const kShareSections = [
  ('riotId', 'Riot ID', 'Your name and tag'),
  ('level', 'Account Level', 'Level, player card and title'),
  ('rank', 'Rank & Peak', 'Current rank, RR and peak rank'),
  ('ranked', 'Ranked Matches & Acts', 'Rank in every act with wins and games'),
  ('combat', 'Combat Stats & Agents', 'Win rate, K/D, KDA, HS%, ACS, ADR, agents and maps'),
  ('premier', 'Premier Team', 'Team, division and record'),
  ('value', 'Collection Value', 'Skins owned and their value in VP'),
  ('loadout', 'Loadout', 'Your equipped skins and your My Gear presets'),
  ('more', 'Buddies, Sprays, Cards & More', 'Equipped sprays and buddies, and how many of each you own'),
];

String shareUrl(String id) => 'https://alexgodly.github.io/VALOWISH/?u=$id';

Map<String, dynamic> shareOf(AppData d) => asMap(d.root['share']);

String _newId() {
  const chars = 'abcdefghijkmnpqrstuvwxyz23456789';
  final r = math.Random.secure();
  return List.generate(12, (_) => chars[r.nextInt(chars.length)]).join();
}

/// Turn sharing on/off and pick sections; rebuilds what the link shows.
void setShare(AppScope s, {bool? on, String? section, bool? sectionOn, bool newLink = false}) {
  final d = s.data;
  final sh = Map<String, dynamic>.from(shareOf(d));
  if (on != null) sh['on'] = on;
  if ((sh['id'] ?? '').toString().isEmpty || newLink) sh['id'] = _newId();
  final sec = {for (final x in kShareSections) x.$1: true, ...asMap(sh['sections'])};
  if (section != null && sectionOn != null) sec[section] = sectionOn;
  sh['sections'] = sec;
  if ((sh['profile'] ?? '').toString().isEmpty && d.isRiotProfile) sh['profile'] = d.profileId;
  sh['public'] = buildPublic(s, sh);
  d.root['share'] = sh;
  d.save();
}

/// Refreshes the Riot part (rank, acts, stats, Premier) from Riot's servers.
Future<void> refreshShareRiot(AppScope s) async {
  final a = s.riot.active;
  final d = s.data;
  if (a == null || a.needsSignIn) return;
  final api = ProfileApi(s.riot.client);
  final riot = <String, dynamic>{'at': DateTime.now().toUtc().toIso8601String(), 'puuid': a.puuid, 'riotId': a.riotId};
  try {
    final seasons = await api.seasons(a).catchError((_) => <String, SeasonInfo>{});
    final r = await api.rankProfile(a);
    final cur = s.content.rank(r.tier), peak = s.content.rank(r.peakTier);
    riot['rank'] = {
      'tier': r.tier, 'name': rankName(s, r.tier), 'icon': cur?.icon ?? '', 'rr': r.rr,
      'peakTier': r.peakTier, 'peakName': rankName(s, r.peakTier), 'peakIcon': peak?.icon ?? '',
      'peakSeason': seasons[r.peakSeason.toLowerCase()]?.name ?? '',
    };
    final acts = [...r.acts]..sort((x, y) => (seasons[y.seasonId.toLowerCase()]?.start ?? DateTime(2000)).compareTo(seasons[x.seasonId.toLowerCase()]?.start ?? DateTime(2000)));
    riot['acts'] = [
      for (final act in acts.take(12))
        {
          'name': seasons[act.seasonId.toLowerCase()]?.name ?? 'Act',
          'tier': act.tier, 'tierName': rankName(s, act.tier), 'icon': s.content.rank(act.tier)?.icon ?? '',
          'peakName': rankName(s, act.peakTier), 'wins': act.wins, 'games': act.games,
        },
    ];
  } catch (_) {}
  try {
    final p = await api.premier(a);
    final ro = p.roster;
    if (ro != null) {
      final season = asMap(ro['season']);
      riot['premier'] = {
        'name': '${ro['name'] ?? ''}', 'tag': '${ro['tag'] ?? ''}', 'division': '${season['division'] ?? ''}',
        'points': season['points'] ?? 0, 'wins': season['wins'] ?? 0, 'games': season['gamesPlayed'] ?? 0,
        'members': (ro['members'] as List? ?? const []).length,
      };
    }
  } catch (_) {}
  // Combat stats from your recent matches (already loaded in Statistics).
  if (s.riot.matches.isEmpty) await s.riot.loadProfile(s.content).catchError((_) {});
  final l = myMatches(s);
  if (l.isNotEmpty) {
    int sum(int Function(MyMatch) f) => l.fold(0, (x, m) => x + f(m));
    final k = sum((m) => m.kills), dd = sum((m) => m.deaths), as = sum((m) => m.assists), rounds = sum((m) => m.rounds);
    final wins = l.where((m) => m.won == true).length;
    final shots = sum((m) => m.shots), head = sum((m) => m.head);
    final byAgent = <String, List<MyMatch>>{};
    final byMap = <String, List<MyMatch>>{};
    for (final m in l) {
      byAgent.putIfAbsent(m.agent.toLowerCase(), () => []).add(m);
      byMap.putIfAbsent(m.match.map, () => []).add(m);
    }
    Map<String, dynamic> group(List<MyMatch> g) {
      final gk = g.fold<int>(0, (x, m) => x + m.kills), gd = g.fold<int>(0, (x, m) => x + m.deaths);
      return {'games': g.length, 'winrate': (g.where((m) => m.won == true).length * 100 / g.length).round(), 'kd': gd == 0 ? gk.toDouble() : double.parse((gk / gd).toStringAsFixed(2))};
    }

    riot['combat'] = {
      'matches': l.length,
      'winrate': (wins * 100 / l.length).round(),
      'kd': dd == 0 ? k.toDouble() : double.parse((k / dd).toStringAsFixed(2)),
      'kda': dd == 0 ? (k + as).toDouble() : double.parse(((k + as) / dd).toStringAsFixed(2)),
      'hs': shots == 0 ? 0 : (head * 100 / shots).round(),
      'acs': rounds == 0 ? 0 : (sum((m) => m.score) / rounds).round(),
      'adr': rounds == 0 ? 0 : (sum((m) => m.damage) / rounds).round(),
      'agents': [
        for (final e in (byAgent.entries.toList()..sort((x, y) => y.value.length - x.value.length)).take(5))
          {'name': s.content.named('agents', e.key)?.name ?? 'Agent', 'icon': s.content.named('agents', e.key)?.icon ?? '', ...group(e.value)},
      ],
      'maps': [
        for (final e in (byMap.entries.toList()..sort((x, y) => y.value.length - x.value.length)).take(6))
          {'name': s.content.named('maps', e.key)?.name ?? 'Map', ...group(e.value)},
      ],
    };
  }
  final sh = Map<String, dynamic>.from(shareOf(d));
  sh['riot'] = riot;
  sh['profile'] = a.puuid;
  sh['public'] = buildPublic(s, sh);
  d.root['share'] = sh;
  d.save();
}

/// Only the switched-on sections (what anyone with the link can see).
Map<String, dynamic> buildPublic(AppScope s, Map<String, dynamic> sh) {
  final d = s.data;
  final sec = {for (final x in kShareSections) x.$1: true, ...asMap(sh['sections'])};
  bool on(String k) => sec[k] == true;
  final riot = asMap(sh['riot']);
  final pid = '${sh['profile'] ?? ''}';
  final prof = pid.isEmpty ? d.root : asMap(asMap(asMap(d.root['riotProfiles'])[pid])['data']);
  final gear = asMap(prof['gearSnapshot']);
  final owned = asList(prof['owned']).map((e) => '$e').toList();
  final out = <String, dynamic>{'v': 1, 'at': DateTime.now().toUtc().toIso8601String()};
  if (on('riotId')) out['riotId'] = riot['riotId'] ?? asMap(asMap(d.root['riotProfiles'])[pid])['riotId'] ?? '';
  if (on('level')) {
    final card = s.catalog.item('playercards:${'${gear['card'] ?? ''}'.toLowerCase()}');
    final title = s.catalog.item('titles:${'${gear['title'] ?? ''}'.toLowerCase()}');
    out['level'] = {'level': gear['level'] ?? 0, 'card': card.known ? card.hero.isNotEmpty ? card.hero : card.icon : '', 'cardIcon': card.known ? card.icon : '', 'title': title.known ? title.name : ''};
  }
  if (on('rank') && riot['rank'] != null) out['rank'] = riot['rank'];
  if (on('ranked') && riot['acts'] != null) out['acts'] = riot['acts'];
  if (on('combat') && riot['combat'] != null) out['combat'] = riot['combat'];
  if (on('premier') && riot['premier'] != null) out['premier'] = riot['premier'];
  if (on('value')) {
    num vp = 0;
    var skins = 0;
    for (final id in owned) {
      final it = s.catalog.item(id);
      if (!it.known || it.weapon.isEmpty || it.isDefault) continue;
      skins++;
      vp += priceOf(d, it) ?? 0;
    }
    out['value'] = {'skins': skins, 'vp': vp.round(), 'items': owned.length};
  }
  Map gun(Map g, {String weapon = ''}) {
    final it = s.catalog.item('${g['skin'] ?? ''}'.toLowerCase());
    final ch = '${g['chroma'] ?? ''}'.toLowerCase();
    final chroma = it.chromas.where((c) => c.id.toLowerCase() == ch).firstOrNull;
    final b = '${g['buddy'] ?? ''}';
    final buddy = b.isEmpty ? null : s.catalog.item(b.contains(':') ? b : 'buddies:$b');
    return {
      'weapon': weapon.isNotEmpty ? weapon : (g['weapon'] ?? ''),
      'skin': it.known ? it.name : '',
      'icon': chroma != null && chroma.render.isNotEmpty ? chroma.render : (it.known ? it.icon : ''),
      'tier': it.tierName,
      if (buddy != null && buddy.known) 'buddy': buddy.name,
      if (buddy != null && buddy.known) 'buddyIcon': buddy.icon,
    };
  }

  final weaponName = {for (final w in s.catalog.weaponList) w.id.toLowerCase(): w.name};
  if (on('loadout')) {
    out['loadout'] = {
      'guns': [for (final g in asList(gear['guns']).whereType<Map>()) gun(g)],
      'presets': [
        for (final p in asList(prof['gearPresets']).whereType<Map>().take(10))
          {
            'name': '${p['name'] ?? 'Preset'}',
            'guns': [for (final e in asMap(p['guns']).entries) if (e.value is Map) gun(e.value as Map, weapon: weaponName['${e.key}'.toLowerCase()] ?? '')],
          },
      ],
    };
  }
  if (on('more')) {
    int count(String kind) => owned.where((i) => i.startsWith('$kind:')).length;
    out['more'] = {
      'sprays': [
        for (final id in asList(gear['sprays']).map((e) => '$e'))
          if (s.catalog.item(id).known) {'name': s.catalog.item(id).name, 'icon': s.catalog.item(id).icon},
      ],
      'counts': {'buddies': count('buddies'), 'sprays': count('sprays'), 'cards': count('playercards'), 'titles': count('titles'), 'flex': count('flex')},
    };
  }
  return out;
}
