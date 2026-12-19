// Live match: agent select and in-game, read from Riot's game servers with the
// phone's Riot login (no PC app needed).
//
// Your own party is exact (Riot's party service). Everyone else's party is an
// estimate: VALOWISH looks at the recent matches of the players in your game
// and links players on the same team who queued together (same party) in
// their latest games together. After the match, the match details give the
// exact parties.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'riot_accounts.dart';
import 'riot_client.dart';

enum LivePhase { idle, pregame, ingame }

class LivePlayer {
  LivePlayer({required this.puuid, required this.team, required this.agent, required this.locked, required this.tier,
      required this.level, required this.incognito, required this.hideLevel});
  final String puuid, team, agent;
  final bool locked, incognito, hideLevel;
  final int tier, level;
  String name = '', tag = '';
  String get riotId => tag.isEmpty ? name : '$name#$tag';
}

class LiveMatch {
  LiveMatch({required this.id, required this.phase, required this.map, required this.queue, required this.players});
  final String id, map, queue;
  final LivePhase phase;
  final List<LivePlayer> players;

  LivePlayer? player(String puuid) {
    for (final p in players) {
      if (p.puuid == puuid) return p;
    }
    return null;
  }
}

/// One group of players believed to be (or known to be) in the same party.
class PartyGroup {
  PartyGroup(this.members, {required this.exact, this.together = 0, this.shared = 0});
  final List<String> members;
  final bool exact;
  /// Recent games these players played in the same party / recent games they played together at all.
  final int together, shared;
}

/// What a past match says about players who are in your game now.
class PastMatch {
  PastMatch(this.start, this.party);
  final DateTime start;
  /// puuid → party id in that match (only players who are in your game now).
  final Map<String, String> party;
}

/// Links players on the same current team who queued together in their latest
/// games together. [ownParty] is exact and is never mixed with guesses.
List<PartyGroup> guessParties({required Map<String, String> teams, required Set<String> ownParty, required List<PastMatch> history}) {
  final groups = <PartyGroup>[];
  final own = ownParty.where(teams.containsKey).toList();
  if (own.length >= 2) groups.add(PartyGroup(own, exact: true));

  final others = teams.keys.where((p) => !ownParty.contains(p)).toList()..sort();
  final sorted = [...history]..sort((a, b) => b.start.compareTo(a.start));
  final parent = {for (final p in others) p: p};
  String find(String p) => parent[p] == p ? p : (parent[p] = find(parent[p]!));
  final together = <String, int>{}, shared = <String, int>{};
  String key(String a, String b) => a.compareTo(b) < 0 ? '$a|$b' : '$b|$a';

  for (var i = 0; i < others.length; i++) {
    for (var j = i + 1; j < others.length; j++) {
      final a = others[i], b = others[j];
      if (teams[a] != teams[b]) continue;
      var both = 0, same = 0;
      bool? latestSame;
      for (final m in sorted) {
        final pa = m.party[a], pb = m.party[b];
        if (pa == null || pb == null) continue;
        both++;
        final s = pa.isNotEmpty && pa == pb;
        if (s) same++;
        latestSame ??= s;
      }
      if (latestSame == true) {
        parent[find(a)] = find(b);
        together[key(a, b)] = same;
        shared[key(a, b)] = both;
      }
    }
  }

  final byRoot = <String, List<String>>{};
  for (final p in others) {
    byRoot.putIfAbsent(find(p), () => []).add(p);
  }
  for (final g in byRoot.values.where((g) => g.length >= 2)) {
    var t = 0, s = 0;
    for (var i = 0; i < g.length; i++) {
      for (var j = i + 1; j < g.length; j++) {
        t = t > (together[key(g[i], g[j])] ?? 0) ? t : (together[key(g[i], g[j])] ?? 0);
        s = s > (shared[key(g[i], g[j])] ?? 0) ? s : (shared[key(g[i], g[j])] ?? 0);
      }
    }
    groups.add(PartyGroup(g, exact: false, together: t, shared: s));
  }
  return groups;
}

class RiotBusyException implements Exception {
  @override
  String toString() => 'Riot is limiting requests for a moment. VALOWISH will try again shortly.';
}

extension RiotLive on RiotClient {
  String _glz(RiotAccount a) => 'https://glz-${a.region}-1.${a.shard}.a.pvp.net';

  Future<Map<String, String>> _liveHeaders(RiotAccount a) async {
    a = await fresh(a);
    return {
      'Authorization': 'Bearer ${a.accessToken}',
        'X-Riot-Entitlements-JWT': a.entitlementsToken,
        'X-Riot-ClientPlatform': kRiotClientPlatform,
        'X-Riot-ClientVersion': await clientVersion(),
        'Content-Type': 'application/json',
    };
  }

  /// GET that answers null for 404 (not in a match / no party).
  Future<dynamic> _maybe(RiotAccount a, String url) async {
    final r = await httpClient.get(Uri.parse(url), headers: await _liveHeaders(a));
    if (r.statusCode == 404) return null;
    if (r.statusCode == 429) throw RiotBusyException();
    if (r.statusCode == 400 || r.statusCode == 401 || r.statusCode == 403) {
      throw RiotException('Riot rejected the login for ${a.riotId}. Sign in again.', expired: true);
    }
    if (r.statusCode < 200 || r.statusCode >= 300) throw RiotException('Riot answered ${r.statusCode}.');
    return r.body.isEmpty ? null : jsonDecode(utf8.decode(r.bodyBytes));
  }

  Future<String?> pregameMatchId(RiotAccount a) async => ((await _maybe(a, '${_glz(a)}/pregame/v1/players/${a.puuid}')) as Map?)?['MatchID'] as String?;
  Future<String?> coreGameMatchId(RiotAccount a) async => ((await _maybe(a, '${_glz(a)}/core-game/v1/players/${a.puuid}')) as Map?)?['MatchID'] as String?;

  Future<LiveMatch?> pregameMatch(RiotAccount a, String id) async {
    final j = await _maybe(a, '${_glz(a)}/pregame/v1/matches/$id') as Map?;
    if (j == null) return null;
    final ally = (j['AllyTeam'] as Map?) ?? const {};
    final enemy = j['EnemyTeam'] as Map?;
    LivePlayer pl(Map p, String team) {
      final ident = (p['PlayerIdentity'] as Map?) ?? const {};
      return LivePlayer(
        puuid: '${p['Subject']}',
        team: team,
        agent: '${p['CharacterID'] ?? ''}',
        locked: '${p['CharacterSelectionState']}' == 'locked',
        tier: (p['CompetitiveTier'] as num?)?.toInt() ?? ((p['SeasonalBadgeInfo'] as Map?)?['Rank'] as num?)?.toInt() ?? 0,
        level: (ident['AccountLevel'] as num?)?.toInt() ?? 0,
        incognito: ident['Incognito'] == true,
        hideLevel: ident['HideAccountLevel'] == true,
      );
    }

    return LiveMatch(
      id: id,
      phase: LivePhase.pregame,
      map: '${j['MapID'] ?? ''}',
      queue: '${j['QueueID'] ?? ''}',
      players: [
        for (final p in (ally['Players'] as List? ?? const []).whereType<Map>()) pl(p, '${ally['TeamID'] ?? 'Ally'}'),
        if (enemy != null)
          for (final p in (enemy['Players'] as List? ?? const []).whereType<Map>()) pl(p, '${enemy['TeamID'] ?? 'Enemy'}'),
      ],
    );
  }

  Future<LiveMatch?> coreGameMatch(RiotAccount a, String id) async {
    final j = await _maybe(a, '${_glz(a)}/core-game/v1/matches/$id') as Map?;
    if (j == null) return null;
    return LiveMatch(
      id: id,
      phase: LivePhase.ingame,
      map: '${j['MapID'] ?? ''}',
      queue: '${((j['MatchmakingData'] as Map?) ?? const {})['QueueID'] ?? ''}',
      players: [
        for (final p in (j['Players'] as List? ?? const []).whereType<Map>())
          if (p['IsCoach'] != true)
            LivePlayer(
              puuid: '${p['Subject']}',
              team: '${p['TeamID'] ?? ''}',
              agent: '${p['CharacterID'] ?? ''}',
              locked: true,
              tier: ((p['SeasonalBadgeInfo'] as Map?)?['Rank'] as num?)?.toInt() ?? 0,
              level: (((p['PlayerIdentity'] as Map?) ?? const {})['AccountLevel'] as num?)?.toInt() ?? 0,
              incognito: ((p['PlayerIdentity'] as Map?) ?? const {})['Incognito'] == true,
              hideLevel: ((p['PlayerIdentity'] as Map?) ?? const {})['HideAccountLevel'] == true,
            ),
      ],
    );
  }

  /// Your current party's members (exact).
  Future<Set<String>> ownParty(RiotAccount a) async {
    final p = await _maybe(a, '${_glz(a)}/parties/v1/players/${a.puuid}') as Map?;
    final id = p?['CurrentPartyID'];
    if (id == null || '$id'.isEmpty) return {a.puuid};
    final party = await _maybe(a, '${_glz(a)}/parties/v1/parties/$id') as Map?;
    return {a.puuid, for (final m in (party?['Members'] as List? ?? const []).whereType<Map>()) '${m['Subject']}'};
  }

  /// Riot IDs for a list of players.
  Future<Map<String, (String, String)>> names(RiotAccount a, List<String> puuids) async {
    if (puuids.isEmpty) return {};
    final r = await httpClient.put(Uri.parse('${a.pd}/name-service/v2/players'), headers: await _liveHeaders(a), body: jsonEncode(puuids));
    if (r.statusCode == 429) throw RiotBusyException();
    if (r.statusCode != 200) return {};
    return {
      for (final n in (jsonDecode(utf8.decode(r.bodyBytes)) as List).whereType<Map>()) '${n['Subject']}': ('${n['GameName'] ?? ''}', '${n['TagLine'] ?? ''}'),
    };
  }

  /// A player's latest match ids, newest first.
  Future<List<String>> historyOf(RiotAccount a, String puuid, {int count = 8}) async {
    final j = await _maybe(a, '${a.pd}/match-history/v1/history/$puuid?startIndex=0&endIndex=$count') as Map?;
    return [for (final h in (j?['History'] as List? ?? const []).whereType<Map>()) '${h['MatchID']}'];
  }

  Future<Map?> matchOrNull(RiotAccount a, String id) async {
    final j = await _maybe(a, '${a.pd}/match-details/v1/matches/$id') as Map?;
    return j == null ? null : fillNames(a, j);
  }
}

/// Follows your current game while the Live tab is open.
class LiveTracker extends ChangeNotifier {
  LiveTracker(this.riot);
  final RiotAccounts riot;

  LivePhase phase = LivePhase.idle;
  LiveMatch? match;
  Set<String> own = {};
  List<PartyGroup> parties = [];
  bool analysing = false, running = false;
  String? error, status;
  DateTime? checkedAt;
  /// The last game you finished while VALOWISH was watching.
  String finishedMatchId = '';
  String _analysedFor = '', _lastId = '';
  Timer? _timer;
  bool _tick = false;
  final Map<String, List<String>> _histories = {};
  final Map<String, Map> _details = {};
  final Map<String, (String, String)> _names = {};

  void start() {
    if (running) return;
    running = true;
    _poll();
  }

  void stop() {
    running = false;
    _timer?.cancel();
    _timer = null;
  }

  void refresh() {
    _analysedFor = '';
    _timer?.cancel();
    _poll();
  }

  void _schedule(Duration d) {
    _timer?.cancel();
    if (running) _timer = Timer(d, _poll);
  }

  Future<void> _poll() async {
    if (_tick) return;
    final a = riot.active;
    if (a == null) return;
    if (a.needsSignIn) {
      error = 'Your Riot login for ${a.riotId} expired. Sign in again to follow your games.';
      notifyListeners();
      return;
    }
    _tick = true;
    var wait = const Duration(seconds: 6);
    try {
      final c = riot.client;
      final coreId = await c.coreGameMatchId(a);
      LiveMatch? m;
      if (coreId != null) {
        m = match?.id == coreId && match?.phase == LivePhase.ingame ? match : await c.coreGameMatch(a, coreId);
        wait = const Duration(seconds: 15);
      } else {
        final preId = await c.pregameMatchId(a);
        if (preId != null) m = await c.pregameMatch(a, preId);
      }
      if (m == null && phase == LivePhase.ingame && match != null) finishedMatchId = match!.id;
      if (m != null && m.id != match?.id && m.id != _lastId) {
        // A new game: everyone's recent games have changed.
        _histories.clear();
        parties = [];
        own = {};
        _lastId = m.id;
      }
      phase = m?.phase ?? LivePhase.idle;
      if (m != null) {
        for (final p in m.players) {
          final n = _names[p.puuid];
          if (n != null) {
            p.name = n.$1;
            p.tag = n.$2;
          }
        }
      }
      match = m;
      error = null;
      checkedAt = DateTime.now();
      notifyListeners();
      if (m != null && _analysedFor != '${m.id}:${m.phase.name}:${m.players.length}') {
        await _analyse(a, m);
      }
    } on RiotBusyException catch (e) {
      error = '$e';
      wait = const Duration(seconds: 30);
    } catch (e) {
      error = '$e';
      if (e is RiotException && e.expired) running = false;
      wait = const Duration(seconds: 15);
    } finally {
      _tick = false;
      notifyListeners();
      _schedule(wait);
    }
  }

  Future<void> _analyse(RiotAccount a, LiveMatch m) async {
    analysing = true;
    status = 'Checking your party…';
    notifyListeners();
    final c = riot.client;
    try {
      own = await c.ownParty(a);
      final missing = m.players.map((p) => p.puuid).where((p) => !_names.containsKey(p)).toList();
      if (missing.isNotEmpty) {
        _names.addAll(await c.names(a, missing));
        for (final p in m.players) {
          final n = _names[p.puuid];
          if (n != null) {
            p.name = n.$1;
            p.tag = n.$2;
          }
        }
      }
      final teams = {for (final p in m.players) p.puuid: p.team};
      parties = guessParties(teams: teams, ownParty: own, history: const []);
      notifyListeners();

      // Recent games of everyone outside your party.
      final others = m.players.where((p) => !own.contains(p.puuid)).toList();
      var done = 0;
      for (final p in others) {
        status = 'Reading recent games ${++done}/${others.length}…';
        notifyListeners();
        if (!_histories.containsKey(p.puuid)) {
          try {
            _histories[p.puuid] = await c.historyOf(a, p.puuid);
          } on RiotBusyException {
            await Future<void>.delayed(const Duration(seconds: 3));
            _histories[p.puuid] = await c.historyOf(a, p.puuid);
          }
        }
      }
      // Games that two or more teammates (outside your party) both played.
      final seen = <String, int>{}, order = <String>[];
      for (final team in teams.values.toSet()) {
        final mates = others.where((p) => p.team == team).map((p) => p.puuid);
        final count = <String, int>{};
        for (final p in mates) {
          for (final id in _histories[p] ?? const <String>[]) {
            count[id] = (count[id] ?? 0) + 1;
          }
        }
        for (final e in count.entries.where((e) => e.value >= 2)) {
          if (!seen.containsKey(e.key)) order.add(e.key);
          seen[e.key] = e.value;
        }
      }
      final wanted = order.take(14).toList();
      done = 0;
      for (final id in wanted) {
        status = 'Comparing games ${++done}/${wanted.length}…';
        notifyListeners();
        if (!_details.containsKey(id)) {
          final d = await c.matchOrNull(a, id);
          if (d != null) _details[id] = d;
        }
      }
      final lobby = teams.keys.toSet();
      final past = <PastMatch>[
        for (final id in wanted)
          if (_details[id] != null)
            PastMatch(
              DateTime.fromMillisecondsSinceEpoch(((_details[id]!['matchInfo'] as Map?)?['gameStartMillis'] as num?)?.toInt() ?? 0),
              {
                for (final p in (_details[id]!['players'] as List? ?? const []).whereType<Map>())
                  if (lobby.contains('${p['subject']}')) '${p['subject']}': '${p['partyId'] ?? ''}',
              },
            ),
      ];
      parties = guessParties(teams: teams, ownParty: own, history: past);
      _analysedFor = '${m.id}:${m.phase.name}:${m.players.length}';
      status = null;
    } on RiotBusyException {
      status = 'Riot is limiting requests. Party guesses will finish on the next check.';
    } catch (e) {
      status = 'Could not finish the party check: $e';
    } finally {
      analysing = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}


/// Watches for a found match while VALOWISH is open on another tab
/// (Settings → Live: auto-detect, open the game automatically, match
/// notification). Light: one request every 20 seconds, only in the foreground.
class LiveWatch {
  LiveWatch(this.riot, {required this.onMatch});
  final RiotAccounts riot;
  final void Function(String matchId) onMatch;
  Timer? _t;
  String _last = '';
  bool _busy = false;

  /// Every 20 seconds, or every 2 seconds while the Instalocker is on.
  void start({bool fast = false}) {
    final every = Duration(seconds: fast ? 2 : 20);
    if (_t != null && _every == every) return;
    _t?.cancel();
    _every = every;
    _t = Timer.periodic(every, (_) => _check());
  }

  Duration? _every;

  void stop() {
    _t?.cancel();
    _t = null;
  }

  Future<void> _check() async {
    final a = riot.active;
    if (_busy || a == null || a.needsSignIn) return;
    _busy = true;
    try {
      final id = await riot.client.pregameMatchId(a);
      if (id != null && id.isNotEmpty && id != _last) {
        _last = id;
        onMatch(id);
      }
    } catch (_) {
    } finally {
      _busy = false;
    }
  }
}
