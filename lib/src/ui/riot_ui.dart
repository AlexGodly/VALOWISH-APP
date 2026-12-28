// VALOWISH 39.0: what the match pages share, in the look of the profiles: the
// top of a match, a team's title, a player's row, and a finished match as a tile.
import 'package:flutter/material.dart';

import '../data/discover_data.dart';
import '../riot/riot_client.dart';
import 'match_screen.dart' show queueName;
import 'net_image.dart';
import 'profile_tools.dart' show rankName;
import 'theme.dart';
import 'widgets.dart';

/// "SWIFTPLAY" as it reads in a sentence.
String niceQueue(String q) {
  final n = queueName(q);
  return n.isEmpty ? n : n[0].toUpperCase() + n.substring(1).toLowerCase();
}

/// Kills, deaths, headshots and score of one player over matches.
class PlayerForm {
  PlayerForm._(this.games, this.wins, this.decided, this.kd, this.acs, this.hs, this.kills, this.agents);
  final int games, wins, decided, acs, kills;
  final double kd;
  final double? hs;

  /// Agent ids, most played first.
  final List<(String, int)> agents;

  static PlayerForm of(Iterable<MatchDetail> l, String puuid) {
    var games = 0, wins = 0, decided = 0, k = 0, d = 0, score = 0, rounds = 0, head = 0, hits = 0;
    final ag = <String, int>{};
    for (final m in l) {
      final p = m.player(puuid);
      if (p == null) continue;
      games++;
      final won = m.teamWon[p.team];
      if (won != null && m.teamRounds.length > 1) {
        decided++;
        if (won) wins++;
      }
      k += p.kills;
      d += p.deaths;
      if (m.queue != 'deathmatch' && m.queue != 'hurm' && m.queue != 'ggteam') {
        score += p.score;
        rounds += p.rounds;
      }
      ag[p.agent] = (ag[p.agent] ?? 0) + 1;
      for (final r in (m.raw['roundResults'] as List? ?? const []).whereType<Map>()) {
        for (final ps in (r['playerStats'] as List? ?? const []).whereType<Map>()) {
          if ('${ps['subject']}' != puuid) continue;
          for (final x in (ps['damage'] as List? ?? const []).whereType<Map>()) {
            final h = (x['headshots'] as num?)?.toInt() ?? 0;
            head += h;
            hits += h + ((x['bodyshots'] as num?)?.toInt() ?? 0) + ((x['legshots'] as num?)?.toInt() ?? 0);
          }
        }
      }
    }
    final a = [for (final e in ag.entries) (e.key, e.value)]..sort((x, y) => y.$2.compareTo(x.$2));
    return PlayerForm._(games, wins, decided, d == 0 ? k.toDouble() : k / d, rounds == 0 ? 0 : (score / rounds).round(), hits == 0 ? null : head / hits, k, a);
  }

  String get winRate => decided == 0 ? '–' : '${(wins / decided * 100).round()}%';
}

/// A finished match the way MatchTile shows it.
Map<String, dynamic> matchMap(AppScope s, MatchDetail m, String puuid) {
  final p = m.player(puuid), dd = DiscoverData.instance, map = dd.mapByUrl(m.map), ag = p == null ? null : dd.agent(p.agent);
  final my = p == null ? 0 : m.teamRounds[p.team] ?? 0;
  final other = p == null ? 0 : m.teamRounds.entries.where((e) => e.key != p.team).fold<int>(0, (x, e) => e.value > x ? e.value : x);
  return {
    'map': map?.name ?? 'Match',
    'mapArt': map == null ? '' : (map.listImage.isNotEmpty ? map.listImage : map.splash),
    'agentIcon': ag?.icon ?? '',
    'queue': m.queue,
    'date': m.start.toUtc().toIso8601String(),
    'k': p?.kills ?? 0, 'd': p?.deaths ?? 0, 'a': p?.assists ?? 0,
    'acs': p?.acs.round() ?? 0,
    'score': m.teamRounds.length < 2 ? '' : '$my–$other',
    'won': p == null ? null : m.teamWon[p.team],
  };
}

/// The top of a match: its map, mode, and the score or what is going on.
class MatchHero extends StatelessWidget {
  const MatchHero({super.key, required this.map, required this.image, required this.sub, this.result = '', this.resultColor = VColors.text, this.score, this.scoreNote = '', this.badge});
  final String map, image, sub, result, scoreNote;
  final Color resultColor;

  /// Your rounds and theirs.
  final (int, int)? score;
  final Widget? badge;
  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 700, z = wide ? 58.0 : 42.0;
    return Container(
      height: wide ? 250 : 196,
      decoration: ShapeDecoration(color: const Color(0xFF10161D), shape: cutShape(cut: 18, side: BorderSide(color: resultColor.withValues(alpha: result.isEmpty ? 0.35 : 0.65), width: 1.4))),
      clipBehavior: Clip.antiAlias,
      child: Stack(fit: StackFit.expand, children: [
        if (image.isNotEmpty) webImage(image, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
        const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x330A0D12), Color(0x4D0A0D12), Color(0xF20A0D12)], stops: [0, 0.4, 1]))),
        if (badge != null) Positioned(right: 16, top: 16, child: badge!),
        Positioned(
          left: 18,
          right: 18,
          bottom: 15,
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(map.toUpperCase(), maxLines: 1, style: VText.d(wide ? 50 : 38, weight: FontWeight.w900, color: Colors.white))),
                const SizedBox(height: 3),
                Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(14.5, weight: FontWeight.w600, color: Colors.white70)),
              ]),
            ),
            if (score != null || result.isNotEmpty) ...[
              const SizedBox(width: 14),
              Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
                if (result.isNotEmpty) Text(result, style: VText.d(wide ? 25 : 21, weight: FontWeight.w900, color: resultColor)),
                if (score != null)
                  Text.rich(TextSpan(children: [
                    TextSpan(text: '${score!.$1}', style: VText.d(z, weight: FontWeight.w900, color: VColors.green)),
                    TextSpan(text: ' – ', style: VText.d(z * 0.7, weight: FontWeight.w900, color: Colors.white54)),
                    TextSpan(text: '${score!.$2}', style: VText.d(z, weight: FontWeight.w900, color: VColors.red)),
                  ])),
                if (scoreNote.isNotEmpty) Text(scoreNote, style: VText.b(13.5, weight: FontWeight.w700, color: Colors.white70)),
              ]),
            ],
          ]),
        ),
      ]),
    );
  }
}

/// A team's title with its average rank, when enough of it is known.
class TeamHead extends StatelessWidget {
  const TeamHead(this.title, {super.key, required this.color, this.tiers = const [], this.sub = ''});
  final String title, sub;
  final Color color;
  final List<int> tiers;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context), known = [for (final t in tiers) if (t >= 3) t];
    final avg = known.length < 2 ? 0 : (known.reduce((a, b) => a + b) / known.length).round();
    final icon = avg == 0 ? '' : s.content.rank(avg)?.icon ?? '';
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(children: [
        Container(width: 5, height: 30, decoration: ShapeDecoration(color: color, shape: cutShape(cut: 2))),
        const SizedBox(width: 11),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: VText.d(23, weight: FontWeight.w900)),
            if (sub.isNotEmpty) Text(sub, style: VText.b(13, color: VColors.muted, weight: FontWeight.w600)),
          ]),
        ),
        if (icon.isNotEmpty)
          Tooltip(
            message: 'Average rank',
            child: Row(mainAxisSize: MainAxisSize.min, children: [SizedBox(width: 28, height: 28, child: webImage(icon)), const SizedBox(width: 7), Text(rankName(s, avg), style: VText.b(14, weight: FontWeight.w800))]),
          ),
      ]),
    );
  }
}

/// A colored word on a player's row: their party, streamer mode, and so on.
class PlayerTag extends StatelessWidget {
  const PlayerTag(this.text, this.color, {super.key, this.icon});
  final String text;
  final Color color;
  final IconData? icon;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
        decoration: ShapeDecoration(color: color.withValues(alpha: 0.2), shape: cutShape(cut: 4, side: BorderSide(color: color.withValues(alpha: 0.7)))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 13, color: color), const SizedBox(width: 5)],
          Text(text, style: VText.b(12, weight: FontWeight.w800, color: color, height: 1.25)),
        ]),
      );
}

/// A player in a match: their agent on its color, their name, what to know about
/// them, and whatever the page puts on the right.
class PlayerPlate extends StatelessWidget {
  const PlayerPlate({super.key, required this.agent, required this.name, this.tag = '', this.me = false, this.dim = false, required this.side, this.party, this.sub = '', this.tags = const [], this.end = const [], this.onTap, this.onHold, this.below, this.dense = false});

  /// The agent's id ('' while they pick).
  final String agent;
  final String name, tag, sub;
  final bool me, dim, dense;

  /// The team's color, and their party's when they are in one.
  final Color side;
  final Color? party;
  final List<Widget> tags, end;
  final VoidCallback? onTap, onHold;
  final Widget? below;
  @override
  Widget build(BuildContext context) {
    final a = DiscoverData.instance.agent(agent), icon = a?.icon ?? AppScope.of(context).content.named('agents', agent)?.icon ?? '';
    final c = a == null || a.colors.isEmpty ? VColors.panel2 : Color(a.colors.first), pic = dense ? 48.0 : 62.0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Material(
        color: Colors.transparent,
        shape: cutShape(cut: 11, side: BorderSide(color: me ? VColors.gold : (party ?? VColors.line).withValues(alpha: party == null ? 1 : 0.7), width: me ? 1.5 : 1)),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(gradient: LinearGradient(colors: [Color.alphaBlend((me ? VColors.gold : party ?? side).withValues(alpha: me || party != null ? 0.15 : 0.07), VColors.panel), VColors.panel], stops: const [0, 0.75])),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            InkWell(
              onTap: onTap,
              onLongPress: onHold,
              onSecondaryTap: onHold,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: pic),
                child: IntrinsicHeight(
                  child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Container(width: 4, color: side),
                    Container(
                      width: pic,
                      decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.withValues(alpha: 0.85), c.withValues(alpha: 0.25)])),
                      child: Opacity(opacity: dim ? 0.45 : 1, child: Center(child: SizedBox(width: pic, height: pic, child: icon.isEmpty ? const Icon(Icons.help_outline, color: VColors.dim) : webImage(icon, errorBuilder: (_, __, ___) => const SizedBox.shrink())))),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                          // The whole name on one line: it shrinks instead of being cut.
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text.rich(TextSpan(children: [
                              TextSpan(text: name, style: VText.d(dense ? 17 : 19, weight: FontWeight.w900, color: me ? VColors.gold : VColors.text, spacing: 0.2)),
                              if (tag.isNotEmpty) TextSpan(text: '  #$tag', style: VText.b(12.5, color: VColors.muted, weight: FontWeight.w600)),
                            ]), maxLines: 1, softWrap: false),
                          ),
                          if (sub.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(13, color: VColors.muted, weight: FontWeight.w600, height: 1.25))),
                          if (tags.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 5), child: Wrap(spacing: 5, runSpacing: 4, children: tags)),
                        ]),
                      ),
                    ),
                    const SizedBox(width: 6),
                    for (final e in end) Center(child: e),
                    const SizedBox(width: 8),
                  ]),
                ),
              ),
            ),
            if (below != null) below!,
          ]),
        ),
      ),
    );
  }
}

/// A number over its name, in a player's row.
class PlateNumber extends StatelessWidget {
  const PlateNumber(this.value, this.label, {super.key, this.width = 52, this.color = VColors.text});
  final String value, label;
  final double width;
  final Color color;
  @override
  Widget build(BuildContext context) => SizedBox(
        width: width,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
          FittedBox(fit: BoxFit.scaleDown, child: Text(value, maxLines: 1, style: VText.d(17, weight: FontWeight.w900, color: color, spacing: 0.2))),
          const SizedBox(height: 2),
          Text(label, maxLines: 1, style: VText.b(11.5, color: VColors.muted, weight: FontWeight.w600)),
        ]),
      );
}

/// Two columns side by side when there is room, under each other when not.
class TeamsSideBySide extends StatelessWidget {
  const TeamsSideBySide(this.teams, {super.key, this.from = 980});
  final List<Widget> teams;
  final double from;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        if (box.maxWidth < from || teams.length != 2) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final (i, t) in teams.indexed) ...[if (i > 0) const SizedBox(height: 16), t]]);
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: teams[0]), const SizedBox(width: 18), Expanded(child: teams[1])]);
      });
}
