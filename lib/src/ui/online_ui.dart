// VALOWISH 43.0: the status dot, your own status, what a friend plays, and
// asking to join their party.
import 'package:flutter/material.dart';

import '../data/multiplayer.dart';
import '../data/notices.dart';
import '../data/online.dart';
import '../data/people.dart' show nameOf;
import '../riot/party.dart';
import '../riot/riot_client.dart' show RiotAccount;
import 'multiplayer_screen.dart' show joinParty;
import 'theme.dart';
import 'widgets.dart';

Color statusColor(String s) => switch (s) { 'online' => VColors.green, 'idle' => VColors.amber, 'dnd' => VColors.red, _ => VColors.dim };
IconData statusIcon(String s) => switch (s) { 'online' => Icons.circle, 'idle' => Icons.nightlight_round, 'dnd' => Icons.remove_circle, _ => Icons.circle_outlined };

/// The dot on someone's picture.
class StatusDot extends StatelessWidget {
  const StatusDot(this.status, {super.key, this.size = 16, this.ring});
  final String status;
  final double size;
  final Color? ring;
  @override
  Widget build(BuildContext context) => Semantics(
        label: statusName(status),
        child: Container(
          width: size + 5,
          height: size + 5,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: ring ?? VColors.panel, shape: BoxShape.circle),
          child: Icon(statusIcon(status), size: size, color: statusColor(status)),
        ),
      );
}

/// A picture with its owner's status on the corner.
class WithStatus extends StatelessWidget {
  const WithStatus(this.username, {super.key, required this.child, this.me = false, this.size = 15, this.onTap});
  final String username;
  final Widget child;
  final bool me;
  final double size;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Online.instance,
        builder: (context, _) {
          final s = me ? Online.instance.shown : Online.instance.of(username).status;
          return Stack(clipBehavior: Clip.none, children: [
            child,
            if (me || s != 'offline')
              Positioned(
                right: -5,
                bottom: -5,
                child: me && onTap != null
                    ? Tooltip(message: 'Your status', child: GestureDetector(onTap: onTap, behavior: HitTestBehavior.opaque, child: StatusDot(s, size: size)))
                    : StatusDot(s, size: size),
              ),
          ]);
        },
      );
}

/// Choose your status.
Future<void> chooseStatus(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Your status', style: VText.d(26, weight: FontWeight.w900)),
            const SizedBox(height: 12),
            const StatusChoice(),
          ]),
        ),
      ),
    );

class StatusChoice extends StatelessWidget {
  const StatusChoice({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Online.instance,
        builder: (context, _) {
          final o = Online.instance;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final (id, name, what) in kStatuses)
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: Material(
                  color: o.mine == id ? statusColor(id).withValues(alpha: 0.16) : VColors.panel,
                  shape: cutShape(cut: 9, side: BorderSide(color: o.mine == id ? statusColor(id) : VColors.line, width: o.mine == id ? 1.6 : 1)),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => o.choose(id),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
                      child: Row(children: [
                        Icon(statusIcon(id), size: 20, color: statusColor(id)),
                        const SizedBox(width: 13),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(name, style: VText.b(15.5, weight: FontWeight.w800)),
                            Text(what, style: VText.b(13, color: VColors.muted)),
                          ]),
                        ),
                        if (o.mine == id) Icon(Icons.check, color: statusColor(id)),
                      ]),
                    ),
                  ),
                ),
              ),
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              value: o.shares,
              onChanged: o.share,
              title: Text('Show what I play', style: VText.b(15, weight: FontWeight.w800)),
              subtitle: Text('VALOWISH multiplayer and VALORANT: the game, the mode and your party\'s size. Only your friends see it.', style: VText.b(13, color: VColors.muted)),
            ),
          ]);
        },
      );
}

/// What a friend does now, with "Ask to join" while they are in a party.
class DoingNow extends StatelessWidget {
  const DoingNow(this.username, {super.key, this.big = false});
  final String username;

  /// A panel of its own (on their profile), not a line in a list.
  final bool big;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Online.instance,
        builder: (context, _) {
          final f = Online.instance.of(username), c = statusColor(f.status);
          if (!f.here) return const SizedBox.shrink();
          final join = f.kind.isNotEmpty;
          if (!big) return Text(f.text, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12.5, weight: FontWeight.w700, color: c));
          return Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Panel(
              accent: c,
              padding: const EdgeInsets.fromLTRB(14, 11, 11, 11),
              child: Row(children: [
                Icon(f.kind == 'val' ? Icons.gps_fixed : f.kind == 'mp' ? Icons.sports_esports_outlined : statusIcon(f.status), color: c, size: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(statusName(f.status), style: VText.d(18, weight: FontWeight.w900)),
                    if (join) Text(f.text, style: VText.b(13.5, color: VColors.muted)),
                  ]),
                ),
                if (join) ...[const SizedBox(width: 8), AskToJoin(username)],
              ]),
            ),
          );
        },
      );
}

/// Asks once; the button then says so for a while.
class AskToJoin extends StatefulWidget {
  const AskToJoin(this.username, {super.key, this.small = false});
  final String username;
  final bool small;
  @override
  State<AskToJoin> createState() => _AskToJoinState();
}

class _AskToJoinState extends State<AskToJoin> {
  static final Map<String, DateTime> _asked = {};
  bool busy = false;

  Future<void> _ask(FriendState f) async {
    setState(() => busy = true);
    final r = await Online.instance.ask(widget.username, f.kind);
    if (!mounted) return;
    setState(() => busy = false);
    if (r == 'sent') _asked[widget.username] = DateTime.now();
    final n = nameOf(widget.username);
    toast(context, switch (r) {
      'sent' => 'You asked $n. When they accept, you go in${f.kind == 'val' ? ' on VALORANT' : ''} by yourself.',
      'friends' => 'You can only ask your friends.',
      'login' => 'Log in to your VALOWISH account first.',
      _ => 'That didn\'t go through. Check your connection and try again.',
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Online.instance,
        builder: (context, _) {
          final f = Online.instance.of(widget.username);
          if (f.kind.isEmpty) return const SizedBox.shrink();
          final at = _asked[widget.username], waiting = at != null && DateTime.now().difference(at).inSeconds < 60;
          final text = f.full ? 'FULL' : waiting ? 'ASKED' : widget.small ? 'JOIN' : 'ASK TO JOIN';
          final go = f.full || waiting || busy ? null : () => _ask(f);
          final style = FilledButton.styleFrom(backgroundColor: VColors.green, foregroundColor: Colors.black, visualDensity: widget.small ? VisualDensity.compact : null, padding: EdgeInsets.symmetric(horizontal: widget.small ? 11 : 16));
          return Tooltip(message: f.full ? 'The party is full' : 'Ask to join their party', child: FilledButton(style: style, onPressed: go, child: Text(text)));
        },
      );
}

/// Someone asked to join your party: let them in, or not.
Future<void> answerAsk(BuildContext context, Notice n, bool yes) async {
  final kind = '${n.m['ask']}', who = nameOf(n.from);
  if (!yes) {
    Notices.instance.change(n.id, {'answer': 'no', 'read': true});
    await Online.instance.answer(n.from, kind, '');
    return;
  }
  var code = '';
  if (kind == 'mp') {
    final mp = Mp.instance;
    if (!mp.inRoom || mp.local) return toast(context, 'You aren\'t in a party anymore.');
    if (mp.people.length >= mp.maxPlayers) return toast(context, 'Your party is full.');
    code = mp.code;
  } else {
    final s = AppScope.of(context), id = Online.instance.playingRiot;
    final a = s.riot.accounts.where((x) => x.puuid == id).firstOrNull ?? s.riot.active;
    try {
      if (a == null || a.needsSignIn) throw Exception();
      code = await _partyCode(s, a);
    } catch (_) {}
    if (code.isEmpty) {
      if (context.mounted) toast(context, 'VALORANT didn\'t give a party code. Open VALORANT on this account and try again.');
      return;
    }
  }
  final r = await Online.instance.answer(n.from, kind, code);
  if (r != 'sent') {
    if (context.mounted) toast(context, 'That didn\'t go through. Check your connection and try again.');
    return;
  }
  Notices.instance.change(n.id, {'answer': 'yes', 'read': true});
  if (context.mounted) toast(context, '$who can come in now');
}

Future<String> _partyCode(AppScope s, RiotAccount a) async {
  final api = PartyApi(s.riot.client);
  var p = await api.current(a);
  if (p != null && p.inviteCode.isEmpty) {
    await api.makeCode(a, p);
    p = await api.current(a);
  }
  return p?.inviteCode ?? '';
}

/// They said yes: you go in. During a match you wait in their party.
Future<void> enterParty(Notice n) async {
  final context = appNavigatorKey.currentContext, kind = '${n.m['ask']}', code = '${n.m['code'] ?? ''}';
  if (context == null || !context.mounted || code.isEmpty) return;
  if (kind == 'mp') {
    await joinParty(context, code);
    if (Mp.instance.code == code) Notices.instance.change(n.id, {'answer': 'yes', 'read': true});
    return;
  }
  final s = AppScope.of(context), a = s.riot.active;
  try {
    if (a == null || a.needsSignIn) throw Exception();
    await PartyApi(s.riot.client).joinByCode(a, code);
    Notices.instance.change(n.id, {'answer': 'yes', 'read': true});
    if (context.mounted) toast(context, 'You are in ${nameOf(n.from)}\'s VALORANT party');
  } catch (_) {
    if (context.mounted) toast(context, 'Type the code $code in VALORANT to join ${nameOf(n.from)}. The game has to be open.');
  }
}
