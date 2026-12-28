import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/discover_data.dart';
import '../data/live_board.dart';
import '../config.dart';
import '../data/riot_people.dart' show RiotPeople;
import '../data/store_prefs.dart';
import '../riot/live_match.dart';
import 'net_image.dart';
import 'player_profile.dart' show openPlayerProfile;
import 'riot_mark.dart' show VwMark;
import 'riot_ui.dart';
import 'profile_tools.dart' show RankPair;
import 'theme.dart';
import 'widgets.dart';

const kOverwolfAddonUrl = 'https://alexgodly.github.io/VALOWISH/#overwolf';

/// 11.0: the add-on zip of this exact VALOWISH version, straight from its release.
const kOverwolfAddonDownload =
    'https://github.com/AlexGodly/VALOWISH-APP/releases/download/valowish-app-v$kAppVersionLabel/VALOWISH-$kAppVersionLabel-Overwolf-addon.zip';

/// The weapon picture for an Overwolf weapon code (TX_Hud_Vandal, Vandal, …).
String boardWeaponIcon(String code) {
  final c = code.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
  if (c.isEmpty) return '';
  final ws = DiscoverData.instance.weapons;
  for (final w in ws) {
    final n = w.name.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
    if (n.isNotEmpty && c.contains(n)) return w.icon;
  }
  return '';
}

String boardWeaponName(String code) {
  final c = code.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
  for (final w in DiscoverData.instance.weapons) {
    final n = w.name.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
    if (n.isNotEmpty && c.contains(n)) return w.name;
  }
  return code.replaceAll(RegExp(r'^TX_Hud_', caseSensitive: false), '').replaceAll('_', ' ');
}

/// The in-game Tab screen (9.0): both teams in frag order with kills, deaths,
/// assists, credits, weapon, shield and ult. Without the Overwolf add-on the
/// rows show agents, names, ranks and levels, and the numbers come when the
/// match ends.
class LiveScoreBoard extends StatefulWidget {
  const LiveScoreBoard({super.key, required this.match, required this.me, required this.own, required this.colors});
  final LiveMatch match;
  final String me;
  final Set<String> own;
  final Map<String, Color> colors;
  @override
  State<LiveScoreBoard> createState() => _LiveScoreBoardState();
}

class _LiveScoreBoardState extends State<LiveScoreBoard> {
  @override
  void initState() {
    super.initState();
    DiscoverData.instance.ensureWeapons();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final s = AppScope.of(context);
      // Phones and other devices follow the board relayed by the add-on.
      if (s.cloud.user != null && StorePrefs.instance.on('addon.use')) LiveBoard.instance.listenRemote(liveCode(s.data));
    });
  }

  @override
  void dispose() {
    LiveBoard.instance.stopRemote();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([LiveBoard.instance, DiscoverData.instance]),
      builder: (context, _) {
        final s = AppScope.of(context);
        final b = LiveBoard.instance;
        final m = widget.match;
        final mine = m.player(widget.me)?.team ?? 'Blue';
        final teams = [mine, ...{for (final p in m.players) p.team}.where((t) => t != mine)];
        final has = b.live && b.players.isNotEmpty;
        final wide = MediaQuery.sizeOf(context).width >= 760;
        int score(LivePlayer p) {
          final r = b.of(p.puuid);
          return r == null ? -1000 + p.tier : r.kills * 1000 + r.assists * 10 - r.deaths;
        }

        Widget head() => Container(
              padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
              decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 11, side: BorderSide(color: has ? VColors.green.withValues(alpha: 0.6) : VColors.line))),
              child: Row(children: [
                Icon(has ? Icons.sensors : Icons.sensors_off, size: 21, color: has ? VColors.green : VColors.muted),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(has ? 'Live from ${b.source == 'pc' ? 'this PC' : 'your PC'}' : 'Kills, credits and guns come when the match ends', style: VText.b(14.5, weight: FontWeight.w800)),
                    if (has && (b.round > 0 || b.phase.isNotEmpty || b.ping != null))
                      Text([if (b.round > 0) 'Round ${b.round}', if (b.phase.isNotEmpty) b.phase.toLowerCase(), if (b.ping != null) '${b.ping} ms'].join(', '), style: VText.b(13, color: VColors.muted)),
                  ]),
                ),
                if (has) ...[
                  Text('${b.won}', style: VText.d(28, weight: FontWeight.w900, color: VColors.green)),
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 7), child: Text('–', style: VText.d(22, color: VColors.muted))),
                  Text('${b.lost}', style: VText.d(28, weight: FontWeight.w900, color: VColors.red)),
                ],
              ]),
            );

        Widget row(LivePlayer p, bool ally) {
          final r = b.of(p.puuid);
          final agent = s.content.named('agents', p.agent);
          final me = p.puuid == widget.me;
          final hiddenName = p.incognito && !widget.own.contains(p.puuid) && !me && !StorePrefs.instance.on('live.reveal');
          final name = hiddenName ? (agent?.name ?? 'Player') : (p.name.isEmpty ? (agent?.name ?? 'Player') : p.name);
          final dead = r != null && !r.alive;
          final streamer = p.incognito && !widget.own.contains(p.puuid) && !me;
          if (streamer) RiotPeople.instance.hidden.add(p.puuid);
          final w = r == null ? '' : boardWeaponIcon(r.weapon);
          return PlayerPlate(
            dense: true,
            agent: p.agent,
            name: name,
            me: me,
            dim: dead,
            side: ally ? VColors.green : VColors.red,
            party: widget.colors[p.puuid],
            sub: [if (agent != null && !hiddenName) agent.name, if (p.level > 0 && !p.hideLevel) 'level ${p.level}'].join(', '),
            tags: [
              if (r != null && r.spike) const PlayerTag('Has the Spike', VColors.red),
              if (dead) const PlayerTag('Dead', VColors.muted),
              if (p.incognito && !hiddenName && !me) const PlayerTag('Streamer mode', VColors.muted),
            ],
            onTap: hiddenName ? null : () => openPlayerProfile(context, puuid: p.puuid, name: p.name, tag: p.tag, agent: p.agent, level: p.hideLevel ? 0 : p.level),
            end: [
              if (!me && !streamer) VwMark(p.puuid, size: 32, pad: const EdgeInsets.only(right: 6)),
              if (!hiddenName || me) RankPair(puuid: p.puuid, fallbackTier: p.tier, size: 30, names: false, peak: false),
              if (r != null) ...[
                PlateNumber('${r.kills}/${r.deaths}/${r.assists}', 'K/D/A', width: wide ? 84 : 66),
                if (wide) PlateNumber(r.money == null ? '–' : '${r.money}', 'Credits', width: 62, color: VColors.green),
                SizedBox(
                  width: wide ? 104 : 58,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Tooltip(
                      message: boardWeaponName(r.weapon),
                      child: SizedBox(height: 22, child: w.isEmpty ? Center(child: Text(boardWeaponName(r.weapon), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12))) : webImage(w, fit: BoxFit.contain)),
                    ),
                    if (r.shieldPoints > 0) Text('${r.shieldPoints} shield', maxLines: 1, style: VText.b(11.5, color: VColors.muted, weight: FontWeight.w600)),
                  ]),
                ),
                if (wide && r.ultMax > 0) PlateNumber(r.ult >= r.ultMax ? 'Ready' : '${r.ult}/${r.ultMax}', 'Ultimate', width: 62, color: r.ult >= r.ultMax ? VColors.gold : VColors.text),
              ],
            ],
          );
        }

        final out = <Widget>[
          head(),
          const SizedBox(height: 14),
          TeamsSideBySide(from: 1180, [
            for (final team in teams)
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                TeamHead(team == mine ? 'YOUR TEAM' : 'ENEMY TEAM', color: team == mine ? VColors.green : VColors.red, tiers: [for (final p in m.players) if (p.team == team) p.tier]),
                for (final p in m.players.where((p) => p.team == team).toList()..sort((a, b) => score(b).compareTo(score(a)))) row(p, team == mine),
              ]),
          ]),
          const SizedBox(height: 12),
        ];
        if (!has && StorePrefs.instance.on('addon.notice')) out.add(const OverwolfAddonCard());
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: out);
      },
    );
  }
}

/// What the optional add-on adds, how to get it and whether it's connected.
class OverwolfAddonCard extends StatelessWidget {
  const OverwolfAddonCard({super.key});
  @override
  Widget build(BuildContext context) {
    final windows = !kIsWeb && Platform.isWindows;
    final b = LiveBoard.instance;
    return Panel(
      accent: VColors.violet,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('LIVE KDA, CREDITS AND GUNS (OPTIONAL)', style: VText.d(18, weight: FontWeight.w900)),
        const SizedBox(height: 4),
        Muted(
          b.addonConnected
              ? 'The VALOWISH Overwolf add-on is connected. The numbers appear as soon as the round starts.'
              : 'Riot keeps kills, deaths, credits, guns and shields inside the game while you play; the full scoreboard comes the moment the match ends. '
                  'To see them live, install the free VALOWISH add-on for Overwolf on your Windows PC: it fills this board here${windows ? '' : ' and on your PC'}.',
          size: 12,
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(
            onPressed: () => launchUrl(Uri.parse(kOverwolfAddonDownload), mode: LaunchMode.externalApplication),
            icon: const Icon(Icons.download, size: 18),
            label: const Text('DOWNLOAD THE ADD-ON'),
          ),
          OutlinedButton.icon(
            onPressed: () => launchUrl(Uri.parse(kOverwolfAddonUrl), mode: LaunchMode.externalApplication),
            icon: const Icon(Icons.format_list_numbered, size: 18),
            label: const Text('HOW TO INSTALL'),
          ),
        ]),
      ]),
    );
  }
}
