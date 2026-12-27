// Any player's profile (from a match, the live game or the leaderboard): card,
// level, rank now and peak, rank history and recent matches you can open.
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../data/identity.dart';
import '../riot/riot_web_auth.dart' show riotWebViewSupported;

import '../data/discover_data.dart';
import '../riot/riot_client.dart';
import '../riot/riot_profile.dart';
import 'friends_screen.dart' show invitePlayer, openChat, AlertBell;
import '../riot/riot_chat.dart';
import 'match_details.dart';
import 'discover_screen.dart' show agentColor, AgentPage;
import 'shared_profile_view.dart';
import 'match_screen.dart' show queueName;
import 'net_image.dart';
import 'profile_tools.dart' show RankBadge, rankName, profileApi, RankHistoryScreen, RankCache;
import 'vw_badges.dart';
import 'collectors.dart' show CollectorProfile;
import 'theme.dart';
import 'widgets.dart';

Future<void> openPlayerProfile(BuildContext context, {required String puuid, String name = '', String tag = '', int level = 0, String agent = '', String card = '', Map<String, Map>? loadout, bool page = false}) =>
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => PlayerProfileScreen(puuid: puuid, name: name, tag: tag, level: level, agent: agent, card: card, loadout: loadout, page: page)));

/// "View my page" (8.2): your own player profile, opened on its VALOWISH tab.
Future<void> openMyProfile(BuildContext context) {
  final s = AppScope.of(context);
  final a = s.riot.active;
  if (a == null || a.puuid.isEmpty) {
    toast(context, 'Sign in to a Riot account to see your profile.');
    return Future.value();
  }
  return openPlayerProfile(context, puuid: a.puuid, name: a.gameName, tag: a.tagLine, page: true);
}

class PlayerProfileScreen extends StatefulWidget {
  const PlayerProfileScreen({super.key, required this.puuid, this.name = '', this.tag = '', this.level = 0, this.agent = '', this.card = '', this.loadout, this.page = false});
  final String puuid, name, tag, agent, card;
  /// Open on the VALOWISH tab when they have a page.
  final bool page;
  final int level;
  /// The player's loadout from a live game (weapon id → gun), when known.
  final Map<String, Map>? loadout;
  @override
  State<PlayerProfileScreen> createState() => _PlayerProfileScreenState();
}

class _PlayerProfileScreenState extends State<PlayerProfileScreen> {
  RankProfile? rank;
  List<MatchDetail>? matches;
  String tab = 'matches', queue = '';
  String name = '', tag = '';
  bool asked = false;
  /// Their VALOWISH page, when they share it and use VALOWISH (8.0).
  Map? _vw;
  /// 14.0.1: badges and VALOWISH-since date for a connected Riot account, even when its page is off.
  Map? _vwBadges;
  /// Their Agent Mastery (11.2), loaded when the tab opens.
  List<MasteryAgent>? mastery;
  String masterySort = 'lifetime';
  bool _masteryAsked = false;

  void _load(AppScope s) {
    asked = true;
    name = widget.name;
    tag = widget.tag;
    sharedProfileForRiot(widget.puuid, fresh: widget.puuid == s.riot.active?.puuid).then((r) {
      if (mounted && r != null) {
        setState(() {
          _vw = r;
          if (widget.page) tab = 'valowish';
        });
      } else if (mounted && widget.page) {
        toast(context, 'Your page is off or this account isn\'t on it: turn it on in Share profile.');
      }
    });
    riotBadges(widget.puuid).then((r) {
      if (mounted && r != null) setState(() => _vwBadges = r);
    });
    final a = s.riot.active;
    if (a == null) return;
    final api = profileApi(s);
    RankCache.of(s, widget.puuid).then((r) {
      if (mounted && r != null) setState(() => rank = r);
    });
    if (name.isEmpty) {
      api.names(a, [widget.puuid]).then((n) {
        if (mounted && n[widget.puuid] != null) {
          setState(() {
            name = n[widget.puuid]!.$1;
            tag = n[widget.puuid]!.$2;
          });
        }
      }).catchError((_) {});
    }
    _matches(s, a);
  }

  Future<void> _matches(AppScope s, RiotAccount a) async {
    try {
      final ids = await profileApi(s).matchIds(a, widget.puuid, count: 8, queue: queue);
      final out = <MatchDetail>[];
      for (final id in ids) {
        try {
          out.add(MatchDetail.fromJson(await s.riot.client.matchJson(a, id)));
        } catch (_) {}
        if (mounted) setState(() => matches = [...out]);
      }
      if (mounted) setState(() => matches = out);
    } catch (_) {
      if (mounted) setState(() => matches = const []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (!asked) _load(s);
    final dd = DiscoverData.instance;
    dd.ensureAgents();
    dd.ensureMaps();
    s.catalog.ensure('playercards');
    // Their card: passed in, yours from Riot, or from one of their recent matches.
    var cardId = widget.card.toLowerCase();
    if (cardId.isEmpty) cardId = Identities.of(s, widget.puuid).card;
    if (cardId.isEmpty) {
      for (final m in matches ?? const <MatchDetail>[]) {
        for (final p in (m.raw['players'] as List? ?? const []).whereType<Map>()) {
          if ('${p['subject']}' == widget.puuid && '${p['playerCard'] ?? ''}'.isNotEmpty) cardId = '${p['playerCard']}'.toLowerCase();
        }
        if (cardId.isNotEmpty) break;
      }
    }
    var level = widget.level;
    if (level == 0) level = Identities.of(s, widget.puuid).level;
    if (level == 0) {
      for (final m in matches ?? const <MatchDetail>[]) {
        for (final p in (m.raw['players'] as List? ?? const []).whereType<Map>()) {
          if ('${p['subject']}' == widget.puuid && (p['accountLevel'] as num?) != null) level = (p['accountLevel'] as num).toInt();
        }
        if (level > 0) break;
      }
    }
    final card = cardId.isEmpty ? null : s.catalog.item('playercards:$cardId');
    final title = tag.isEmpty ? (name.isEmpty ? 'Player' : name) : '$name#$tag';
    final ag = dd.agent(widget.agent);
    return Scaffold(
      appBar: AppBar(title: Text(title), actions: [
        if (name.isNotEmpty && tag.isNotEmpty && widget.puuid != s.riot.active?.puuid)
          IconButton(tooltip: 'Invite to party', icon: const Icon(Icons.person_add_alt_1), onPressed: () => invitePlayer(context, name, tag)),
        if (RiotChat.instance.friends[widget.puuid] != null)
          IconButton(tooltip: 'Chat', icon: const Icon(Icons.chat_bubble_outline), onPressed: () => openChat(context, RiotChat.instance.friends[widget.puuid]!)),
        // 10.0: online alert for this player, on or off at a glance.
        if (widget.puuid != s.riot.active?.puuid) AlertBell(puuid: widget.puuid, name: name),
      ]),
      body: ListenableBuilder(
        listenable: DiscoverData.instance,
        builder: (context, _) => ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 60), children: [
          CutClip(cut: 14, child: SizedBox(
              height: 130,
              child: Stack(fit: StackFit.expand, children: [
                if (card != null && card.hero.isNotEmpty) webImage(card.hero, fit: BoxFit.cover) else const ColoredBox(color: VColors.panel2),
                const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [VColor(0xEE080B10), VColor(0x55080B10)]))),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(children: [
                    Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(border: Border.all(color: VColors.red, width: 2)),
                      child: card != null && card.icon.isNotEmpty ? webImage(card.icon, fit: BoxFit.cover) : const Icon(Icons.person, size: 36),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text.rich(TextSpan(children: [
                          TextSpan(text: name.isEmpty ? 'Player' : name, style: VText.d(22, weight: FontWeight.w900)),
                          if (tag.isNotEmpty) TextSpan(text: '#$tag', style: VText.b(14, color: VColors.muted)),
                        ])),
                        if (level > 0) Text('Level $level', style: VText.b(13, color: VColors.text)),
                        // 13.1: the VALOWISH account behind this Riot account.
                        if ((_vw ?? _vwBadges) != null) Padding(padding: const EdgeInsets.only(top: 4), child: VwBadgeRow(data: {...?_vwBadges, ...?_vw}, compact: true, onDark: true)),
                        // 18.0.2: the owner's collector profile.
                        if ('${_vwBadges?['collector'] ?? ''}'.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              IconButton.outlined(
                                tooltip: 'Collector profile',
                                visualDensity: VisualDensity.compact,
                                style: IconButton.styleFrom(foregroundColor: VColors.gold, side: const BorderSide(color: VColors.gold)),
                                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CollectorProfile(username: '${_vwBadges!['collector']}'))),
                                icon: const Icon(Icons.style_outlined, size: 18),
                              ),
                              const SizedBox(width: 6),
                              // 34.0: and their VALOWISH profile.
                              IconButton.outlined(
                                tooltip: 'VALOWISH profile',
                                visualDensity: VisualDensity.compact,
                                style: IconButton.styleFrom(side: const BorderSide(color: VColors.red)),
                                onPressed: () => openProfileLink(context, '${_vwBadges!['collector']}'),
                                icon: Image.asset('assets/branding/valowish-mark-256.png', width: 18, height: 18, filterQuality: FilterQuality.medium),
                              ),
                            ]),
                          ),
                      ]),
                    ),
                  ]),
                ),
              ]),
            ),
          ),
          if (ag != null) ...[
            const SizedBox(height: 14),
            Text('Agent', style: VText.d(20, weight: FontWeight.w900)),
            const SizedBox(height: 6),
            Panel(padding: const EdgeInsets.all(10), child: Row(children: [SizedBox(width: 36, height: 36, child: webImage(ag.icon)), const SizedBox(width: 10), Text(ag.name, style: VText.b(15, weight: FontWeight.w800))])),
          ],
          const SizedBox(height: 14),
          Text('Rank', style: VText.d(20, weight: FontWeight.w900)),
          const SizedBox(height: 6),
          Panel(
            padding: EdgeInsets.zero,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: rank == null
                    ? const Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)))
                    : Row(children: [
                        Expanded(child: Column(children: [Text('Current', style: VText.b(12, color: VColors.muted)), RankBadge(tier: rank!.tier, size: 48, label: false), Text(rankName(s, rank!.tier), style: VText.b(14, weight: FontWeight.w800)), Text('${rank!.rr} RR', style: VText.b(12, color: VColors.muted))])),
                        Expanded(child: Column(children: [Text('Peak', style: VText.b(12, color: VColors.muted)), RankBadge(tier: rank!.peakTier, size: 48, label: false), Text(rankName(s, rank!.peakTier), style: VText.b(14, weight: FontWeight.w800))])),
                      ]),
              ),
              const Divider(height: 1),
              ListTile(
                title: Text('Rank History', style: VText.b(14, weight: FontWeight.w800)),
                subtitle: Text('Every act, peak and act rank badge', style: VText.b(12, color: VColors.muted)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => RankHistoryScreen(puuid: widget.puuid, title: title.toUpperCase()))),
              ),
            ]),
          ),
          const SizedBox(height: 14),
          CutTabs(
            tabs: [if (_vw != null) ('valowish', 'VALOWISH'), if ((_vw ?? _vwBadges) != null) ('badges', 'Badges'), ('matches', 'Matches'), ('mastery', 'Mastery'), if (widget.loadout != null) ('loadout', 'Loadout'), ('tracker', 'tracker.gg')],
            assets: const {'valowish': 'assets/branding/valowish-mark-256.png'},
            icons: const {'valowish': Icons.public, 'badges': Icons.military_tech_outlined, 'matches': Icons.sports_esports_outlined, 'mastery': Icons.person_pin_outlined, 'loadout': Icons.inventory_2_outlined, 'tracker': Icons.query_stats},
            value: tab,
            onChanged: (v) => setState(() => tab = v),
          ),
          const SizedBox(height: 10),
          if (tab == 'valowish' && _vw != null)
            SharedProfileView(data: _vw!, focus: widget.puuid)
          else if (tab == 'badges')
            // 18.0: every badge of the VALOWISH account this Riot profile belongs to.
            Panel(child: VwBadgeRow(data: {...?_vwBadges, ...?_vw}, all: true))
          else if (tab == 'tracker')
            ..._tracker(name, tag)
          else if (tab == 'mastery')
            ..._mastery(s)
          else if (tab == 'loadout' && widget.loadout != null)
            ..._loadout(s)
          else
            ..._history(s),
        ]),
      ),
    );
  }

  void _loadMastery(AppScope s) {
    final a = s.riot.active;
    if (a == null) {
      mastery = const [];
      return;
    }
    mastery = null;
    profileApi(s).mastery(a, puuid: widget.puuid).then((m) {
      if (mounted) setState(() => mastery = m);
    }).catchError((_) {
      if (mounted) setState(() => mastery = const []);
    });
  }

  /// Every agent they have mastery with: lifetime level, this act, last act, points.
  List<Widget> _mastery(AppScope s) {
    if (mastery == null && !_masteryAsked) {
      _masteryAsked = true;
      _loadMastery(s);
    }
    final dd = DiscoverData.instance;
    if (s.riot.active == null) return [const Muted('Sign in with a Riot account to see Agent Mastery.')];
    if (mastery == null) return [const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))];
    if (mastery!.isEmpty) return [const Padding(padding: EdgeInsets.symmetric(vertical: 30), child: Center(child: Muted('No Agent Mastery yet, or Riot doesn\'t share it for this player.')))];
    final list = [...mastery!];
    switch (masterySort) {
      case 'act':
        list.sort((a, b) => b.act != a.act ? b.act.compareTo(a.act) : b.points.compareTo(a.points));
      case 'name':
        list.sort((a, b) => (dd.agent(a.agent)?.name ?? '').compareTo(dd.agent(b.agent)?.name ?? ''));
      default:
        list.sort((a, b) => b.lifetime != a.lifetime ? b.lifetime.compareTo(a.lifetime) : b.points.compareTo(a.points));
    }
    final totalLevels = mastery!.fold<int>(0, (x, m) => x + m.lifetime);
    final top = [...mastery!]..sort((a, b) => b.lifetime.compareTo(a.lifetime));
    Widget stat(String v, String l) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
            decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 8, side: const BorderSide(color: VColors.line))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              FittedBox(fit: BoxFit.scaleDown, child: Text(v, style: VText.d(24, weight: FontWeight.w900))),
              Text(l, style: VText.m(9)),
            ]),
          ),
        );
    return [
      Row(children: [
        stat('${mastery!.length}', 'AGENTS'),
        const SizedBox(width: 6),
        stat('$totalLevels', 'LEVELS IN TOTAL'),
        const SizedBox(width: 6),
        stat(dd.agent(top.first.agent)?.name.toUpperCase() ?? '—', 'HIGHEST · LVL ${top.first.lifetime}'),
      ]),
      const SizedBox(height: 10),
      Wrap(spacing: 6, children: [
        for (final (k, l) in const [('lifetime', 'Lifetime level'), ('act', 'This act'), ('name', 'Name')])
          ChoiceChip(label: Text(l), selected: masterySort == k, showCheckmark: false, onSelected: (_) => setState(() => masterySort = k)),
      ]),
      const SizedBox(height: 10),
      LayoutBuilder(builder: (context, box) {
        final cols = box.maxWidth > 900 ? 4 : box.maxWidth > 560 ? 3 : 2;
        final w = (box.maxWidth - 8 * (cols - 1)) / cols;
        return Wrap(spacing: 8, runSpacing: 8, children: [
          for (final m in list) SizedBox(width: w, child: _masteryCard(m, dd.agent(m.agent))),
        ]);
      }),
      const SizedBox(height: 8),
      const Muted('Lifetime level grows forever; the act level starts over each act. Rewards unlock every 5 lifetime levels.', size: 11),
    ];
  }

  Widget _masteryCard(MasteryAgent m, AgentInfo? a) {
    final c = a == null ? VColors.lineHi : agentColor(a);
    final next = ((m.lifetime ~/ 5) + 1) * 5;
    final prog = (m.lifetime % 5) / 5;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: a == null ? null : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AgentPage(agent: a))),
        child: ClipPath(
          clipper: ShapeBorderClipper(shape: cutShape(cut: 12)),
          child: Container(
            height: 190,
            decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [c.withValues(alpha: 0.6), const VColor(0xFF0B1015)])),
            child: Stack(children: [
              if (a != null && a.portrait.isNotEmpty)
                Positioned(right: -30, top: 0, bottom: 40, width: 190, child: Opacity(opacity: 0.9, child: webImage(a.portrait, fit: BoxFit.cover, alignment: Alignment.topCenter))),
              const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.center, colors: [VColor(0xF20B1015), VColor(0x000B1015)])))),
              Positioned(
                left: 12,
                top: 10,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('LEVEL', style: VText.m(8, color: VColors.white70)),
                  Text('${m.lifetime}', style: VText.d(40, weight: FontWeight.w900)),
                ]),
              ),
              Positioned(
                left: 12,
                right: 12,
                bottom: 10,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text((a?.name ?? 'Agent').toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(20, weight: FontWeight.w900)),
                  Text('Act ${m.act}${m.lastAct > 0 ? ' · last act ${m.lastAct}' : ''} · ${m.points} MP', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(11, color: VColors.text, weight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(value: prog, minHeight: 4, backgroundColor: VColors.white12, valueColor: AlwaysStoppedAnimation(c)),
                  ),
                  const SizedBox(height: 3),
                  Text('Next reward at level $next', style: VText.m(8)),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  /// Their tracker.gg page, right inside the profile.
  List<Widget> _tracker(String name, String tag) {
    if (name.isEmpty) return [const Muted('This player hides their name, so tracker.gg can\'t be opened.')];
    final url = 'https://tracker.gg/valorant/profile/riot/${Uri.encodeComponent(tag.isEmpty ? name : '$name#$tag')}/overview';
    return [
      Row(children: [
        Expanded(child: Text('tracker.gg', style: VText.d(20, weight: FontWeight.w900))),
        TextButton.icon(onPressed: () => openTracker(name, tag), icon: const Icon(Icons.open_in_new, size: 16), label: const Text('OPEN IN BROWSER')),
      ]),
      const SizedBox(height: 6),
      if (riotWebViewSupported)
        SizedBox(
          height: MediaQuery.of(context).size.height * 0.78,
          child: CutClip(
            cut: 10,
            child: InAppWebView(
              initialUrlRequest: URLRequest(url: WebUri(url)),
              initialSettings: InAppWebViewSettings(transparentBackground: true, javaScriptEnabled: true),
              gestureRecognizers: {Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer())},
            ),
          ),
        )
      else
        const Muted('Open it in your browser on this device.'),
    ];
  }

  List<Widget> _history(AppScope s) {
    final dd = DiscoverData.instance;
    return [
      Row(children: [
        Expanded(child: Text('Match History', style: VText.d(20, weight: FontWeight.w900))),
        PopupMenuButton<String>(
          initialValue: queue,
          onSelected: (v) {
            setState(() {
              queue = v;
              matches = null;
            });
            final a = s.riot.active;
            if (a != null) _matches(s, a);
          },
          itemBuilder: (_) => [
            for (final q in const ['', 'competitive', 'unrated', 'swiftplay', 'spikerush', 'deathmatch', 'premier']) PopupMenuItem(value: q, child: Text(q.isEmpty ? 'All' : queueName(q))),
          ],
          child: Chip(label: Text(queue.isEmpty ? 'ALL' : queueName(queue))),
        ),
      ]),
      const SizedBox(height: 6),
      if (matches == null) const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())),
      if (matches != null && matches!.isEmpty) const Muted('No recent matches (or the profile is private).'),
      for (final m in matches ?? const <MatchDetail>[])
        Builder(builder: (_) {
          final p = m.player(widget.puuid);
          final map = dd.mapByUrl(m.map);
          final my = p == null ? 0 : m.teamRounds[p.team] ?? 0;
          final other = p == null ? 0 : m.teamRounds.entries.where((e) => e.key != p.team).fold<int>(0, (x, e) => e.value > x ? e.value : x);
          final won = p == null ? null : m.teamWon[p.team];
          final ago = DateTime.now().difference(m.start);
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: InkWell(
              onTap: () => openMatchDetails(context, m, me: widget.puuid),
              child: CutClip(cut: 12, child: SizedBox(
                  height: 110,
                  child: Stack(fit: StackFit.expand, children: [
                    if (map != null) webImage(map.listImage.isNotEmpty ? map.listImage : map.splash, fit: BoxFit.cover),
                    const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [VColor(0x00000000), VColor(0xEE080B10)]))),
                    Positioned(
                      left: 12,
                      right: 12,
                      bottom: 10,
                      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text.rich(TextSpan(children: [
                              TextSpan(text: '${map?.name ?? 'Match'}  $my - $other  ', style: VText.d(18, weight: FontWeight.w900)),
                              TextSpan(text: won == true ? 'Victory' : won == false ? 'Defeat' : '', style: VText.b(12, weight: FontWeight.w800, color: won == true ? VColors.green : VColors.red)),
                            ])),
                            Text('K/D/A: ${p?.kills ?? 0}/${p?.deaths ?? 0}/${p?.assists ?? 0} · ${ago.inHours < 24 ? '${ago.inHours}h ago' : '${ago.inDays}d ago'}', style: VText.b(12, color: VColors.text)),
                          ]),
                        ),
                        Text(queueName(m.queue), style: VText.m(9, color: VColors.text)),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
          );
        }),
    ];
  }

  List<Widget> _loadout(AppScope s) {
    final guns = widget.loadout!;
    final weapons = s.catalog.weaponList;
    return [
      for (final w in weapons)
        if (guns[w.id.toLowerCase()] != null)
          Builder(builder: (_) {
            final g = guns[w.id.toLowerCase()]!;
            final skin = s.catalog.item('${g['skin'] ?? ''}'.toLowerCase());
            final buddy = g['buddy'] == null ? null : s.catalog.item(s.catalog.idForRiot('buddies', '${g['buddy']}') ?? '');
            // Their variant: its picture and name (the first chroma is the base look).
            final chromaId = '${g['chroma'] ?? ''}';
            final ci = skin.chromas.indexWhere((c) => c.id.toLowerCase() == chromaId);
            final chroma = ci > 0 ? skin.chromas[ci] : null;
            final lv = skin.levelInfo.indexWhere((l) => l.id.toLowerCase() == '${g['level'] ?? ''}');
            final art = chroma != null && chroma.render.isNotEmpty ? chroma.render : skin.icon;
            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Panel(
                padding: const EdgeInsets.all(10),
                child: Row(children: [
                  SizedBox(width: 110, height: 48, child: art.isEmpty ? Icon(Icons.gps_fixed, color: VColors.muted) : webImage(art, fit: BoxFit.contain)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(w.name, style: VText.b(14, weight: FontWeight.w800)),
                      Text(skin.known && !skin.isDefault ? skin.name : 'Standard ${w.name}', style: VText.b(12, color: VColors.muted)),
                      if (chroma != null || lv > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Row(children: [
                            if (chroma != null && chroma.swatch.isNotEmpty) Padding(padding: const EdgeInsets.only(right: 5), child: SizedBox(width: 14, height: 14, child: webImage(chroma.swatch))),
                            Flexible(
                              child: Text(
                                  [if (chroma != null) 'Variant ${ci + 1}: ${chroma.name.replaceFirst(skin.name, '').replaceAll(RegExp(r'^[\s\-–(]+|[)\s]+$'), '').trim().isEmpty ? chroma.name : chroma.name.replaceFirst(skin.name, '').replaceAll(RegExp(r'^[\s\-–(]+|[)\s]+$'), '').trim()}', if (lv > 0) 'Level ${lv + 1}'].join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: VText.m(9, color: VColors.gold)),
                            ),
                          ]),
                        ),
                    ]),
                  ),
                  if (buddy != null && buddy.icon.isNotEmpty) SizedBox(width: 28, height: 28, child: webImage(buddy.icon)),
                ]),
              ),
            );
          }),
    ];
  }
}
