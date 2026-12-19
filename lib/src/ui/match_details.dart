// Match Details (4.0): the whole match on one screen — Teams, Scoreboard,
// Rounds (with a kill-by-kill viewer on the minimap) and Progress (XP, Kingdom
// Credits, mastery) — plus a share card and every player's profile.
import 'package:flutter/material.dart';

import '../data/discover_data.dart';
import '../riot/riot_client.dart';
import '../riot/riot_profile.dart';
import 'match_screen.dart' show queueName, kPartyColors;
import 'net_image.dart';
import 'player_profile.dart';
import 'profile_tools.dart' show RankBadge, rankName, profileApi;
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
        final head = ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(
            height: 150,
            child: Stack(fit: StackFit.expand, children: [
              if (map != null) webImage(map.splash.isNotEmpty ? map.splash : map.listImage, fit: BoxFit.cover),
              const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x22000000), Color(0xDD000000)]))),
              Positioned(
                left: 14,
                right: 14,
                bottom: 12,
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(map?.name ?? 'Match', style: VText.d(24, weight: FontWeight.w900)),
                      Text('${_title(queueName(m.queue))} · ${(m.lengthMs / 60000).round()}min', style: VText.b(12, color: VColors.text)),
                    ]),
                  ),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text.rich(TextSpan(children: [
                      TextSpan(text: '$my - $other ', style: VText.d(22, weight: FontWeight.w900)),
                      TextSpan(text: won == true ? 'Victory' : won == false ? 'Defeat' : 'Draw', style: VText.b(13, weight: FontWeight.w800, color: won == true ? VColors.green : won == false ? VColors.red : VColors.muted)),
                    ])),
                    Text('${when.day}/${when.month}/${when.year}, ${TimeOfDay.fromDateTime(when).format(context)}', style: VText.b(11, color: VColors.text)),
                  ]),
                ]),
              ),
            ]),
          ),
        );
        final tabs = Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(color: VColors.panel, borderRadius: BorderRadius.circular(30)),
          child: Row(children: [
            for (final t in const [('teams', 'Teams'), ('scoreboard', 'Scoreboard'), ('rounds', 'Rounds'), ('progress', 'Progress')])
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(30),
                  onTap: () => setState(() => tab = t.$1),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(color: tab == t.$1 ? VColors.red : Colors.transparent, borderRadius: BorderRadius.circular(30)),
                    alignment: Alignment.center,
                    child: FittedBox(child: Text(t.$2, style: VText.b(13, weight: FontWeight.w700))),
                  ),
                ),
              ),
          ]),
        );
        Widget body;
        switch (tab) {
          case 'teams':
            body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Your Team', style: VText.d(20, weight: FontWeight.w900)),
              const SizedBox(height: 6),
              for (final r in rows.where((r) => r.p.team == myTeam)) _player(s, r, partyColor, true),
              const SizedBox(height: 12),
              Text('Enemy Team', style: VText.d(20, weight: FontWeight.w900)),
              const SizedBox(height: 6),
              for (final r in rows.where((r) => r.p.team != myTeam)) _player(s, r, partyColor, false),
            ]);
          case 'rounds':
            body = _rounds(s, m, myTeam);
          case 'progress':
            body = _progress(s, m);
          default:
            body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final r in rows) _player(s, r, partyColor, r.p.team == myTeam)]);
        }
        return Scaffold(
          appBar: AppBar(title: const Text('MATCH DETAILS'), actions: [
            IconButton(tooltip: 'Share this match', icon: const Icon(Icons.ios_share), onPressed: () => _share(context, s, m, map, mine, my, other, won)),
          ]),
          body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 60), children: [head, const SizedBox(height: 12), tabs, const SizedBox(height: 12), body]),
        );
      },
    );
  }

  static String _title(String s) => s.isEmpty ? s : s[0] + s.substring(1).toLowerCase();

  Widget _player(AppScope s, BoardRow r, Map<String, Color> party, bool ally) {
    final p = r.p;
    final ag = DiscoverData.instance.agent(p.agent);
    final isOpen = open.contains(p.puuid);
    final pc = party[p.party];
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Container(
        decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 8)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          InkWell(
            onTap: () => setState(() => isOpen ? open.remove(p.puuid) : open.add(p.puuid)),
            child: IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Container(width: 4, color: ally ? VColors.green : VColors.red),
                const SizedBox(width: 8),
                Center(child: SizedBox(width: 38, height: 38, child: ag == null ? const Icon(Icons.person) : webImage(ag.icon))),
                const SizedBox(width: 6),
                Center(child: RankBadge(tier: p.tier, size: 22, label: false)),
                const SizedBox(width: 8),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                      Row(children: [
                        Flexible(child: Text(p.name.isEmpty ? 'Player' : p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w800))),
                        if (pc != null) Padding(padding: const EdgeInsets.only(left: 4), child: Icon(Icons.group, size: 14, color: pc)),
                        if (p.puuid == me)
                          Container(
                            margin: const EdgeInsets.only(left: 4),
                            padding: const EdgeInsets.symmetric(horizontal: 5),
                            decoration: BoxDecoration(color: VColors.red, borderRadius: BorderRadius.circular(8)),
                            child: Text('YOU', style: VText.m(8, color: Colors.white, spacing: 0.5)),
                          ),
                      ]),
                      Text('${ag?.name ?? 'Agent'} · ${rankName(s, p.tier)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(11, color: VColors.muted)),
                    ]),
                  ),
                ),
                _num('${p.acs.round()}', 'ACS'),
                _num('${p.kills}/${p.deaths}/${p.assists}', 'K/D/A', w: 64),
                _num(r.hs == null ? '—' : '${(r.hs! * 100).round()}%', 'HS'),
                Icon(isOpen ? Icons.expand_less : Icons.expand_more, color: VColors.muted),
                const SizedBox(width: 4),
              ]),
            ),
          ),
          if (isOpen) _PlayerMore(player: p, level: r.level),
        ]),
      ),
    );
  }

  Widget _num(String v, String label, {double w = 44}) => SizedBox(
        width: w,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          FittedBox(child: Text(v, style: VText.d(14, weight: FontWeight.w900))),
          Text(label, style: VText.m(7)),
        ]),
      );

  Widget _rounds(AppScope s, MatchDetail m, String myTeam) {
    final kills = killsOf(m);
    final names = {for (final p in m.players) p.puuid: p};
    final rounds = (m.raw['roundResults'] as List? ?? const []).whereType<Map>().toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final r in rounds)
        Builder(builder: (_) {
          final n = (r['roundNum'] as num?)?.toInt() ?? 0;
          final won = '${r['winningTeam']}' == myTeam;
          final ks = kills.where((k) => k.round == n).toList();
          final isOpen = openRounds.contains(n);
          return Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Panel(
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                InkWell(
                  onTap: () => setState(() => isOpen ? openRounds.remove(n) : openRounds.add(n)),
                  child: Row(children: [
                    Icon(Icons.circle, size: 10, color: won ? VColors.green : VColors.red),
                    const SizedBox(width: 8),
                    Text('Round ${n + 1}', style: VText.b(14, weight: FontWeight.w800)),
                    const SizedBox(width: 6),
                    Text(_result('${r['roundResult'] ?? ''}'), style: VText.b(11, color: VColors.muted)),
                    const Spacer(),
                    Text('${ks.length} kill${ks.length == 1 ? '' : 's'}', style: VText.b(12, color: VColors.muted)),
                    Icon(isOpen ? Icons.expand_less : Icons.expand_more, color: VColors.muted),
                  ]),
                ),
                if (isOpen) ...[
                  for (final k in ks)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(children: [
                        Container(width: 3, height: 22, color: names[k.killer]?.team == myTeam ? VColors.green : VColors.red),
                        const SizedBox(width: 6),
                        Expanded(child: Text(names[k.killer]?.name ?? '—', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w700))),
                        SizedBox(
                          width: 60,
                          height: 20,
                          child: weaponIcon(k.weapon).isEmpty ? Center(child: Text(weaponLabel(k.weapon, k.type), style: VText.m(8))) : webImage(weaponIcon(k.weapon), fit: BoxFit.contain),
                        ),
                        Container(width: 3, height: 22, margin: const EdgeInsets.only(left: 6), color: names[k.victim]?.team == myTeam ? VColors.green : VColors.red),
                        const SizedBox(width: 6),
                        Expanded(child: Text(names[k.victim]?.name ?? '—', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w700))),
                      ]),
                    ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: ks.isEmpty ? null : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => RoundViewer(match: m, round: n, kills: ks, me: me))),
                    child: const Text('OPEN ROUND'),
                  ),
                ],
              ]),
            ),
          );
        }),
      if (rounds.isEmpty) const Muted('This mode has no rounds.'),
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
    if (a == null || m.player(a.puuid) == null) return const Panel(child: Muted('Progress is only shown for your own matches.'));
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
    if (p.isEmpty) return const Panel(child: Muted('Riot has no progress for this match.'));
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('$xpTotal XP', style: VText.d(24, weight: FontWeight.w900)), Text('XP earned', style: VText.b(12, color: VColors.muted))])),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [Text('$kcTotal KC', style: VText.d(20, weight: FontWeight.w900, color: VColors.gold)), Text('Kingdom Credits', style: VText.b(12, color: VColors.muted))]),
        ]),
        const Divider(height: 22),
        for (final e in [('Match played', n(xp, 'GamePlayed')), ('Match won', n(xp, 'GameWon')), ('Rounds played', n(xp, 'RoundPlayed')), ('Rounds won', n(xp, 'RoundWon'))])
          if (e.$2 > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(children: [Expanded(child: Text(e.$1, style: VText.b(13))), Text('+${e.$2}', style: VText.b(13, weight: FontWeight.w800))]),
            ),
        if (mp != null) ...[
          const Divider(height: 22),
          Row(children: [
            if (ag != null) SizedBox(width: 30, height: 30, child: webImage(ag.icon)),
            const SizedBox(width: 8),
            Expanded(child: Text('${ag?.name ?? 'Agent'} mastery', style: VText.b(14, weight: FontWeight.w800))),
            Text('+$mp MP', style: VText.b(14, weight: FontWeight.w800, color: VColors.violet)),
          ]),
          if (delta['ShortLevelAfter'] != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('Act level ${delta['ShortLevelBefore'] ?? '?'} → ${delta['ShortLevelAfter']} · Lifetime level ${delta['LongLevelBefore'] ?? '?'} → ${delta['LongLevelAfter']}',
                  style: VText.b(12, color: VColors.muted)),
            ),
        ],
      ]),
    );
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
            Expanded(child: FilledButton.icon(onPressed: () => pictureAction(_card, name: 'VALOWISH-match-${m.id.substring(0, 8)}', action: 'share', text: 'My ${map?.name ?? ''} match on VALOWISH'), icon: const Icon(Icons.ios_share), label: const Text('SHARE'))),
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
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Container(
        width: 360,
        color: VColors.bg,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            height: 300,
            child: Stack(fit: StackFit.expand, children: [
              if (map != null) webImage(map!.splash.isNotEmpty ? map!.splash : map!.listImage, fit: BoxFit.cover),
              const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xF0080B10)]))),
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
                      Text(won == true ? 'VICTORY' : won == false ? 'DEFEAT' : 'DRAW', style: VText.m(10, color: won == true ? VColors.green : won == false ? VColors.red : VColors.muted)),
                    ]),
                  ]),
                ]),
              ),
            ]),
          ),
          Container(
            margin: const EdgeInsets.fromLTRB(18, 0, 18, 12),
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(color: VColors.panel, borderRadius: BorderRadius.circular(12)),
            child: Row(children: [n(kda, 'K/D/A'), n(kd, 'K/D'), n(acs, 'ACS'), n(hs, 'HS')]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
            child: Row(children: [
              Image.asset('assets/branding/valowish-mark-256.png', width: 20, height: 20, errorBuilder: (_, __, ___) => const SizedBox()),
              const SizedBox(width: 6),
              Text('VALOWISH', style: VText.d(14, weight: FontWeight.w900)),
              const Spacer(),
              Text('BY ALEX GODLY', style: VText.m(9)),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// The expanded player row: rank now and peak, mastery, Open Profile.
class _PlayerMore extends StatefulWidget {
  const _PlayerMore({required this.player, required this.level});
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
    api.rankProfile(a, puuid: widget.player.puuid, currentAct: s.riot.act?.actId ?? '').then((r) {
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
              Text('Current Rank', style: VText.b(11, color: VColors.muted)),
              const SizedBox(height: 4),
              RankBadge(tier: rank?.tier ?? p.tier, rr: rank?.rr, size: 30),
            ]),
          ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Peak Rank', style: VText.b(11, color: VColors.muted)),
              const SizedBox(height: 4),
              rank == null ? const SizedBox(height: 30, child: Align(alignment: Alignment.centerLeft, child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)))) : RankBadge(tier: rank!.peakTier, size: 30),
            ]),
          ),
        ]),
        const Divider(height: 20),
        Text('AGENT MASTERY · ${(dd.agent(p.agent)?.name ?? 'AGENT').toUpperCase()}', style: VText.m(9)),
        const SizedBox(height: 4),
        Text(mastery == null ? 'Loading…' : here == null ? 'No Agent Mastery with ${dd.agent(p.agent)?.name ?? 'this agent'} yet' : 'Act level ${here.act} · Lifetime level ${here.lifetime} · ${here.points} MP',
            style: VText.b(12, color: VColors.muted)),
        if ((mastery ?? const []).isNotEmpty) ...[
          const SizedBox(height: 10),
          Text('TOP AGENT MASTERY', style: VText.m(9)),
          const SizedBox(height: 6),
          Row(children: [
            for (final m in mastery!.take(3))
              Expanded(
                child: Column(children: [
                  SizedBox(width: 44, height: 44, child: dd.agent(m.agent) == null ? const Icon(Icons.person) : ClipOval(child: webImage(dd.agent(m.agent)!.icon))),
                  Text(dd.agent(m.agent)?.name ?? 'Agent', style: VText.b(12, weight: FontWeight.w700)),
                  Text('Mastery ${m.lifetime}', style: VText.b(11, color: VColors.muted)),
                ]),
              ),
          ]),
        ],
        const SizedBox(height: 10),
        FilledButton.tonal(
          onPressed: () => openPlayerProfile(context, puuid: p.puuid, name: p.name, tag: p.tag, level: widget.level, agent: p.agent),
          child: const Text('OPEN PROFILE'),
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
      appBar: AppBar(title: Text('ROUND ${widget.round + 1}')),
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
                          child: Container(width: d.$3 * 2, height: d.$3 * 2, decoration: BoxDecoration(color: d.$2, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 1.5))),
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
      ..color = Colors.white.withValues(alpha: 0.8)
      ..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_LinePainter o) => o.a != a || o.b != b;
}
