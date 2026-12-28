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
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 10, side: BorderSide(color: has ? VColors.green.withValues(alpha: 0.6) : VColors.line))),
              child: Row(children: [
                Icon(has ? Icons.sensors : Icons.sensors_off, size: 18, color: has ? VColors.green : VColors.muted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    has
                        ? 'LIVE BOARD · ${b.source == 'pc' ? 'FROM THIS PC' : 'FROM YOUR PC'}${b.round > 0 ? ' · ROUND ${b.round}' : ''}${b.phase.isNotEmpty ? ' · ${b.phase.toUpperCase()}' : ''}'
                        : 'BOARD · KDA, CREDITS AND GUNS WHEN THE MATCH ENDS',
                    style: VText.m(10, color: VColors.text, spacing: 1),
                  ),
                ),
                if (has) ...[
                  Text('${b.won}', style: VText.d(22, weight: FontWeight.w900, color: VColors.green)),
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Text('–', style: VText.d(18, color: VColors.muted))),
                  Text('${b.lost}', style: VText.d(22, weight: FontWeight.w900, color: VColors.red)),
                  if (b.ping != null) Padding(padding: const EdgeInsets.only(left: 12), child: Text('${b.ping} MS', style: VText.m(10, color: VColors.muted))),
                ],
              ]),
            );

        Widget columns() => Padding(
              padding: const EdgeInsets.fromLTRB(60, 4, 10, 2),
              child: Row(children: [
                Expanded(child: Text('PLAYER', style: VText.m(8.5, color: VColors.muted, spacing: 1))),
                SizedBox(width: wide ? 120 : 78, child: Text('K / D / A', textAlign: TextAlign.center, style: VText.m(8.5, color: VColors.muted, spacing: 1))),
                if (wide) SizedBox(width: 70, child: Text('CREDITS', textAlign: TextAlign.center, style: VText.m(8.5, color: VColors.muted, spacing: 1))),
                SizedBox(width: wide ? 110 : 64, child: Text('LOADOUT', textAlign: TextAlign.center, style: VText.m(8.5, color: VColors.muted, spacing: 1))),
                if (wide) SizedBox(width: 56, child: Text('ULT', textAlign: TextAlign.center, style: VText.m(8.5, color: VColors.muted, spacing: 1))),
              ]),
            );

        Widget row(LivePlayer p) {
          final r = b.of(p.puuid);
          final agent = s.content.named('agents', p.agent);
          final me = p.puuid == widget.me;
          final hiddenName = p.incognito && !widget.own.contains(p.puuid) && !me && !StorePrefs.instance.on('live.reveal');
          final name = hiddenName ? (agent?.name ?? 'Player') : (p.name.isEmpty ? (agent?.name ?? 'Player') : p.name);
          final dead = r != null && !r.alive;
          final streamer = p.incognito && !widget.own.contains(p.puuid) && !me;
          if (streamer) RiotPeople.instance.hidden.add(p.puuid);
          final c = widget.colors[p.puuid];
          final w = r == null ? '' : boardWeaponIcon(r.weapon);
          return Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Material(
              color: me ? VColors.gold.withValues(alpha: 0.14) : VColors.panel,
              shape: cutShape(cut: 7, side: BorderSide(color: c?.withValues(alpha: 0.6) ?? VColors.line)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: hiddenName ? null : () => openPlayerProfile(context, puuid: p.puuid, name: p.name, tag: p.tag, agent: p.agent, level: p.hideLevel ? 0 : p.level),
                child: Opacity(
                  opacity: dead ? 0.45 : 1,
                  child: SizedBox(
                    height: 50,
                    child: Row(children: [
                      Container(width: 3, color: c ?? Colors.transparent),
                      const SizedBox(width: 6),
                      SizedBox(width: 40, height: 40, child: agent == null || agent.icon.isEmpty ? const Icon(Icons.help_outline, color: VColors.dim) : webImage(agent.icon)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(name, maxLines: 1, style: VText.b(14, weight: FontWeight.w800, color: me ? VColors.gold : VColors.text)),
                          ),
                          Text(
                            [
                              if (me) 'YOU',
                              if (p.incognito && !hiddenName && !me) 'STREAMER MODE',
                              if (p.level > 0 && !p.hideLevel) 'LVL ${p.level}',
                              if (r != null && r.spike) 'SPIKE',
                              if (dead) 'DEAD',
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: VText.m(8.5, color: r != null && r.spike ? VColors.red : VColors.muted),
                          ),
                        ]),
                      ),
                      if (!me && !streamer) VwMark(p.puuid, size: 28),
                      if (!hiddenName || me) RankPair(puuid: p.puuid, fallbackTier: p.tier, size: 22, names: false, peak: false),
                      SizedBox(
                        width: wide ? 120 : 78,
                        child: Text(r == null ? '— / — / —' : '${r.kills} / ${r.deaths} / ${r.assists}',
                            textAlign: TextAlign.center, style: VText.d(wide ? 17 : 15, weight: FontWeight.w800, color: r == null ? VColors.dim : VColors.text)),
                      ),
                      if (wide)
                        SizedBox(
                          width: 70,
                          child: Text(r?.money == null ? '—' : '¤ ${r!.money}', textAlign: TextAlign.center, style: VText.b(12, weight: FontWeight.w700, color: r?.money == null ? VColors.dim : VColors.green)),
                        ),
                      SizedBox(
                        width: wide ? 110 : 64,
                        child: r == null
                            ? Center(child: Text('—', style: VText.b(12, color: VColors.dim)))
                            : Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                                if (r.shieldPoints > 0)
                                  Tooltip(
                                    message: '${r.shieldLabel} SHIELD',
                                    child: Padding(
                                      padding: const EdgeInsets.only(right: 4),
                                      child: Icon(r.shieldPoints >= 50 ? Icons.shield : Icons.shield_outlined, size: 16, color: r.shield == 4 ? VColors.violet : VColors.text),
                                    ),
                                  ),
                                Flexible(
                                  child: Tooltip(
                                    message: boardWeaponName(r.weapon),
                                    child: w.isEmpty
                                        ? Text(boardWeaponName(r.weapon), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(8.5))
                                        : SizedBox(height: 18, child: webImage(w, fit: BoxFit.contain)),
                                  ),
                                ),
                              ]),
                      ),
                      if (wide)
                        SizedBox(
                          width: 56,
                          child: r == null || r.ultMax == 0
                              ? Center(child: Text('—', style: VText.b(12, color: VColors.dim)))
                              : Text(r.ult >= r.ultMax ? 'READY' : '${r.ult}/${r.ultMax}',
                                  textAlign: TextAlign.center, style: VText.m(10, color: r.ult >= r.ultMax ? VColors.gold : VColors.muted)),
                        ),
                      const SizedBox(width: 6),
                    ]),
                  ),
                ),
              ),
            ),
          );
        }

        final out = <Widget>[head(), const SizedBox(height: 8)];
        for (final team in teams) {
          final ps = m.players.where((p) => p.team == team).toList()..sort((a, b) => score(b).compareTo(score(a)));
          out.addAll([
            Row(children: [
              Container(width: 4, height: 16, color: team == mine ? VColors.green : VColors.red),
              const SizedBox(width: 8),
              Text(team == mine ? 'YOUR TEAM' : 'ENEMY TEAM', style: VText.d(18, weight: FontWeight.w900)),
            ]),
            columns(),
            for (final p in ps) row(p),
            const SizedBox(height: 10),
          ]);
        }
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
