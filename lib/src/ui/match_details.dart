// Match Details (4.0): the whole match on one screen — Teams, Scoreboard,
// Rounds (with a kill-by-kill viewer on the minimap) and Progress (XP, Kingdom
// Credits, mastery) — plus a share card and every player's profile.
import 'package:flutter/material.dart';

import '../data/discover_data.dart';
import '../riot/riot_client.dart';
import '../riot/riot_profile.dart';
import 'match_screen.dart' show queueName, kPartyColors;
import 'card_deck.dart' show DeckTitle;
import 'card_shop.dart' show pagePad;
import 'net_image.dart';
import 'riot_ui.dart';
import 'profile_parts.dart' show ProfileEmpty, ProfileRows, ProfileTabs, ProfileTile, ProgressLine, TileGrid;
import 'player_profile.dart';
import 'riot_mark.dart' show VwLobby, VwMark;
import 'profile_tools.dart' show RankBadge, RankCache, RankPair, rankName, profileApi;
import 'store_image.dart' show pictureAction;
import 'theme.dart';
import 'widgets.dart';

Future<void> openMatchDetails(BuildContext context, MatchDetail m, {String? me}) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => MatchDetailsScreen(match: m, me: me)));

/// Per-player numbers the scoreboard needs (HS% from the damage events).
class BoardRow {
  BoardRow(this.p, {required this.hs, required this.level, required this.card});
  final MatchPlayer p;
  final double? hs;
  final int level;
  final String card;
}

List<BoardRow> boardRows(MatchDetail m) {
  final head = <String, int>{}, all = <String, int>{};
  for (final r in (m.raw['roundResults'] as List? ?? const []).whereType<Map>()) {
    for (final ps in (r['playerStats'] as List? ?? const []).whereType<Map>()) {
      final who = '${ps['subject']}';
      for (final d in (ps['damage'] as List? ?? const []).whereType<Map>()) {
        final h = (d['headshots'] as num?)?.toInt() ?? 0, b = (d['bodyshots'] as num?)?.toInt() ?? 0, l = (d['legshots'] as num?)?.toInt() ?? 0;
        head[who] = (head[who] ?? 0) + h;
        all[who] = (all[who] ?? 0) + h + b + l;
      }
    }
  }
  final raw = {for (final p in (m.raw['players'] as List? ?? const []).whereType<Map>()) '${p['subject']}': p};
  return [
    for (final p in m.players)
      BoardRow(p,
          hs: (all[p.puuid] ?? 0) == 0 ? null : head[p.puuid]! / all[p.puuid]!,
          level: (raw[p.puuid]?['accountLevel'] as num?)?.toInt() ?? 0,
          card: '${raw[p.puuid]?['playerCard'] ?? ''}'),
  ]..sort((a, b) => b.p.acs.compareTo(a.p.acs));
}

/// One kill, with where everyone stood.
class KillEvent {
  KillEvent({required this.round, required this.time, required this.killer, required this.victim, required this.weapon, required this.type,
      required this.victimAt, required this.positions});
  final int round, time;
  final String killer, victim, weapon, type;
  final Offset? victimAt;
  /// puuid → game position when the kill happened.
  final Map<String, Offset> positions;
}

List<KillEvent> killsOf(MatchDetail m) {
  final out = <KillEvent>[];
  final top = (m.raw['kills'] as List? ?? const []).whereType<Map>().toList();
  Offset? pos(dynamic l) => l is Map && l['x'] is num ? Offset((l['x'] as num).toDouble(), (l['y'] as num).toDouble()) : null;
  KillEvent make(Map k, int round) => KillEvent(
        round: round,
        time: ((k['roundTime'] ?? k['timeSinceRoundStartMillis']) as num?)?.toInt() ?? 0,
        killer: '${k['killer'] ?? ''}',
        victim: '${k['victim'] ?? ''}',
        weapon: '${(k['finishingDamage'] as Map?)?['damageItem'] ?? ''}'.toLowerCase(),
        type: '${(k['finishingDamage'] as Map?)?['damageType'] ?? ''}',
        victimAt: pos(k['victimLocation']),
        positions: {
          for (final pl in (k['playerLocations'] as List? ?? const []).whereType<Map>())
            if (pos(pl['location']) != null) '${pl['subject']}': pos(pl['location'])!,
        },
      );
  if (top.isNotEmpty) {
    for (final k in top) {
      out.add(make(k, (k['round'] as num?)?.toInt() ?? 0));
    }
  } else {
    for (final r in (m.raw['roundResults'] as List? ?? const []).whereType<Map>()) {
      final n = (r['roundNum'] as num?)?.toInt() ?? 0;
      for (final ps in (r['playerStats'] as List? ?? const []).whereType<Map>()) {
        for (final k in (ps['kills'] as List? ?? const []).whereType<Map>()) {
          out.add(make(k, n));
        }
      }
    }
  }
  out.sort((a, b) => a.round != b.round ? a.round.compareTo(b.round) : a.time.compareTo(b.time));
  return out;
}

String weaponLabel(String id, String type) {
  if (type == 'Ability') return 'Ability';
  if (type == 'Bomb') return 'Spike';
  if (type == 'Fall') return 'Fall';
  for (final w in DiscoverData.instance.weapons) {
    if (w.id.toLowerCase() == id) return w.name;
  }
  return type == 'Melee' ? 'Melee' : 'Weapon';
}

String weaponIcon(String id) {
  for (final w in DiscoverData.instance.weapons) {
    if (w.id.toLowerCase() == id) return w.icon;
  }
  return '';
}

class MatchDetailsScreen extends StatefulWidget {
  const MatchDetailsScreen({super.key, required this.match, this.me});
  final MatchDetail match;
  final String? me;
  @override
  State<MatchDetailsScreen> createState() => _MatchDetailsScreenState();
}

class _MatchDetailsScreenState extends State<MatchDetailsScreen> {
  String tab = 'scoreboard';
  final Set<String> open = {};
  final Set<int> openRounds = {};
  Map? progress;
  bool progressAsked = false;
  final GlobalKey _card = GlobalKey();

  @override
  void initState() {
    super.initState();
    final dd = DiscoverData.instance;
    dd.ensureAgents();
    dd.ensureMaps();
    dd.ensureWeapons();
  }

  String get me => widget.me ?? AppScope.of(context).riot.active?.puuid ?? '';

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: DiscoverData.instance,
      builder: (context, _) {
        final s = AppScope.of(context);
        final m = widget.match;
        final dd = DiscoverData.instance;
        final map = dd.mapByUrl(m.map);
        final mine = m.player(me);
        final myTeam = mine?.team ?? (m.teamRounds.keys.isEmpty ? '' : m.teamRounds.keys.first);
        final my = m.teamRounds[myTeam] ?? 0;
        final other = m.teamRounds.entries.where((e) => e.key != myTeam).fold<int>(0, (x, e) => e.value > x ? e.value : x);
        final won = m.teamWon[myTeam];
        final rows = boardRows(m);
        final parties = m.parties;
        final partyColor = <String, Color>{for (final (i, k) in parties.keys.indexed) k: kPartyColors[i % kPartyColors.length]};
        final when = m.start.toLocal();
        final res = won == true ? ('Victory', VColors.green) : won == false ? ('Defeat', VColors.red) : ('Draw', VColors.muted);
        final rounds = m.teamRounds.length > 1;
        final head = MatchHero(
          map: map?.name ?? 'Match',
          image: map == null ? '' : (map.splash.isNotEmpty ? map.splash : map.listImage),
          sub: '${niceQueue(m.queue)}, ${(m.lengthMs / 60000).round()} minutes\n${when.day}/${when.month}/${when.year}, ${TimeOfDay.fromDateTime(when).format(context)}',
          result: won == null && !rounds ? '' : res.$1,
          resultColor: res.$2,
          score: rounds ? (my, other) : null,
        );
        final at = rows.indexWhere((r) => r.p.puuid == me);
        final tabs = ProfileTabs(
          const [('scoreboard', 'Scoreboard', Icons.leaderboard_outlined), ('teams', 'Teams', Icons.groups_outlined), ('rounds', 'Rounds', Icons.timeline), ('progress', 'Progress', Icons.trending_up)],
          value: tab,
          onChanged: (v) => setState(() => tab = v),
        );
        Widget team(String title, bool mine) {
          final l = [for (final r in rows) if ((r.p.team == myTeam) == mine) r];
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TeamHead(title, color: mine ? VColors.green : VColors.red, tiers: [for (final r in l) r.p.tier], sub: rounds ? '${mine ? my : other} rounds won' : ''),
            for (final r in l) _player(s, r, partyColor, mine),
          ]);
        }

        Widget body;
        switch (tab) {
          case 'teams':
            body = TeamsSideBySide([team('YOUR TEAM', true), team('ENEMY TEAM', false)], from: 1100);
          case 'rounds':
            body = _rounds(s, m, myTeam);
          case 'progress':
            body = _progress(s, m);
          default:
            body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final r in rows) _player(s, r, partyColor, r.p.team == myTeam)]);
        }
        return Scaffold(
          appBar: AppBar(title: const Text('Match details'), actions: [
            IconButton(tooltip: 'Share this match', icon: const Icon(Icons.ios_share), onPressed: () => _share(context, s, m, map, mine, my, other, won)),
          ]),
          body: ListView(padding: pagePad(context, top: 8, bottom: 60), children: [head, const SizedBox(height: 12), if (at >= 0) ...[_mine(rows, at), const SizedBox(height: 12)], VwLobby([for (final p in m.players) if (p.puuid != me && p.name.isNotEmpty) p.puuid]), tabs, const SizedBox(height: 12), body]),
        );
      },
    );
  }

  /// Your numbers in this match.
  Widget _mine(List<BoardRow> rows, int at) {
    final r = rows[at], p = r.p, kd = p.deaths == 0 ? p.kills.toDouble() : p.kills / p.deaths;
    return TileGrid([
      ProfileTile('Kills, deaths, assists', ProfileTile.number('${p.kills} / ${p.deaths} / ${p.assists}'), icon: Icons.gps_fixed, color: VColors.red),
      ProfileTile('K/D', ProfileTile.number(kd.toStringAsFixed(2)), icon: Icons.balance, color: kd >= 1 ? VColors.green : VColors.amber),
      ProfileTile('Combat score', ProfileTile.number('${p.acs.round()}'), icon: Icons.bolt, color: VColors.gold),
      ProfileTile('Headshots', ProfileTile.number(r.hs == null ? '–' : '${(r.hs! * 100).round()}%'), icon: Icons.adjust, color: VColors.violet),
      ProfileTile('Place', ProfileTile.number('${at + 1} of ${rows.length}'), icon: Icons.emoji_events_outlined, color: const VColor(0xFF4FB8E8)),
    ], phone: 2, tablet: 5, wide: 5);
  }

  Widget _player(AppScope s, BoardRow r, Map<String, Color> party, bool ally) {
    final p = r.p;
    final ag = DiscoverData.instance.agent(p.agent);
    final isOpen = open.contains(p.puuid);
    final pc = party[p.party], mine = p.puuid == me, narrow = MediaQuery.sizeOf(context).width < 600;
    final n = widget.match.parties[p.party]?.length ?? 0;
    return PlayerPlate(
      dense: narrow,
      agent: p.agent,
      name: p.name.isEmpty ? 'Player' : p.name,
      tag: narrow ? '' : p.tag,
      me: mine,
      side: ally ? VColors.green : VColors.red,
      party: pc,
      // Their rank in this match; the icons show their rank now.
      sub: '${ag?.name ?? 'Agent'}${p.tier >= 3 ? ', ${rankName(s, p.tier)} then' : ''}',
      tags: [
        if (mine && s.data.riotProfiles.containsKey(me)) const PlayerTag('You', VColors.gold),
        if (pc != null && n > 1) PlayerTag(_stack(n), pc, icon: Icons.group),
      ],
      onTap: () => setState(() => isOpen ? open.remove(p.puuid) : open.add(p.puuid)),
      end: [
        if (!s.data.riotProfiles.containsKey(p.puuid) && p.name.isNotEmpty) VwMark(p.puuid, size: 32, pad: const EdgeInsets.only(right: 5)),
        RankPair(puuid: p.puuid, fallbackTier: p.tier, size: narrow ? 26 : 32, names: false, peak: !narrow),
        const SizedBox(width: 4),
        PlateNumber('${p.acs.round()}', 'ACS', width: narrow ? 42 : 58, color: VColors.gold),
        PlateNumber('${p.kills}/${p.deaths}/${p.assists}', 'K/D/A', width: narrow ? 62 : 82),
        if (!narrow) PlateNumber(r.hs == null ? '–' : '${(r.hs! * 100).round()}%', 'Headshots', width: 74),
        Icon(isOpen ? Icons.expand_less : Icons.expand_more, color: VColors.muted, size: 21),
      ],
      below: isOpen ? _PlayerMore(player: p, level: r.level, hs: narrow ? r.hs : null) : null,
    );
  }

  static String _stack(int n) => switch (n) { 2 => 'Duo', 3 => 'Trio', _ => 'Party of $n' };

  Widget _rounds(AppScope s, MatchDetail m, String myTeam) {
    final kills = killsOf(m);
    final names = {for (final p in m.players) p.puuid: p};
    final rounds = (m.raw['roundResults'] as List? ?? const []).whereType<Map>().toList();
    if (rounds.isEmpty) return const ProfileEmpty(Icons.timeline, 'No rounds', 'This mode is played without rounds.');
    IconData how(String r) => switch (r) { 'Bomb detonated' => Icons.local_fire_department, 'Bomb defused' => Icons.handyman_outlined, 'Round timer expired' => Icons.timer_outlined, _ => Icons.gps_fixed };
    bool wonBy(Map r) => '${r['winningTeam']}' == myTeam;
    final first = {for (final k in kills.reversed) k.round: k};
    final opened = first.values.where((k) => names[k.killer]?.team == myTeam).length;
    var streak = 0, best = 0;
    for (final r in rounds) {
      streak = wonBy(r) ? streak + 1 : 0;
      if (streak > best) best = streak;
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TileGrid([
        ProfileTile('First kills', ProfileTile.number('$opened of ${first.length}'), icon: Icons.flash_on, color: VColors.gold, sub: 'rounds your team opened'),
        ProfileTile('Best run', ProfileTile.number('$best round${best == 1 ? '' : 's'}'), icon: Icons.local_fire_department, color: VColors.red, sub: 'won in a row'),
      ], phone: 2, tablet: 2, wide: 2),
      const SizedBox(height: 12),
      // Every round at a glance: green ones are yours.
      Container(
        padding: const EdgeInsets.all(12),
        decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 11, side: const BorderSide(color: VColors.line))),
        child: Wrap(spacing: 5, runSpacing: 5, children: [
          for (final r in rounds)
            Builder(builder: (_) {
              final n = (r['roundNum'] as num?)?.toInt() ?? 0, c = wonBy(r) ? VColors.green : VColors.red;
              return Tooltip(
                message: 'Round ${n + 1}: ${_result('${r['roundResult'] ?? ''}').toLowerCase()}',
                child: InkWell(
                  onTap: () => setState(() => openRounds.contains(n) ? openRounds.remove(n) : openRounds.add(n)),
                  child: Container(
                    width: 38,
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    decoration: ShapeDecoration(color: c.withValues(alpha: openRounds.contains(n) ? 0.5 : 0.18), shape: cutShape(cut: 5, side: BorderSide(color: c.withValues(alpha: 0.75)))),
                    child: Column(children: [Icon(how('${r['roundResult'] ?? ''}'), size: 16, color: c), const SizedBox(height: 2), Text('${n + 1}', style: VText.d(14, weight: FontWeight.w900))]),
                  ),
                ),
              );
            }),
        ]),
      ),
      const SizedBox(height: 14),
      for (final r in rounds)
        Builder(builder: (_) {
          final n = (r['roundNum'] as num?)?.toInt() ?? 0, won = wonBy(r), c = won ? VColors.green : VColors.red;
          final ks = kills.where((k) => k.round == n).toList();
          final isOpen = openRounds.contains(n);
          final me2 = ks.where((k) => k.killer == me).length;
          Widget who(String id) {
            final p = names[id], ag = DiscoverData.instance.agent(p?.agent ?? ''), team = p?.team == myTeam ? VColors.green : VColors.red;
            return Row(children: [
              Container(width: 4, height: 30, color: team),
              const SizedBox(width: 7),
              SizedBox(width: 30, height: 30, child: ag == null ? null : webImage(ag.icon)),
              const SizedBox(width: 8),
              Expanded(child: Text(p?.name.isNotEmpty == true ? p!.name : 'Player', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w800, color: id == me ? VColors.gold : VColors.text))),
            ]);
          }

          return Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: Material(
              color: Colors.transparent,
              shape: cutShape(cut: 11, side: BorderSide(color: c.withValues(alpha: 0.45))),
              clipBehavior: Clip.antiAlias,
              child: Ink(
                decoration: BoxDecoration(gradient: LinearGradient(colors: [Color.alphaBlend(c.withValues(alpha: 0.18), VColors.panel), VColors.panel], stops: const [0, 0.6])),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  InkWell(
                    onTap: () => setState(() => isOpen ? openRounds.remove(n) : openRounds.add(n)),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                      child: Row(children: [
                        Icon(how('${r['roundResult'] ?? ''}'), size: 21, color: c),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('Round ${n + 1}', style: VText.d(18, weight: FontWeight.w900)),
                            Text('${won ? 'Won' : 'Lost'}: ${_result('${r['roundResult'] ?? ''}').toLowerCase()}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, color: VColors.muted)),
                          ]),
                        ),
                        if (me2 > 0) PlayerTag('You: $me2', VColors.gold, icon: Icons.gps_fixed),
                        const SizedBox(width: 10),
                        Text('${ks.length} kill${ks.length == 1 ? '' : 's'}', style: VText.b(13.5, color: VColors.muted, weight: FontWeight.w700)),
                        Icon(isOpen ? Icons.expand_less : Icons.expand_more, color: VColors.muted),
                      ]),
                    ),
                  ),
                  if (isOpen)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 13),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        for (final k in ks)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 7),
                            child: Row(children: [
                              SizedBox(width: 38, child: Text('${k.time ~/ 60000}:${(k.time ~/ 1000 % 60).toString().padLeft(2, '0')}', style: VText.b(12.5, color: VColors.muted))),
                              Expanded(child: who(k.killer)),
                              Tooltip(
                                message: weaponLabel(k.weapon, k.type),
                                child: Container(
                                  width: 74,
                                  height: 26,
                                  margin: const EdgeInsets.symmetric(horizontal: 8),
                                  child: weaponIcon(k.weapon).isEmpty ? Center(child: Text(weaponLabel(k.weapon, k.type), style: VText.b(12, weight: FontWeight.w700))) : webImage(weaponIcon(k.weapon), fit: BoxFit.contain),
                                ),
                              ),
                              Expanded(child: who(k.victim)),
                            ]),
                          ),
                        const SizedBox(height: 3),
                        OutlinedButton.icon(
                          onPressed: ks.isEmpty ? null : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => RoundViewer(match: m, round: n, kills: ks, me: me))),
                          icon: const Icon(Icons.map_outlined, size: 18),
                          label: const Text('See it on the map'),
                        ),
                      ]),
                    ),
                ]),
              ),
            ),
          );
        }),
    ]);
  }

  static String _result(String r) => switch (r) {
        'Eliminated' => 'Elimination',
        'Bomb detonated' => 'Spike detonated',
        'Bomb defused' => 'Spike defused',
        'Round timer expired' => 'Time ran out',
        _ => r,
      };

  Widget _progress(AppScope s, MatchDetail m) {
    final a = s.riot.active;
    if (a == null || m.player(a.puuid) == null) return const ProfileEmpty(Icons.trending_up, 'Only for your own matches', 'Riot shows XP and mastery to the player who earned them.');
    if (!progressAsked) {
      progressAsked = true;
      profileApi(s).matchProgress(a, m.id).then((v) {
        if (mounted) setState(() => progress = v ?? const {});
      }).catchError((_) {
        if (mounted) setState(() => progress = const {});
      });
    }
    final p = progress;
    if (p == null) return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
    final c = (p['contracts'] as Map?) ?? const {};
    final xp = (c['XPGrants'] as Map?) ?? const {}, kc = (c['DoughGrants'] as Map?) ?? const {};
    int n(Map x, String k) => (x[k] as num?)?.toInt() ?? 0;
    final xpTotal = n(xp, 'GamePlayed') + n(xp, 'GameWon') + n(xp, 'RoundPlayed') + n(xp, 'RoundWon');
    final kcTotal = n(kc, 'GamePlayed') + n(kc, 'RoundPlayed') + n(kc, 'RoundWon');
    final mastery = (p['mastery'] as Map?) ?? const {};
    final delta = (mastery['Delta'] as Map?) ?? const {};
    final mp = ((delta['EarningsBreakdown'] as Map?)?['TotalMPGranted'] as num?)?.toInt();
    final ag = DiscoverData.instance.agent('${mastery['PlayedCharacter'] ?? ''}');
    if (p.isEmpty) return const ProfileEmpty(Icons.trending_up, 'Nothing here', 'Riot has no progress for this match.');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TileGrid([
        ProfileTile('XP earned', ProfileTile.number('$xpTotal'), icon: Icons.star_outline, color: VColors.green),
        ProfileTile('Kingdom Credits', ProfileTile.number('$kcTotal'), icon: Icons.toll, color: VColors.gold),
        if (mp != null) ProfileTile('${ag?.name ?? 'Agent'} mastery', ProfileTile.number('+$mp'), image: ag?.icon ?? '', icon: Icons.person_pin_outlined, color: VColors.violet, sub: 'mastery points'),
        if (delta['LongLevelAfter'] != null) ProfileTile('Lifetime level', ProfileTile.number('${delta['LongLevelBefore'] ?? '?'} → ${delta['LongLevelAfter']}'), icon: Icons.trending_up, color: const VColor(0xFF4FB8E8), sub: delta['ShortLevelAfter'] == null ? '' : 'this act ${delta['ShortLevelBefore'] ?? '?'} → ${delta['ShortLevelAfter']}'),
      ], phone: 2, tablet: 4, wide: 4),
      const SizedBox(height: 14),
      const DeckTitle('WHERE THE XP CAME FROM', icon: Icons.star_outline, color: VColors.green),
      ProfileRows([
        for (final e in [('Match played', n(xp, 'GamePlayed')), ('Match won', n(xp, 'GameWon')), ('Rounds played', n(xp, 'RoundPlayed')), ('Rounds won', n(xp, 'RoundWon'))])
          if (e.$2 > 0)
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [Expanded(child: Text(e.$1, style: VText.b(15, weight: FontWeight.w700))), Text('+${e.$2}', style: VText.d(18, weight: FontWeight.w900))]),
              const SizedBox(height: 7),
              ProgressLine(xpTotal == 0 ? 0 : e.$2 / xpTotal, color: VColors.green),
            ]),
      ]),
    ]);
  }

  Future<void> _share(BuildContext context, AppScope s, MatchDetail m, MapInfo? map, MatchPlayer? me, int my, int other, bool? won) async {
    if (me == null) {
      toast(context, 'Only your own matches can be shared as a card.');
      return;
    }
    final row = boardRows(m).firstWhere((r) => r.p.puuid == me.puuid);
    final ag = DiscoverData.instance.agent(me.agent);
    await showDialog<void>(
      context: context,
      builder: (c) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          RepaintBoundary(
            key: _card,
            child: MatchShareCard(map: map, queue: m.queue, start: m.start, agentName: ag?.name ?? '', agentIcon: ag?.icon ?? '', player: me.name, my: my, other: other, won: won,
                kda: '${me.kills}/${me.deaths}/${me.assists}', kd: me.deaths == 0 ? '${me.kills}' : (me.kills / me.deaths).toStringAsFixed(2), acs: '${me.acs.round()}',
                hs: row.hs == null ? '—' : '${(row.hs! * 100).round()}%'),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: FilledButton.icon(onPressed: () => pictureAction(_card, name: 'VALOWISH-match-${m.id.substring(0, 8)}', action: 'share', text: 'My ${map?.name ?? ''} match on VALOWISH'), icon: const Icon(Icons.ios_share), label: const Text('Share'))),
            const SizedBox(width: 8),
            IconButton.filledTonal(onPressed: () => pictureAction(_card, name: 'VALOWISH-match-${m.id.substring(0, 8)}', action: 'save'), icon: const Icon(Icons.download)),
            IconButton.filledTonal(onPressed: () => pictureAction(_card, name: 'VALOWISH-match-${m.id.substring(0, 8)}', action: 'copy'), icon: const Icon(Icons.copy)),
          ]),
        ]),
      ),
    );
  }
}

/// The match picture: map, mode, your agent, score and your numbers.
class MatchShareCard extends StatelessWidget {
  const MatchShareCard({super.key, required this.map, required this.queue, required this.start, required this.agentName, required this.agentIcon,
      required this.player, required this.my, required this.other, required this.won, required this.kda, required this.kd, required this.acs, required this.hs});
  final MapInfo? map;
  final String queue, agentName, agentIcon, player, kda, kd, acs, hs;
  final DateTime start;
  final int my, other;
  final bool? won;
  @override
  Widget build(BuildContext context) {
    final when = start.toLocal();
    Widget n(String v, String l) => Expanded(child: Column(children: [Text(v, style: VText.d(20, weight: FontWeight.w900)), Text(l, style: VText.m(9, color: VColors.text))]));
    return CutClip(
      cut: 16,
      child: Container(
        width: 360,
        color: VColors.bg,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            height: 300,
            child: Stack(fit: StackFit.expand, children: [
              if (map != null) webImage(map!.splash.isNotEmpty ? map!.splash : map!.listImage, fit: BoxFit.cover),
              const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [VColor(0x00000000), VColor(0xF0080B10)]))),
              Positioned(
                left: 18,
                right: 18,
                bottom: 14,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(map?.name ?? 'Match', style: VText.d(30, weight: FontWeight.w900)),
                  Text('${queueName(queue)} · ${when.day}/${when.month}/${when.year}', style: VText.b(12, color: VColors.text)),
                  const SizedBox(height: 12),
                  Row(children: [
                    if (agentIcon.isNotEmpty) ClipOval(child: SizedBox(width: 44, height: 44, child: webImage(agentIcon))),
                    const SizedBox(width: 10),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(player, style: VText.b(15, weight: FontWeight.w800)), Text(agentName, style: VText.b(12, color: VColors.muted))])),
                    Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text('$my - $other', style: VText.d(26, weight: FontWeight.w900)),
                      Text(won == true ? 'Victory' : won == false ? 'Defeat' : 'Draw', style: VText.m(10, color: won == true ? VColors.green : won == false ? VColors.red : VColors.muted)),
                    ]),
                  ]),
                ]),
              ),
            ]),
          ),
          Container(
            margin: const EdgeInsets.fromLTRB(18, 0, 18, 12),
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 10)),
            child: Row(children: [n(kda, 'K/D/A'), n(kd, 'K/D'), n(acs, 'ACS'), n(hs, 'HS')]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
            child: Row(children: [
              Image.asset('assets/branding/valowish-mark-256.png', width: 20, height: 20, errorBuilder: (_, __, ___) => const SizedBox()),
              const SizedBox(width: 6),
              Text('VALOWISH', style: VText.d(14, weight: FontWeight.w900)),
              const Spacer(),
              Text('By alex godly', style: VText.m(9)),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// The expanded player row: rank now and peak, mastery, Open Profile.
class _PlayerMore extends StatefulWidget {
  const _PlayerMore({required this.player, required this.level, this.hs});

  /// Shown here on phones, where the row has no room for it.
  final double? hs;
  final MatchPlayer player;
  final int level;
  @override
  State<_PlayerMore> createState() => _PlayerMoreState();
}

class _PlayerMoreState extends State<_PlayerMore> {
  RankProfile? rank;
  List<MasteryAgent>? mastery;
  bool asked = false;

  void _load(AppScope s) {
    asked = true;
    final a = s.riot.active;
    if (a == null) return;
    final api = profileApi(s);
    RankCache.of(s, widget.player.puuid).then((r) {
      if (mounted) setState(() => rank = r);
    }).catchError((_) {});
    api.mastery(a, puuid: widget.player.puuid).then((m) {
      if (mounted) setState(() => mastery = m);
    }).catchError((_) {
      if (mounted) setState(() => mastery = const []);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (!asked) _load(s);
    final dd = DiscoverData.instance;
    final p = widget.player;
    final here = mastery?.where((x) => x.agent == p.agent.toLowerCase()).firstOrNull;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Rank now', style: VText.b(13, color: VColors.muted)),
              const SizedBox(height: 4),
              RankBadge(tier: rank?.tier ?? p.tier, rr: rank?.rr, size: 34),
            ]),
          ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Peak', style: VText.b(13, color: VColors.muted)),
              const SizedBox(height: 4),
              rank == null ? const SizedBox(height: 30, child: Align(alignment: Alignment.centerLeft, child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)))) : RankBadge(tier: rank!.peakTier, size: 30),
            ]),
          ),
        ]),
        const Divider(height: 24),
        if (widget.hs != null) Padding(padding: const EdgeInsets.only(bottom: 9), child: Text('${(widget.hs! * 100).round()}% headshots', style: VText.b(14, weight: FontWeight.w700))),
        Text('${dd.agent(p.agent)?.name ?? 'Agent'} mastery', style: VText.b(14, weight: FontWeight.w800)),
        const SizedBox(height: 2),
        Text(mastery == null ? 'Loading…' : here == null ? 'No Agent Mastery with ${dd.agent(p.agent)?.name ?? 'this agent'} yet' : 'Level ${here.lifetime}, this act ${here.act}, ${here.points} points',
            style: VText.b(13.5, color: VColors.muted)),
        if ((mastery ?? const []).isNotEmpty) ...[
          const SizedBox(height: 10),
          Text('Their best agents', style: VText.b(14, weight: FontWeight.w800)),
          const SizedBox(height: 6),
          Row(children: [
            for (final m in mastery!.take(3))
              Expanded(
                child: Column(children: [
                  SizedBox(width: 44, height: 44, child: dd.agent(m.agent) == null ? const Icon(Icons.person) : ClipOval(child: webImage(dd.agent(m.agent)!.icon))),
                  Text(dd.agent(m.agent)?.name ?? 'Agent', style: VText.b(13.5, weight: FontWeight.w700)),
                  Text('Level ${m.lifetime}', style: VText.b(12.5, color: VColors.muted)),
                ]),
              ),
          ]),
        ],
        const SizedBox(height: 10),
        FilledButton.tonal(
          onPressed: () => openPlayerProfile(context, puuid: p.puuid, name: p.name, tag: p.tag, level: widget.level, agent: p.agent),
          child: const Text('Open profile'),
        ),
      ]),
    );
  }
}

/// Kill-by-kill: where the killer and the victim stood, the weapon and the time.
class RoundViewer extends StatefulWidget {
  const RoundViewer({super.key, required this.match, required this.round, required this.kills, required this.me});
  final MatchDetail match;
  final int round;
  final List<KillEvent> kills;
  final String me;
  @override
  State<RoundViewer> createState() => _RoundViewerState();
}

class _RoundViewerState extends State<RoundViewer> {
  int i = 0;
  @override
  Widget build(BuildContext context) {
    final m = widget.match;
    final k = widget.kills[i];
    final map = DiscoverData.instance.mapByUrl(m.map);
    final names = {for (final p in m.players) p.puuid: p};
    final myTeam = m.player(widget.me)?.team ?? '';
    final ag = DiscoverData.instance.agent;
    Color side(String puuid) => names[puuid]?.team == myTeam ? VColors.green : VColors.red;
    final killerAt = k.positions[k.killer];
    final secs = (k.time / 1000).round();
    Widget who(String puuid, String role) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(border: Border(left: BorderSide(color: side(puuid), width: 3))),
          child: Row(children: [
            SizedBox(width: 30, height: 30, child: ag(names[puuid]?.agent ?? '') == null ? const Icon(Icons.person) : webImage(ag(names[puuid]!.agent)!.icon)),
            const SizedBox(width: 10),
            Expanded(child: Text(names[puuid]?.name ?? 'Player', style: VText.b(14, weight: FontWeight.w800))),
            Text(role, style: VText.b(12, color: VColors.muted)),
          ]),
        );
    return Scaffold(
      appBar: AppBar(title: Text('Round ${widget.round + 1}')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
        AspectRatio(
          aspectRatio: 1,
          child: Panel(
            padding: const EdgeInsets.all(8),
            child: map == null || map.minimap.isEmpty
                ? const Center(child: Muted('Minimap not available'))
                : LayoutBuilder(builder: (context, box) {
                    Offset? at(Offset? g) {
                      final o = g == null ? null : map.toMinimap(g.dx, g.dy);
                      return o == null ? null : Offset(o.dx * box.maxWidth, o.dy * box.maxHeight);
                    }

                    final dots = <(Offset, Color, double)>[
                      for (final e in k.positions.entries)
                        if (e.key != k.killer && at(e.value) != null) (at(e.value)!, side(e.key).withValues(alpha: 0.45), 5),
                      if (at(killerAt) != null) (at(killerAt)!, side(k.killer), 8),
                      if (at(k.victimAt) != null) (at(k.victimAt)!, side(k.victim), 8),
                    ];
                    return Stack(children: [
                      Positioned.fill(child: webImage(map.minimap, fit: BoxFit.fill)),
                      if (at(killerAt) != null && at(k.victimAt) != null)
                        Positioned.fill(child: CustomPaint(painter: _LinePainter(at(killerAt)!, at(k.victimAt)!))),
                      for (final d in dots)
                        Positioned(
                          left: d.$1.dx - d.$3,
                          top: d.$1.dy - d.$3,
                          child: Container(width: d.$3 * 2, height: d.$3 * 2, decoration: BoxDecoration(color: d.$2, shape: BoxShape.circle, border: Border.all(color: VColors.white, width: 1.5))),
                        ),
                    ]);
                  }),
          ),
        ),
        const SizedBox(height: 10),
        Panel(
          padding: EdgeInsets.zero,
          child: Column(children: [
            who(k.killer, 'Killer'),
            const Divider(height: 1),
            who(k.victim, 'Victim'),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                SizedBox(width: 70, height: 26, child: weaponIcon(k.weapon).isEmpty ? const Icon(Icons.bolt) : webImage(weaponIcon(k.weapon), fit: BoxFit.contain)),
                const SizedBox(width: 10),
                Text(weaponLabel(k.weapon, k.type), style: VText.b(14, weight: FontWeight.w700)),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        Row(children: [
          IconButton.filledTonal(onPressed: i == 0 ? null : () => setState(() => i--), icon: const Icon(Icons.chevron_left)),
          Expanded(
            child: Column(children: [
              Text('Kill ${i + 1} of ${widget.kills.length}', style: VText.b(14, weight: FontWeight.w800)),
              Text('${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}', style: VText.b(12, color: VColors.muted)),
            ]),
          ),
          IconButton.filled(onPressed: i >= widget.kills.length - 1 ? null : () => setState(() => i++), icon: const Icon(Icons.chevron_right)),
        ]),
      ]),
    );
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter(this.a, this.b);
  final Offset a, b;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawLine(a, b, Paint()
      ..color = VColors.white.withValues(alpha: 0.8)
      ..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_LinePainter o) => o.a != a || o.b != b;
}
