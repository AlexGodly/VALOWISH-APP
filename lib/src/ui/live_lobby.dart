// VALOWISH 41.0: Live's party in the look of VALORANT's lobby. The one before it
// is a switch away, at the bottom of the section.
part of 'live_party.dart';

extension _LobbyLook on _LivePartyViewState {
  Widget _lobby(BuildContext context, Party p) {
    final s = AppScope.of(context);
    final me = s.riot.active!.puuid;
    final mine = p.members.where((m) => m.puuid == me).firstOrNull;
    final owner = mine?.owner ?? false;
    final risky = StorePrefs.instance.on('risky.off');
    final q = p.custom ? 'custom' : p.queue;
    final banner = Queues.instance.banner(q);
    final since = p.queueSince;
    final waited = since == null ? Duration.zero : DateTime.now().toUtc().difference(since.toUtc());
    final clock = '${waited.inMinutes}:${(waited.inSeconds % 60).toString().padLeft(2, '0')}';
    final members = [...p.members]..sort((a, b) => a.puuid == me ? -1 : b.puuid == me ? 1 : 0);
    final notReady = p.members.where((m) => !m.ready).length;
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= 860;
      final mode = LobbyMode(
        title: p.custom ? 'Custom game' : p.queue.isEmpty ? 'Lobby' : Queues.instance.name(p.queue),
        sub: p.matchmaking ? 'In queue' : owner ? 'Tap to change' : 'The leader picks',
        icon: Queues.instance.icon(q),
        art: banner.isEmpty ? null : webImage(banner, fit: BoxFit.cover, alignment: const Alignment(0, -0.35)),
        height: wide ? 104 : 92,
        onTap: busy || !owner || p.matchmaking ? null : () => _pickQueue(p),
      );
      final banners = LobbyBanners(height: wide ? (MediaQuery.sizeOf(context).height * 0.4).clamp(300, 420).toDouble() : 268, children: [
        for (final m in members) _member(context, s, p, m, me: m.puuid == me, owner: owner),
        for (var i = members.length; i < 5; i++) LobbyBanner(onTap: busy ? null : () => _inviteWindow(context, p)),
      ]);
      final go = Column(mainAxisSize: MainAxisSize.min, children: [
        LobbyButton(
          label: p.matchmaking ? 'CANCEL  $clock' : p.custom ? 'START' : 'FIND MATCH',
          color: p.matchmaking ? const Color(0xFF2F8F7E) : const Color(0xFFFF4655),
          busy: busy,
          sub: p.matchmaking
              ? 'Looking for a match'
              : p.custom
                  ? 'Start the custom game from VALORANT'
                  : !owner
                      ? 'The leader starts the queue'
                      : notReady > 0
                          ? 'Waiting for $notReady player${notReady == 1 ? '' : 's'} to be ready'
                          : '',
          onTap: !owner || p.custom || (!p.matchmaking && notReady > 0)
              ? null
              : () => p.matchmaking ? _act('Leaving the queue', (api, a, p) => api.stopQueue(a, p)) : _act('Starting the queue', (api, a, p) => api.startQueue(a, p)),
        ),
        if (mine != null)
          TextButton.icon(
            onPressed: busy ? null : () => _act('Ready', (api, a, p) => api.setReady(a, p, !mine.ready)),
            icon: Icon(mine.ready ? Icons.check_circle : Icons.radio_button_unchecked, size: 18, color: mine.ready ? const Color(0xFF39D9A7) : Colors.white70),
            label: Text(mine.ready ? 'You\'re ready' : 'I\'m ready', style: VText.b(14, weight: FontWeight.w800, color: Colors.white)),
          ),
      ]);
      final rows = _menu(context, p, owner);
      final center = Column(children: [SizedBox(height: wide ? 12 : 10), banners, SizedBox(height: wide ? 22 : 16), go, const SizedBox(height: 8)]);
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (risky)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Panel(
              accent: VColors.amber,
              padding: const EdgeInsets.all(12),
              child: Text('Queue, ready, custom game and The Range are off. Turn off "Disable risky features" in Settings, Live, to use them.', style: VText.b(13, weight: FontWeight.w600)),
            ),
          ),
        LobbyBackdrop(
          art: banner,
          child: Padding(
            padding: EdgeInsets.all(wide ? 22 : 12),
            child: wide
                ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SizedBox(width: 236, child: Padding(padding: const EdgeInsets.only(top: 40), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [mode, ...rows]))),
                    Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 18), child: center)),
                    if (box.maxWidth >= 1120) SizedBox(width: 236, child: Padding(padding: const EdgeInsets.only(top: 40), child: _FriendsStrip(party: p, onInvite: _inviteFriend))),
                  ])
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [mode, center, ...rows]),
          ),
        ),
      ]);
    });
  }

  Widget _member(BuildContext context, AppScope s, Party p, PartyMember m, {required bool me, required bool owner}) {
    final card = m.card.isEmpty ? null : s.catalog.item('playercards:${m.card.toLowerCase()}');
    final hidden = m.incognito && !me && !StorePrefs.instance.on('live.reveal');
    return LobbyBanner(
      art: card != null && card.known ? webImage(card.icon.isNotEmpty ? card.icon : card.small, fit: BoxFit.cover) : const ColoredBox(color: Color(0xFF1A2530), child: Align(alignment: Alignment(0, -0.4), child: Icon(Icons.person, size: 54, color: Colors.white38))),
      name: hidden ? 'Player' : m.name.isEmpty ? 'Loading' : m.name,
      line: [if (!hidden && m.tag.isNotEmpty) '#${m.tag}', if (m.ping > 0) '${m.ping} ms'].join('  '),
      status: m.ready ? 'READY' : 'NOT READY',
      statusColor: m.ready ? const Color(0xFF39D9A7) : const Color(0xFFB9C4CC),
      accent: m.owner ? const Color(0xFFE6C599) : m.ready ? const Color(0xFF39D9A7) : const Color(0xFF7D8A95),
      badge: m.level > 0 ? '${m.level}' : '',
      top: RankPair(puuid: m.puuid, fallbackTier: m.tier, size: 24, names: false),
      onTap: () => openPlayerProfile(context, puuid: m.puuid, name: m.name, tag: m.tag, level: m.level, card: m.card),
      corner: Column(mainAxisSize: MainAxisSize.min, children: [
        if (m.owner) const Padding(padding: EdgeInsets.fromLTRB(0, 6, 8, 0), child: Tooltip(message: 'Leader', child: Icon(Icons.star, size: 18, color: Color(0xFFE6C599), shadows: [Shadow(blurRadius: 6)]))),
        if (!me && !m.incognito) VwMark(m.puuid, size: 28, pad: const EdgeInsets.only(right: 4, top: 2)),
        if (owner && !me)
          PopupMenuButton<String>(
            tooltip: 'More',
            icon: const Icon(Icons.more_vert, size: 19, color: Colors.white, shadows: [Shadow(blurRadius: 6)]),
            onSelected: (v) => v == 'crown' ? _act('Changing the leader', (api, a, p) => api.makeOwner(a, p, m.puuid)) : _act('Removing a player', (api, a, p) => api.kick(a, p, m.puuid)),
            itemBuilder: (_) => const [PopupMenuItem(value: 'crown', child: Text('Make leader')), PopupMenuItem(value: 'kick', child: Text('Remove from the party'))],
          ),
      ]),
    );
  }

  List<Widget> _menu(BuildContext context, Party p, bool owner) {
    final api = PartyApi(AppScope.of(context).riot.client);
    final pods = api.pods(p, AppScope.of(context).riot.active?.puuid ?? ''), pref = api.preferredPods(p);
    return [
      LobbyRow(label: 'Enter The Range', icon: Icons.gps_fixed, onTap: busy || p.matchmaking ? null : () => _act('The Range', (api, a, p) => api.startRange(a))),
      LobbyRow(
        label: 'Party code',
        value: p.inviteCode.isEmpty ? 'Tap to make one' : p.inviteCode,
        icon: p.inviteCode.isEmpty ? Icons.sms_outlined : null,
        onTap: busy
            ? null
            : p.inviteCode.isEmpty
                ? () => _act('Making a code', (api, a, p) => api.makeCode(a, p), risky: false)
                : () {
                    Clipboard.setData(ClipboardData(text: p.inviteCode));
                    toast(context, 'Party code copied');
                  },
        trailing: p.inviteCode.isEmpty
            ? null
            : Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(tooltip: 'Share', visualDensity: VisualDensity.compact, color: Colors.white70, onPressed: () => Share.share('Join my VALORANT party with code ${p.inviteCode}'), icon: const Icon(Icons.ios_share, size: 18)),
                IconButton(tooltip: 'Remove the code', visualDensity: VisualDensity.compact, color: Colors.white70, onPressed: busy ? null : () => _act('Revoking the code', (api, a, p) => api.revokeCode(a, p), risky: false), icon: const Icon(Icons.close, size: 18)),
              ]),
      ),
      LobbyRow(
        label: p.open ? 'Party open' : 'Party closed',
        value: p.open ? 'Friends can join' : 'Only by invite',
        trailing: Switch(value: p.open, onChanged: busy || !owner ? null : (v) => _act('Changing the privacy', (api, a, p) => api.setOpen(a, p, v), risky: false)),
      ),
      if (pods.isNotEmpty)
        LobbyRow(label: 'Server', value: pref.isEmpty ? 'Best ping' : pref.map(PartyApi.podName).join(', '), icon: Icons.dns_outlined, onTap: busy || !owner || p.matchmaking ? null : () => _pickServer(p, pods, pref)),
      if (p.custom) LobbyRow(label: 'Leave the custom game', icon: Icons.undo, onTap: busy || !owner ? null : () => _act('Leaving custom game', (api, a, p) => api.leaveCustom(a, p, 'unrated'))),
      LobbyRow(label: 'Invite friends', icon: Icons.person_add_alt, onTap: busy ? null : () => _inviteWindow(context, p)),
      LobbyRow(
        label: 'Join with a code',
        icon: Icons.login,
        onTap: busy
            ? null
            : () async {
                final code = await askText(context, title: 'JOIN WITH CODE', hint: 'Party code');
                if (code != null && code.trim().isNotEmpty) await _act('Joining a party', (api, a, p) => api.joinByCode(a, code), risky: false);
              },
      ),
      LobbyRow(label: 'Leave party', icon: Icons.logout, danger: true, onTap: busy || p.members.length < 2 ? null : () => _act('Leaving the party', (api, a, p) => api.leave(a, p))),
    ];
  }

  Future<void> _inviteFriend(String name, String tag) async {
    await _act('Inviting', (api, a, p) => api.invite(a, p, name, tag), risky: false);
    if (mounted) toast(context, 'Invite sent to $name');
  }

  Future<void> _inviteWindow(BuildContext context, Party p) => showDialog<void>(context: context, builder: (_) => LobbyDialog(title: 'Invite friends', width: 560, child: _RiotInvite(party: p, onInvite: _inviteFriend)));

  /// The game's play menu with every mode this account can queue for.
  Future<void> _playMenu(Party p, List<String> ids) async {
    int at(String x) {
      final i = Queues.core.indexOf(x.replaceFirst('console_', ''));
      return i < 0 ? 99 : i;
    }

    PlayChoice<String> choice(String q, {bool custom = false}) => PlayChoice(q, custom ? 'Custom game' : Queues.instance.name(q),
        sub: Queues.instance.about(q), on: custom ? p.custom : !p.custom && q == p.queue, locked: !custom && p.eligibleQueues.isNotEmpty && !p.eligibleQueues.contains(q), image: Queues.instance.banner(q));
    final pick = await showPlayMenu<String>(context, [
      for (final g in const [('CORE', 'Core'), ('LIMITED TIME', 'Limited time'), ('WARM UP', 'Warm up'), ('ARCADE', 'Arcade')])
        (g.$2, [for (final q in ids.where((q) => Queues.instance.group(q) == g.$1).toList()..sort((a, b) => at(a).compareTo(at(b)))) choice(q)]),
      ('Custom', [choice('custom', custom: true)]),
    ]);
    if (pick == null || (pick == p.queue && !p.custom)) return;
    pick == 'custom' ? await _act('Custom game', (api, a, p) => api.customGame(a, p)) : await _act('Changing the queue', (api, a, p) => api.setQueue(a, p, pick));
  }
}

List<RiotFriend> _inviteable(Party p) {
  final here = {for (final m in p.members) m.puuid};
  return RiotChat.instance.sorted.where((f) => f.valorant != null && !here.contains(f.puuid) && f.name.isNotEmpty).toList();
}

/// Riot friends who are in VALORANT, down the right side like in the game.
class _FriendsStrip extends StatelessWidget {
  const _FriendsStrip({required this.party, required this.onInvite});
  final Party party;
  final Future<void> Function(String name, String tag) onInvite;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: RiotChat.instance,
        builder: (context, _) {
          final l = _inviteable(party);
          return Container(
            constraints: const BoxConstraints(maxHeight: 460),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0xCC111922), border: Border.all(color: Colors.white12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Text('Friends playing ${l.length}', style: VText.d(18, weight: FontWeight.w900, color: Colors.white)),
              const SizedBox(height: 8),
              if (l.isEmpty) Text('Nobody is in VALORANT right now.', style: VText.b(13, color: Colors.white70)),
              Flexible(child: ListView(shrinkWrap: true, children: [for (final f in l) _FriendRow(f, key: ValueKey(f.puuid), onInvite: onInvite)])),
            ]),
          );
        },
      );
}

class _FriendRow extends StatefulWidget {
  const _FriendRow(this.f, {super.key, required this.onInvite});
  final RiotFriend f;
  final Future<void> Function(String name, String tag) onInvite;
  @override
  State<_FriendRow> createState() => _FriendRowState();
}

class _FriendRowState extends State<_FriendRow> {
  bool sent = false;
  @override
  Widget build(BuildContext context) {
    final f = widget.f;
    final card = f.card.isEmpty ? null : AppScope.of(context).catalog.item('playercards:${f.card}');
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: const Color(0xFF222D38),
        child: Row(children: [
          SizedBox.square(dimension: 46, child: card != null && card.known ? webImage(card.small, fit: BoxFit.cover) : const Icon(Icons.person, color: Colors.white54)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w800, color: Colors.white)),
              Text(f.status, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, color: presenceColor(f))),
            ]),
          ),
          TextButton(
            onPressed: sent
                ? null
                : () {
                    setState(() => sent = true);
                    widget.onInvite(f.name, f.tag);
                  },
            child: Text(sent ? 'Sent' : 'Invite', style: VText.b(13, weight: FontWeight.w800, color: const Color(0xFF39D9A7))),
          ),
        ]),
      ),
    );
  }
}

class _RiotInvite extends StatefulWidget {
  const _RiotInvite({required this.party, required this.onInvite});
  final Party party;
  final Future<void> Function(String name, String tag) onInvite;
  @override
  State<_RiotInvite> createState() => _RiotInviteState();
}

class _RiotInviteState extends State<_RiotInvite> {
  final c = TextEditingController();
  String q = '';

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  void _send() {
    final i = c.text.lastIndexOf('#');
    if (i < 1) return toast(context, 'Type the whole Riot ID, like Name#TAG');
    widget.onInvite(c.text.substring(0, i).trim(), c.text.substring(i + 1).trim());
    c.clear();
    setState(() => q = '');
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(18),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: TextField(
                controller: c,
                style: VText.b(15, color: Colors.white),
                onChanged: (v) => setState(() => q = v.trim().toLowerCase()),
                onSubmitted: (_) => _send(),
                decoration: const InputDecoration(isDense: true, filled: true, fillColor: Color(0xFF16212C), hintText: 'Search, or Name#TAG', hintStyle: TextStyle(color: Colors.white54)),
              ),
            ),
            const SizedBox(width: 10),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF4F9C8D), foregroundColor: Colors.white, disabledBackgroundColor: const Color(0xFF2A3742), shape: const RoundedRectangleBorder(), padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16)),
              onPressed: q.contains('#') ? _send : null,
              child: const Text('Invite'),
            ),
          ]),
          const SizedBox(height: 14),
          Flexible(
            child: ListenableBuilder(
              listenable: RiotChat.instance,
              builder: (context, _) {
                final l = [for (final f in _inviteable(widget.party)) if (q.isEmpty || f.riotId.toLowerCase().contains(q)) f];
                if (l.isEmpty) return Padding(padding: const EdgeInsets.symmetric(vertical: 14), child: Text(q.isEmpty ? 'None of your friends is in VALORANT right now. You can still invite anyone by Riot ID.' : 'No friend matches.', style: VText.b(14, color: Colors.white70)));
                return ListView(shrinkWrap: true, children: [for (final f in l) _FriendRow(f, key: ValueKey(f.puuid), onInvite: widget.onInvite)]);
              },
            ),
          ),
        ]),
      );
}
