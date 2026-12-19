// Live → Friends (4.0): your Riot friends with live presence, search, friend
// requests, and chat with history — like Riot Mobile.
import 'package:flutter/material.dart';

import '../riot/riot_chat.dart';
import 'mailbox_screen.dart';
import 'player_profile.dart' show openPlayerProfile;
import 'theme.dart';
import 'widgets.dart';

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

class FriendsView extends StatefulWidget {
  const FriendsView({super.key});
  @override
  State<FriendsView> createState() => _FriendsViewState();
}

class _FriendsViewState extends State<FriendsView> {
  String q = '';
  bool showOffline = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = AppScope.of(context);
    final a = s.riot.active;
    if (a != null && !a.needsSignIn) RiotChat.instance.connect(s.riot.client, a);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return ListenableBuilder(
      listenable: RiotChat.instance,
      builder: (context, _) {
        final c = RiotChat.instance;
        if (c.connecting && c.friends.isEmpty) return const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()));
        if (c.error != null && !c.connected) {
          return Panel(
            accent: VColors.amber,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c.error!, style: VText.b(13)),
              const SizedBox(height: 8),
              FilledButton(onPressed: () => c.connect(s.riot.client, s.riot.active!), child: const Text('TRY AGAIN')),
            ]),
          );
        }
        final all = c.sorted.where((f) => q.isEmpty || f.riotId.toLowerCase().contains(q.toLowerCase()) || f.note.toLowerCase().contains(q.toLowerCase())).toList();
        final online = all.where((f) => f.online).toList(), offline = all.where((f) => !f.online).toList();
        final req = c.requests;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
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
          TextField(
            onChanged: (v) => setState(() => q = v),
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search friends', isDense: true),
          ),
          const SizedBox(height: 12),
          Row(children: [
            _Count(label: 'ONLINE', value: '${c.sorted.where((f) => f.online).length}', color: VColors.green),
            const SizedBox(width: 8),
            _Count(label: 'IN VALORANT', value: '${c.sorted.where((f) => f.valorant != null).length}', color: VColors.red),
            const SizedBox(width: 8),
            _Count(label: 'FRIENDS', value: '${c.sorted.length}', color: VColors.muted),
          ]),
          if (req.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text('Friend requests ${req.length}', style: VText.d(18, weight: FontWeight.w900)),
            const SizedBox(height: 6),
            Panel(
              padding: EdgeInsets.zero,
              child: Column(children: [
                for (final f in req)
                  ListTile(
                    leading: const Icon(Icons.person_add_alt_1, color: VColors.amber),
                    title: Text(f.riotId, style: VText.b(14, weight: FontWeight.w700)),
                    subtitle: const Text('Accept or decline it in VALORANT or the Riot Client', style: TextStyle(fontSize: 11, color: VColors.muted)),
                  ),
              ]),
            ),
          ],
          const SizedBox(height: 14),
          Text('Online ${online.length}', style: VText.d(18, weight: FontWeight.w900)),
          const SizedBox(height: 6),
          if (online.isEmpty) const Muted('No friends online right now.', size: 12) else _FriendList(friends: online),
          const SizedBox(height: 14),
          InkWell(
            onTap: () => setState(() => showOffline = !showOffline),
            child: Row(children: [
              Text('Offline ${offline.length}', style: VText.d(18, weight: FontWeight.w900)),
              Icon(showOffline ? Icons.expand_less : Icons.expand_more, color: VColors.muted),
            ]),
          ),
          const SizedBox(height: 6),
          if (showOffline || q.isNotEmpty) _FriendList(friends: offline),
        ]);
      },
    );
  }
}

class _Count extends StatelessWidget {
  const _Count({required this.label, required this.value, required this.color});
  final String label, value;
  final Color color;
  @override
  Widget build(BuildContext context) => Expanded(
        child: Panel(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(value, style: VText.d(22, weight: FontWeight.w900, color: color)),
            Text(label, style: VText.m(8.5)),
          ]),
        ),
      );
}

class _FriendList extends StatelessWidget {
  const _FriendList({required this.friends});
  final List<RiotFriend> friends;
  @override
  Widget build(BuildContext context) {
    final c = RiotChat.instance;
    return Panel(
      padding: EdgeInsets.zero,
      child: Column(children: [
        for (final f in friends)
          ListTile(
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ChatScreen(friend: f))),
            leading: Stack(clipBehavior: Clip.none, children: [
              Container(width: 40, height: 40, alignment: Alignment.center, decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 8)), child: Text(f.name.isEmpty ? '?' : f.name[0].toUpperCase(), style: VText.d(18, weight: FontWeight.w900))),
              Positioned(
                right: -1,
                bottom: -1,
                child: Container(width: 12, height: 12, decoration: BoxDecoration(color: presenceColor(f), shape: BoxShape.circle, border: Border.all(color: VColors.panel, width: 2))),
              ),
            ]),
            title: Row(children: [
              Flexible(child: Text(f.name.isEmpty ? f.puuid.substring(0, 8) : f.name, overflow: TextOverflow.ellipsis, style: VText.b(14, weight: FontWeight.w800))),
              if (f.tag.isNotEmpty) Text(' #${f.tag}', style: VText.b(12, color: VColors.muted)),
            ]),
            subtitle: Text(
              f.online ? f.status : (f.lastOnline == null ? 'Offline' : 'Offline · ${agoText(f.lastOnline!)}'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: VText.b(12, color: f.online ? presenceColor(f) : VColors.muted),
            ),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              if ((c.unread[f.puuid] ?? 0) > 0)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: ShapeDecoration(color: VColors.red, shape: cutShape(cut: 10)),
                  child: Text('${c.unread[f.puuid]}', style: VText.b(11, weight: FontWeight.w800, color: Colors.white)),
                ),
              IconButton(
                tooltip: 'Profile',
                icon: const Icon(Icons.person_outline, color: VColors.muted),
                onPressed: () => openPlayerProfile(context, puuid: f.puuid, name: f.name, tag: f.tag),
              ),
            ]),
          ),
      ]),
    );
  }
}

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.friend});
  final RiotFriend friend;
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _text = TextEditingController();
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    RiotChat.instance.history(widget.friend);
    RiotChat.instance.read(widget.friend.puuid);
  }

  @override
  void dispose() {
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send() {
    RiotChat.instance.sendMessage(widget.friend, _text.text);
    _text.clear();
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.friend;
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(f.riotId, style: VText.b(16, weight: FontWeight.w800)),
          ListenableBuilder(listenable: RiotChat.instance, builder: (context, _) => Text(f.status, style: VText.b(11, color: presenceColor(f)))),
        ]),
        actions: [IconButton(icon: const Icon(Icons.person_outline), onPressed: () => openPlayerProfile(context, puuid: f.puuid, name: f.name, tag: f.tag))],
      ),
      body: Column(children: [
        Expanded(
          child: ListenableBuilder(
            listenable: RiotChat.instance,
            builder: (context, _) {
              final c = RiotChat.instance;
              final list = (c.messages[f.puuid] ?? const <RiotMessage>[]).reversed.toList();
              WidgetsBinding.instance.addPostFrameCallback((_) => c.read(f.puuid));
              if (list.isEmpty) return const Center(child: Muted('No messages yet. Say hi!'));
              return ListView.builder(
                controller: _scroll,
                reverse: true,
                padding: const EdgeInsets.all(12),
                itemCount: list.length,
                itemBuilder: (context, i) {
                  final m = list[i];
                  return Align(
                    alignment: m.mine ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75),
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: ShapeDecoration(color: m.mine ? VColors.red : VColors.panel2, shape: cutShape(cut: 10)),
                      child: Column(crossAxisAlignment: m.mine ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
                        SelectableText(m.body, style: VText.b(14, color: Colors.white)),
                        const SizedBox(height: 2),
                        Text(TimeOfDay.fromDateTime(m.at).format(context), style: VText.b(9, color: Colors.white70)),
                      ]),
                    ),
                  );
                },
              );
            },
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _text,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  decoration: const InputDecoration(hintText: 'Message', isDense: true),
                ),
              ),
              const SizedBox(width: 6),
              IconButton.filled(onPressed: _send, icon: const Icon(Icons.send)),
            ]),
          ),
        ),
      ]),
    );
  }
}
