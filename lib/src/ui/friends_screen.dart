// Social → Friends, Inbox, Requests (7.0): your Riot friends with their player
// card, banner, level and ranks, live status with the real mode names, hold a
// friend for options (invite, chat, profile, tracker.gg), and a VALORANT-style
// chat that is your Riot chat (the same messages as in the game).
import 'package:flutter/material.dart';
import '../platform/background_service.dart';
import '../platform/chat_watch.dart';
import 'package:flutter/services.dart';
import '../data/store_prefs.dart';

import '../riot/party.dart';
import '../riot/riot_chat.dart';
import '../riot/riot_client.dart';
import '../riot/riot_profile.dart' show ProfileApi;
import 'package:shared_preferences/shared_preferences.dart';
import 'mailbox_screen.dart';
import 'net_image.dart';
import 'player_profile.dart' show openPlayerProfile;
import 'profile_tools.dart' show RankPair;
import 'theme.dart';
import 'widgets.dart';

/// A Riot game's short badge and brand colours: (badge, accent, dark).
(String, Color, Color) gameStyle(String game) => switch (game) {
      'League of Legends' => ('LoL', const VColor(0xFFC89B3C), const VColor(0xFF091428)),
      'Teamfight Tactics' => ('TFT', const VColor(0xFFE8A33B), const VColor(0xFF1A1435)),
      'Legends of Runeterra' => ('LoR', const VColor(0xFFD4A542), const VColor(0xFF0D2B3E)),
      '2XKO' => ('2XKO', const VColor(0xFFFF3C5F), const VColor(0xFF1A0B2E)),
      'Wild Rift' => ('WR', const VColor(0xFF39C0FF), const VColor(0xFF0A1A2E)),
      _ => (game.split(' ').where((w) => w.isNotEmpty).map((w) => w[0]).take(3).join().toUpperCase(), const VColor(0xFF9AA3AD), const VColor(0xFF151C24)),
    };

Color presenceColor(RiotFriend f) => !f.online
    ? VColors.dim
    : f.valorant == null
        ? VColors.muted
        : switch (f.loop) { 'INGAME' => VColors.red, 'PREGAME' => VColors.amber, _ => VColors.green };

String agoText(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inHours < 1) return '${d.inMinutes} min ago';
  if (d.inDays < 1) return '${d.inHours} h ago';
  return '${d.inDays} d ago';
}

void _connect(BuildContext context) {
  final s = AppScope.of(context);
  final a = s.riot.active;
  if (a == null || a.needsSignIn) return;
  // Once this page is drawn: connecting tells everyone who listens, and the tab
  // bar around the page is still being built, which made it disappear.
  WidgetsBinding.instance.addPostFrameCallback((_) => RiotChat.instance.connect(s.riot.client, a));
}

/// Invites a friend to your party (works even with risky features off).
Future<void> inviteFriend(BuildContext context, RiotFriend f) => invitePlayer(context, f.name, f.tag);

/// Invites any Riot ID to your party.
Future<void> invitePlayer(BuildContext context, String name, String tag) async {
  final s = AppScope.of(context);
  final a = s.riot.active;
  if (a == null) return;
  try {
    final api = PartyApi(s.riot.client);
    final p = await api.current(a);
    if (p == null) {
      if (context.mounted) toast(context, 'Open VALORANT first: you need to be in the lobby to invite.');
      return;
    }
    await api.invite(a, p, name, tag);
    if (context.mounted) toast(context, 'Invite sent to $name#$tag');
  } catch (e) {
    if (context.mounted) toast(context, e is RiotException ? e.message : 'Could not invite: $e');
  }
}

Future<void> confirmUnfriend(BuildContext context, RiotFriend f) async {
  final ok = await confirm(context, title: 'Unfriend ${f.name.toUpperCase()}?', message: '${f.riotId} will be removed from your Riot friends list, in the game too.', ok: 'Unfriend', danger: true);
  if (ok && context.mounted) {
    RiotChat.instance.removeFriend(f);
    toast(context, 'Removed ${f.riotId}');
  }
}

Future<void> confirmBlock(BuildContext context, RiotFriend f) async {
  final ok = await confirm(context, title: 'Block ${f.name.toUpperCase()}?', message: '${f.riotId} will be removed from your friends and blocked: they can\'t message you or send you requests. You can unblock them in the Riot Client.', ok: 'Block', danger: true);
  if (ok && context.mounted) {
    RiotChat.instance.blockPlayer(f);
    toast(context, 'Blocked ${f.riotId}');
  }
}

void openChat(BuildContext context, RiotFriend f) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ChatScreen(friend: f)));

/// Hold a friend: invite, chat, profile, tracker.gg, copy Riot ID.
/// 9.0: adds or removes this friend from "Friends coming online" alerts.
/// 10.0: works for any player (chat, profile, menus) and the bell shows its state.
Future<void> toggleOnlineAlert(BuildContext context, RiotFriend f) => toggleAlertFor(context, f.puuid, f.name);

Future<void> toggleAlertFor(BuildContext context, String puuid, String name) async {
  final p = await SharedPreferences.getInstance();
  final on = !SocialNotifyPrefs.chosen(p).contains(puuid);
  await SocialNotifyPrefs.toggleIn(SocialNotifyPrefs.kList, puuid, on);
  if (on) {
    if (!SocialNotifyPrefs.friends(p)) await SocialNotifyPrefs.put(SocialNotifyPrefs.kFriends, true);
    await SocialNotify.refresh(startService: BackgroundService.apply);
  }
  final who = name.isEmpty ? 'this player' : name;
  final when = SocialNotifyPrefs.when(p) == 'online' ? 'comes online' : 'opens VALORANT';
  if (context.mounted) toast(context, on ? 'Alert on: you\'ll get a notification when $who $when.' : 'Alert off for $who.');
}

/// The bell for a player's online alert: filled and gold when on, outline when off.
class AlertBell extends StatelessWidget {
  const AlertBell({super.key, required this.puuid, required this.name, this.size = 22});
  final String puuid, name;
  final double size;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Set<String>>(
        valueListenable: SocialNotifyPrefs.alerts,
        builder: (context, set, _) {
          final on = set.contains(puuid);
          return IconButton(
            tooltip: on ? 'Online alert is on · tap to turn off' : 'Alert me when they\'re online',
            onPressed: () => toggleAlertFor(context, puuid, name),
            icon: Icon(on ? Icons.notifications_active : Icons.notifications_none, size: size, color: on ? VColors.gold : VColors.muted),
          );
        },
      );
}

Future<void> friendMenu(BuildContext context, RiotFriend f) {
  return showModalBottomSheet(
    context: context,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 8), child: FriendRow(friend: f, compact: true)),
          for (final x in [
            (Icons.person_add_alt_1, 'Invite to party', () => inviteFriend(context, f)),
            (Icons.chat_bubble_outline, 'Chat', () => openChat(context, f)),
            (Icons.person_outline, 'Profile', () => openPlayerProfile(context, person: true, puuid: f.puuid, name: f.name, tag: f.tag, card: f.card.isNotEmpty ? f.card : f.lastCard, level: f.level)),
            SocialNotifyPrefs.alertOn(f.puuid)
                ? (Icons.notifications_off_outlined, 'Turn off the online alert', () => toggleOnlineAlert(context, f))
                : (Icons.notifications_active_outlined, 'Alert me when they\'re online', () => toggleOnlineAlert(context, f)),
            (Icons.query_stats, 'tracker.gg', () => openTracker(f.name, f.tag)),
            (Icons.copy, 'Copy Riot ID', () {
              Clipboard.setData(ClipboardData(text: f.riotId));
              toast(context, 'Copied ${f.riotId}');
            }),
            (Icons.person_remove_outlined, 'Unfriend', () => confirmUnfriend(context, f)),
            (Icons.block, 'Block', () => confirmBlock(context, f)),
          ])
            ListTile(
              leading: Icon(x.$1, color: VColors.red),
              title: Text(x.$2, style: VText.b(14, weight: FontWeight.w700)),
              onTap: () {
                Navigator.pop(c);
                x.$3();
              },
            ),
        ]),
      ),
    ),
  );
}

/// One friend: banner from their card, card, name, status, level, rank and peak.
class FriendRow extends StatelessWidget {
  const FriendRow({super.key, required this.friend, this.compact = false, this.onTap, this.leader = false});
  final RiotFriend friend;
  final bool compact, leader;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final f = friend;
    final cardId = f.card.isNotEmpty ? f.card : f.lastCard;
    final card = cardId.isEmpty ? null : s.catalog.item('playercards:$cardId');
    if (cardId.isEmpty) RiotChat.instance.lookupCard(f);
    final level = f.level > 0 ? f.level : f.lastLevel;
    final unread = RiotChat.instance.unread[f.puuid] ?? 0;
    final game = f.online && f.valorant == null && f.otherGame.isNotEmpty ? gameStyle(f.otherGame) : null;
    final body = SizedBox(
      height: 70,
      child: Stack(children: [
        if (game != null) Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [game.$3, game.$2.withValues(alpha: 0.55)])))),
        if (card != null && card.known && card.hero.isNotEmpty) Positioned.fill(child: Opacity(opacity: game != null ? 0.18 : (f.online ? 0.32 : 0.15), child: webImage(card.hero, fit: BoxFit.cover))),
        Positioned.fill(
          child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [VColors.panel.withValues(alpha: 0.96), VColors.panel.withValues(alpha: game != null ? 0.2 : 0.5)]))),
        ),
        if (game != null)
          Positioned(
            right: 8,
            top: 6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(color: game.$3, border: Border.all(color: game.$2)),
              child: Text(game.$1, style: VText.d(11, weight: FontWeight.w900, color: game.$2)),
            ),
          ),
        Positioned(left: 0, top: 0, bottom: 0, child: Container(width: 3, color: presenceColor(f))),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          child: Row(children: [
            SizedBox(
              width: 46,
              height: 46,
              child: Stack(clipBehavior: Clip.none, children: [
                Positioned.fill(
                  child: CutClip(
                    cut: 6,
                    child: card != null && card.known && card.small.isNotEmpty
                        ? Opacity(opacity: f.online ? 1 : 0.55, child: webImage(card.small, fit: BoxFit.cover))
                        : game != null
                            // The game's badge when we don't know their VALORANT card yet.
                            ? Container(
                                decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [game.$2, game.$3])),
                                alignment: Alignment.center,
                                child: Text(game.$1, style: VText.d(14, weight: FontWeight.w900, color: VColors.white)),
                              )
                            : Container(
                                color: VColors.panel2,
                                alignment: Alignment.center,
                                child: Text(f.name.isEmpty ? '?' : f.name[0].toUpperCase(), style: VText.d(20, weight: FontWeight.w900)),
                              ),
                  ),
                ),
                if (level > 0)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: -6,
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        color: const VColor(0xE6000000),
                        child: Text('$level', style: VText.m(8, color: VColors.text)),
                      ),
                    ),
                  ),
              ]),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text.rich(
                  TextSpan(children: [
                    if (leader) const WidgetSpan(alignment: PlaceholderAlignment.middle, child: Padding(padding: EdgeInsets.only(right: 4), child: Icon(Icons.workspace_premium, size: 14, color: VColors.gold))),
                    TextSpan(text: f.name.isEmpty ? f.puuid.substring(0, 8) : f.name, style: VText.b(14, weight: FontWeight.w800)),
                    if (f.tag.isNotEmpty) TextSpan(text: ' #${f.tag}', style: VText.b(11, color: VColors.muted)),
                    // 10.0: the online alert is on for this friend.
                    if (SocialNotifyPrefs.alertOn(f.puuid))
                      const WidgetSpan(alignment: PlaceholderAlignment.middle, child: Padding(padding: EdgeInsets.only(left: 5), child: Icon(Icons.notifications_active, size: 13, color: VColors.gold))),
                  ]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  f.online ? f.status : (f.lastOnline == null ? 'Offline' : 'Offline · ${agoText(f.lastOnline!)}'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: VText.b(11, color: f.online ? presenceColor(f) : VColors.muted),
                ),
              ]),
            ),
            if (unread > 0)
              Container(
                margin: const EdgeInsets.only(right: 6),
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: ShapeDecoration(color: VColors.red, shape: cutShape(cut: 4)),
                child: Text('$unread', style: VText.b(11, weight: FontWeight.w800, color: VColors.white)),
              ),
            if (!compact) RankPair(puuid: f.puuid, fallbackTier: f.tier, size: 22),
          ]),
        ),
      ]),
    );
    return Material(
      color: VColors.panel,
      shape: cutShape(cut: 8, side: const BorderSide(color: VColors.line)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap ?? () => openChat(context, f),
        onLongPress: () => friendMenu(context, f),
        onSecondaryTap: () => friendMenu(context, f),
        child: body,
      ),
    );
  }
}

class FriendsView extends StatefulWidget {
  const FriendsView({super.key, this.showMail = true});
  final bool showMail;
  @override
  State<FriendsView> createState() => _FriendsViewState();
}

/// Sections you collapsed, remembered while the app runs and on the device.
final Set<String> _collapsed = {'offline'};
bool _collapsedLoaded = false;

class _FriendsViewState extends State<FriendsView> {
  String q = '';
  Party? _mine;
  String _mineFor = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _connect(context);
    AppScope.of(context).catalog.ensure('playercards');
    if (!_collapsedLoaded) {
      _collapsedLoaded = true;
      SharedPreferences.getInstance().then((p) {
        final l = p.getStringList('friends_collapsed');
        if (l != null && mounted) {
          setState(() => _collapsed
            ..clear()
            ..addAll(l));
        }
      });
    }
  }

  void _toggle(String k) {
    setState(() => _collapsed.contains(k) ? _collapsed.remove(k) : _collapsed.add(k));
    SharedPreferences.getInstance().then((p) => p.setStringList('friends_collapsed', _collapsed.toList()));
  }

  /// Your own party, fetched once per party, so non-friends in it get names too.
  void _loadMine(String partyId) {
    if (partyId.isEmpty || partyId == _mineFor) return;
    _mineFor = partyId;
    final s = AppScope.of(context);
    final a = s.riot.active;
    if (a == null) return;
    PartyApi(s.riot.client).current(a).then((p) async {
      if (p == null) return;
      final miss = [for (final m in p.members) m.puuid];
      final n = await ProfileApi(s.riot.client).names(a, miss).catchError((_) => <String, (String, String)>{});
      for (final m in p.members) {
        m.name = n[m.puuid]?.$1 ?? '';
        m.tag = n[m.puuid]?.$2 ?? '';
      }
      if (mounted) setState(() => _mine = p);
    }).catchError((_) {});
  }

  Widget _section(String key, String title, int count, Color color, List<Widget> body) {
    final open = !_collapsed.contains(key) || q.isNotEmpty;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      InkWell(
        onTap: () => _toggle(key),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(children: [
            Container(width: 3, height: 16, color: color),
            const SizedBox(width: 8),
            Text('$title ', style: VText.d(18, weight: FontWeight.w900)),
            Text('$count', style: VText.m(11, color: VColors.muted)),
            const Spacer(),
            Icon(open ? Icons.expand_less : Icons.expand_more, color: VColors.muted),
          ]),
        ),
      ),
      if (open) ...[
        if (body.isEmpty) const Padding(padding: EdgeInsets.only(bottom: 8), child: Muted('Nobody here right now.', size: 12)),
        ...body,
      ],
      const SizedBox(height: 4),
    ]);
  }

  /// Friends in the same party show together: leader first, open/closed, size, and anyone in it who isn't your friend.
  List<Widget> _grouped(List<RiotFriend> list) {
    final c = RiotChat.instance;
    final myParty = '${presenceField(c.selfValorant, 'partyId') ?? ''}';
    final groups = <String, List<RiotFriend>>{};
    final solo = <RiotFriend>[];
    for (final f in list) {
      if (f.partyId.isNotEmpty && (f.partySize > 1 || f.partyId == myParty)) {
        groups.putIfAbsent(f.partyId, () => []).add(f);
      } else {
        solo.add(f);
      }
    }
    final out = <Widget>[];
    for (final e in groups.entries) {
      final fs = e.value..sort((a, b) => (b.partyLeader ? 1 : 0) - (a.partyLeader ? 1 : 0));
      final lead = fs.first;
      final withMe = e.key == myParty;
      if (withMe) _loadMine(e.key);
      final mine = withMe && _mine?.id == e.key ? _mine : null;
      final known = {for (final f in fs) f.puuid, c.forPuuid};
      final strangers = mine == null ? <PartyMember>[] : mine.members.where((m) => !known.contains(m.puuid)).toList();
      final size = mine?.members.length ?? lead.partySize;
      final unknown = size - fs.length - (withMe ? 1 : 0) - strangers.length;
      final leaderPuuid = mine?.members.where((m) => m.owner).firstOrNull?.puuid ?? (lead.partyLeader ? lead.puuid : '');
      final open = mine?.open ?? lead.partyOpen;
      out.add(Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 2),
          decoration: ShapeDecoration(color: VColors.panel2.withValues(alpha: 0.5), shape: cutShape(cut: 10, side: BorderSide(color: withMe ? VColors.red : VColors.line))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                const Icon(Icons.groups_2_outlined, size: 16, color: VColors.red),
                Text(withMe ? 'Your party' : 'Party', style: VText.d(15, weight: FontWeight.w900)),
                _tag('$size/${lead.partyMax}', VColors.text),
                _tag(open ? 'OPEN' : 'CLOSED', open ? VColors.green : VColors.muted),
                if (leaderPuuid.isNotEmpty)
                  Text('Leader: ${leaderPuuid == c.forPuuid ? 'you' : (c.friends[leaderPuuid]?.name ?? mine?.members.where((m) => m.puuid == leaderPuuid).firstOrNull?.name ?? 'not your friend')}',
                      style: VText.m(9, color: VColors.gold)),
              ]),
            ),
            for (final f in fs) Padding(padding: const EdgeInsets.only(bottom: 6), child: FriendRow(friend: f, leader: f.puuid == leaderPuuid)),
            for (final m in strangers)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: _StrangerRow(member: m, leader: m.puuid == leaderPuuid),
              ),
            if (unknown > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
                child: Row(children: [
                  const Icon(Icons.person_off_outlined, size: 16, color: VColors.muted),
                  const SizedBox(width: 8),
                  Expanded(child: Text('+$unknown ${unknown == 1 ? 'player' : 'players'} not on your friends list', style: VText.b(12, color: VColors.muted))),
                ]),
              ),
          ]),
        ),
      ));
    }
    for (final f in solo) {
      out.add(Padding(padding: const EdgeInsets.only(bottom: 6), child: FriendRow(friend: f)));
    }
    return out;
  }

  Widget _tag(String t, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(border: Border.all(color: c.withValues(alpha: 0.6))),
        child: Text(t, style: VText.m(9, color: c)),
      );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([RiotChat.instance, SocialNotifyPrefs.alerts]),
      builder: (context, _) {
        final c = RiotChat.instance;
        if (c.connecting && c.friends.isEmpty) return const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()));
        if (c.error != null && !c.connected) {
          return Panel(
            accent: VColors.amber,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c.error!, style: VText.b(13)),
              const SizedBox(height: 8),
              FilledButton(onPressed: () => c.connect(s.riot.client, s.riot.active!), child: const Text('Try again')),
            ]),
          );
        }
        final all = c.sorted.where((f) => q.isEmpty || f.riotId.toLowerCase().contains(q.toLowerCase()) || f.note.toLowerCase().contains(q.toLowerCase())).toList();
        final inVal = all.where((f) => f.online && f.valorant != null && !f.console).toList();
        final console = all.where((f) => f.online && f.console).toList();
        final other = all.where((f) => f.online && f.valorant == null && !f.console && f.otherGame.isNotEmpty).toList();
        final online = all.where((f) => f.online && f.valorant == null && !f.console && f.otherGame.isEmpty).toList();
        final offline = all.where((f) => !f.online).toList();
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (widget.showMail) ...[
            Material(
              color: VColors.panel,
              shape: cutShape(cut: 10, side: const BorderSide(color: VColors.line)),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                leading: const Icon(Icons.mail_outline, color: VColors.red),
                title: Text('Riot Messages', style: VText.b(14, weight: FontWeight.w800)),
                subtitle: Text('Report feedback and notices from Riot', style: VText.b(11, color: VColors.muted)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MailboxScreen())),
              ),
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            onChanged: (v) => setState(() => q = v),
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search friends', isDense: true),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: StatTile('${c.sorted.where((f) => f.online).length}', 'ONLINE', color: VColors.green)),
            const SizedBox(width: 8),
            Expanded(child: StatTile('${c.sorted.where((f) => f.valorant != null).length}', 'IN VALORANT', color: VColors.red)),
            const SizedBox(width: 8),
            Expanded(child: StatTile('${c.sorted.length}', 'FRIENDS')),
          ]),
          const SizedBox(height: 6),
          const Muted('Tap to chat · hold for invite, profile, unfriend, block · tap a section to fold it', size: 11),
          const SizedBox(height: 6),
          _section('valorant', 'IN VALORANT', inVal.length, VColors.red, _grouped(inVal)),
          _section('other', 'OTHER GAMES', other.length, VColors.muted, [for (final f in other) Padding(padding: const EdgeInsets.only(bottom: 6), child: FriendRow(friend: f))]),
          if (console.isNotEmpty || q.isEmpty) _section('console', 'ON CONSOLE', console.length, VColors.amber, _grouped(console)),
          _section('online', 'ONLINE', online.length, VColors.green, [for (final f in online) Padding(padding: const EdgeInsets.only(bottom: 6), child: FriendRow(friend: f))]),
          _section('offline', 'OFFLINE', offline.length, VColors.dim, [for (final f in offline) Padding(padding: const EdgeInsets.only(bottom: 6), child: FriendRow(friend: f))]),
        ]);
      },
    );
  }
}

/// Someone in a party with you who isn't on your friends list.
class _StrangerRow extends StatelessWidget {
  const _StrangerRow({required this.member, required this.leader});
  final PartyMember member;
  final bool leader;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final card = member.card.isEmpty ? null : s.catalog.item('playercards:${member.card.toLowerCase()}');
    final name = (member.incognito && !StorePrefs.instance.on('live.reveal')) || member.name.isEmpty ? 'Player' : member.name;
    return Material(
      color: VColors.panel,
      shape: cutShape(cut: 8, side: const BorderSide(color: VColors.line)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openPlayerProfile(context, person: true, puuid: member.puuid, name: member.name, tag: member.tag, card: member.card, level: member.level),
        child: SizedBox(
          height: 70,
          child: Stack(children: [
            if (card != null && card.known && card.hero.isNotEmpty) Positioned.fill(child: Opacity(opacity: 0.22, child: webImage(card.hero, fit: BoxFit.cover))),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              child: Row(children: [
                SizedBox(width: 46, height: 46, child: CutClip(cut: 6, child: card != null && card.known && card.small.isNotEmpty ? webImage(card.small, fit: BoxFit.cover) : const ColoredBox(color: VColors.panel2))),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      if (leader) const Padding(padding: EdgeInsets.only(right: 4), child: Icon(Icons.workspace_premium, size: 14, color: VColors.gold)),
                      Flexible(child: Text('$name${member.tag.isNotEmpty && (!member.incognito || StorePrefs.instance.on('live.reveal')) ? ' #${member.tag}' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w800))),
                    ]),
                    Text('Not your friend${member.level > 0 ? ' · level ${member.level}' : ''}', style: VText.b(11, color: VColors.amber)),
                  ]),
                ),
                RankPair(puuid: member.puuid, fallbackTier: member.tier, size: 22),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Social → Inbox: every conversation, newest first, with search (8.1).
class InboxView extends StatefulWidget {
  const InboxView({super.key});
  @override
  State<InboxView> createState() => _InboxViewState();
}

class _InboxViewState extends State<InboxView> {
  String q = '';
  bool unreadOnly = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _connect(context);
    AppScope.of(context).catalog.ensure('playercards');
  }

  String _when(BuildContext context, DateTime t) {
    final now = DateTime.now();
    if (t.year == now.year && t.month == now.month && t.day == now.day) return TimeOfDay.fromDateTime(t).format(context);
    final d = DateTime(now.year, now.month, now.day).difference(DateTime(t.year, t.month, t.day)).inDays;
    if (d == 1) return 'Yesterday';
    if (d < 7) return const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][t.weekday - 1];
    return '${t.day}/${t.month}';
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([RiotChat.instance, SocialNotifyPrefs.alerts]),
      builder: (context, _) {
        final c = RiotChat.instance;
        final all = c.conversations;
        final lq = q.toLowerCase();
        final convs = all.where((f) {
          if (unreadOnly && (c.unread[f.puuid] ?? 0) == 0) return false;
          if (lq.isEmpty) return true;
          return f.riotId.toLowerCase().contains(lq) || (c.messages[f.puuid] ?? const []).any((m) => m.body.toLowerCase().contains(lq));
        }).toList();
        if (!c.connected && c.connecting && all.isEmpty) return const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()));
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            onChanged: (v) => setState(() => q = v.trim()),
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search chats and messages', isDense: true),
          ),
          const SizedBox(height: 8),
          Row(children: [
            CutChip(label: 'All ${all.length}', selected: !unreadOnly, onTap: () => setState(() => unreadOnly = false)),
            const SizedBox(width: 6),
            CutChip(label: 'Unread ${c.unreadTotal}', selected: unreadOnly, onTap: () => setState(() => unreadOnly = true)),
          ]),
          const SizedBox(height: 10),
          if (all.isEmpty)
            const Padding(
              padding: EdgeInsets.all(30),
              child: Center(child: EmptyPlate('No conversations yet. Messages from your friends show up here, and stay on this device after you close the app.')),
            )
          else if (convs.isEmpty)
            Padding(padding: const EdgeInsets.all(20), child: Center(child: Muted(unreadOnly ? 'No unread chats.' : 'Nothing matches "$q".', size: 12))),
          for (final f in convs)
            Builder(builder: (context) {
              final msgs = c.messages[f.puuid]!;
              final last = msgs.last;
              final un = c.unread[f.puuid] ?? 0;
              final hit = lq.isEmpty ? null : msgs.reversed.where((m) => m.body.toLowerCase().contains(lq)).firstOrNull;
              final shown = hit ?? last;
              final cardId = f.card.isNotEmpty ? f.card : f.lastCard;
              final card = cardId.isEmpty ? null : s.catalog.item('playercards:$cardId');
              if (cardId.isEmpty) c.lookupCard(f);
              return Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Material(
                  color: VColors.panel,
                  shape: cutShape(cut: 8, side: BorderSide(color: un > 0 ? VColors.red : VColors.line)),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => openChat(context, f),
                    onLongPress: () => friendMenu(context, f),
                    onSecondaryTap: () => friendMenu(context, f),
                    child: Stack(children: [
                      if (card != null && card.known && card.hero.isNotEmpty) Positioned.fill(child: Opacity(opacity: 0.3, child: webImage(card.hero, fit: BoxFit.cover))),
                      Padding(
                        padding: const EdgeInsets.all(10),
                        child: Row(children: [
                          SizedBox(
                            width: 48,
                            height: 48,
                            child: Stack(clipBehavior: Clip.none, children: [
                              Positioned.fill(
                                child: CutClip(
                                  cut: 6,
                                  child: card != null && card.known && card.small.isNotEmpty
                                      ? webImage(card.small, fit: BoxFit.cover)
                                      : Container(color: VColors.panel2, alignment: Alignment.center, child: Text(f.name.isEmpty ? '?' : f.name[0].toUpperCase(), style: VText.d(20, weight: FontWeight.w900))),
                                ),
                              ),
                              Positioned(
                                right: -3,
                                bottom: -3,
                                child: Container(width: 12, height: 12, decoration: BoxDecoration(color: presenceColor(f), shape: BoxShape.circle, border: Border.all(color: VColors.panel, width: 2))),
                              ),
                            ]),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Row(children: [
                                Expanded(
                                  child: Text.rich(
                                    TextSpan(children: [
                                      TextSpan(text: f.name, style: VText.b(14, weight: un > 0 ? FontWeight.w900 : FontWeight.w800)),
                                      if (f.tag.isNotEmpty) TextSpan(text: ' #${f.tag}', style: VText.b(11, color: VColors.muted)),
                                    ]),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                Text(_when(context, shown.at), style: VText.m(9, color: un > 0 ? VColors.red : VColors.muted)),
                              ]),
                              const SizedBox(height: 2),
                              Row(children: [
                                if (shown.mine) const Padding(padding: EdgeInsets.only(right: 4), child: Icon(Icons.done_all, size: 13, color: VColors.muted)),
                                Expanded(
                                  child: Text(shown.body, maxLines: 1, overflow: TextOverflow.ellipsis,
                                      style: VText.b(12, color: un > 0 ? VColors.text : VColors.muted, weight: un > 0 ? FontWeight.w700 : FontWeight.w400)),
                                ),
                                if (un > 0)
                                  Container(
                                    margin: const EdgeInsets.only(left: 8),
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                    decoration: ShapeDecoration(color: VColors.red, shape: cutShape(cut: 4)),
                                    child: Text('$un', style: VText.b(11, weight: FontWeight.w800, color: VColors.white)),
                                  ),
                              ]),
                              Text(f.online ? f.status : 'Offline', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(8, color: presenceColor(f))),
                            ]),
                          ),
                        ]),
                      ),
                    ]),
                  ),
                ),
              );
            }),
        ]);
      },
    );
  }
}

/// Social → Requests: incoming and sent, as two tabs, plus add by Riot ID (8.1).
class RequestsView extends StatefulWidget {
  const RequestsView({super.key});
  @override
  State<RequestsView> createState() => _RequestsViewState();
}

class _RequestsViewState extends State<RequestsView> {
  String tab = 'in';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _connect(context);
  }

  Widget _row(RiotFriend f, Widget trailing, {required IconData icon, required Color color}) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Panel(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
          child: Row(children: [
            Icon(icon, color: color),
            const SizedBox(width: 10),
            Expanded(
              child: Text.rich(TextSpan(children: [
                TextSpan(text: f.name.isEmpty ? 'Player' : f.name, style: VText.b(14, weight: FontWeight.w800)),
                if (f.tag.isNotEmpty) TextSpan(text: ' #${f.tag}', style: VText.b(11, color: VColors.muted)),
              ])),
            ),
            trailing,
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([RiotChat.instance, SocialNotifyPrefs.alerts]),
      builder: (context, _) {
        final c = RiotChat.instance;
        final incoming = c.requests, sent = c.friends.values.where((f) => f.outgoing).toList();
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          FilledButton.icon(
            onPressed: () async {
              final id = await askText(context, title: 'Add friend', hint: 'Name#TAG');
              if (id == null || !id.contains('#')) return;
              final i = id.lastIndexOf('#');
              c.addFriend(id.substring(0, i).trim(), id.substring(i + 1).trim());
              if (context.mounted) toast(context, 'Friend request sent to $id');
              setState(() => tab = 'out');
            },
            icon: const Icon(Icons.person_add_alt_1),
            label: const Text('Add friend by Riot ID'),
          ),
          const SizedBox(height: 12),
          CutTabs(tabs: [('in', 'Incoming ${incoming.length}'), ('out', 'Sent ${sent.length}')], value: tab, onChanged: (v) => setState(() => tab = v)),
          const SizedBox(height: 10),
          if (tab == 'in') ...[
            if (incoming.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Center(child: EmptyPlate('No friend requests.'))),
            for (final f in incoming)
              _row(
                f,
                Row(mainAxisSize: MainAxisSize.min, children: [
                  TextButton(onPressed: () => c.answerRequest(f, false), child: const Text('Decline')),
                  FilledButton(onPressed: () => c.answerRequest(f, true), child: const Text('Accept')),
                ]),
                icon: Icons.person_add_alt_1,
                color: VColors.amber,
              ),
          ] else ...[
            if (sent.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Center(child: EmptyPlate('No pending requests you sent.'))),
            for (final f in sent)
              _row(
                f,
                TextButton(
                  onPressed: () {
                    c.removeFriend(f);
                    toast(context, 'Request to ${f.riotId} cancelled');
                  },
                  child: const Text('Cancel'),
                ),
                icon: Icons.schedule_send,
                color: VColors.muted,
              ),
          ],
        ]);
      },
    );
  }
}

/// The chat: your Riot chat with this friend, VALORANT style.
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.friend});
  final RiotFriend friend;
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _text = TextEditingController();

  @override
  void initState() {
    super.initState();
    RiotChat.instance.history(widget.friend);
    RiotChat.instance.read(widget.friend.puuid);
    final w = ChatWatch.instance
      ..openAccount = RiotChat.instance.forPuuid
      ..openFriend = widget.friend.puuid
      ..appVisible = true;
    BackgroundService.screen(visible: true, account: w.openAccount, friend: w.openFriend);
  }

  @override
  void dispose() {
    ChatWatch.instance
      ..openAccount = ''
      ..openFriend = '';
    BackgroundService.screen(visible: true);
    _text.dispose();
    super.dispose();
  }

  void _send() {
    RiotChat.instance.sendMessage(widget.friend, _text.text);
    _text.clear();
  }

  String _day(DateTime t) {
    final now = DateTime.now();
    if (t.year == now.year && t.month == now.month && t.day == now.day) return 'TODAY';
    final y = now.subtract(const Duration(days: 1));
    if (t.year == y.year && t.month == y.month && t.day == y.day) return 'YESTERDAY';
    return '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final f = widget.friend;
    return Scaffold(
      backgroundColor: VColors.bg,
      appBar: AppBar(
        titleSpacing: 0,
        title: ListenableBuilder(
          listenable: Listenable.merge([RiotChat.instance, SocialNotifyPrefs.alerts]),
          builder: (context, _) {
            final cardId = f.card.isNotEmpty ? f.card : f.lastCard;
            final card = cardId.isEmpty ? null : s.catalog.item('playercards:$cardId');
            return Row(children: [
              SizedBox(width: 36, height: 36, child: CutClip(cut: 5, child: card != null && card.known && card.small.isNotEmpty ? webImage(card.small, fit: BoxFit.cover) : const ColoredBox(color: VColors.panel2))),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(f.riotId, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(18, weight: FontWeight.w900)),
                  Text(f.online ? f.status : 'Offline', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(11, color: presenceColor(f))),
                ]),
              ),
            ]);
          },
        ),
        actions: [
          AlertBell(puuid: f.puuid, name: f.name),
          IconButton(tooltip: 'Invite to party', icon: const Icon(Icons.person_add_alt_1), onPressed: () => inviteFriend(context, f)),
          IconButton(
            tooltip: 'Profile',
            icon: const Icon(Icons.person_outline),
            onPressed: () => openPlayerProfile(context, person: true, puuid: f.puuid, name: f.name, tag: f.tag, card: f.card.isNotEmpty ? f.card : f.lastCard),
          ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'unfriend') await confirmUnfriend(context, f);
              if (v == 'block') await confirmBlock(context, f);
              if (v == 'forget' && context.mounted && await confirm(context, title: 'Delete this chat?', message: 'Deletes this conversation from this device. Riot may still show recent messages.', ok: 'Delete', danger: true)) {
                RiotChat.instance.forgetChat(f.puuid);
              }
              if ((v == 'unfriend' || v == 'block') && context.mounted && RiotChat.instance.friends[f.puuid] == null) Navigator.of(context).maybePop();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'forget', child: Text('Delete chat from this device')),
              PopupMenuItem(value: 'unfriend', child: Text('Unfriend')),
              PopupMenuItem(value: 'block', child: Text('Block')),
            ],
          ),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: ListenableBuilder(
            listenable: Listenable.merge([RiotChat.instance, SocialNotifyPrefs.alerts]),
            builder: (context, _) {
              final c = RiotChat.instance;
              final list = (c.messages[f.puuid] ?? const <RiotMessage>[]).reversed.toList();
              WidgetsBinding.instance.addPostFrameCallback((_) => c.read(f.puuid));
              if (list.isEmpty) {
                return Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.forum_outlined, size: 40, color: VColors.dim),
                    const SizedBox(height: 8),
                    Text('Say hi to ${f.name.toUpperCase()}', style: VText.d(18, weight: FontWeight.w900, color: VColors.muted)),
                    const Muted('Messages here are your Riot chat: they show in the game too.', size: 11),
                  ]),
                );
              }
              return ListView.builder(
                reverse: true,
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                itemCount: list.length,
                itemBuilder: (context, i) {
                  final m = list[i];
                  final older = i + 1 < list.length ? list[i + 1] : null;
                  final newDay = older == null || _day(older.at) != _day(m.at);
                  final grouped = older != null && older.mine == m.mine && !newDay && m.at.difference(older.at).inMinutes < 3;
                  return Column(children: [
                    if (newDay)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(children: [
                          const Expanded(child: Divider(color: VColors.line)),
                          Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text(_day(m.at), style: VText.m(9))),
                          const Expanded(child: Divider(color: VColors.line)),
                        ]),
                      ),
                    Align(
                      alignment: m.mine ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.76),
                        margin: EdgeInsets.only(top: grouped ? 2 : 8),
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                        decoration: ShapeDecoration(
                          color: m.mine ? VColors.red.withValues(alpha: 0.9) : VColors.panel2,
                          shape: BeveledRectangleBorder(
                            borderRadius: BorderRadius.only(
                              topLeft: Radius.circular(m.mine ? 8 : 2),
                              topRight: Radius.circular(m.mine ? 2 : 8),
                              bottomLeft: const Radius.circular(8),
                              bottomRight: const Radius.circular(8),
                            ),
                            side: BorderSide(color: m.mine ? Colors.transparent : VColors.line),
                          ),
                        ),
                        child: Column(crossAxisAlignment: m.mine ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
                          SelectableText(m.body, style: VText.b(14, color: VColors.white)),
                          const SizedBox(height: 2),
                          Text(TimeOfDay.fromDateTime(m.at).format(context), style: VText.m(8, color: m.mine ? VColors.white70 : VColors.muted)),
                        ]),
                      ),
                    ),
                  ]);
                },
              );
            },
          ),
        ),
        Container(
          decoration: const BoxDecoration(color: VColors.panel, border: Border(top: BorderSide(color: VColors.line))),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    controller: _text,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    decoration: InputDecoration(hintText: 'Message ${f.name}', isDense: true, border: InputBorder.none),
                  ),
                ),
                const SizedBox(width: 6),
                Material(
                  color: VColors.red,
                  shape: cutShape(cut: 6),
                  child: InkWell(
                    onTap: _send,
                    child: const Padding(padding: EdgeInsets.all(10), child: Icon(Icons.send, color: VColors.white, size: 20)),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}
