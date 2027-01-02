// Any player's profile (from a match, the live game or the leaderboard): card,
// level, rank now and peak, rank history and recent matches you can open.
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../data/rewards.dart';
import '../data/catalog.dart' show Item;
import '../data/identity.dart';
import '../data/riot_people.dart' show RiotPeople;
import '../riot/riot_web_auth.dart' show riotWebViewSupported;

import '../data/discover_data.dart';
import '../riot/riot_client.dart';
import '../riot/riot_profile.dart';
import 'friends_screen.dart' show invitePlayer, openChat, AlertBell;
import '../riot/riot_chat.dart';
import 'match_details.dart';
import 'discover_screen.dart' show agentColor, AgentPage;
import 'person.dart' show riotOwner;
import 'card_deck.dart' show DeckPill, DeckTitle;
import 'card_shop.dart' show pagePad;
import 'played_together.dart';
import 'profile_page.dart' show openProfile;
import 'profile_parts.dart' show MatchTile, ProfileEmpty, ProfileTabs, ProfileTile, RankPlate, TileGrid;
import 'riot_ui.dart';
import 'riot_mark.dart' show VwMark;
import 'net_image.dart';
import 'profile_tools.dart' show rankName, profileApi, RankHistoryScreen, RankCache;
import 'vw_badges.dart' show badgeChip;
import 'riot_screens.dart' show WebPageGone;
import 'theme.dart';
import 'widgets.dart';
import 'premium_tabs.dart';

Future<void> openPlayerProfile(BuildContext context, {required String puuid, String name = '', String tag = '', int level = 0, String agent = '', String card = '', Map<String, Map>? loadout, bool person = false}) async {
  if (puuid != AppScope.of(context).riot.active?.puuid) Rewards.instance.player(puuid);
  // 37.0: the Riot page, with what Riot knows right now, from every match. Where
  // you look for the [person] (friends, find a player), their profile first.
  if (person && puuid.isNotEmpty && puuid != AppScope.of(context).riot.active?.puuid) {
    final link = await riotOwner(puuid).timeout(const Duration(milliseconds: 900), onTimeout: () => '');
    if (!context.mounted) return;
    if (link.isNotEmpty) return openProfile(context, link, tab: 'valorant', focus: puuid);
  }
  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => PlayerProfileScreen(puuid: puuid, name: name, tag: tag, level: level, agent: agent, card: card, loadout: loadout)));
}

class PlayerProfileScreen extends StatefulWidget {
  const PlayerProfileScreen({super.key, required this.puuid, this.name = '', this.tag = '', this.level = 0, this.agent = '', this.card = '', this.loadout});
  final String puuid, name, tag, agent, card;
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
  /// Their Agent Mastery (11.2), loaded when the tab opens.
  List<MasteryAgent>? mastery;
  String masterySort = 'lifetime';
  bool _masteryAsked = false;

  void _load(AppScope s) {
    asked = true;
    name = widget.name;
    tag = widget.tag;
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
        builder: (context, _) => ListView(padding: pagePad(context, top: 8, bottom: 60), children: [
          _hero(card, level, ag),
          const SizedBox(height: 12),
          _ranks(s, title),
          if (matches != null && matches!.isNotEmpty) ...[const SizedBox(height: 10), _form(matches!)],
          // 39.0: the games you two were in.
          if (!s.data.riotProfiles.containsKey(widget.puuid)) PlayedTogether(theirs: [widget.puuid], name: name.isEmpty ? 'them' : name, compact: true),
          const SizedBox(height: 14),
          ProfileTabs(
            [('matches', 'Matches', Icons.sports_esports_outlined), ('mastery', 'Mastery', Icons.person_pin_outlined), if (widget.loadout != null) ('loadout', 'Loadout', Icons.inventory_2_outlined), ('tracker', 'tracker.gg', Icons.query_stats)],
            value: tab,
            onChanged: (v) => setState(() => tab = v),
          ),
          const SizedBox(height: 14),
          if (tab == 'tracker')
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

  /// Their banner, picture and name, with the agent they play right now.
  Widget _hero(Item? card, int level, AgentInfo? ag) {
    final narrow = MediaQuery.sizeOf(context).width < 560, pic = narrow ? 84.0 : 112.0;
    return Container(
      height: narrow ? 188 : 232,
      decoration: ShapeDecoration(color: const Color(0xFF10161D), shape: cutShape(cut: 18, side: BorderSide(color: VColors.red.withValues(alpha: 0.6), width: 1.4))),
      clipBehavior: Clip.antiAlias,
      child: Stack(fit: StackFit.expand, children: [
        if (card != null && card.hero.isNotEmpty) webImage(card.hero, fit: BoxFit.cover),
        const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x260A0D12), Color(0x4D0A0D12), Color(0xF00A0D12)]))),
        if (ag != null && ag.portrait.isNotEmpty) Positioned(right: narrow ? -40 : 10, top: 8, bottom: 0, width: narrow ? 190 : 260, child: Opacity(opacity: narrow ? 0.5 : 0.95, child: webImage(ag.portrait, fit: BoxFit.cover, alignment: Alignment.topCenter))),
        Positioned(
          left: 16,
          right: 16,
          bottom: 15,
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Container(
              width: pic,
              height: pic,
              decoration: BoxDecoration(color: const Color(0xFF151C25), border: Border.all(color: VColors.red, width: 2)),
              child: card != null && card.icon.isNotEmpty ? webImage(card.small.isNotEmpty ? card.small : card.icon, fit: BoxFit.cover) : const Icon(Icons.person, size: 44, color: Colors.white38),
            ),
            const SizedBox(width: 15),
            Expanded(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(name.isEmpty ? 'Player' : name, maxLines: 1, style: VText.d(narrow ? 31 : 44, weight: FontWeight.w900, color: Colors.white)),
                ),
                Text([if (tag.isNotEmpty) '#$tag', if (level > 0) 'level $level', if (ag != null) 'plays ${ag.name}'].join(', '), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(14.5, color: Colors.white70, weight: FontWeight.w600)),
                // 37.0: the VALOWISH badge they show.
                ListenableBuilder(
                  listenable: RiotPeople.instance,
                  builder: (context, _) {
                    final b = RiotPeople.instance.of(widget.puuid)?.badge ?? '';
                    return b.isEmpty ? const SizedBox.shrink() : Padding(padding: const EdgeInsets.only(top: 6), child: badgeChip(b, compact: true));
                  },
                ),
              ]),
            ),
            VwMark(widget.puuid, size: 58, pad: const EdgeInsets.only(left: 10)),
          ]),
        ),
      ]),
    );
  }

  /// Rank now, peak, and every act behind them.
  Widget _ranks(AppScope s, String title) {
    void history() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => RankHistoryScreen(puuid: widget.puuid, title: title.toUpperCase())));
    final r = rank;
    Color of(int tier) => Color(s.content.rank(tier)?.color ?? 0xFF8A97A6);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TileGrid([
        RankPlate('Rank now', icon: r == null || r.tier < 3 ? '' : s.content.rank(r.tier)?.icon ?? '', name: r == null ? 'Looking…' : rankName(s, r.tier), sub: r == null || r.tier < 3 ? '' : '${r.rr} RR', color: r == null ? VColors.muted : of(r.tier), onTap: history),
        RankPlate('Peak', icon: r == null || r.peakTier < 3 ? '' : s.content.rank(r.peakTier)?.icon ?? '', name: r == null ? 'Looking…' : rankName(s, r.peakTier), color: r == null ? VColors.muted : of(r.peakTier), onTap: history),
      ], phone: 2, tablet: 2, wide: 2),
      const SizedBox(height: 8),
      OutlinedButton.icon(onPressed: history, icon: const Icon(Icons.history, size: 18), label: const Text('Every act and rank badge')),
    ]);
  }

  /// How they did in the matches below.
  Widget _form(List<MatchDetail> l) {
    final f = PlayerForm.of(l, widget.puuid), a = f.agents.isEmpty ? null : DiscoverData.instance.agent(f.agents.first.$1);
    final last = 'last ${f.games} match${f.games == 1 ? '' : 'es'}';
    return TileGrid([
      ProfileTile('Win rate', ProfileTile.number(f.winRate), icon: Icons.emoji_events_outlined, color: VColors.green, sub: f.decided == 0 ? last : '${f.wins} won, ${f.decided - f.wins} lost'),
      ProfileTile('K/D', ProfileTile.number(f.kd.toStringAsFixed(2)), icon: Icons.gps_fixed, color: f.kd >= 1 ? VColors.green : VColors.amber, sub: last),
      ProfileTile('Combat score', ProfileTile.number(f.acs == 0 ? '–' : '${f.acs}'), icon: Icons.bolt, color: VColors.gold, sub: 'a round'),
      ProfileTile('Headshots', ProfileTile.number(f.hs == null ? '–' : '${(f.hs! * 100).round()}%'), icon: Icons.adjust, color: VColors.violet, sub: last),
      if (a != null) ProfileTile('Plays most', ProfileTile.number(a.name), image: a.icon, color: VColors.red, sub: '${f.agents.first.$2} of ${f.games}'),
    ], phone: 2, tablet: 5, wide: 5);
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
    if (mastery!.isEmpty) return [const Padding(padding: EdgeInsets.symmetric(vertical: 30), child: Center(child: EmptyPlate('No Agent Mastery yet, or Riot doesn\'t share it for this player.')))];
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
    return [
      TileGrid([
        ProfileTile('Agents', ProfileTile.number('${mastery!.length}'), icon: Icons.groups_outlined, color: VColors.red),
        ProfileTile('Levels in all', ProfileTile.number('$totalLevels'), icon: Icons.stacked_line_chart, color: VColors.gold),
        ProfileTile('Highest', ProfileTile.number(dd.agent(top.first.agent)?.name ?? '–'), image: dd.agent(top.first.agent)?.icon ?? '', color: VColors.violet, sub: 'level ${top.first.lifetime}'),
      ], phone: 3, tablet: 3, wide: 3),
      const SizedBox(height: 12),
      Wrap(spacing: 6, children: [
        for (final (k, l) in const [('lifetime', 'Lifetime level'), ('act', 'This act'), ('name', 'Name')])
          PremiumChip(label: Text(l), selected: masterySort == k, showCheckmark: false, onSelected: (_) => setState(() => masterySort = k)),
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
                  Text('Level', style: VText.b(13, color: VColors.white70, weight: FontWeight.w700)),
                  Text('${m.lifetime}', style: VText.d(40, weight: FontWeight.w900)),
                ]),
              ),
              Positioned(
                left: 12,
                right: 12,
                bottom: 10,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text((a?.name ?? 'Agent').toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(20, weight: FontWeight.w900)),
                  Text('This act ${m.act}${m.lastAct > 0 ? ', last act ${m.lastAct}' : ''}, ${m.points} points', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12.5, color: VColors.text, weight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(value: prog, minHeight: 4, backgroundColor: VColors.white12, valueColor: AlwaysStoppedAnimation(c)),
                  ),
                  const SizedBox(height: 3),
                  Text('Next reward at level $next', style: VText.b(12, color: VColors.white70)),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  bool _webGone = false;

  /// Their tracker.gg page, right inside the profile.
  List<Widget> _tracker(String name, String tag) {
    if (name.isEmpty) return [const Muted('This player hides their name, so tracker.gg can\'t be opened.')];
    final url = 'https://tracker.gg/valorant/profile/riot/${Uri.encodeComponent(tag.isEmpty ? name : '$name#$tag')}/overview';
    return [
      Row(children: [
        Expanded(child: Text('tracker.gg', style: VText.d(22, weight: FontWeight.w900))),
        TextButton.icon(onPressed: () => openTracker(name, tag), icon: const Icon(Icons.open_in_new, size: 16), label: const Text('Open in browser')),
      ]),
      const SizedBox(height: 6),
      if (riotWebViewSupported)
        SizedBox(
          height: MediaQuery.of(context).size.height * 0.78,
          child: CutClip(
            cut: 10,
            child: _webGone ? WebPageGone(onRetry: () => setState(() => _webGone = false)) : InAppWebView(
              initialUrlRequest: URLRequest(url: WebUri(url)),
              initialSettings: InAppWebViewSettings(transparentBackground: true, javaScriptEnabled: true, useOnRenderProcessGone: true),
              onRenderProcessGone: (c, _) {
                if (mounted) setState(() => _webGone = true);
              },
              gestureRecognizers: {Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer())},
            ),
          ),
        )
      else
        const Muted('Open it in your browser on this device.'),
    ];
  }

  List<Widget> _history(AppScope s) {
    final l = matches;
    return [
      DeckTitle('LATEST MATCHES',
          icon: Icons.sports_esports_outlined,
          color: VColors.green,
          sub: queue.isEmpty ? 'Tap one for everything about it' : 'Only ${niceQueue(queue).toLowerCase()}',
          trailing: PopupMenuButton<String>(
            tooltip: 'Mode',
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
              for (final q in const ['', 'competitive', 'unrated', 'swiftplay', 'spikerush', 'deathmatch', 'premier']) PopupMenuItem(value: q, child: Text(q.isEmpty ? 'Every mode' : niceQueue(q))),
            ],
            child: IgnorePointer(child: DeckPill(icon: Icons.tune, label: queue.isEmpty ? 'Every mode' : niceQueue(queue), on: queue.isNotEmpty, onTap: () {})),
          )),
      if (l == null) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
      if (l != null && l.isEmpty) const ProfileEmpty(Icons.sports_esports_outlined, 'No recent matches', 'They haven\'t played lately, or Riot keeps their matches private.'),
      LayoutBuilder(builder: (context, box) {
        final two = box.maxWidth >= 1000, w = two ? (box.maxWidth - 10) / 2 : box.maxWidth;
        return Wrap(spacing: 10, runSpacing: 9, children: [
          for (final m in l ?? const <MatchDetail>[]) SizedBox(width: w, child: MatchTile(matchMap(s, m, widget.puuid), onTap: () => openMatchDetails(context, m, me: widget.puuid))),
        ]);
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
