// Live → Party (4.0): your party, its members, queue and privacy, party code,
// invites, and Start Queue / Ready — like VALORANT's lobby, from the phone.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../data/store_prefs.dart';
import '../data/queues.dart';
import '../riot/party.dart';
import '../riot/riot_chat.dart';
import '../riot/riot_client.dart';
import '../riot/riot_profile.dart';
import 'friends_screen.dart' show presenceColor;
import 'net_image.dart';
import 'player_profile.dart' show openPlayerProfile;
import 'riot_mark.dart' show VwMark;
import 'profile_tools.dart' show RankPair;
import 'lobby_look.dart';
import 'theme.dart';
import 'widgets.dart';

part 'live_lobby.dart';


class LivePartyView extends StatefulWidget {
  const LivePartyView({super.key, required this.visible});
  final bool visible;
  @override
  State<LivePartyView> createState() => _LivePartyViewState();
}

class _LivePartyViewState extends State<LivePartyView> {
  Party? party;
  bool loaded = false, busy = false;
  String? error;
  Timer? _poll, _tick;
  final Map<String, (String, String)> _names = {};

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && (party?.matchmaking ?? false)) setState(() {});
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _schedule();
  }

  @override
  void didUpdateWidget(LivePartyView old) {
    super.didUpdateWidget(old);
    _schedule();
  }

  void _schedule() {
    _poll?.cancel();
    if (!widget.visible) return;
    _load();
    // Every 5 seconds while you look at it (Settings → Live → Auto-detect).
    if (StorePrefs.instance.on('live.autoDetect')) _poll = Timer.periodic(const Duration(seconds: 5), (_) => _load());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final s = AppScope.of(context);
    final a = s.riot.active;
    if (a == null || a.needsSignIn) return;
    if (!RiotChat.instance.connected && !RiotChat.instance.connecting && RiotChat.instance.error == null) RiotChat.instance.connect(s.riot.client, a);
    try {
      final p = await PartyApi(s.riot.client).current(a);
      final missing = [for (final m in p?.members ?? const <PartyMember>[]) if (!_names.containsKey(m.puuid)) m.puuid];
      if (missing.isNotEmpty) _names.addAll(await ProfileApi(s.riot.client).names(a, missing).catchError((_) => <String, (String, String)>{}));
      for (final m in p?.members ?? const <PartyMember>[]) {
        m.name = _names[m.puuid]?.$1 ?? '';
        m.tag = _names[m.puuid]?.$2 ?? '';
      }
      if (mounted) {
        setState(() {
          party = p;
          loaded = true;
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = e is RiotException ? e.message : '$e');
    }
  }

  Future<void> _act(String what, Future<void> Function(PartyApi api, RiotAccount a, Party p) f, {bool risky = true}) async {
    final s = AppScope.of(context);
    // Party code, joining with a code, invites and open/closed don't touch your game: never blocked.
    if (risky && StorePrefs.instance.on('risky.off')) {
      toast(context, '$what is a risky feature. Turn off "Disable risky features" in Settings → Live to use it.');
      return;
    }
    final a = s.riot.active, p = party;
    if (a == null || p == null) return;
    setState(() => busy = true);
    try {
      await f(PartyApi(s.riot.client), a, p);
      await _load();
    } catch (e) {
      if (mounted) toast(context, e is RiotException ? e.message : 'Could not: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = party;
    final risky = StorePrefs.instance.on('risky.off');
    if (!loaded && error == null) return const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()));
    if (p == null) {
      return Column(children: [
        const SizedBox(height: 40),
        const Icon(Icons.sports_esports_outlined, size: 48, color: VColors.muted),
        const SizedBox(height: 8),
        Text('Not in a lobby', style: VText.d(22, weight: FontWeight.w900)),
        const SizedBox(height: 6),
        const Padding(
            padding: EdgeInsets.symmetric(horizontal: 30),
            child: Muted('Start VALORANT on your PC or console. Your party and queue show up here as soon as you are in the lobby.', size: 13)),
        if (error != null) Padding(padding: const EdgeInsets.all(12), child: Text(error!, style: VText.b(12, color: VColors.amber))),
      ]);
    }
    // 41.0: the new lobby, or the one before it.
    final neu = StorePrefs.instance.on('live.party.new');
    final look = Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Panel(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: SwitchListTile(
          title: Text('VALORANT lobby look', style: VText.b(14, weight: FontWeight.w700)),
          subtitle: Text(neu ? 'Turn it off to go back to the old party.' : 'Your party as banners, with the play menu.', style: VText.b(12, color: VColors.muted)),
          value: neu,
          onChanged: (v) => setState(() => StorePrefs.instance.put('live.party.new', v)),
        ),
      ),
    );
    if (neu) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [_lobby(context, p), look]);
    final me = s.riot.active!.puuid;
    final mine = p.members.where((m) => m.puuid == me).firstOrNull;
    final owner = mine?.owner ?? false;
    final since = p.queueSince;
    final waited = since == null ? Duration.zero : DateTime.now().toUtc().difference(since.toUtc());
    String mmss(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (risky)
        Panel(
          accent: VColors.amber,
          padding: const EdgeInsets.all(10),
          child: Row(children: [
            const Icon(Icons.shield_outlined, color: VColors.amber),
            const SizedBox(width: 8),
            Expanded(child: Text('Risky features are off: party code, invites and privacy work, but queue, ready, custom game and The Range need "Disable risky features" turned off in Settings → Live.', style: VText.b(12))),
          ]),
        ),
      const SizedBox(height: 8),
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(p.queue.isEmpty ? 'Lobby' : Queues.instance.name(p.queue), style: VText.d(24, weight: FontWeight.w900))),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: VColors.red),
              onPressed: busy ? null : () => _act('Leaving the party', (api, a, p) => api.leave(a, p)),
              icon: const Icon(Icons.logout, size: 16),
              label: const Text('LEAVE'),
            ),
          ]),
          const SizedBox(height: 10),
          SizedBox(
            height: 50,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: p.matchmaking ? VColors.panel2 : VColors.red, shape: cutShape(cut: 10) as OutlinedBorder),
              onPressed: busy || !owner ? null : () => p.matchmaking ? _act('Leaving the queue', (api, a, p) => api.stopQueue(a, p)) : _act('Starting the queue', (api, a, p) => api.startQueue(a, p)),
              icon: Icon(p.matchmaking ? Icons.stop_circle_outlined : Icons.play_circle_outline),
              label: Text(p.matchmaking ? 'LEAVE QUEUE · ${mmss(waited)}' : owner ? 'START QUEUE' : 'THE LEADER STARTS THE QUEUE', style: VText.b(15, weight: FontWeight.w800)),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 14),
      Text('Members ${p.members.length}', style: VText.d(20, weight: FontWeight.w900)),
      const SizedBox(height: 6),
      Panel(
        padding: const EdgeInsets.all(8),
        child: Column(children: [
          for (final m in p.members) Padding(padding: const EdgeInsets.only(bottom: 8), child: PartyMemberCard(member: m, me: m.puuid == me)),
          if (mine != null)
            SwitchListTile(
              title: Text('Ready', style: VText.b(14, weight: FontWeight.w700)),
              value: mine.ready,
              onChanged: busy ? null : (v) => _act('Ready', (api, a, p) => api.setReady(a, p, v)),
            ),
        ]),
      ),
      const SizedBox(height: 14),
      Text('Settings', style: VText.d(20, weight: FontWeight.w900)),
      const SizedBox(height: 6),
      Panel(
        padding: EdgeInsets.zero,
        child: Column(children: [
          ListTile(
            leading: SizedBox(
              width: 28,
              height: 28,
              child: Queues.instance.icon(p.custom ? 'custom' : p.queue).isEmpty
                  ? const Icon(Icons.sports_esports_outlined)
                  : webImage(Queues.instance.icon(p.custom ? 'custom' : p.queue)),
            ),
            title: const Text('Queue'),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(p.custom ? 'Custom Game' : Queues.instance.name(p.queue), style: VText.b(13, weight: FontWeight.w700)),
              const Icon(Icons.unfold_more, size: 18, color: VColors.muted),
            ]),
            onTap: busy || !owner || p.matchmaking ? null : () => _pickQueue(p),
          ),
          Builder(builder: (context) {
            final api = PartyApi(AppScope.of(context).riot.client);
            final pods = api.pods(p, AppScope.of(context).riot.active?.puuid ?? '');
            final pref = api.preferredPods(p);
            if (pods.isEmpty) return const SizedBox();
            final label = pref.isEmpty ? 'Any (best ping)' : pref.map(PartyApi.podName).join(', ');
            return ListTile(
              leading: const Icon(Icons.dns_outlined),
              title: const Text('Server'),
              subtitle: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: const Icon(Icons.unfold_more, size: 18, color: VColors.muted),
              onTap: busy || !owner || p.matchmaking ? null : () => _pickServer(p, pods, pref),
            );
          }),
          ListTile(
            leading: const Icon(Icons.lock_outline),
            title: const Text('Privacy'),
            trailing: DropdownButton<bool>(
              value: p.open,
              items: const [DropdownMenuItem(value: false, child: Text('Closed')), DropdownMenuItem(value: true, child: Text('Open'))],
              onChanged: busy || !owner ? null : (v) => v == null ? null : _act('Changing the privacy', (api, a, p) => api.setOpen(a, p, v), risky: false),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.gps_fixed),
            title: const Text('The Range'),
            subtitle: const Text('Start The Range on your PC'),
            trailing: TextButton(
              onPressed: busy || p.matchmaking ? null : () => _act('The Range', (api, a, p) => api.startRange(a)),
              child: const Text('START'),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.tune),
            title: const Text('Custom game'),
            subtitle: const Text('Turn the lobby into a custom game'),
            trailing: TextButton(
              onPressed: busy || !owner ? null : () => p.custom ? _act('Leaving custom game', (api, a, p) => api.leaveCustom(a, p, 'unrated')) : _act('Custom game', (api, a, p) => api.customGame(a, p)),
              child: Text(p.custom ? 'LEAVE' : 'START'),
            ),
          ),
        ]),
      ),
      // Friends in VALORANT right now, one tap to invite (Riot chat).
      ListenableBuilder(
        listenable: RiotChat.instance,
        builder: (context, _) {
          final inParty = {for (final m in p.members) m.puuid};
          final on = RiotChat.instance.sorted.where((f) => f.valorant != null && !inParty.contains(f.puuid) && f.name.isNotEmpty).toList();
          if (on.isEmpty) return const SizedBox.shrink();
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SizedBox(height: 14),
            Text('Online friends ${on.length}', style: VText.d(20, weight: FontWeight.w900)),
            const SizedBox(height: 6),
            SizedBox(
              height: 92,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: on.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, i) {
                  final f = on[i];
                  return Container(
                    width: 130,
                    padding: const EdgeInsets.all(8),
                    decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 10, side: BorderSide(color: VColors.line))),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w800)),
                      Text(f.status, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(10, color: presenceColor(f))),
                      const Spacer(),
                      SizedBox(
                        height: 28,
                        width: double.infinity,
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(padding: EdgeInsets.zero),
                          onPressed: busy ? null : () => _act('Inviting', (api, a, p) => api.invite(a, p, f.name, f.tag), risky: false),
                          child: const Text('INVITE'),
                        ),
                      ),
                    ]),
                  );
                },
              ),
            ),
          ]);
        },
      ),
      const SizedBox(height: 14),
      Text('Invite', style: VText.d(20, weight: FontWeight.w900)),
      const SizedBox(height: 6),
      Panel(
        padding: EdgeInsets.zero,
        child: Column(children: [
          ListTile(
            leading: const Icon(Icons.key),
            title: const Text('Party code'),
            subtitle: Text(p.inviteCode.isEmpty ? 'No code yet' : p.inviteCode, style: VText.b(14, weight: FontWeight.w800)),
            trailing: Wrap(spacing: 6, children: [
              if (p.inviteCode.isNotEmpty) ...[
                OutlinedButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: p.inviteCode));
                    Share.share('Join my VALORANT party with code ${p.inviteCode}');
                  },
                  icon: const Icon(Icons.ios_share, size: 16),
                  label: const Text('SHARE'),
                ),
                FilledButton(onPressed: busy ? null : () => _act('Revoking the code', (api, a, p) => api.revokeCode(a, p), risky: false), child: const Text('REVOKE')),
              ] else
                FilledButton(onPressed: busy ? null : () => _act('Making a code', (api, a, p) => api.makeCode(a, p), risky: false), child: const Text('MAKE CODE')),
            ]),
          ),
          ListTile(
            leading: const Icon(Icons.login),
            title: const Text('Join with code'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              final code = await askText(context, title: 'JOIN WITH CODE', hint: 'Party code');
              if (code != null && code.trim().isNotEmpty) await _act('Joining a party', (api, a, p) => api.joinByCode(a, code), risky: false);
            },
          ),
          ListTile(
            leading: const Icon(Icons.person_add_alt),
            title: const Text('Invite player'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              final id = await askText(context, title: 'INVITE PLAYER', hint: 'Name#TAG');
              if (id == null || !id.contains('#')) return;
              final i = id.lastIndexOf('#');
              await _act('Inviting', (api, a, p) => api.invite(a, p, id.substring(0, i).trim(), id.substring(i + 1).trim()), risky: false);
              if (mounted) toast(context, 'Invite sent to $id');
            },
          ),
        ]),
      ),
      look,
    ]);
  }

  /// The play menu, like the game: Core, Limited time, Warm up, Arcade, Custom.
  /// Lobby server picker: your ping to every server; pick one or more, or let the game choose.
  Future<void> _pickServer(Party p, List<(String, int)> pods, List<String> pref) async {
    final chosen = {...pref};
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.8),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 4), child: Text('SERVER', style: VText.d(22, weight: FontWeight.w900))),
              const Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 8), child: Muted('Pick the servers to queue on. None picked = the game picks the best one.', size: 11)),
              Flexible(
                child: ListView(shrinkWrap: true, children: [
                  CheckboxListTile(
                    value: chosen.isEmpty,
                    onChanged: (_) => set(chosen.clear),
                    title: Text('Any (best ping)', style: VText.b(14, weight: FontWeight.w700)),
                  ),
                  for (final x in pods)
                    CheckboxListTile(
                      value: chosen.contains(x.$1),
                      onChanged: (v) => set(() => v == true ? chosen.add(x.$1) : chosen.remove(x.$1)),
                      title: Text(PartyApi.podName(x.$1), style: VText.b(14, weight: FontWeight.w700)),
                      secondary: Text(x.$2 == 0 ? '—' : '${x.$2} ms',
                          style: VText.m(11, color: x.$2 == 0 ? VColors.muted : x.$2 < 50 ? VColors.green : x.$2 < 90 ? VColors.amber : VColors.red)),
                    ),
                ]),
              ),
              Padding(padding: const EdgeInsets.all(16), child: FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('USE THESE SERVERS'))),
            ]),
          ),
        ),
      ),
    );
    if (ok == true) await _act('Changing the server', (api, a, p) => api.setPods(a, p, chosen.toList()));
  }

  Future<void> _pickQueue(Party p) async {
    final s = AppScope.of(context);
    final a = s.riot.active!;
    final all = await PartyApi(s.riot.client).enabledQueues(a).catchError((_) => <String>[]);
    await Queues.instance.ensure();
    // PC or console queues (Settings → Live → Platform).
    final console = StorePrefs.instance.on('platform.console');
    final ids = {...all, ...p.eligibleQueues, if (p.queue.isNotEmpty) p.queue}.where((q) => q.startsWith('console_') == console && q != 'custom' && q != 'console_custom').toList();
    if (!mounted) return;
    if (StorePrefs.instance.on('live.party.new')) return _playMenu(p, ids);
    const order = ['CORE', 'LIMITED TIME', 'WARM UP', 'ARCADE'];
    final pick = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.8),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 16), shrinkWrap: true, children: [
            for (final g in order)
              if (ids.any((q) => Queues.instance.group(q) == g)) ...[
                Padding(padding: const EdgeInsets.fromLTRB(0, 10, 0, 6), child: Text(g, style: VText.d(22, weight: FontWeight.w900))),
                for (final q in ids.where((q) => Queues.instance.group(q) == g).toList()
                  ..sort((x, y) => (Queues.core.indexOf(x.replaceFirst('console_', '')) < 0 ? 99 : Queues.core.indexOf(x.replaceFirst('console_', ''))).compareTo(Queues.core.indexOf(y.replaceFirst('console_', '')) < 0 ? 99 : Queues.core.indexOf(y.replaceFirst('console_', '')))))
                  Builder(builder: (c) {
                    final can = p.eligibleQueues.isEmpty || p.eligibleQueues.contains(q);
                    final on = q == p.queue;
                    final banner = Queues.instance.banner(q), icon = Queues.instance.icon(q), about = Queues.instance.about(q);
                    // Each mode as its own card: its banner behind, its icon, name and what it is.
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Material(
                        color: VColors.panel2,
                        shape: cutShape(cut: 10, side: BorderSide(color: on ? VColors.red : VColors.line, width: on ? 2 : 1)),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: can ? () => Navigator.pop(c, q) : null,
                          child: SizedBox(
                            height: 76,
                            child: Stack(children: [
                              if (banner.isNotEmpty) Positioned.fill(child: Opacity(opacity: can ? 0.75 : 0.3, child: webImage(banner, fit: BoxFit.cover, alignment: const Alignment(0, -0.35)))),
                              const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [VColor(0xF20F1923), VColor(0xB30F1923), VColor(0x330F1923)])))),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                                child: Row(children: [
                                  SizedBox(width: 40, height: 40, child: icon.isEmpty ? const Icon(Icons.sports_esports, color: VColors.muted) : Opacity(opacity: can ? 1 : 0.4, child: webImage(icon))),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Text(Queues.instance.name(q).toUpperCase(), style: VText.d(18, weight: FontWeight.w900, color: can ? VColors.text : VColors.muted)),
                                      if (about.isNotEmpty) Text(about, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(10, color: VColors.muted)),
                                    ]),
                                  ),
                                  if (on) const Icon(Icons.check_circle, color: VColors.red) else if (!can) const Icon(Icons.lock, size: 16, color: VColors.muted),
                                ]),
                              ),
                            ]),
                          ),
                        ),
                      ),
                    );
                  }),
              ],
            Padding(padding: const EdgeInsets.fromLTRB(0, 10, 0, 6), child: Text('CUSTOM', style: VText.d(22, weight: FontWeight.w900))),
            Builder(builder: (c) {
                    const q = 'custom';
                    final can = !p.matchmaking;
                    final on = p.custom;
                    final banner = Queues.instance.banner(q), icon = Queues.instance.icon(q), about = Queues.instance.about(q);
                    // Each mode as its own card: its banner behind, its icon, name and what it is.
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Material(
                        color: VColors.panel2,
                        shape: cutShape(cut: 10, side: BorderSide(color: on ? VColors.red : VColors.line, width: on ? 2 : 1)),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: can ? () => Navigator.pop(c, q) : null,
                          child: SizedBox(
                            height: 76,
                            child: Stack(children: [
                              if (banner.isNotEmpty) Positioned.fill(child: Opacity(opacity: can ? 0.75 : 0.3, child: webImage(banner, fit: BoxFit.cover, alignment: const Alignment(0, -0.35)))),
                              const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [VColor(0xF20F1923), VColor(0xB30F1923), VColor(0x330F1923)])))),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                                child: Row(children: [
                                  SizedBox(width: 40, height: 40, child: icon.isEmpty ? const Icon(Icons.sports_esports, color: VColors.muted) : Opacity(opacity: can ? 1 : 0.4, child: webImage(icon))),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Text(Queues.instance.name(q).toUpperCase(), style: VText.d(18, weight: FontWeight.w900, color: can ? VColors.text : VColors.muted)),
                                      if (about.isNotEmpty) Text(about, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(10, color: VColors.muted)),
                                    ]),
                                  ),
                                  if (on) const Icon(Icons.check_circle, color: VColors.red) else if (!can) const Icon(Icons.lock, size: 16, color: VColors.muted),
                                ]),
                              ),
                            ]),
                          ),
                        ),
                      ),
                    );
                  }),
          ]),
        ),
      ),
    );
    if (pick == null || pick == p.queue) return;
    if (pick == 'custom') {
      await _act('Custom game', (api, a, p) => api.customGame(a, p));
    } else {
      await _act('Changing the queue', (api, a, p) => api.setQueue(a, p, pick));
    }
  }

}


/// A party member, VALORANT lobby style (8.0): their player card's banner behind,
/// the card as their picture with the account level, full Riot ID, leader, ready,
/// ping, and current and peak rank.
class PartyMemberCard extends StatelessWidget {
  const PartyMemberCard({super.key, required this.member, required this.me});
  final PartyMember member;
  final bool me;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final m = member;
    final card = m.card.isEmpty ? null : s.catalog.item('playercards:${m.card.toLowerCase()}');
    Widget chip(String t, Color bg, {Color fg = VColors.white}) => Container(
          margin: const EdgeInsets.only(right: 4, top: 4),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          decoration: ShapeDecoration(color: bg, shape: cutShape(cut: 4)),
          child: Text(t, style: VText.m(9, color: fg, spacing: 0.5)),
        );
    return Material(
      color: VColors.panel2,
      shape: cutShape(cut: 10, side: BorderSide(color: me ? VColors.red : VColors.line)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openPlayerProfile(context, puuid: m.puuid, name: m.name, tag: m.tag, level: m.level, card: m.card),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 100),
          child: Stack(children: [
            if (card != null && card.known && card.hero.isNotEmpty) Positioned.fill(child: webImage(card.hero, fit: BoxFit.cover)),
            const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [VColor(0xF20F1923), VColor(0xB30F1923), VColor(0x660F1923)])))),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Row(children: [
                SizedBox(
                  width: 72,
                  height: 80,
                  child: Stack(clipBehavior: Clip.none, children: [
                    Positioned.fill(
                      child: Container(
                        decoration: BoxDecoration(border: Border.all(color: m.owner ? VColors.gold : VColors.white24, width: 2)),
                        child: card != null && card.known && card.small.isNotEmpty ? webImage(card.small, fit: BoxFit.cover) : const ColoredBox(color: VColors.panel, child: Icon(Icons.person, color: VColors.muted)),
                      ),
                    ),
                    // On the card itself, so the name keeps its room.
                    if (!me && !m.incognito) Positioned(right: 0, top: 0, child: VwMark(m.puuid, size: 30, pad: EdgeInsets.zero)),
                    if (m.level > 0)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: -8,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                            decoration: BoxDecoration(color: const VColor(0xF0000000), border: Border.all(color: VColors.white24)),
                            child: Text('${m.level}', style: VText.m(10, color: VColors.text)),
                          ),
                        ),
                      ),
                  ]),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(m.incognito && !me && !StorePrefs.instance.on('live.reveal') ? 'Player' : (m.name.isEmpty ? 'Loading…' : m.name), softWrap: true, style: VText.d(19, weight: FontWeight.w900)),
                    if (m.tag.isNotEmpty && (!m.incognito || me || StorePrefs.instance.on('live.reveal'))) Text('#${m.tag}', style: VText.b(12, color: VColors.muted)),
                    Wrap(children: [
                      if (me) chip('YOU', VColors.red),
                      if (m.owner) chip('LEADER', VColors.gold, fg: VColors.black),
                      chip(m.ready ? 'READY' : 'NOT READY', m.ready ? VColors.green.withValues(alpha: 0.85) : VColors.white12, fg: m.ready ? VColors.black : VColors.muted),
                      if (m.level > 0) chip('LEVEL ${m.level}', VColors.white12, fg: VColors.text),
                      if (m.ping > 0) chip('${m.ping} MS', VColors.white12, fg: m.ping < 50 ? VColors.green : m.ping < 90 ? VColors.amber : VColors.red),
                    ]),
                  ]),
                ),
                const SizedBox(width: 6),
                RankPair(puuid: m.puuid, fallbackTier: m.tier, size: 30),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
