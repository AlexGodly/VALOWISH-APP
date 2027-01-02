import 'package:flutter/material.dart';

import '../data/queues.dart';

import '../riot/riot_client.dart';
import 'battlepass_screen.dart' show Bar;
import 'theme.dart';
import 'player_profile.dart' show openPlayerProfile;
import 'riot_mark.dart' show VwLobby, VwMark;
import 'widgets.dart';
import 'net_image.dart';

/// Colors that mark players who queued together.
const List<Color> kPartyColors = [VColor(0xFFF2B33D), VColor(0xFF4FD1E8), VColor(0xFFB98CFF), VColor(0xFF3FD18B), VColor(0xFFFF7FBF), VColor(0xFFFF8A3D)];

String stackName(int n) => switch (n) { 2 => 'DUO', 3 => 'TRIO', 4 => '4-STACK', 5 => '5-STACK', _ => '$n-STACK' };

String queueName(String q) => Queues.instance.name(q).toUpperCase();

/// Rank and recent matches for the signed-in Riot account (Profile tab).
class RiotProfileSection extends StatelessWidget {
  const RiotProfileSection({super.key, this.rank = true, this.matches = true});
  final bool rank, matches;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final r = s.riot;
    final a = r.active!;
    if (r.rankInfo == null && !r.profileBusy && r.profileError == null && !a.needsSignIn) {
      WidgetsBinding.instance.addPostFrameCallback((_) => r.loadProfile(s.content));
    }
    final rank = r.profileFor == a.puuid ? r.rankInfo : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (r.profileError != null)
        Panel(accent: VColors.amber, padding: const EdgeInsets.all(12), child: Text(r.profileError!, style: VText.b(13, color: VColors.amber))),
      if (this.rank && rank != null) _RankCard(rank: rank),
      if (matches) ...[
      if (this.rank) const SizedBox(height: 18),
      Row(children: [
        Expanded(child: Text('Recent matches', style: VText.d(24, weight: FontWeight.w900))),
        if (r.profileBusy)
          const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
        else
          IconButton(tooltip: 'Reload', onPressed: () => r.loadProfile(s.content, force: true), icon: const Icon(Icons.refresh, color: VColors.muted)),
      ]),
      Text('Party markers show who queued together', style: VText.m(10)),
      const SizedBox(height: 8),
      if (r.matches.isEmpty && !r.profileBusy) const EmptyPlate('No recent matches.'),
      for (final m in r.matches) ...[
        _MatchRow(match: m, me: a.puuid),
        const SizedBox(height: 8),
      ],
      ],
    ]);
  }
}

class _RankCard extends StatelessWidget {
  const _RankCard({required this.rank});
  final RankInfo rank;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final cur = s.content.rank(rank.tier), peak = s.content.rank(rank.peakTier);
    final color = cur == null ? VColors.muted : Color(cur.color);
    final losses = rank.games - rank.wins;
    return Panel(
      tint: color,
      accent: color,
      padding: const EdgeInsets.all(16),
      child: Row(children: [
        SizedBox(width: 84, height: 84, child: cur == null || cur.icon.isEmpty ? const SizedBox.shrink() : webImage(cur.icon, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Current rank', style: VText.m(10)),
          Text((cur?.name ?? 'Unranked').toUpperCase(), style: VText.d(30, weight: FontWeight.w900, color: color == VColors.muted ? VColors.text : color)),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: Bar(rank.rr / 100, color)),
            const SizedBox(width: 8),
            Text('${rank.rr} RR', style: VText.d(16, weight: FontWeight.w800)),
            if (rank.lastChange != null) ...[
              const SizedBox(width: 6),
              Text('${rank.lastChange! >= 0 ? '+' : ''}${rank.lastChange}', style: VText.d(16, weight: FontWeight.w800, color: rank.lastChange! >= 0 ? VColors.green : VColors.red)),
            ],
          ]),
          const SizedBox(height: 8),
          Text([
            if (peak != null) 'PEAK ${peak.name.toUpperCase()}',
            if (rank.games > 0) 'THIS ACT ${rank.wins}W ${losses}L',
          ].join('  ·  '), style: VText.m(10)),
        ])),
      ]),
    );
  }
}

class _MatchRow extends StatelessWidget {
  const _MatchRow({required this.match, required this.me});
  final MatchDetail match;
  final String me;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = match.player(me);
    if (p == null) return const SizedBox.shrink();
    final map = s.content.named('maps', match.map);
    final agent = s.content.named('agents', p.agent);
    final won = match.teamWon[p.team] == true;
    final my = match.teamRounds[p.team] ?? 0;
    final other = match.teamRounds.entries.where((e) => e.key != p.team).fold<int>(0, (a, e) => e.value > a ? e.value : a);
    final draw = match.teamRounds.length > 1 && my == other && !won;
    final result = match.teamRounds.length < 2 ? '' : draw ? 'DRAW' : won ? 'VICTORY' : 'DEFEAT';
    final color = draw || result.isEmpty ? VColors.muted : won ? VColors.green : VColors.red;
    final parties = match.parties;
    final myParty = parties[p.party];
    final enemyStacks = parties.values.where((g) => g.first.team != p.team).map((g) => g.length).toList();
    final allyStacks = parties.values.where((g) => g.first.team == p.team && g != myParty).map((g) => g.length).toList();
    return Material(
      color: Colors.transparent,
      shape: cutShape(cut: 10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => MatchScreen(match: match, me: me))),
        child: Ink(
          height: 84,
          decoration: ShapeDecoration(
            shape: cutShape(cut: 10, side: BorderSide(color: color.withValues(alpha: 0.4))),
            image: map != null && map.icon.isNotEmpty ? DecorationImage(image: ResizeImage(NetworkImage(map.icon), width: 900, policy: ResizeImagePolicy.fit), fit: BoxFit.cover, opacity: 0.22) : null,
            gradient: LinearGradient(colors: [color.withValues(alpha: 0.22), VColors.panel2.withValues(alpha: 0.9)]),
          ),
          child: Row(children: [
            Container(width: 4, color: color),
            const SizedBox(width: 10),
            SizedBox(width: 48, height: 48, child: agent == null || agent.icon.isEmpty ? const SizedBox.shrink() : webImage(agent.icon, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
            const SizedBox(width: 10),
            Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text(result, style: VText.d(18, color: color, weight: FontWeight.w900)),
                if (result.isNotEmpty) const SizedBox(width: 8),
                Text((map?.name ?? 'Map').toUpperCase(), style: VText.d(18, weight: FontWeight.w800)),
              ]),
              Text('${queueName(match.queue)} · ${p.kills}/${p.deaths}/${p.assists} · ${p.acs.round()} ACS', style: VText.m(10, color: VColors.text)),
              const SizedBox(height: 4),
              Wrap(spacing: 4, runSpacing: 2, children: [
                if (myParty != null) Badge2('You · ${stackName(myParty.length)}', kPartyColors[0], small: true),
                for (final n in allyStacks) Badge2('Ally ${stackName(n)}', kPartyColors[1], small: true),
                for (final n in enemyStacks) Badge2('Enemy ${stackName(n)}', VColors.red, small: true),
              ]),
            ])),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Text(match.teamRounds.length < 2 ? '' : '$my-$other', style: VText.d(26, weight: FontWeight.w900, color: color)),
            ),
          ]),
        ),
      ),
    );
  }
}

/// One match: both teams, every player's stats and who queued with whom.
class MatchScreen extends StatelessWidget {
  const MatchScreen({super.key, required this.match, required this.me});
  final MatchDetail match;
  final String me;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = match.player(me);
    final map = s.content.named('maps', match.map);
    final parties = match.parties.entries.toList();
    final partyColor = <String, Color>{for (var i = 0; i < parties.length; i++) parties[i].key: kPartyColors[i % kPartyColors.length]};
    final teams = match.teamRounds.keys.toList()..sort((a, b) => a == p?.team ? -1 : b == p?.team ? 1 : a.compareTo(b));
    if (teams.isEmpty) teams.add('');
    return Scaffold(
      appBar: AppBar(title: Text((map?.name ?? 'Match').toUpperCase())),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
        if (map != null && map.extra.isNotEmpty)
          ClipPath(
            clipper: ShapeBorderClipper(shape: cutShape(cut: 14)),
            child: SizedBox(height: 140, child: webImage(map.extra, fit: BoxFit.cover, cacheWidth: 900, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
          ),
        const SizedBox(height: 12),
        Text('${queueName(match.queue)} · ${match.start.toLocal().toString().substring(0, 16)} · ${(match.lengthMs / 60000).round()} min', style: VText.m(11)),
        const SizedBox(height: 6),
        if (parties.isEmpty) const Muted('Everyone queued solo.') else Text('${parties.length} part${parties.length == 1 ? 'y' : 'ies'} in this match', style: VText.d(16, weight: FontWeight.w800)),
        const SizedBox(height: 12),
        VwLobby([for (final x in match.players) if (x.puuid != me && x.name.isNotEmpty) x.puuid]),
        for (final t in teams) ...[
          _TeamBlock(match: match, team: t, me: me, partyColor: partyColor, mine: t == p?.team),
          const SizedBox(height: 14),
        ],
      ]),
    );
  }
}

class _TeamBlock extends StatelessWidget {
  const _TeamBlock({required this.match, required this.team, required this.me, required this.partyColor, required this.mine});
  final MatchDetail match;
  final String team, me;
  final Map<String, Color> partyColor;
  final bool mine;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final players = match.players.where((x) => team.isEmpty || x.team == team).toList()..sort((a, b) => b.score.compareTo(a.score));
    final won = match.teamWon[team] == true;
    final color = mine ? VColors.green : VColors.red;
    return Panel(
      accent: color,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(mine ? 'Your team' : 'Enemy team', style: VText.d(18, weight: FontWeight.w900, color: color)),
          const Spacer(),
          if (team.isNotEmpty) Text('${match.teamRounds[team] ?? 0} rounds${won ? ' · won' : ''}', style: VText.m(11)),
        ]),
        const SizedBox(height: 6),
        for (final pl in players)
          InkWell(
            onTap: pl.name.isEmpty || pl.puuid == me ? null : () => openPlayerProfile(context, puuid: pl.puuid, name: pl.name, tag: pl.tag, agent: pl.agent),
            child: Container(
            margin: const EdgeInsets.only(bottom: 4),
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
            color: pl.puuid == me ? VColors.red.withValues(alpha: 0.10) : Colors.transparent,
            child: Row(children: [
              Container(width: 4, height: 30, color: partyColor[pl.party] ?? Colors.transparent),
              const SizedBox(width: 8),
              SizedBox(width: 30, height: 30, child: Builder(builder: (_) {
                final ag = s.content.named('agents', pl.agent);
                return ag == null || ag.icon.isEmpty ? const SizedBox.shrink() : webImage(ag.icon, errorBuilder: (_, __, ___) => const SizedBox.shrink());
              })),
              const SizedBox(width: 8),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(pl.name.isEmpty ? 'Hidden player' : pl.riotId, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w600)),
                if (partyColor[pl.party] != null)
                  Text('Party · ${stackName(match.parties[pl.party]!.length)}', style: VText.m(9, color: partyColor[pl.party]!)),
              ])),
              if (pl.puuid != me && pl.name.isNotEmpty) VwMark(pl.puuid, size: 28),
              if (pl.tier > 2)
                SizedBox(width: 24, height: 24, child: Builder(builder: (_) {
                  final rk = s.content.rank(pl.tier);
                  return rk == null || rk.icon.isEmpty ? const SizedBox.shrink() : webImage(rk.icon, errorBuilder: (_, __, ___) => const SizedBox.shrink());
                })),
              const SizedBox(width: 8),
              SizedBox(width: 64, child: Text('${pl.kills}/${pl.deaths}/${pl.assists}', textAlign: TextAlign.right, style: VText.d(15, weight: FontWeight.w700))),
              SizedBox(width: 44, child: Text('${pl.acs.round()}', textAlign: TextAlign.right, style: VText.m(11))),
            ]),
          )),
      ]),
    );
  }
}
