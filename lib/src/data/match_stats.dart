// Your numbers in one match, from Riot's full match details: rounds, lead,
// economy, damage and hits, kills by weapon, first engagements, ability
// casts and MVPs. Everything is computed on this device.

import '../riot/riot_client.dart';

class RoundInfo {
  RoundInfo({required this.n, required this.won, required this.attack, required this.loadout, required this.enemyLoadout,
      required this.spent, required this.remaining, required this.kills, required this.result});
  final int n;
  final bool won;
  /// Your side that round (null when the mode has no sides).
  final bool? attack;
  final int loadout, spent, remaining, kills;
  final double enemyLoadout;
  final String result;

  /// Eco under 2,000 credits, half buy under 3,900, full buy above.
  String get buy => loadout < 2000 ? 'eco' : loadout < 3900 ? 'half' : 'full';
}

class Engagement {
  Engagement(this.round, this.kill, this.attack, this.x, this.y);
  final int round;
  /// You got the first kill (true) or died first (false).
  final bool kill;
  final bool? attack;
  /// Game coordinates, turned into minimap spots with MapInfo.toMinimap.
  final num? x, y;
}

class MyMatch {
  MyMatch._(this.match, this.me);
  final MatchDetail match;
  final String me;

  String team = '';
  /// true won, false lost, null draw or unknown.
  bool? won;
  int my = 0, other = 0;
  int kills = 0, deaths = 0, assists = 0, score = 0, rounds = 0;
  int head = 0, body = 0, legs = 0, damage = 0;
  int firstKills = 0, firstDeaths = 0, multiKillRounds = 0, plants = 0, defuses = 0;
  final Map<String, int> killsByWeapon = {};
  /// Per weapon (the one you carried that round): head, body and leg hits and damage.
  final Map<String, List<int>> weaponHits = {};
  /// Kills by ability slot (Ability1, Ability2, GrenadeAbility, Ultimate).
  final Map<String, int> abilityKills = {};
  final Map<String, int> casts = {};
  final List<RoundInfo> roundList = [];
  final List<int> lead = [];
  final List<Engagement> engagements = [];
  String matchMvp = '', teamMvp = '';
  String agent = '';

  double get acs => rounds == 0 ? 0 : score / rounds;
  double get adr => rounds == 0 ? 0 : damage / rounds;
  /// 37.0: a mode with real rounds. Deathmatch and Team Deathmatch have none (and
  /// Riot sends no damage for them), so they'd pull the per-round numbers down.
  bool get hasRounds => match.queue != 'deathmatch' && match.queue != 'hurm' && match.queue != 'ggteam' && roundList.length > 1;
  static ({int acs, int adr}) perRound(Iterable<MyMatch> l) {
    var score = 0, damage = 0, rounds = 0;
    for (final m in l) {
      if (!m.hasRounds) continue;
      score += m.score;
      damage += m.damage;
      rounds += m.rounds;
    }
    return rounds == 0 ? (acs: 0, adr: 0) : (acs: (score / rounds).round(), adr: (damage / rounds).round());
  }

  int get shots => head + body + legs;
  double get hs => shots == 0 ? 0 : head / shots;
  double get kd => deaths == 0 ? kills.toDouble() : kills / deaths;
  int get biggestLead => lead.isEmpty ? 0 : lead.reduce((a, b) => a > b ? a : b).clamp(0, 99);
  int get biggestDeficit => lead.isEmpty ? 0 : (-lead.reduce((a, b) => a < b ? a : b)).clamp(0, 99);
  /// Times your team went from behind to ahead.
  int get comebacks {
    var n = 0;
    var behind = false;
    for (final l in lead) {
      if (l < 0) behind = true;
      if (l > 0 && behind) {
        n++;
        behind = false;
      }
    }
    return n;
  }

  int get totalSpent => roundList.fold(0, (a, r) => a + r.spent);
  double get avgSpent => roundList.isEmpty ? 0 : totalSpent / roundList.length;
  double get avgKept => roundList.isEmpty ? 0 : roundList.fold<int>(0, (a, r) => a + r.remaining) / roundList.length;

  /// Rounds and wins by buy type.
  ({int rounds, int wins}) buyStats(String type) {
    final r = roundList.where((x) => x.buy == type);
    return (rounds: r.length, wins: r.where((x) => x.won).length);
  }

  String get result => won == null ? (match.teamRounds.length < 2 ? '' : 'DRAW') : won! ? 'VICTORY' : 'DEFEAT';

  static final Map<String, MyMatch> _cache = {};

  /// [weaponName] turns a weapon id from the match into its name.
  static MyMatch? of(MatchDetail m, String me, {String Function(String id)? weaponName}) {
    final key = '${m.id}:$me';
    if (_cache.containsKey(key)) return _cache[key];
    final p = m.player(me);
    if (p == null) return null;
    final s = MyMatch._(m, me)..team = p.team;
    s.kills = p.kills;
    s.deaths = p.deaths;
    s.assists = p.assists;
    s.score = p.score;
    s.rounds = p.rounds;
    s.agent = p.agent;
    s.my = m.teamRounds[p.team] ?? 0;
    s.other = m.teamRounds.entries.where((e) => e.key != p.team).fold<int>(0, (a, e) => e.value > a ? e.value : a);
    if (m.teamRounds.length >= 2) {
      if (m.teamWon[p.team] == true) {
        s.won = true;
      } else if (s.my != s.other) {
        s.won = false;
      }
    }
    // MVPs: best score in the match, and in your team.
    var best = -1, bestTeam = -1;
    for (final x in m.players) {
      if (x.score > best) {
        best = x.score;
        s.matchMvp = x.puuid;
      }
      if (x.team == p.team && x.score > bestTeam) {
        bestTeam = x.score;
        s.teamMvp = x.puuid;
      }
    }
    final raw = m.raw;
    for (final pl in (raw['players'] as List? ?? const []).whereType<Map>()) {
      if ('${pl['subject']}' != me) continue;
      final c = ((pl['stats'] as Map?)?['abilityCasts'] as Map?) ?? const {};
      for (final k in const ['grenadeCasts', 'ability1Casts', 'ability2Casts', 'ultimateCasts']) {
        s.casts[k] = (c[k] as num?)?.toInt() ?? 0;
      }
    }
    final queue = m.queue;
    final half = queue == 'swiftplay' ? 4 : queue == 'spikerush' ? 3 : 12;
    final sided = queue != 'deathmatch' && queue != 'ggteam' && queue != 'hurm';
    bool? attackIn(int n) {
      if (!sided) return null;
      final redAttacks = n < half ? true : n < half * 2 ? false : n.isEven;
      return p.team == 'Red' ? redAttacks : !redAttacks;
    }

    var lead = 0;
    for (final r in (raw['roundResults'] as List? ?? const []).whereType<Map>()) {
      final n = (r['roundNum'] as num?)?.toInt() ?? s.roundList.length;
      final wonRound = '${r['winningTeam']}' == p.team;
      lead += wonRound ? 1 : -1;
      s.lead.add(lead);
      if ('${r['bombPlanter'] ?? ''}' == me) s.plants++;
      if ('${r['bombDefuser'] ?? ''}' == me) s.defuses++;
      var myLoadout = 0, spent = 0, remaining = 0, myKills = 0;
      final enemy = <int>[];
      // Every kill of the round, to find the first one.
      final roundKills = <Map>[];
      for (final ps in (r['playerStats'] as List? ?? const []).whereType<Map>()) {
        final subject = '${ps['subject']}';
        final eco = (ps['economy'] as Map?) ?? const {};
        final isMe = subject == me;
        final teamOf = m.player(subject)?.team;
        if (isMe) {
          myLoadout = (eco['loadoutValue'] as num?)?.toInt() ?? 0;
          spent = (eco['spent'] as num?)?.toInt() ?? 0;
          remaining = (eco['remaining'] as num?)?.toInt() ?? 0;
          final carried = '${eco['weapon'] ?? ''}'.toLowerCase();
          final wName = carried.isEmpty ? 'Classic' : (weaponName?.call(carried) ?? 'Weapon');
          final wh = s.weaponHits.putIfAbsent(wName, () => [0, 0, 0, 0, 0]);
          wh[4]++;
          for (final d in (ps['damage'] as List? ?? const []).whereType<Map>()) {
            final dmg = (d['damage'] as num?)?.toInt() ?? 0, hh = (d['headshots'] as num?)?.toInt() ?? 0;
            final bb = (d['bodyshots'] as num?)?.toInt() ?? 0, ll = (d['legshots'] as num?)?.toInt() ?? 0;
            s.damage += dmg;
            s.head += hh;
            s.body += bb;
            s.legs += ll;
            wh[0] += hh;
            wh[1] += bb;
            wh[2] += ll;
            wh[3] += dmg;
          }
        } else if (teamOf != null && teamOf != p.team) {
          enemy.add((eco['loadoutValue'] as num?)?.toInt() ?? 0);
        }
        for (final k in (ps['kills'] as List? ?? const []).whereType<Map>()) {
          roundKills.add(k);
          if ('${k['killer']}' == me) {
            myKills++;
            final fd = (k['finishingDamage'] as Map?) ?? const {};
            final type = '${fd['damageType'] ?? ''}';
            final item = '${fd['damageItem'] ?? ''}';
            final name = switch (type) {
              'Weapon' || 'Melee' => weaponName?.call(item.toLowerCase()) ?? 'Weapon',
              'Ability' => 'Abilities',
              'Bomb' => 'Spike',
              _ => type.isEmpty ? 'Other' : type,
            };
            s.killsByWeapon[name] = (s.killsByWeapon[name] ?? 0) + 1;
            if (type == 'Ability') s.abilityKills[item] = (s.abilityKills[item] ?? 0) + 1;
          }
        }
      }
      if (myKills >= 3) s.multiKillRounds++;
      if (roundKills.isNotEmpty) {
        roundKills.sort((a, b) => ((a['roundTime'] as num?) ?? 0).compareTo((b['roundTime'] as num?) ?? 0));
        final first = roundKills.first;
        final killer = '${first['killer']}', victim = '${first['victim']}';
        if (killer == me) {
          s.firstKills++;
          Map? at;
          for (final pl in (first['playerLocations'] as List? ?? const []).whereType<Map>()) {
            if ('${pl['subject']}' == me) at = pl['location'] as Map?;
          }
          s.engagements.add(Engagement(n, true, attackIn(n), at?['x'] as num?, at?['y'] as num?));
        } else if (victim == me) {
          s.firstDeaths++;
          final at = first['victimLocation'] as Map?;
          s.engagements.add(Engagement(n, false, attackIn(n), at?['x'] as num?, at?['y'] as num?));
        }
      }
      s.roundList.add(RoundInfo(
        n: n,
        won: wonRound,
        attack: attackIn(n),
        loadout: myLoadout,
        enemyLoadout: enemy.isEmpty ? 0 : enemy.reduce((a, b) => a + b) / enemy.length,
        spent: spent,
        remaining: remaining,
        kills: myKills,
        result: '${r['roundResultCode'] ?? r['roundResult'] ?? ''}',
      ));
    }
    _cache[key] = s;
    return s;
  }
}
