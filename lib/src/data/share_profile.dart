// Public profile link (6.0). Nothing is copied for it: the link reads your one
// synced VALOWISH row live, and the database leaves out every part you switched
// off before anything is sent (supabase/shared_profile_v6.sql).
//
// root['share'] = {on, id, sections: {key: bool}, accounts: {puuid: bool}}
// root['riotLive'][puuid] = today's stores, wallet, passes, missions, calendar
//   and stats — small, overwritten in place, only while the link is on.
import 'dart:math' as math;

import '../riot/riot_profile.dart';
import '../ui/widgets.dart' show AppScope;
import '../ui/profile_tools.dart' show myMatches, rankName;
import 'app_data.dart';
import 'json_util.dart';
import 'match_stats.dart' show MyMatch;

/// Every part of your profile link, by group; each can be shown or hidden.
const kShareGroups = [
  ('PROFILE', [
    ('riotId', 'Riot ID & server', 'Your name, tag and server'),
    ('level', 'Account level & card', 'Level, player card and title'),
    ('rank', 'Rank & peak', 'Current rank, RR and peak rank, with icons'),
    ('ranked', 'Ranked acts', 'Rank in every act with wins and games'),
    ('combat', 'Combat stats & agents', 'Win rate, K/D, KDA, HS%, ACS, ADR, agents and maps'),
    ('premier', 'Premier team', 'Team, division and record'),
    ('matches', 'Recent matches', 'Map, agent, K/D/A, ACS and RR change of your last games'),
  ]),
  ('STORE', [
    ('daily', 'Daily Store', "Today's four skins and their prices"),
    ('night', 'Night Market', 'Your offers and discounts'),
    ('accessories', 'Accessories store', 'This week\'s accessories in Kingdom Credits'),
    ('storeBundles', 'Featured bundles', 'Bundles in your store now'),
    ('calendar', 'Store calendar', 'Your stores of the last weeks, day by day'),
    ('wallet', 'Wallet', 'VALORANT Points, Kingdom Credits and Radianite'),
  ]),
  ('PROGRESS', [
    ('pass', 'Battle pass', 'Level of your battle and event passes'),
    ('missions', 'Missions', 'Daily and weekly missions progress'),
  ]),
  ('COLLECTION', [
    ('skins', 'Skins', 'Every weapon skin you own'),
    ('value', 'Collection value', 'What your skins are worth in VP'),
    ('sprays', 'Sprays', ''),
    ('cards', 'Player cards', ''),
    ('buddies', 'Gun buddies', ''),
    ('flex', 'Flex', ''),
    ('titles', 'Titles', ''),
    ('bundles', 'Bundles owned', ''),
    ('agents', 'Agents', ''),
  ]),
  ('VALOWISH', [
    ('wishlist', 'Wishlist', ''),
    ('priority', 'Priority list', ''),
    ('plan', 'Buying plans', 'Your priority plan and what you are saving for'),
    ('favorites', 'Favorites', ''),
    ('gear', 'Current loadout', 'What you have equipped right now'),
    ('loadouts', 'Saved loadouts & presets', 'Your My Gear presets and saved loadouts'),
    ('tierlists', 'Tier lists', ''),
    ('ratings', 'Ratings', 'Your star ratings'),
    ('lists', 'My lists', ''),
    ('purchases', 'Purchases', 'What you bought, where and for how much'),
  ]),
];

final kShareSections = [for (final g in kShareGroups) ...g.$2];

/// Everything starts shown except your wallet and purchases.
final kShareDefaults = {for (final x in kShareSections) x.$1: x.$1 != 'wallet' && x.$1 != 'purchases'};

/// Old links showed loadouts as one switch: current loadout follows it.
bool shareSection(Map sec, String k) => sec[k] ?? (k == 'gear' ? sec['loadouts'] ?? true : kShareDefaults[k] ?? false) == true;

String shareUrl(String id) => 'https://alexgodly.github.io/VALOWISH/gamer/$id';

/// 12.1: a Riot account's own page, with its own random link.
String riotPageUrl(String id) => 'https://alexgodly.github.io/VALOWISH/riot/$id';

/// What each Riot account shares on its own (root['share']['perRiot'][puuid]):
/// {on: its own link is on, id: random code, show: what a player profile of this
/// account shows — 'profile' (your VALOWISH profile), 'own' (this account only) or 'none'}.
Map<String, dynamic> riotShareOf(AppData d, String puuid) => asMap(asMap(shareOf(d)['perRiot'])[puuid]);

String riotShowOf(AppData d, String puuid) => '${riotShareOf(d, puuid)['show'] ?? 'profile'}';

void setRiotShare(AppScope s, String puuid, {bool? on, String? show, bool newLink = false}) {
  final d = s.data;
  final sh = Map<String, dynamic>.from(shareOf(d));
  final all = Map<String, dynamic>.from(asMap(sh['perRiot']));
  final x = Map<String, dynamic>.from(asMap(all[puuid]));
  if (on != null) x['on'] = on;
  if (show != null) x['show'] = show;
  if ('${x['id'] ?? ''}'.isEmpty || newLink) x['id'] = _newId();
  all[puuid] = x;
  sh['perRiot'] = all;
  // The page uses the same "What to show" switches as your profile link.
  sh['sections'] = {...kShareDefaults, ...asMap(sh['sections'])};
  d.root['share'] = sh;
  d.save();
}

/// Whether anything public reads this Riot account's live part (stores, rank…).
bool shareLiveFor(AppData d, String puuid) {
  final sh = shareOf(d);
  final r = riotShareOf(d, puuid);
  return sh['on'] == true || r['on'] == true || r['show'] == 'own';
}

/// The link you hand out: your username if you chose it, else the random code.
String shareLink(AppScope s) {
  final sh = shareOf(s.data);
  final name = s.cloud.username;
  return shareUrl(sh['byName'] == true && name.isNotEmpty ? name : '${sh['id'] ?? ''}');
}

Map<String, dynamic> shareOf(AppData d) => asMap(d.root['share']);

String _newId() {
  const chars = 'abcdefghijkmnpqrstuvwxyz23456789';
  final r = math.Random.secure();
  return List.generate(12, (_) => chars[r.nextInt(chars.length)]).join();
}

/// Turn sharing on/off and pick sections; rebuilds what the link shows.
void setShare(AppScope s, {bool? on, String? section, bool? sectionOn, bool newLink = false, String? account, bool? accountOn, bool? byName, List<String>? order, bool? findable}) {
  final d = s.data;
  final sh = Map<String, dynamic>.from(shareOf(d));
  if (on != null) sh['on'] = on;
  if ((sh['id'] ?? '').toString().isEmpty || newLink) sh['id'] = _newId();
  final sec = {...kShareDefaults, ...asMap(sh['sections'])};
  if (section != null && sectionOn != null) sec[section] = sectionOn;
  sh['sections'] = sec;
  if (account != null && accountOn != null) sh['accounts'] = {...asMap(sh['accounts']), account: accountOn};
  if (byName != null) sh['byName'] = byName;
  if (order != null) sh['order'] = order;
  if (findable != null) sh['findable'] = findable;
  // 6.0: no copy of your data for the link; the old one is removed.
  sh.remove('public');
  sh.remove('riot');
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
  // Recent matches and RR changes (like the game's career page).
  try {
    final hist = await api.rankedHistory(a, count: 10);
    final rr = {for (final h in hist) h.matchId: h};
    riot['rrHistory'] = [
      for (final h in hist.take(10))
        {'tier': h.tierAfter, 'icon': s.content.rank(h.tierAfter)?.icon ?? '', 'rr': h.rrAfter, 'earned': h.earned, 'map': s.content.named('maps', h.mapId)?.name ?? ''},
    ];
    riot['matches'] = [
      for (final m in l.take(10))
        {
          'map': s.content.named('maps', m.match.map)?.name ?? 'Map',
          'mapArt': s.content.named('maps', m.match.map)?.icon ?? '',
          'agent': s.content.named('agents', m.agent)?.name ?? '',
          'agentIcon': s.content.named('agents', m.agent)?.icon ?? '',
          'queue': m.match.queue,
          'date': m.match.start.toUtc().toIso8601String(),
          'k': m.kills, 'd': m.deaths, 'a': m.assists,
          'acs': m.rounds == 0 ? 0 : (m.score / m.rounds).round(),
          'score': '${m.my}–${m.other}',
          'won': m.won,
          if (rr[m.match.id] != null) 'rr': rr[m.match.id]!.earned,
          if (rr[m.match.id] != null) 'tierIcon': s.content.rank(rr[m.match.id]!.tierAfter)?.icon ?? '',
        },
    ];
  } catch (_) {}
  // Saved with your Riot account's live part (overwritten in place).
  final all = Map<String, dynamic>.from(asMap(d.root['riotLive']));
  final mine = Map<String, dynamic>.from(asMap(all[a.puuid]));
  mine['stats'] = riot;
  mine['riotId'] = a.riotId;
  mine['region'] = a.region;
  all[a.puuid] = mine;
  d.root['riotLive'] = all;
  d.save();
}
