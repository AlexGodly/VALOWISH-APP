// Profile data from Riot's game servers (4.0): ranked history by match, rank
// per act, the leaderboard, Premier, agent mastery, and other players' public
// profile (name, rank, recent matches). Read with the phone's Riot login.
import 'riot_client.dart';

/// One ranked game's RR change.
class CompUpdate {
  CompUpdate({required this.matchId, required this.mapId, required this.start, required this.tierBefore, required this.tierAfter,
      required this.rrBefore, required this.rrAfter, required this.earned, required this.seasonId});
  final String matchId, mapId, seasonId;
  final DateTime start;
  final int tierBefore, tierAfter, rrBefore, rrAfter, earned;
  bool get won => earned > 0 || tierAfter > tierBefore;

  factory CompUpdate.fromJson(Map m) => CompUpdate(
        matchId: '${m['MatchID'] ?? ''}',
        mapId: '${m['MapID'] ?? ''}',
        seasonId: '${m['SeasonID'] ?? ''}',
        start: DateTime.fromMillisecondsSinceEpoch(((m['MatchStartTime'] as num?) ?? 0).toInt()),
        tierBefore: (m['TierBeforeUpdate'] as num?)?.toInt() ?? 0,
        tierAfter: (m['TierAfterUpdate'] as num?)?.toInt() ?? 0,
        rrBefore: (m['RankedRatingBeforeUpdate'] as num?)?.toInt() ?? 0,
        rrAfter: (m['RankedRatingAfterUpdate'] as num?)?.toInt() ?? 0,
        earned: (m['RankedRatingEarned'] as num?)?.toInt() ?? 0,
      );
}

/// Your rank in one act.
class ActRank {
  ActRank({required this.seasonId, required this.tier, required this.rr, required this.wins, required this.games, required this.peakTier});
  final String seasonId;
  final int tier, rr, wins, games, peakTier;
}

/// A player's ranked profile: current rank, peak and every act.
class RankProfile {
  RankProfile({required this.tier, required this.rr, required this.peakTier, required this.peakSeason, required this.acts});
  final int tier, rr, peakTier;
  final String peakSeason;
  final List<ActRank> acts;
}

/// Acts and episodes by id, with names like "V26 · ACT V".
class SeasonInfo {
  SeasonInfo(this.id, this.name, this.type, this.start, this.end, this.active, this.parent);
  final String id, name, type, parent;
  final DateTime? start, end;
  final bool active;
}

class LeaderboardEntry {
  LeaderboardEntry({required this.rank, required this.puuid, required this.name, required this.tag, required this.rr, required this.wins,
      required this.tier, required this.anonymized, required this.card, required this.title});
  final int rank, rr, wins, tier;
  final String puuid, name, tag, card, title;
  final bool anonymized;
}

class Leaderboard {
  Leaderboard({required this.entries, required this.thresholds, required this.total});
  final List<LeaderboardEntry> entries;
  /// tier → (RR threshold, starting leaderboard position).
  final Map<int, (int, int)> thresholds;
  final int total;
}

class MasteryAgent {
  MasteryAgent({required this.agent, required this.lifetime, required this.act, required this.points, this.lastAct = 0});
  final String agent;
  final int lifetime, act, points, lastAct;
}

class PremierInfo {
  PremierInfo({this.raw = const {}, this.roster, this.eligibility, this.matches = const [], this.crests});
  final Map raw;
  final Map? roster, eligibility, crests;
  final List<Map> matches;
  bool get inTeam => roster != null;
}

class ProfileApi {
  ProfileApi(this.c);
  final RiotClient c;

  /// Ranked games, newest first ([count] up to 20 per call; pages with [start]).
  Future<List<CompUpdate>> rankedHistory(RiotAccount a, {String? puuid, int start = 0, int count = 20}) async {
    final j = await c.getJson(a, '${a.pd}/mmr/v1/players/${puuid ?? a.puuid}/competitiveupdates?startIndex=$start&endIndex=${start + count}&queue=competitive',
        'ranked history') as Map;
    return [for (final m in (j['Matches'] as List? ?? const []).whereType<Map>()) CompUpdate.fromJson(m)];
  }

  /// Up to [pages] × 20 ranked games.
  Future<List<CompUpdate>> rankedHistoryLong(RiotAccount a, {String? puuid, int pages = 3}) async {
    final out = <CompUpdate>[];
    for (var p = 0; p < pages; p++) {
      final page = await rankedHistory(a, puuid: puuid, start: p * 20);
      out.addAll(page);
      if (page.length < 20) break;
    }
    return out;
  }

  /// Every act, episode and event, for names and dates.
  Future<Map<String, SeasonInfo>> seasons(RiotAccount a) async {
    final j = await c.getJson(a, '${c.sharedHost(a)}/content-service/v3/content', 'seasons') as Map;
    final list = [for (final s in (j['Seasons'] as List? ?? const []).whereType<Map>()) s];
    // Acts follow their episode in Riot's list; remember the episode for each act.
    final out = <String, SeasonInfo>{};
    var episode = '';
    for (final s in list) {
      final type = '${s['Type'] ?? ''}'.toLowerCase();
      final name = '${s['Name'] ?? ''}';
      if (type == 'episode') episode = name;
      out['${s['ID']}'.toLowerCase()] = SeasonInfo('${s['ID']}', name, type, DateTime.tryParse('${s['StartTime'] ?? ''}'),
          DateTime.tryParse('${s['EndTime'] ?? ''}'), s['IsActive'] == true, type == 'act' ? episode : '');
    }
    return out;
  }

  /// Rank now, peak and per act for any player (yours by default).
  Future<RankProfile> rankProfile(RiotAccount a, {String? puuid, String currentAct = ''}) async {
    final j = await c.getJson(a, '${a.pd}/mmr/v1/players/${puuid ?? a.puuid}', 'rank') as Map;
    final comp = ((j['QueueSkills'] as Map?)?['competitive'] as Map?) ?? const {};
    final seasons = (comp['SeasonalInfoBySeasonID'] as Map?) ?? const {};
    final latest = (j['LatestCompetitiveUpdate'] as Map?) ?? const {};
    var peak = 0;
    var peakSeason = '';
    final acts = <ActRank>[];
    for (final e in seasons.entries) {
      final s = e.value;
      if (s is! Map) continue;
      var actPeak = (s['CompetitiveTier'] as num?)?.toInt() ?? 0;
      for (final k in ((s['WinsByTier'] as Map?) ?? const {}).keys) {
        final t = int.tryParse('$k') ?? 0;
        if (t > actPeak) actPeak = t;
      }
      if (actPeak > peak) {
        peak = actPeak;
        peakSeason = '${e.key}';
      }
      final games = (s['NumberOfGames'] as num?)?.toInt() ?? 0;
      if (games > 0 || actPeak > 0) {
        acts.add(ActRank(seasonId: '${e.key}', tier: (s['CompetitiveTier'] as num?)?.toInt() ?? 0, rr: (s['RankedRating'] as num?)?.toInt() ?? 0,
            wins: (s['NumberOfWins'] as num?)?.toInt() ?? 0, games: games, peakTier: actPeak));
      }
    }
    final cur = (seasons[currentAct] as Map?) ?? const {};
    return RankProfile(
      tier: (cur['CompetitiveTier'] as num?)?.toInt() ?? (latest['TierAfterUpdate'] as num?)?.toInt() ?? 0,
      rr: (cur['RankedRating'] as num?)?.toInt() ?? (latest['RankedRatingAfterUpdate'] as num?)?.toInt() ?? 0,
      peakTier: peak,
      peakSeason: peakSeason,
      acts: acts,
    );
  }

  /// The ranked leaderboard of your region this act.
  Future<Leaderboard> leaderboard(RiotAccount a, String seasonId, {int start = 0, int size = 100, String query = ''}) async {
    final j = await c.getJson(a,
        '${a.pd}/mmr/v1/leaderboards/affinity/${a.region}/queue/competitive/season/$seasonId?startIndex=$start&size=$size&query=${Uri.encodeQueryComponent(query)}',
        'the leaderboard') as Map;
    final entries = [
      for (final p in (j['Players'] as List? ?? const []).whereType<Map>())
        LeaderboardEntry(
          rank: (p['leaderboardRank'] as num?)?.toInt() ?? 0,
          puuid: '${p['puuid'] ?? ''}',
          name: '${p['gameName'] ?? ''}',
          tag: '${p['tagLine'] ?? ''}',
          rr: (p['rankedRating'] as num?)?.toInt() ?? 0,
          wins: (p['numberOfWins'] as num?)?.toInt() ?? 0,
          tier: (p['competitiveTier'] as num?)?.toInt() ?? 0,
          anonymized: p['IsAnonymized'] == true,
          card: '${p['PlayerCardID'] ?? ''}',
          title: '${p['TitleID'] ?? ''}',
        ),
    ];
    final th = <int, (int, int)>{};
    for (final e in ((j['tierDetails'] as Map?) ?? const {}).entries) {
      final d = e.value;
      if (d is Map) th[int.tryParse('${e.key}') ?? 0] = ((d['rankedRatingThreshold'] as num?)?.toInt() ?? 0, (d['startingIndex'] as num?)?.toInt() ?? 0);
    }
    return Leaderboard(entries: entries, thresholds: th, total: (j['totalPlayers'] as num?)?.toInt() ?? entries.length);
  }

  /// Agent mastery for every agent you played (Riot's "bloomline").
  Future<List<MasteryAgent>> mastery(RiotAccount a, {String? puuid}) async {
    final j = await c.getOrNull(a, '${a.pd}/bloomline/v0/players/${puuid ?? a.puuid}', 'agent mastery');
    if (j is! Map) return const [];
    final out = <MasteryAgent>[];
    for (final b in (j['Bonsais'] as List? ?? const []).whereType<Map>()) {
      final f = (b['Flourish'] as Map?) ?? const {};
      out.add(MasteryAgent(
        agent: '${b['BonsaiID'] ?? ''}'.toLowerCase(),
        lifetime: (f['LongLevel'] as num?)?.toInt() ?? 0,
        act: (f['ShortLevel'] as num?)?.toInt() ?? 0,
        points: (f['Points'] as num?)?.toInt() ?? 0,
        lastAct: (f['LastShortLevel'] as num?)?.toInt() ?? (f['PreviousShortLevel'] as num?)?.toInt() ?? 0,
      ));
    }
    out.sort((x, y) => y.points.compareTo(x.points));
    return out;
  }

  /// What a match gave you: mastery points, XP and Kingdom Credits.
  Future<Map?> matchProgress(RiotAccount a, String matchId) async {
    final mastery = await c.getOrNull(a, '${a.pd}/bloomline/v0/players/${a.puuid}/matches/$matchId', 'match mastery').catchError((_) => null);
    final contracts = await c.getOrNull(a, '${a.pd}/contracts/v1/players/${a.puuid}/matches/$matchId', 'match progress').catchError((_) => null);
    if (mastery == null && contracts == null) return null;
    return {'mastery': mastery, 'contracts': contracts};
  }

  /// Your Premier team, its matches and crests, and whether you can play.
  Future<PremierInfo> premier(RiotAccount a) async {
    Future<dynamic> safe(String url) async {
      try {
        return await c.getOrNull(a, url, 'Premier');
      } catch (_) {
        return null;
      }
    }

    final results = await Future.wait([
      safe('${a.pd}/premier/v2/players/${a.puuid}'),
      safe('${a.pd}/premier/v1/player/eligibility'),
      safe('${a.pd}/premier/v2/players/${a.puuid}/crests'),
    ]);
    final player = results[0] is Map ? results[0] as Map : const {};
    final rosterId = '${player['rosterId'] ?? player['RosterID'] ?? ''}';
    Map? roster;
    var matches = <Map>[];
    if (rosterId.isNotEmpty && rosterId != '00000000-0000-0000-0000-000000000000') {
      final r = await Future.wait([safe('${a.pd}/premier/v2/rosters/$rosterId'), safe('${a.pd}/premier/v1/rosters/$rosterId/matchhistory')]);
      roster = r[0] is Map ? r[0] as Map : null;
      if (r[1] is Map) {
        final m = r[1] as Map;
        matches = [
          for (final k in const ['leagueMatchHistory', 'tournamentMatchHistory', 'scrimMatchHistory'])
            for (final x in (m[k] as List? ?? const []).whereType<Map>()) {...x, 'kind': k.replaceAll('MatchHistory', '')},
        ]..sort((x, y) => '${y['startTime']}'.compareTo('${x['startTime']}'));
      }
    }
    return PremierInfo(raw: player, roster: roster, eligibility: results[1] is Map ? results[1] as Map : null, matches: matches,
        crests: results[2] is Map ? results[2] as Map : null);
  }

  /// Names for players (Riot IDs).
  Future<Map<String, (String, String)>> names(RiotAccount a, List<String> puuids) async {
    if (puuids.isEmpty) return const {};
    final j = await c.putJson(a, '${a.pd}/name-service/v2/players', 'names', puuids);
    return {
      for (final p in (j as List? ?? const []).whereType<Map>()) '${p['Subject']}': ('${p['GameName'] ?? ''}', '${p['TagLine'] ?? ''}'),
    };
  }

  /// A player's recent match ids.
  Future<List<String>> matchIds(RiotAccount a, String puuid, {int count = 10, String queue = ''}) async {
    final j = await c.getJson(a,
        '${a.pd}/match-history/v1/history/$puuid?startIndex=0&endIndex=$count${queue.isEmpty ? '' : '&queue=$queue'}', 'match history') as Map;
    return [for (final h in (j['History'] as List? ?? const []).whereType<Map>()) '${h['MatchID']}'];
  }
}
