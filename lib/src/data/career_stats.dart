// 11.0: your career stats like tracker.gg, worked out on this device from Riot's
// match details. Each match is boiled down once to a small MatchLine and kept on
// the device, so later visits only fetch new matches.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../riot/riot_accounts.dart';
import '../riot/riot_client.dart';
import 'match_stats.dart';

/// One of your matches, everything the Stats tab needs and nothing more.
class MatchLine {
  MatchLine({
    required this.id, required this.start, required this.lengthMs, required this.queue, required this.map, required this.agent,
    required this.won, required this.my, required this.other, required this.kills, required this.deaths, required this.assists,
    required this.score, required this.rounds, required this.damage, required this.received, required this.head, required this.body,
    required this.legs, required this.firstKills, required this.firstDeaths, required this.kast, required this.flawless,
    required this.multi, required this.clutches, required this.clutchTries, required this.plants, required this.defuses,
    required this.spent, required this.attackRounds, required this.attackWins, required this.defenseRounds, required this.defenseWins,
    required this.tier, required this.weapons, required this.matchMvp, required this.teamMvp, required this.place,
    this.players = const [],
  });

  /// 11.0.2: everyone else in the match, for Encounters: (puuid, Riot ID, same team, agent).
  final List<(String, String, bool, String)> players;

  final String id, queue, map, agent;
  final DateTime start;
  final int lengthMs;
  /// true won, false lost, null draw.
  final bool? won;
  final int my, other, kills, deaths, assists, score, rounds, damage, received, head, body, legs;
  final int firstKills, firstDeaths, kast, flawless, plants, defuses, spent;
  /// Rounds with exactly 2, 3, 4 and 5+ of your kills.
  final List<int> multi;
  /// Clutches won and tried, by how many enemies were alive (1v1 … 1v5).
  final List<int> clutches, clutchTries;
  final int attackRounds, attackWins, defenseRounds, defenseWins;
  /// Your rank in that match (0 unranked).
  final int tier;
  /// Weapon → [kills, head, body, legs, damage].
  final Map<String, List<int>> weapons;
  final bool matchMvp, teamMvp;
  /// Your place on the scoreboard by combat score (1 = top).
  final int place;

  int get aces => multi[3];

  Map<String, dynamic> toJson() => {
        'i': id, 's': start.millisecondsSinceEpoch, 'l': lengthMs, 'q': queue, 'm': map, 'a': agent, 'w': won, 'my': my, 'ot': other,
        'k': kills, 'd': deaths, 'as': assists, 'sc': score, 'r': rounds, 'dm': damage, 'rc': received, 'h': head, 'b': body, 'lg': legs,
        'fk': firstKills, 'fd': firstDeaths, 'ka': kast, 'fl': flawless, 'mu': multi, 'cl': clutches, 'ct': clutchTries, 'pl': plants,
        'df': defuses, 'sp': spent, 'ar': attackRounds, 'aw': attackWins, 'dr': defenseRounds, 'dw': defenseWins, 't': tier,
        'wp': weapons, 'mv': matchMvp, 'tm': teamMvp, 'pc': place,
        'ps': [for (final x in players) [x.$1, x.$2, x.$3, x.$4]],
      };

  static List<int> _ints(Object? v, int n) {
    final l = [for (final x in (v as List? ?? const [])) (x as num).toInt()];
    while (l.length < n) {
      l.add(0);
    }
    return l;
  }

  factory MatchLine.fromJson(Map j) {
    int n(String k) => (j[k] as num?)?.toInt() ?? 0;
    return MatchLine(
      id: '${j['i']}', start: DateTime.fromMillisecondsSinceEpoch(n('s')), lengthMs: n('l'), queue: '${j['q'] ?? ''}', map: '${j['m'] ?? ''}',
      agent: '${j['a'] ?? ''}', won: j['w'] as bool?, my: n('my'), other: n('ot'), kills: n('k'), deaths: n('d'), assists: n('as'),
      score: n('sc'), rounds: n('r'), damage: n('dm'), received: n('rc'), head: n('h'), body: n('b'), legs: n('lg'),
      firstKills: n('fk'), firstDeaths: n('fd'), kast: n('ka'), flawless: n('fl'), multi: _ints(j['mu'], 4), clutches: _ints(j['cl'], 5),
      clutchTries: _ints(j['ct'], 5), plants: n('pl'), defuses: n('df'), spent: n('sp'), attackRounds: n('ar'), attackWins: n('aw'),
      defenseRounds: n('dr'), defenseWins: n('dw'), tier: n('t'),
      weapons: {for (final e in ((j['wp'] as Map?) ?? const {}).entries) '${e.key}': _ints(e.value, 5)},
      matchMvp: j['mv'] == true, teamMvp: j['tm'] == true, place: n('pc'),
      players: [
        for (final x in (j['ps'] as List? ?? const []).whereType<List>())
          if (x.length >= 4) ('${x[0]}', '${x[1]}', x[2] == true, '${x[3]}'),
      ],
    );
  }

  /// Works out the line from Riot's full match details.
  static MatchLine? of(MatchDetail m, String me, {String Function(String id)? weaponName}) {
    final base = MyMatch.of(m, me, weaponName: weaponName);
    final p = m.player(me);
    if (base == null || p == null) return null;
    final team = p.team;
    String teamOf(String s) => m.player(s)?.team ?? '';
    var received = 0, kast = 0, flawless = 0;
    final multi = [0, 0, 0, 0], clutches = [0, 0, 0, 0, 0], tries = [0, 0, 0, 0, 0];
    final rounds = (m.raw['roundResults'] as List? ?? const []).whereType<Map>().toList();
    for (final r in rounds) {
      final kills = <Map>[];
      var myKills = 0;
      var assisted = false;
      for (final ps in (r['playerStats'] as List? ?? const []).whereType<Map>()) {
        final subject = '${ps['subject']}';
        for (final d in (ps['damage'] as List? ?? const []).whereType<Map>()) {
          if ('${d['receiver']}' == me && subject != me) received += (d['damage'] as num?)?.toInt() ?? 0;
        }
        for (final k in (ps['kills'] as List? ?? const []).whereType<Map>()) {
          kills.add(k);
          if ('${k['killer']}' == me) myKills++;
          if ((k['assistants'] as List? ?? const []).map((x) => '$x').contains(me)) assisted = true;
        }
      }
      kills.sort((a, b) => ((a['roundTime'] as num?) ?? 0).compareTo((b['roundTime'] as num?) ?? 0));
      final won = '${r['winningTeam']}' == team;
      if (myKills >= 2) multi[(myKills >= 5 ? 5 : myKills) - 2]++;
      // KAST: a kill, an assist, survived, or traded (your killer died within 5 seconds).
      Map? myDeath;
      for (final k in kills) {
        if ('${k['victim']}' == me) myDeath = k;
      }
      var traded = false;
      if (myDeath != null) {
        final t = (myDeath['roundTime'] as num?) ?? 0;
        final killer = '${myDeath['killer']}';
        traded = kills.any((k) => '${k['victim']}' == killer && teamOf('${k['killer']}') == team && ((k['roundTime'] as num?) ?? 0) - t <= 5000 && ((k['roundTime'] as num?) ?? 0) >= t);
      }
      if (myKills > 0 || assisted || myDeath == null || traded) kast++;
      // Flawless: your team won without losing anyone.
      if (won && !kills.any((k) => teamOf('${k['victim']}') == team)) flawless++;
      // Clutch: you were the last one alive on your team against one or more enemies.
      final alive = <String>{for (final x in m.players) x.puuid};
      int? clutchVs;
      for (final k in kills) {
        alive.remove('${k['victim']}');
        if (clutchVs != null || !alive.contains(me)) continue;
        final mates = alive.where((s) => s != me && teamOf(s) == team).length;
        final foes = alive.where((s) => teamOf(s).isNotEmpty && teamOf(s) != team).length;
        if (mates == 0 && foes > 0 && m.players.where((x) => x.team == team).length > 1) clutchVs = foes.clamp(1, 5);
      }
      if (clutchVs != null) {
        tries[clutchVs - 1]++;
        if (won) clutches[clutchVs - 1]++;
      }
    }
    final weapons = <String, List<int>>{};
    for (final e in base.weaponHits.entries) {
      weapons[e.key] = [0, e.value[0], e.value[1], e.value[2], e.value[3]];
    }
    for (final e in base.killsByWeapon.entries) {
      (weapons[e.key] ??= [0, 0, 0, 0, 0])[0] += e.value;
    }
    var ar = 0, aw = 0, dr = 0, dw = 0;
    for (final r in base.roundList) {
      if (r.attack == true) {
        ar++;
        if (r.won) aw++;
      } else if (r.attack == false) {
        dr++;
        if (r.won) dw++;
      }
    }
    final ranked = [...m.players]..sort((a, b) => b.score.compareTo(a.score));
    return MatchLine(
      id: m.id, start: m.start, lengthMs: m.lengthMs, queue: m.queue, map: m.map, agent: p.agent, won: base.won, my: base.my,
      other: base.other, kills: p.kills, deaths: p.deaths, assists: p.assists, score: p.score, rounds: p.rounds, damage: base.damage,
      received: received, head: base.head, body: base.body, legs: base.legs, firstKills: base.firstKills, firstDeaths: base.firstDeaths,
      kast: kast, flawless: flawless, multi: multi, clutches: clutches, clutchTries: tries, plants: base.plants, defuses: base.defuses,
      spent: base.totalSpent, attackRounds: ar, attackWins: aw, defenseRounds: dr, defenseWins: dw, tier: p.tier, weapons: weapons,
      matchMvp: base.matchMvp == me, teamMvp: base.teamMvp == me, place: ranked.indexWhere((x) => x.puuid == me) + 1,
      players: [for (final x in m.players) if (x.puuid != me) (x.puuid, x.riotId, x.team == team, x.agent)],
    );
  }
}

/// Totals over a set of matches, with every number tracker.gg shows.
class StatTotals {
  StatTotals(this.lines);
  final List<MatchLine> lines;

  int _sum(int Function(MatchLine) f) => lines.fold(0, (a, x) => a + f(x));
  int get matches => lines.length;
  int get wins => lines.where((x) => x.won == true).length;
  int get losses => lines.where((x) => x.won == false).length;
  int get draws => lines.where((x) => x.won == null).length;
  int get kills => _sum((x) => x.kills);
  int get deaths => _sum((x) => x.deaths);
  int get assists => _sum((x) => x.assists);
  int get rounds => _sum((x) => x.rounds);
  int get damage => _sum((x) => x.damage);
  int get received => _sum((x) => x.received);
  int get score => _sum((x) => x.score);
  int get head => _sum((x) => x.head);
  int get body => _sum((x) => x.body);
  int get legs => _sum((x) => x.legs);
  int get shots => head + body + legs;
  int get firstKills => _sum((x) => x.firstKills);
  int get firstDeaths => _sum((x) => x.firstDeaths);
  int get kastRounds => _sum((x) => x.kast);
  int get flawless => _sum((x) => x.flawless);
  int get plants => _sum((x) => x.plants);
  int get defuses => _sum((x) => x.defuses);
  int get spent => _sum((x) => x.spent);
  int get playMs => _sum((x) => x.lengthMs);
  int get mvps => lines.where((x) => x.matchMvp).length;
  int get teamMvps => lines.where((x) => x.teamMvp && !x.matchMvp).length;
  int multi(int i) => _sum((x) => x.multi[i]);
  int get aces => multi(3);
  int get clutchesWon => _sum((x) => x.clutches.fold(0, (a, b) => a + b));
  int get clutchTries => _sum((x) => x.clutchTries.fold(0, (a, b) => a + b));
  int clutchWon(int vs) => _sum((x) => x.clutches[vs - 1]);
  int clutchTry(int vs) => _sum((x) => x.clutchTries[vs - 1]);
  int get attackRounds => _sum((x) => x.attackRounds);
  int get attackWins => _sum((x) => x.attackWins);
  int get defenseRounds => _sum((x) => x.defenseRounds);
  int get defenseWins => _sum((x) => x.defenseWins);

  double get kd => deaths == 0 ? kills.toDouble() : kills / deaths;
  double get kad => deaths == 0 ? (kills + assists).toDouble() : (kills + assists) / deaths;
  double get winRate => matches == 0 ? 0 : wins / matches;
  double get adr => rounds == 0 ? 0 : damage / rounds;
  double get acs => rounds == 0 ? 0 : score / rounds;
  double get ddDelta => rounds == 0 ? 0 : (damage - received) / rounds;
  double get kpr => rounds == 0 ? 0 : kills / rounds;
  double get hs => shots == 0 ? 0 : head / shots;
  double get kast => rounds == 0 ? 0 : kastRounds / rounds;
  /// Riot's Econ Rating: damage for every 1,000 credits spent.
  double get econ => spent == 0 ? 0 : damage * 1000 / spent;
  int get mostKills => lines.isEmpty ? 0 : lines.map((x) => x.kills).reduce((a, b) => a > b ? a : b);
  int get peakTier => lines.isEmpty ? 0 : lines.map((x) => x.tier).reduce((a, b) => a > b ? a : b);

  /// Totals split by [key] (agent, map …), biggest first.
  Map<String, StatTotals> by(String Function(MatchLine) key) {
    final out = <String, List<MatchLine>>{};
    for (final x in lines) {
      out.putIfAbsent(key(x), () => []).add(x);
    }
    final e = out.entries.toList()..sort((a, b) => b.value.length.compareTo(a.value.length));
    return {for (final x in e) x.key: StatTotals(x.value)};
  }

  /// Weapon → [kills, head, body, legs, damage], most kills first.
  List<MapEntry<String, List<int>>> get weapons {
    final t = <String, List<int>>{};
    for (final x in lines) {
      for (final e in x.weapons.entries) {
        final w = t.putIfAbsent(e.key, () => [0, 0, 0, 0, 0]);
        for (var i = 0; i < 5; i++) {
          w[i] += e.value[i];
        }
      }
    }
    t.removeWhere((k, v) => k == 'Abilities' || k == 'Spike' || k == 'Other' || (v[0] == 0 && v[1] + v[2] + v[3] == 0));
    return t.entries.toList()..sort((a, b) => b.value[0].compareTo(a.value[0]));
  }
}

/// Loads and keeps your match lines, per Riot account.
class CareerStats extends ChangeNotifier {
  CareerStats._();
  static final CareerStats instance = CareerStats._();

  static const _kMax = 400;
  final Map<String, List<MatchLine>> _lines = {};
  final Map<String, bool> _more = {};
  final Map<String, int> _scanned = {};
  bool busy = false;
  String error = '';

  /// Acts, newest first (loaded once per account).
  final Map<String, List<({String id, String name, DateTime start, DateTime end, bool active})>> acts = {};

  Future<void> loadActs(RiotAccounts riot) async {
    final a = riot.active;
    if (a == null || acts.containsKey(a.puuid) || a.needsSignIn) return;
    try {
      acts[a.puuid] = await riot.client.acts(a);
      notifyListeners();
    } catch (_) {}
  }
  String progress = '';

  List<MatchLine> lines(String puuid) => _lines[puuid] ?? const [];
  bool hasMore(String puuid, String queue) => _more['$puuid|$queue'] ?? true;

  Future<void> _restore(String puuid) async {
    if (_lines.containsKey(puuid)) return;
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString('stats.lines2.$puuid');
      _lines[puuid] = raw == null ? [] : [for (final j in (jsonDecode(raw) as List).whereType<Map>()) MatchLine.fromJson(j)];
    } catch (_) {
      _lines[puuid] = [];
    }
  }

  Future<void> _save(String puuid) async {
    try {
      final l = [..._lines[puuid]!]..sort((a, b) => b.start.compareTo(a.start));
      if (l.length > _kMax) l.removeRange(_kMax, l.length);
      _lines[puuid] = l;
      final p = await SharedPreferences.getInstance();
      await p.setString('stats.lines2.$puuid', jsonEncode([for (final x in l) x.toJson()]));
    } catch (_) {}
  }

  /// Gets your newest matches of [queue] ('' every mode), [want] at a time.
  /// Matches already worked out are not fetched again.
  Future<void> load(RiotAccounts riot, String queue, {int want = 20, bool older = false, String Function(String id)? weaponName}) async {
    final a = riot.active;
    if (a == null || busy || a.needsSignIn) return;
    busy = true;
    error = '';
    progress = 'Getting your match list…';
    notifyListeners();
    final key = '${a.puuid}|$queue';
    try {
      await _restore(a.puuid);
      final have = {for (final x in _lines[a.puuid]!) x.id};
      final start = older ? (_scanned[key] ?? 0) : 0;
      final ids = await riot.client.matchIds(a, count: want, start: start, queue: queue);
      _scanned[key] = start + ids.length;
      _more[key] = ids.length >= want;
      final missing = [for (final id in ids) if (!have.contains(id)) id];
      var done = 0;
      for (final id in missing) {
        progress = 'Working out match ${++done} of ${missing.length}…';
        notifyListeners();
        try {
          final m = MatchDetail.fromJson(await riot.client.matchJson(a, id));
          final line = MatchLine.of(m, a.puuid, weaponName: weaponName);
          if (line != null) _lines[a.puuid]!.add(line);
        } catch (_) {}
      }
      if (missing.isNotEmpty) await _save(a.puuid);
    } on RiotException catch (e) {
      error = e.message;
    } catch (e) {
      error = 'Couldn\'t load your matches: $e';
    } finally {
      busy = false;
      progress = '';
      notifyListeners();
    }
  }

  /// Shows what's kept on this device right away.
  Future<void> restore(String puuid) async {
    await _restore(puuid);
    notifyListeners();
  }
}
