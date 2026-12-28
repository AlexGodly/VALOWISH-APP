import 'package:flutter/material.dart';

import '../data/discover_data.dart';
import '../data/identity.dart';
import '../data/json_util.dart';
import '../data/riot_people.dart' show RiotPeople;
import '../data/store_prefs.dart';
import 'live_board_view.dart';
import '../riot/live_match.dart';
import '../riot/party.dart';
import '../riot/riot_chat.dart';
import '../riot/riot_client.dart';
import 'icons.dart';
import 'match_screen.dart';
import 'profiles.dart';
import 'riot_screens.dart';
import 'friends_screen.dart';
import 'live_agents.dart';
import 'live_party.dart';
import 'match_details.dart' show openMatchDetails;
import 'profile_parts.dart' show AccountPlate, ProfileTabs;
import 'profile_tools.dart' show RankPair;
import 'riot_ui.dart';
import 'player_profile.dart' show openPlayerProfile;
import 'riot_mark.dart' show VwMark;
import 'theme.dart';
import 'widgets.dart';

/// Live tab: who you're playing with and against, and who queued together,
/// during agent select and in-game. Checks Riot every few seconds while open.
class LiveScreen extends StatefulWidget {
  const LiveScreen({super.key, required this.visible});
  final bool visible;
  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> with WidgetsBindingObserver {
  LiveTracker? _t;
  bool _foreground = true;
  /// Party (your lobby) or Game (agent select and in game).
  String? seg;
  Map<String, Map<String, Map>> _loadouts = {};
  String _preTab = 'agents';
  /// In a match: the Tab-style board or the players with their parties (9.0).
  String _gameTab = 'board';
  String _loadoutsFor = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = AppScope.of(context);
    _t ??= LiveTracker(s.riot);
    s.content.ensureMatchData();
    DiscoverData.instance.ensureAgents();
    _sync();
  }

  @override
  void didUpdateWidget(LiveScreen old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _sync();
  }

  void _sync() {
    final t = _t;
    if (t == null) return;
    final s = AppScope.of(context);
    final on = widget.visible && _foreground && riotLive(s) && !(s.riot.active?.needsSignIn ?? true);
    if (on) {
      t.start();
    } else {
      t.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _t?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _sync();
      });
      const pad = EdgeInsets.fromLTRB(16, 8, 16, 120);
      if (!riotLive(s)) {
        return ListView(padding: pad, children: [
          const ScreenTitle('Live', eyebrow: 'party detector'),
          Panel(
            accent: VColors.red,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('SEE WHO QUEUED WITH WHO', style: VText.d(22, weight: FontWeight.w900)),
              const SizedBox(height: 6),
              const Muted('Switch to a Riot profile (or sign in to one). While you are in agent select or in a game, this tab shows every player, their rank and the parties in the lobby. No PC app needed.'),
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton(onPressed: () => riotSignIn(context, newAccount: true), child: const Text('SIGN IN WITH RIOT')),
                if (s.riot.accounts.isNotEmpty) OutlinedButton(onPressed: () => showProfileSwitcher(context), child: const Text('SWITCH PROFILE')),
              ]),
            ]),
          ),
        ]);
      }
      final a = s.riot.active!;
      final t = _t!;
      return ListenableBuilder(
        listenable: t,
        builder: (context, _) {
          final m = t.match;
          return RefreshIndicator(
            onRefresh: () async => t.refresh(),
            child: ListView(padding: pad, children: [
              // 39.0: your account the way it looks on your profile, and what VALOWISH sees now.
              AccountPlate(
                {...asMap(asMap(s.data.root['riotLive'])[a.puuid])..remove('at'), 'riotId': a.riotId, 'region': a.region, 'gear': {'card': Identities.of(s, a.puuid).card, 'level': Identities.of(s, a.puuid).level}},
                height: 104,
                foot: _StatusBar(tracker: t, expired: a.needsSignIn, onCheck: a.needsSignIn ? null : t.refresh),
              ),
              const SizedBox(height: 12),
              // Party · Game, like VALORANT's lobby and match.
              ProfileTabs(
                const [('party', 'Party', Icons.groups_outlined), ('game', 'Game', Icons.sports_esports_outlined), ('friends', 'Friends', Icons.chat_bubble_outline)],
                value: seg ?? (m != null ? 'game' : 'party'),
                onChanged: (v) => setState(() => seg = v),
              ),
              const SizedBox(height: 12),
              if ((seg ?? (m != null ? 'game' : 'party')) == 'party' && !a.needsSignIn)
                LivePartyView(visible: widget.visible && _foreground)
              else if (seg == 'friends' && !a.needsSignIn)
                const FriendsView()
              else ...[
              if (a.needsSignIn)
                Panel(
                  accent: VColors.amber,
                  child: Row(children: [
                    Expanded(child: Text('Your Riot login expired (it lasts about an hour). Sign in again to follow your games.', style: VText.b(13))),
                    const SizedBox(width: 8),
                    FilledButton(onPressed: () => riotSignIn(context), child: const Text('SIGN IN')),
                  ]),
                )
              else if (t.error != null)
                Panel(accent: VColors.amber, padding: const EdgeInsets.all(12), child: Text(t.error!, style: VText.b(13, color: VColors.amber))),
              if (m == null && !a.needsSignIn) ...[
                if (t.finishedMatchId.isNotEmpty) ...[
                  _Finished(id: t.finishedMatchId, me: a.puuid),
                  const SizedBox(height: 12),
                ],
                const _Idle(),
              ],
              if (m != null) ..._match(context, s, t, m, a.puuid),
              ],
            ]),
          );
        },
      );
    });
  }

  List<Widget> _match(BuildContext context, AppScope s, LiveTracker t, LiveMatch m, String me) {
    final mine = m.player(me)?.team ?? (m.players.isEmpty ? '' : m.players.first.team);
    final teams = <String>{mine, ...m.players.map((p) => p.team)}.where((x) => m.players.any((p) => p.team == x)).toList();
    final colors = <String, Color>{};
    final groupOf = <String, PartyGroup>{};
    var next = 1;
    for (final g in t.parties) {
      final color = g.exact ? kPartyColors[0] : kPartyColors[next++ % kPartyColors.length];
      for (final p in g.members) {
        colors[p] = color;
        groupOf[p] = g;
      }
    }
    final map = s.content.named('maps', m.map);
    if (m.phase == LivePhase.ingame && _loadoutsFor != m.id) {
      _loadoutsFor = m.id;
      final acct = s.riot.active!;
      PartyApi(s.riot.client).gameLoadouts(acct, m.id).then((l) async {
        final byId = {for (final e in l.entries) e.key.toLowerCase(): e.value};
        // 13.1: your own loadout too, from your account if the match leaves you out.
        if (!byId.containsKey(acct.puuid.toLowerCase())) {
          try {
            final lo = await s.riot.client.loadout(acct);
            byId[acct.puuid.toLowerCase()] = {
              for (final g in ((lo['Guns'] as List?) ?? const []).whereType<Map>())
                '${g['ID']}'.toLowerCase(): {
                  'skin': '${g['SkinID'] ?? ''}',
                  if (g['CharmID'] != null) 'buddy': '${g['CharmID']}',
                  'chroma': '${g['ChromaID'] ?? ''}'.toLowerCase(),
                  'level': '${g['SkinLevelID'] ?? ''}'.toLowerCase(),
                },
            };
          } catch (_) {}
        }
        if (mounted) setState(() => _loadouts = byId);
      }).catchError((_) {});
    }
    return [
      // The round score comes from your own status in Riot chat (Settings → Live).
      ListenableBuilder(
        listenable: RiotChat.instance,
        builder: (context, _) {
          (int, int)? sc;
          if (m.phase == LivePhase.ingame && StorePrefs.instance.on('live.score')) {
            final v = RiotChat.instance.selfValorant;
            sc = '${presenceField(v, 'sessionLoopState') ?? ''}' == 'INGAME' ? scoreOf(v) : null;
            if (sc == null && !RiotChat.instance.connected && !RiotChat.instance.connecting) RiotChat.instance.connect(s.riot.client, s.riot.active!);
          }
          final pre = m.phase == LivePhase.pregame;
          return MatchHero(
            map: map?.name ?? 'Map',
            image: map?.extra.isNotEmpty == true ? map!.extra : (map?.icon ?? ''),
            sub: niceQueue(m.queue),
            resultColor: sc == null || sc.$1 == sc.$2 ? VColors.text : sc.$1 > sc.$2 ? VColors.green : VColors.red,
            score: sc,
            scoreNote: sc == null ? '' : 'Round ${sc.$1 + sc.$2 + 1}',
            badge: PlayerTag(pre ? 'Agent select' : 'Live now', pre ? VColors.amber : VColors.red, icon: pre ? Icons.hourglass_bottom : Icons.sensors),
          );
        },
      ),
      const SizedBox(height: 14),
      if (t.analysing || t.status != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(children: [
            if (t.analysing) const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
            if (t.analysing) const SizedBox(width: 10),
            Expanded(child: Text(t.status ?? '', style: VText.b(14, weight: FontWeight.w600))),
          ]),
        ),
      // Agent select: the game's agent grid (tap to hover, hold to lock) or your team.
      if (m.phase == LivePhase.pregame) ...[
        ProfileTabs(const [('agents', 'Agents', Icons.grid_view), ('team', 'Your team', Icons.groups_outlined)], value: _preTab, onChanged: (v) => setState(() => _preTab = v)),
        const SizedBox(height: 10),
      ],
      if (m.phase == LivePhase.pregame && _preTab == 'agents')
        AgentSelectGrid(matchId: m.id, current: m.player(me)?.agent ?? '', locked: m.player(me)?.locked ?? false),
      if (m.phase == LivePhase.pregame && _preTab == 'agents') const SizedBox(height: 14),
      if (m.phase == LivePhase.ingame && StorePrefs.instance.on('live.board')) ...[
        ProfileTabs(const [('board', 'Board', Icons.leaderboard_outlined), ('players', 'Players and parties', Icons.groups_outlined)], value: _gameTab, onChanged: (v) => setState(() => _gameTab = v)),
        const SizedBox(height: 10),
      ],
      if (m.phase == LivePhase.ingame && _gameTab == 'board' && StorePrefs.instance.on('live.board')) ...[
        LiveScoreBoard(match: m, me: me, own: t.own, colors: colors),
        const SizedBox(height: 12),
      ],
      if (!(m.phase == LivePhase.pregame && _preTab == 'agents') && !(m.phase == LivePhase.ingame && _gameTab == 'board' && StorePrefs.instance.on('live.board'))) ...[
        TeamsSideBySide([
          for (final team in teams)
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TeamHead(team == mine ? 'YOUR TEAM' : 'ENEMY TEAM', color: team == mine ? VColors.green : VColors.red, tiers: [for (final p in m.players) if (p.team == team) p.tier]),
              for (final p in m.players.where((p) => p.team == team))
                _PlayerRow(player: p, me: p.puuid == me, ally: team == mine, color: colors[p.puuid], group: groupOf[p.puuid], ownParty: t.own.contains(p.puuid), loadout: _loadouts[p.puuid.toLowerCase()]),
            ]),
        ]),
        const SizedBox(height: 14),
      ],
      if (m.phase == LivePhase.pregame)
        const Padding(padding: EdgeInsets.only(bottom: 12), child: Muted('Enemies show up when the game loads in.')),
      // Risky features (Settings → Live): leave agent select or the match.
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: VColors.red, minimumSize: const Size.fromHeight(46)),
          icon: const Icon(Icons.logout),
          label: Text(m.phase == LivePhase.pregame ? 'LEAVE AGENT SELECT' : 'LEAVE MATCH'),
          onPressed: () async {
            if (StorePrefs.instance.on('risky.off')) {
              toast(context, 'Leaving is a risky feature. Turn off "Disable risky features" in Settings → Live to use it.');
              return;
            }
            final ok = await confirm(context, title: m.phase == LivePhase.pregame ? 'LEAVE AGENT SELECT?' : 'LEAVE THE MATCH?', ok: 'LEAVE',
                message: m.phase == LivePhase.pregame ? 'Dodging can cost RR and a queue penalty.' : 'Leaving a match can give you a penalty and costs RR in ranked.');
            if (!ok || !context.mounted) return;
            final acc = s.riot.active!;
            try {
              final api = PartyApi(s.riot.client);
              m.phase == LivePhase.pregame ? await api.quitPregame(acc, m.id) : await api.leaveGame(acc, m.id);
            } catch (e) {
              if (context.mounted) toast(context, e is RiotException ? e.message : 'Could not leave: $e');
            }
          },
        ),
      ),
      const _Legend(),
    ];
  }
}

class _StatusBar extends StatelessWidget {
  const _StatusBar({required this.tracker, required this.expired, required this.onCheck});
  final LiveTracker tracker;
  final bool expired;
  final VoidCallback? onCheck;
  @override
  Widget build(BuildContext context) {
    final (label, color, icon) = switch (tracker.phase) {
      LivePhase.pregame => ('Agent select', VColors.amber, Icons.hourglass_bottom),
      LivePhase.ingame => ('In a match', VColors.green, Icons.sports_esports),
      LivePhase.idle => ('Not in a match', Colors.white60, Icons.nightlight_outlined),
    };
    final at = tracker.checkedAt;
    return Container(
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFF2A3441)))),
      padding: const EdgeInsets.only(left: 14),
      height: 46,
      child: Row(children: [
        Icon(expired ? Icons.lock_clock : icon, size: 18, color: expired ? VColors.amber : color),
        const SizedBox(width: 9),
        Text(expired ? 'Paused' : label, style: VText.b(14.5, weight: FontWeight.w800, color: expired ? VColors.amber : color)),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            expired
                ? 'Sign in again to keep watching'
                : tracker.running
                    ? (at == null ? 'Looking…' : 'Checked ${_ago(at)}')
                    : 'Paused while this tab is closed',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.right,
            style: VText.b(13, color: Colors.white54),
          ),
        ),
        IconButton(tooltip: 'Check now', onPressed: onCheck, icon: const Icon(Icons.refresh, size: 20, color: Colors.white70)),
      ]),
    );
  }

  static String _ago(DateTime t) {
    final s = DateTime.now().difference(t).inSeconds;
    return s < 5 ? 'just now' : '$s s ago';
  }
}

class _Idle extends StatelessWidget {
  const _Idle();
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(20, 26, 20, 26),
        decoration: ShapeDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.alphaBlend(VColors.red.withValues(alpha: 0.2), VColors.panel), VColors.panel], stops: const [0, 0.7]),
          shape: cutShape(cut: 18, side: BorderSide(color: VColors.red.withValues(alpha: 0.5))),
        ),
        child: Column(children: [
          const VIcon(VGlyph.live, size: 52, color: VColors.red, active: true),
          const SizedBox(height: 14),
          Text('Waiting for your next game', textAlign: TextAlign.center, style: VText.d(27, weight: FontWeight.w900)),
          const SizedBox(height: 7),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Text('Queue up on your PC. Your team shows here with ranks and parties when agent select starts, and the enemy team once the game loads. Keep this tab open: it looks every few seconds.', textAlign: TextAlign.center, style: VText.b(14.5, color: VColors.muted)),
          ),
        ]),
      );
}

class _Finished extends StatefulWidget {
  const _Finished({required this.id, required this.me});
  final String id, me;
  @override
  State<_Finished> createState() => _FinishedState();
}

class _FinishedState extends State<_Finished> {
  bool _busy = false;
  String? _msg;

  Future<void> _open() async {
    final s = AppScope.of(context);
    final a = s.riot.active;
    if (a == null) return;
    setState(() {
      _busy = true;
      _msg = null;
    });
    try {
      final j = await s.riot.client.matchOrNull(a, widget.id);
      if (!mounted) return;
      if (j == null) {
        setState(() => _msg = 'Riot hasn\'t published this match yet. Try again in a minute.');
      } else {
        openMatchDetails(context, MatchDetail.fromJson(j), me: widget.me);
      }
    } catch (e) {
      if (mounted) setState(() => _msg = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Panel(
        accent: VColors.green,
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Match over', style: VText.d(23, weight: FontWeight.w900)),
            Muted(_msg ?? 'Its page now has everyone\'s numbers and the exact parties.', size: 14),
          ])),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: _busy ? null : _open,
            child: _busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('OPEN IT'),
          ),
        ]),
      );
}

class _PlayerRow extends StatelessWidget {
  const _PlayerRow({required this.player, required this.me, required this.ally, required this.color, required this.group, required this.ownParty, this.loadout});
  final LivePlayer player;
  /// Their skins in this game (core-game loadouts), shown on their profile.
  final Map<String, Map>? loadout;
  final bool me, ally, ownParty;
  final Color? color;
  final PartyGroup? group;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final agent = s.content.named('agents', player.agent);
    // 9.0: Riot's name service gives every player's real name, streamer mode too.
    final reveal = StorePrefs.instance.on('live.reveal');
    final streamer = player.incognito && !ownParty && !me;
    final hidden = streamer && !reveal;
    final name = me
        ? (player.name.isNotEmpty ? player.name : 'YOU')
        : hidden
            ? (agent?.name ?? 'Hidden player')
            : (player.name.isEmpty ? (agent?.name ?? 'Player') : player.name);
    final g = group;
    // Tap: their profile (rank, history, and their skins in this game).
    final canOpen = me || !hidden;
    if (streamer) RiotPeople.instance.hidden.add(player.puuid);
    final tracker = !me && !hidden && player.name.isNotEmpty ? () => openTracker(player.name, player.tag) : null;
    final narrow = MediaQuery.sizeOf(context).width < 600;
    return PlayerPlate(
      dense: narrow,
      agent: player.agent,
      name: name,
      tag: hidden ? '' : player.tag,
      me: me,
      dim: agent != null && !player.locked,
      side: ally ? VColors.green : VColors.red,
      party: color,
      sub: [
        if (hidden) 'Hides their name' else if (agent == null) 'Picking an agent' else if (!player.locked) 'Hovers ${agent.name}' else agent.name,
        if (player.level > 0 && !player.hideLevel) 'level ${player.level}',
      ].join(', '),
      tags: [
        if (me) const PlayerTag('You', VColors.gold),
        if (g != null) PlayerTag(g.exact ? 'Party: ${stackName(g.members.length).toLowerCase()}' : 'Likely ${stackName(g.members.length).toLowerCase()}, ${g.together} of ${g.shared} games', color ?? VColors.amber, icon: Icons.group),
        if (streamer && !hidden) const PlayerTag('Streamer mode', VColors.muted),
      ],
      onTap: canOpen ? () => openPlayerProfile(context, puuid: player.puuid, name: player.name, tag: player.tag, level: player.hideLevel ? 0 : player.level, agent: player.agent, loadout: loadout) : null,
      onHold: tracker,
      end: [
        if (!me && !streamer) VwMark(player.puuid, size: narrow ? 30 : 36, pad: const EdgeInsets.only(right: 5)),
        // Current and peak rank with their icons, always (looked up for everyone).
        if (!hidden || me) RankPair(puuid: player.puuid, fallbackTier: player.tier, size: narrow ? 25 : 34, peak: StorePrefs.instance.on('live.peakRank')),
      ],
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend();
  @override
  Widget build(BuildContext context) => Panel(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('How parties are found', style: VText.d(17, weight: FontWeight.w900)),
          const SizedBox(height: 5),
          const Muted('Your party is exact. Other parties are estimates: players on the same team who were in the same party in their latest games together. '
              'The numbers show in how many of those games they were partied. Once the match ends, its page shows Riot\'s real parties.', size: 13.5),
        ]),
      );
}
