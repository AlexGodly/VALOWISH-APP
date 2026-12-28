import 'package:flutter/material.dart';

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
import 'profile_tools.dart' show RankPair;
import 'player_profile.dart' show openPlayerProfile;
import 'riot_mark.dart' show VwMark;
import 'theme.dart';
import 'widgets.dart';
import 'net_image.dart';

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
              ScreenTitle('Live', eyebrow: 'party detector · ${a.riotId}', trailing: IconButton(
                tooltip: 'Check now',
                onPressed: a.needsSignIn ? null : t.refresh,
                icon: const Icon(Icons.refresh, color: VColors.muted),
              )),
              _StatusBar(tracker: t, expired: a.needsSignIn),
              const SizedBox(height: 10),
              // You: current and peak rank with their icons.
              if (!a.needsSignIn)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 10, side: const BorderSide(color: VColors.line))),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('YOU', style: VText.m(9)),
                        Text(a.riotId, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(18, weight: FontWeight.w900)),
                      ]),
                    ),
                    RankPair(puuid: a.puuid, size: 30),
                  ]),
                ),
              // Party · Game, like VALORANT's lobby and match.
              CutTabs(
                tabs: const [('party', 'Party'), ('game', 'Game'), ('friends', 'Friends')],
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
      _MapBanner(name: map?.name ?? 'Map', image: map?.extra.isNotEmpty == true ? map!.extra : (map?.icon ?? ''), queue: queueName(m.queue), phase: m.phase),
      const SizedBox(height: 10),
      // Live round score from your own status in Riot chat (Settings → Live).
      if (m.phase == LivePhase.ingame && StorePrefs.instance.on('live.score'))
        ListenableBuilder(
          listenable: RiotChat.instance,
          builder: (context, _) {
            final v = RiotChat.instance.selfValorant;
            final sc = '${presenceField(v, 'sessionLoopState') ?? ''}' == 'INGAME' ? scoreOf(v) : null;
            if (sc == null) {
              if (!RiotChat.instance.connected && !RiotChat.instance.connecting) RiotChat.instance.connect(s.riot.client, s.riot.active!);
              return const SizedBox.shrink();
            }
            final ahead = sc.$1 > sc.$2, behind = sc.$1 < sc.$2;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
                decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 10, side: BorderSide(color: ahead ? VColors.green : behind ? VColors.red : VColors.line))),
                child: Row(children: [
                  Text('LIVE SCORE', style: VText.m(10)),
                  const Spacer(),
                  Text('${sc.$1}', style: VText.d(30, weight: FontWeight.w900, color: VColors.green)),
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text('–', style: VText.d(26, color: VColors.muted))),
                  Text('${sc.$2}', style: VText.d(30, weight: FontWeight.w900, color: VColors.red)),
                  const Spacer(),
                  Text('ROUND ${sc.$1 + sc.$2 + 1}', style: VText.m(10)),
                ]),
              ),
            );
          },
        ),
      if (t.analysing || t.status != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(children: [
            if (t.analysing) const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
            if (t.analysing) const SizedBox(width: 10),
            Expanded(child: Text((t.status ?? '').toUpperCase(), style: VText.m(10, color: VColors.text))),
          ]),
        ),
      // Agent select: the game's agent grid (tap to hover, hold to lock) or your team.
      if (m.phase == LivePhase.pregame) ...[
        CutTabs(tabs: const [('agents', 'Agents'), ('team', 'Your team')], value: _preTab, onChanged: (v) => setState(() => _preTab = v)),
        const SizedBox(height: 10),
      ],
      if (m.phase == LivePhase.pregame && _preTab == 'agents')
        AgentSelectGrid(matchId: m.id, current: m.player(me)?.agent ?? '', locked: m.player(me)?.locked ?? false),
      if (m.phase == LivePhase.pregame && _preTab == 'agents') const SizedBox(height: 14),
      if (m.phase == LivePhase.ingame && StorePrefs.instance.on('live.board')) ...[
        CutTabs(tabs: const [('board', 'Board'), ('players', 'Players & parties')], value: _gameTab, onChanged: (v) => setState(() => _gameTab = v)),
        const SizedBox(height: 10),
      ],
      if (m.phase == LivePhase.ingame && _gameTab == 'board' && StorePrefs.instance.on('live.board')) ...[
        LiveScoreBoard(match: m, me: me, own: t.own, colors: colors),
        const SizedBox(height: 12),
      ],
      for (final team in teams)
        if (!(m.phase == LivePhase.pregame && _preTab == 'agents') && !(m.phase == LivePhase.ingame && _gameTab == 'board' && StorePrefs.instance.on('live.board'))) ...[
        _TeamHeader(mine: team == mine, players: m.players.where((p) => p.team == team).length),
        const SizedBox(height: 6),
        for (final p in m.players.where((p) => p.team == team)) ...[
          _PlayerRow(player: p, me: p.puuid == me, color: colors[p.puuid], group: groupOf[p.puuid], ownParty: t.own.contains(p.puuid), loadout: _loadouts[p.puuid.toLowerCase()]),
          const SizedBox(height: 6),
        ],
        const SizedBox(height: 12),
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
  const _StatusBar({required this.tracker, required this.expired});
  final LiveTracker tracker;
  final bool expired;
  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (tracker.phase) {
      LivePhase.pregame => ('AGENT SELECT', VColors.amber),
      LivePhase.ingame => ('IN GAME', VColors.green),
      LivePhase.idle => ('NOT IN A MATCH', VColors.muted),
    };
    final at = tracker.checkedAt;
    return Row(children: [
      Badge2(expired ? 'PAUSED' : label, expired ? VColors.dim : color),
      const SizedBox(width: 10),
      Expanded(child: Text(
        expired
            ? 'SIGN IN AGAIN TO KEEP WATCHING'
            : tracker.running
                ? 'WATCHING · ${at == null ? 'CHECKING…' : 'CHECKED ${_ago(at)}'}'
                : 'PAUSED WHILE THE TAB IS CLOSED',
        style: VText.m(10),
      )),
    ]);
  }

  static String _ago(DateTime t) {
    final s = DateTime.now().difference(t).inSeconds;
    return s < 5 ? 'JUST NOW' : '${s}S AGO';
  }
}

class _Idle extends StatelessWidget {
  const _Idle();
  @override
  Widget build(BuildContext context) => Panel(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const VIcon(VGlyph.live, size: 34, color: VColors.red, active: true),
          const SizedBox(height: 10),
          Text('WAITING FOR YOUR NEXT GAME', style: VText.d(22, weight: FontWeight.w900)),
          const SizedBox(height: 6),
          const Muted('Queue up on your PC. As soon as agent select starts, your team shows up here with ranks and parties; the enemy team appears once the game loads. Keep this tab open: it checks every few seconds.'),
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
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => MatchScreen(match: MatchDetail.fromJson(j), me: widget.me)));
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
            Text('MATCH OVER', style: VText.d(22, weight: FontWeight.w900)),
            Muted(_msg ?? 'The match details now show the exact parties.', size: 12),
          ])),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: _busy ? null : _open,
            child: _busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('EXACT PARTIES'),
          ),
        ]),
      );
}

class _MapBanner extends StatelessWidget {
  const _MapBanner({required this.name, required this.image, required this.queue, required this.phase});
  final String name, image, queue;
  final LivePhase phase;
  @override
  Widget build(BuildContext context) => Container(
        height: 96,
        decoration: ShapeDecoration(
          shape: cutShape(cut: 14, side: const BorderSide(color: VColors.line)),
          image: image.isEmpty ? null : DecorationImage(image: ResizeImage(NetworkImage(image), width: 900, policy: ResizeImagePolicy.fit), fit: BoxFit.cover, opacity: 0.45),
          gradient: const LinearGradient(colors: [VColors.panel, VColors.panel2]),
        ),
        padding: const EdgeInsets.all(14),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.end, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(queue, style: VText.m(10, color: VColors.text)),
            Text(name.toUpperCase(), style: VText.d(34, weight: FontWeight.w900)),
          ])),
          Badge2(phase == LivePhase.pregame ? 'AGENT SELECT' : 'LIVE', phase == LivePhase.pregame ? VColors.amber : VColors.red),
        ]),
      );
}

class _TeamHeader extends StatelessWidget {
  const _TeamHeader({required this.mine, required this.players});
  final bool mine;
  final int players;
  @override
  Widget build(BuildContext context) => Row(children: [
        Container(width: 4, height: 18, color: mine ? VColors.green : VColors.red),
        const SizedBox(width: 8),
        Text(mine ? 'YOUR TEAM' : 'ENEMY TEAM', style: VText.d(20, weight: FontWeight.w900)),
        const SizedBox(width: 8),
        Text('$players PLAYERS', style: VText.m(10)),
      ]);
}

class _PlayerRow extends StatelessWidget {
  const _PlayerRow({required this.player, required this.me, required this.color, required this.group, required this.ownParty, this.loadout});
  final LivePlayer player;
  /// Their skins in this game (core-game loadouts), shown on their profile.
  final Map<String, Map>? loadout;
  final bool me, ownParty;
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
    final sub = [
      if (me) 'YOU',
      if (!me && hidden) 'NAME HIDDEN',
      if (streamer && !hidden) 'STREAMER MODE',
      if (!hidden && player.tag.isNotEmpty) '#${player.tag}',
      if (agent != null && !hidden) agent.name.toUpperCase(),
      if (agent == null) 'PICKING',
      if (agent != null && !player.locked) 'HOVERING',
      if (player.level > 0 && !player.hideLevel) 'LVL ${player.level}',
    ].join(' · ');
    final g = group;
    final narrow = MediaQuery.sizeOf(context).width < 600;
    // Tap: their profile (rank, history, and their skins in this game).
    final canOpen = me || !hidden;
    if (streamer) RiotPeople.instance.hidden.add(player.puuid);
    return InkWell(
      onTap: canOpen ? () => openPlayerProfile(context, puuid: player.puuid, name: player.name, tag: player.tag, level: player.hideLevel ? 0 : player.level, agent: player.agent, loadout: loadout) : null,
      onLongPress: !me && !hidden && player.name.isNotEmpty ? () => openTracker(player.name, player.tag) : null,
      onSecondaryTap: !me && !hidden && player.name.isNotEmpty ? () => openTracker(player.name, player.tag) : null,
      child: Container(
      constraints: const BoxConstraints(minHeight: 62),
      decoration: ShapeDecoration(
        shape: cutShape(cut: 9, side: BorderSide(color: (color ?? VColors.line).withValues(alpha: color == null ? 1 : 0.6))),
        gradient: LinearGradient(colors: [(color ?? VColors.panel).withValues(alpha: color == null ? 1 : 0.16), VColors.panel2]),
      ),
      child: IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(width: 4, color: color ?? Colors.transparent),
        const SizedBox(width: 8),
        Center(child: SizedBox(
          width: 44,
          height: 44,
          child: agent == null || agent.icon.isEmpty
              ? const Center(child: Icon(Icons.help_outline, color: VColors.dim))
              : Opacity(opacity: player.locked ? 1 : 0.45, child: webImage(agent.icon, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
        )),
        const SizedBox(width: 10),
        Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
          // The whole name, on two lines if it needs them (never cut off).
          // The whole name on one line, as written (case kept): it shrinks to fit instead of being cut.
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(name, maxLines: 1, softWrap: false, style: VText.b(16, weight: FontWeight.w800, color: me ? VColors.red : VColors.text)),
            ),
          ),
          Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(sub, softWrap: true, style: VText.m(9.5))),
          // On a phone the party goes under the name, so the name keeps its room.
          if (g != null && narrow)
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Wrap(spacing: 6, runSpacing: 3, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Badge2(g.exact ? 'PARTY · ${stackName(g.members.length)}' : stackName(g.members.length), color ?? VColors.amber, small: true),
                Text(g.exact ? 'EXACT' : 'LIKELY · ${g.together}/${g.shared}', style: VText.m(8.5)),
              ]),
            ),
        ])),
        if (!me && !streamer) Center(child: VwMark(player.puuid)),
        if (g != null && !narrow)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
              Badge2(g.exact ? 'PARTY · ${stackName(g.members.length)}' : stackName(g.members.length), color ?? VColors.amber, small: true),
              const SizedBox(height: 3),
              Text(g.exact ? 'EXACT' : 'LIKELY · ${g.together}/${g.shared} GAMES', style: VText.m(8.5)),
            ]),
          ),
        // Current and peak rank with their icons, always (looked up for everyone).
        if (!hidden || me) Center(child: RankPair(puuid: player.puuid, fallbackTier: player.tier, size: 26, peak: StorePrefs.instance.on('live.peakRank'))),
        const SizedBox(width: 6),
      ])),
    ));
  }
}

class _Legend extends StatelessWidget {
  const _Legend();
  @override
  Widget build(BuildContext context) => Panel(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('HOW PARTIES ARE FOUND', style: VText.m(10, color: VColors.text)),
          const SizedBox(height: 6),
          const Muted('Your party is exact. Other parties are estimates: players on the same team who were in the same party in their latest games together. '
              'The numbers show in how many of those games they were partied. Once the match ends, EXACT PARTIES shows Riot\'s real parties.', size: 11),
        ]),
      );
}
