// 35.0: Multiplayer: a party that stays together. Invite friends (or anyone by
// username), pick games live, get ready, play for the pot, and go again.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData, HapticFeedback;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/people.dart' show nameOf, People;
import '../data/card_book.dart';
import '../data/multiplayer.dart';
import '../data/notices.dart';
import '../data/perf.dart';
import '../data/vw_friends.dart';
import '../engine/engine.dart' show fmt;
import 'card_deck.dart' show DeckPill, DeckTitle;
import 'card_shop.dart' show CoinAmount, pagePad;
import 'collectors.dart' show collectorPic;
import 'gambling.dart' show kGambleGames;
import 'minigames_screen.dart' show kMiniGames, miniDef, miniArt, QuestionGame;
import 'net_image.dart';
import 'pack_rip.dart' show sfxPlay;
import 'pack_sfx.dart';
import 'person.dart';
import 'profile_picture.dart' show myPicture;
import 'theme.dart';
import 'unique_colors.dart';
import 'widgets.dart';
import 'wishcoin.dart' show WishCoin;

const kMpFees = [0, 500, 1000, 5000, 25000];

class _Choice {
  const _Choice(this.key, this.name, this.sub, this.icon, this.color, this.group);
  final String key, name, sub, group;
  final IconData icon;
  final Color color;
  bool get gamble => key.startsWith('gamble:');
}

List<_Choice>? _all;
List<_Choice> _choices() => _all ??= [
      for (final g in kMiniGames) _Choice('mini:${g.id}', g.title, g.sub, g.icon, g.tint, g.section),
      for (final g in kGambleGames) _Choice('gamble:${g.id}', g.name, g.blurb, g.icon, g.tint, 'Gambling'),
    ];

_Choice? _choice(String key) => _choices().where((c) => c.key == key).firstOrNull;
Color _tint(String key) => vivid(_choice(key)?.color ?? uniqueColor('hub:multi'));

String _rule(String key) => key.startsWith('gamble:')
    ? 'Everyone starts with ${fmt(kMpChips)} chips. The biggest stack after 3 minutes wins.'
    : 'Everyone gets the same questions. The best score wins.';

String _place(int i) => switch (i) { 0 => '1st', 1 => '2nd', 2 => '3rd', _ => '${i + 1}th' };

// ---------------------------------------------------------------- getting in

/// The entry fee and the winnings go through your own WishCoins, wherever you
/// are in the app when a match starts or ends.
void _bindMoney(AppScope s) {
  final mp = Mp.instance, stats = CardBook(s.data).stats;
  mp.pay = (fee) {
    if (fee > 0) stats.spend(fee, 'Multiplayer entry: ${mp.gameName}');
  };
  mp.collect = (won) {
    if (won > 0) stats.earn(won, 'Won a multiplayer ${mp.gameName}', boost: false);
  };
  mp.refund = (fee) {
    if (fee > 0) stats.transfer(fee, 'Multiplayer entry back: nobody scored in ${mp.gameName}');
  };
}

bool _signedIn(BuildContext context, AppScope s) {
  if (s.cloud.user != null && s.cloud.username.isNotEmpty) return true;
  toast(context, 'Log in to your VALOWISH account to play with others.');
  return false;
}

Future<bool> _mayLeave(BuildContext context) async {
  final mp = Mp.instance;
  if (!mp.inRoom || mp.players.length < 2) return true;
  return confirm(context, title: 'LEAVE YOUR PARTY?', message: mp.playing ? 'You\'re in a match: leaving now loses your entry fee.' : 'You\'re in a party with ${mp.players.length - 1} other${mp.players.length == 2 ? '' : 's'}.', ok: 'LEAVE');
}

void _openLobby(BuildContext context) {
  if (_lobbyUp > 0) {
    Navigator.of(context, rootNavigator: true).popUntil((r) => r.settings.name == 'mp-lobby' || r.isFirst);
    return;
  }
  Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(settings: const RouteSettings(name: 'mp-lobby'), builder: (_) => const MpLobby()));
}

/// Starts a party that you lead.
Future<bool> startParty(BuildContext context, {bool open = true}) async {
  final s = AppScope.of(context);
  if (!_signedIn(context, s) || !await _mayLeave(context) || !context.mounted) return false;
  _bindMoney(s);
  final old = _choice(Mp.instance.game) ?? _choices().first;
  await Mp.instance.open(Mp.newCode(), s.cloud.username.toLowerCase(), host: true, gameKey: old.key, title: old.name, entry: math.min(1000, CardBook(s.data).coins), size: 4, picture: myPicture(s));
  if (open && context.mounted) _openLobby(context);
  return true;
}

Future<void> joinParty(BuildContext context, String code) async {
  final s = AppScope.of(context), c = code.trim().toUpperCase();
  if (!_signedIn(context, s)) return;
  if (!RegExp(r'^[A-Z0-9]{6}$').hasMatch(c)) return toast(context, 'Party codes are 6 letters and numbers.');
  if (Mp.instance.inRoom && Mp.instance.code == c) return _openLobby(context);
  if (!await _mayLeave(context) || !context.mounted) return;
  _bindMoney(s);
  await Mp.instance.open(c, s.cloud.username.toLowerCase(), host: false, picture: myPicture(s));
  if (context.mounted) _openLobby(context);
}

/// JOIN or NOT NOW on an invite.
Future<void> answerInvite(BuildContext context, Notice n, bool yes) async {
  final code = '${n.m['code'] ?? ''}';
  if (yes) {
    await joinParty(context, code);
    if (Mp.instance.code == code) Notices.instance.change(n.id, {'answer': 'yes', 'read': true});
    return;
  }
  Notices.instance.change(n.id, {'answer': 'no', 'read': true});
  try {
    await Supabase.instance.client.rpc('vw_party_decline', params: {'to_name': n.from, 'room': code});
  } catch (_) {}
}

/// Invites someone; starts a party first when there is none.
Future<void> inviteToParty(BuildContext context, String username) async {
  final u = username.trim().toLowerCase().replaceFirst('@', '');
  if (u.isEmpty) return;
  final mp = Mp.instance;
  if (!mp.inRoom && !await startParty(context)) return;
  mp.invited[u] = 'sent';
  mp.touch();
  var r = 'bad';
  try {
    r = '${await Supabase.instance.client.rpc('vw_party_invite', params: {'to_name': u, 'room': mp.code, 'game': mp.game, 'title': mp.gameName, 'fee': mp.fee})}';
  } catch (_) {}
  if (r != 'sent') {
    mp.invited.remove(u);
    mp.touch();
  }
  final c = appNavigatorKey.currentContext;
  if (c == null || !c.mounted) return;
  toast(c, switch (r) {
    'sent' => 'Invite sent to ${nameOf(u)}',
    'missing' => 'No VALOWISH user is called @$u.',
    'self' => 'That\'s you.',
    'busy' => '${nameOf(u)} has a lot of invites right now. Try again in a minute.',
    'login' => 'Log in to your VALOWISH account first.',
    _ => 'The invite didn\'t go through. Check your connection.',
  });
}

/// 27.2.1: type your own entry fee (up to 10,000,000 WishCoins).
Future<int?> _customFee(BuildContext context, int now) async {
  final c = TextEditingController(text: kMpFees.contains(now) ? '' : '$now');
  final v = await showDialog<int>(
    context: context,
    builder: (d) {
      void done() => Navigator.pop(d, int.tryParse(c.text.replaceAll(RegExp(r'[^0-9]'), '')));
      return AlertDialog(
        title: const Text('YOUR OWN ENTRY FEE'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(
            controller: c,
            autofocus: true,
            keyboardType: TextInputType.number,
            onSubmitted: (_) => done(),
            decoration: const InputDecoration(labelText: 'WishCoins per player', prefixIcon: Padding(padding: EdgeInsets.all(12), child: WishCoin(size: 20))),
          ),
          const SizedBox(height: 8),
          const Muted('0 makes it free. Up to 10,000,000. Everyone pays it when the match starts and the winner takes the pot.', size: 12),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('CANCEL')), FilledButton(onPressed: done, child: const Text('SET FEE'))],
      );
    },
  );
  c.dispose();
  return v?.clamp(0, 10000000);
}

// ---------------------------------------------------------------- the Multiplayer page

class MultiplayerScreen extends StatefulWidget {
  const MultiplayerScreen({super.key, this.embedded = false});

  /// Inside the VALOWISH tab, without its own top bar.
  final bool embedded;
  @override
  State<MultiplayerScreen> createState() => _MultiplayerScreenState();
}

class _MultiplayerScreenState extends State<MultiplayerScreen> {
  final codeC = TextEditingController();

  @override
  void initState() {
    super.initState();
    VwFriends.instance.load();
    Notices.instance.refresh(force: true);
  }

  @override
  void dispose() {
    codeC.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        final coins = CardBook(s.data).coins;
        final accent = uniqueColor('hub:multi');
        return ListenableBuilder(
          listenable: Listenable.merge([Mp.instance, Notices.instance, VwFriends.instance, People.instance]),
          builder: (context, _) {
            final mp = Mp.instance, inv = Notices.instance.invites;
            final wide = MediaQuery.sizeOf(context).width >= 860;
            final party = _Glow(
              color: accent,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(mp.inRoom ? 'Your party is open' : 'Start a party', style: VText.d(28, weight: FontWeight.w900)),
                const SizedBox(height: 4),
                Text(mp.inRoom ? '${mp.players.length} of ${mp.maxPlayers} in · ${mp.gameName}' : 'Invite your friends, pick any minigame or a gambling tournament, and play for the pot. You stay together between games.', style: VText.b(14, color: VColors.muted)),
                if (mp.inRoom) ...[const SizedBox(height: 12), Row(children: [for (final p in mp.byJoin) Padding(padding: const EdgeInsets.only(right: 6), child: PersonPic(p.name, pfp: p.pfp, size: 42, border: p.host ? VColors.gold : VColors.lineHi))])],
                const SizedBox(height: 16),
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: accent, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 17)),
                  onPressed: () => mp.inRoom ? _openLobby(context) : startParty(context),
                  icon: Icon(mp.inRoom ? Icons.meeting_room_outlined : Icons.groups),
                  label: Text(mp.inRoom ? 'BACK TO THE PARTY' : 'START A PARTY', style: VText.d(18, weight: FontWeight.w900, color: Colors.black)),
                ),
              ]),
            );
            final join = Panel(
              padding: const EdgeInsets.all(18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('Have a code?', style: VText.d(22, weight: FontWeight.w900)),
                const SizedBox(height: 10),
                TextField(
                  controller: codeC,
                  textCapitalization: TextCapitalization.characters,
                  textAlign: TextAlign.center,
                  maxLength: 6,
                  style: VText.d(26, weight: FontWeight.w900, spacing: 7),
                  decoration: const InputDecoration(hintText: 'ABC123', counterText: ''),
                  onSubmitted: (v) => joinParty(context, v),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)), onPressed: () => joinParty(context, codeC.text), icon: const Icon(Icons.login, size: 18), label: const Text('JOIN WITH THE CODE')),
              ]),
            );
            return Scaffold(
              backgroundColor: widget.embedded ? Colors.transparent : null,
              appBar: widget.embedded ? null : AppBar(title: const Text('MULTIPLAYER'), actions: [Padding(padding: const EdgeInsets.only(right: 14), child: Center(child: CoinAmount(coins, size: 17)))]),
              body: ListView(padding: pagePad(context, top: widget.embedded ? 14 : 4, bottom: widget.embedded ? 180 : 90), children: [
                if (mp.error != null && !mp.inRoom) _News(mp.error!, VColors.amber, onClose: () {
                  mp.error = null;
                  mp.touch();
                }),
                for (final n in inv) Padding(padding: const EdgeInsets.only(bottom: 10), child: _InviteCard(n)),
                if (wide) IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(flex: 3, child: party), const SizedBox(width: 14), Expanded(flex: 2, child: join)])) else ...[party, const SizedBox(height: 14), join],
                const SizedBox(height: 22),
                const _InviteList(),
                const SizedBox(height: 22),
                DeckTitle('GAMES', icon: Icons.sports_esports_outlined, color: accent, sub: '${_choices().length} games to play together'),
                const _GameGrid(),
              ]),
            );
          },
        );
      });
}

class _Glow extends StatelessWidget {
  const _Glow({required this.color, required this.child});
  final Color color;
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(20),
        decoration: ShapeDecoration(
          shape: cutShape(cut: 18, side: BorderSide(color: color.withValues(alpha: 0.75), width: 1.5)),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.alphaBlend(color.withValues(alpha: 0.3), VColors.panel), VColors.panel, VColors.panel], stops: const [0, 0.65, 1]),
          shadows: [if (!liteEffects) BoxShadow(color: color.withValues(alpha: 0.16), blurRadius: 30)],
        ),
        child: child,
      );
}

class _News extends StatelessWidget {
  const _News(this.text, this.color, {this.onClose});
  final String text;
  final Color color;
  final VoidCallback? onClose;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
        decoration: ShapeDecoration(color: color.withValues(alpha: 0.14), shape: cutShape(cut: 9, side: BorderSide(color: color.withValues(alpha: 0.7)))),
        child: Row(children: [
          Expanded(child: Text(text, style: VText.b(14, weight: FontWeight.w700))),
          if (onClose != null) IconButton(visualDensity: VisualDensity.compact, onPressed: onClose, icon: const Icon(Icons.close, size: 17)) else const SizedBox(height: 20),
        ]),
      );
}

class _InviteCard extends StatelessWidget {
  const _InviteCard(this.n);
  final Notice n;
  @override
  Widget build(BuildContext context) => _Glow(
        color: VColors.green,
        child: Wrap(spacing: 14, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, alignment: WrapAlignment.spaceBetween, children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            PersonPic(n.from, size: 52, border: VColors.green),
            const SizedBox(width: 12),
            Flexible(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${nameOf(n.from)} invites you', style: VText.d(20, weight: FontWeight.w900)),
                Text(n.body, style: VText.b(13, color: VColors.muted)),
              ]),
            ),
          ]),
          Row(mainAxisSize: MainAxisSize.min, children: [
            OutlinedButton(onPressed: () => answerInvite(context, n, false), child: const Text('DENY')),
            const SizedBox(width: 8),
            FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: VColors.green, foregroundColor: Colors.black), onPressed: () => answerInvite(context, n, true), icon: const Icon(Icons.login, size: 18), label: const Text('ACCEPT')),
          ]),
        ]),
      );
}

/// Your friends with an INVITE button each, and anyone by username.
class _InviteList extends StatefulWidget {
  const _InviteList();
  @override
  State<_InviteList> createState() => _InviteListState();
}

class _InviteListState extends State<_InviteList> {
  final c = TextEditingController();
  String q = '';

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  void _send() {
    final u = c.text;
    if (u.trim().isEmpty) return;
    c.clear();
    setState(() => q = '');
    inviteToParty(context, u);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([VwFriends.instance, Mp.instance, Notices.instance]),
        builder: (context, _) {
          final mp = Mp.instance;
          final friends = [for (final f in VwFriends.instance.friends) if (q.isEmpty || '${f['username']} ${f['name'] ?? ''}'.toLowerCase().contains(q)) f];
          final said = {for (final n in Notices.instance.of('party')) if (n.m['code'] == null && DateTime.now().difference(n.at).inMinutes < 2) n.from};
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const DeckTitle('INVITE', icon: Icons.person_add_alt_1, color: VColors.green, sub: 'They get it right away, wherever they are in VALOWISH'),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: c,
                  onChanged: (v) => setState(() => q = v.trim().toLowerCase().replaceFirst('@', '')),
                  onSubmitted: (_) => _send(),
                  decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.alternate_email, size: 19), hintText: 'Find a friend, or type any username'),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(style: FilledButton.styleFrom(backgroundColor: VColors.green, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15)), onPressed: q.isEmpty ? null : _send, child: const Text('INVITE')),
            ]),
            const SizedBox(height: 10),
            if (friends.isEmpty)
              Muted(q.isNotEmpty ? 'No friend matches. INVITE sends it to @$q.' : 'Your VALOWISH friends show here. Add some in Friends.', size: 13)
            else
              LayoutBuilder(builder: (context, box) {
                final cols = (box.maxWidth / 300).floor().clamp(1, 4);
                final w = (box.maxWidth - (cols - 1) * 8) / cols;
                return Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final f in friends.take(24))
                    Builder(builder: (context) {
                      final u = '${f['username']}'.toLowerCase();
                      final here = mp.players.containsKey(u), no = said.contains(u), sent = mp.invited.containsKey(u);
                      return Container(
                        width: w,
                        padding: const EdgeInsets.fromLTRB(9, 8, 8, 8),
                        decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 9, side: BorderSide(color: here ? VColors.green : VColors.line))),
                        child: Row(children: [
                          PersonPic(u, pfp: '${f['pfp'] ?? ''}', size: 40, border: here ? VColors.green : VColors.lineHi),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(nameOf(u), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(16, weight: FontWeight.w800)),
                              if (here || no || sent) Text(here ? 'In the party' : no ? 'Can\'t join right now' : 'Invited, waiting…', style: VText.b(12, color: here ? VColors.green : no ? VColors.amber : VColors.muted)),
                            ]),
                          ),
                          if (!here) OutlinedButton(style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact), onPressed: () => inviteToParty(context, u), child: Text(sent ? 'AGAIN' : 'INVITE')),
                        ]),
                      );
                    }),
                ]);
              }),
          ]);
        },
      );
}

// ---------------------------------------------------------------- the games

/// Every game with its art, what it is, and how you win. In a party you lead,
/// a tap picks it and everyone sees it at once.
class _GameGrid extends StatefulWidget {
  const _GameGrid({this.onPick});
  final VoidCallback? onPick;
  @override
  State<_GameGrid> createState() => _GameGridState();
}

class _GameGridState extends State<_GameGrid> {
  String group = '', q = '';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([Mp.instance, People.instance]),
        builder: (context, _) {
          final mp = Mp.instance;
          final groups = {for (final c in _choices()) c.group};
          final l = [for (final c in _choices()) if ((group.isEmpty || c.group == group) && (q.isEmpty || '${c.name} ${c.sub}'.toLowerCase().contains(q))) c];
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(onChanged: (v) => setState(() => q = v.trim().toLowerCase()), decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search, size: 19), hintText: 'Find a game')),
            const SizedBox(height: 10),
            Wrap(spacing: 7, runSpacing: 7, children: [
              DeckPill(icon: Icons.apps, label: 'All', on: group.isEmpty, onTap: () => setState(() => group = '')),
              for (final g in groups)
                DeckPill(
                  icon: switch (g) { 'Agents' => Icons.person_outline, 'Maps' => Icons.map_outlined, 'Skins' => Icons.auto_awesome, 'Weapons' => Icons.gps_fixed, 'Ranks' => Icons.military_tech_outlined, _ => Icons.casino_outlined },
                  label: g,
                  on: group == g,
                  onTap: () => setState(() => group = group == g ? '' : g),
                ),
            ]),
            const SizedBox(height: 12),
            LayoutBuilder(builder: (context, box) {
              final cols = (box.maxWidth / 215).floor().clamp(2, 6);
              final w = (box.maxWidth - (cols - 1) * 10) / cols;
              return Wrap(spacing: 10, runSpacing: 10, children: [
                for (final c in l)
                  SizedBox(
                    width: w,
                    height: 164,
                    child: _GameCard(
                      c,
                      on: mp.inRoom && mp.game == c.key,
                      onTap: () async {
                        if (mp.inRoom && !mp.isHost) return toast(context, '${nameOf(mp.leader)} leads the party and picks the games.');
                        if (!mp.inRoom && !await startParty(context, open: false)) return;
                        HapticFeedback.selectionClick();
                        sfxPlay('chip', volume: 0.5);
                        mp.setGame(c.key, c.name);
                        if (!context.mounted) return;
                        widget.onPick != null ? widget.onPick!() : _openLobby(context);
                      },
                    ),
                  ),
              ]);
            }),
          ]);
        },
      );
}

class _GameCard extends StatelessWidget {
  const _GameCard(this.c, {required this.on, required this.onTap});
  final _Choice c;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final t = vivid(c.color);
    return Material(
      color: const Color(0xFF10151C),
      shape: cutShape(cut: 13, side: BorderSide(color: on ? t : t.withValues(alpha: 0.4), width: on ? 2.4 : 1.2)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Stack(fit: StackFit.expand, children: [
          _GameArt(c),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(padding: const EdgeInsets.all(7), decoration: ShapeDecoration(color: t, shape: cutShape(cut: 6)), child: Icon(c.icon, size: 19, color: Colors.black)),
                const Spacer(),
                if (on) Icon(Icons.check_circle, color: t, size: 22),
              ]),
              const Spacer(),
              Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(20, weight: FontWeight.w900, color: Colors.white)),
              Text(c.sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(12, color: Colors.white70)),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// The picture of a game: its VALORANT art, or its table in its own colour.
class _GameArt extends StatelessWidget {
  const _GameArt(this.c, {this.big = false});
  final _Choice c;
  final bool big;
  @override
  Widget build(BuildContext context) {
    final t = vivid(c.color);
    final art = c.gamble ? '' : miniArt(AppScope.of(context), miniDef(c.key.substring(5)), _choices().indexOf(c));
    final contain = c.group == 'Weapons' || c.group == 'Skins' || c.group == 'Ranks';
    return Stack(fit: StackFit.expand, children: [
      DecoratedBox(decoration: BoxDecoration(gradient: RadialGradient(center: const Alignment(0.7, -0.5), radius: 1.3, colors: [Color.lerp(t, Colors.black, 0.25)!, Color.lerp(t, Colors.black, 0.78)!]))),
      if (art.isNotEmpty)
        Align(
          alignment: contain ? const Alignment(0.9, -0.7) : Alignment.center,
          child: contain
              ? FractionallySizedBox(widthFactor: big ? 0.5 : 0.75, heightFactor: big ? 0.75 : 0.55, child: webImage(art, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink()))
              : SizedBox.expand(child: Opacity(opacity: 0.75, child: webImage(art, fit: BoxFit.cover, alignment: c.group == 'Agents' ? const Alignment(0.6, -0.6) : Alignment.center, errorBuilder: (_, __, ___) => const SizedBox.shrink()))),
        )
      else
        Align(alignment: const Alignment(1.15, -0.4), child: Icon(c.icon, size: big ? 190 : 118, color: Colors.white.withValues(alpha: 0.16))),
      const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xB3080B10), Color(0xF2080B10)], stops: [0.1, 0.6, 1]))),
    ]);
  }
}

class _GamePicker extends StatelessWidget {
  const _GamePicker();
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('PICK A GAME')),
        body: ListView(padding: pagePad(context, top: 8, bottom: 90), children: [
          const Muted('Your party sees what you pick right away.', size: 13),
          const SizedBox(height: 10),
          _GameGrid(onPick: () => Navigator.of(context).maybePop()),
        ]),
      );
}

// ---------------------------------------------------------------- the party

int _lobbyUp = 0;

class MpLobby extends StatefulWidget {
  const MpLobby({super.key});
  @override
  State<MpLobby> createState() => _MpLobbyState();
}

class _MpLobbyState extends State<MpLobby> {
  final mp = Mp.instance;
  int launched = 0, _count = -1;
  MpResult? _shown;
  Timer? tick;

  @override
  void initState() {
    super.initState();
    _lobbyUp++;
    VwFriends.instance.load();
    _shown = mp.last;
    mp.addListener(_changed);
    tick = Timer.periodic(const Duration(milliseconds: 200), (_) => _beat());
  }

  @override
  void dispose() {
    _lobbyUp--;
    tick?.cancel();
    mp.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    final route = ModalRoute.of(context);
    // Back here when your game is over (time ran out, or you finished).
    if (launched != 0 && (!mp.playing || mp.finished.contains(mp.me))) {
      if (route != null && !route.isCurrent) Navigator.of(context).popUntil((r) => r.settings.name == 'mp-lobby' || r.isFirst);
      if (!mp.playing) launched = 0;
    }
    if (mp.last != null && mp.last != _shown) {
      final r = _shown = mp.last!;
      final won = r.winners.contains(mp.me);
      PackSfx.instance.play(won ? 'win-huge' : r.winners.isEmpty ? 'win-small' : 'win-fail', 0.6);
      if (won) HapticFeedback.heavyImpact();
    }
    setState(() {});
  }

  void _beat() {
    if (!mounted || !mp.playing || launched == mp.startAt || mp.finished.contains(mp.me)) return;
    final left = ((mp.startAt - DateTime.now().millisecondsSinceEpoch) / 1000).ceil();
    if (left > 0) {
      if (left != _count) {
        _count = left;
        // Something open over the lobby closes, so nobody misses the start.
        final route = ModalRoute.of(context);
        if (route != null && !route.isCurrent) Navigator.of(context).popUntil((r) => r.settings.name == 'mp-lobby' || r.isFirst);
        sfxPlay(left == 1 ? 'spin_land' : 'spin_tick');
        setState(() {});
      }
      return;
    }
    _count = -1;
    launched = mp.startAt;
    _play();
  }

  void _play() {
    final key = mp.game;
    if (key.startsWith('mini:')) {
      final def = miniDef(key.substring(5));
      def.open != null ? def.open!(context) : Navigator.of(context).push(MaterialPageRoute(builder: (_) => QuestionGame(def: def)));
    } else {
      final g = kGambleGames.where((x) => x.id == key.substring(7)).firstOrNull;
      if (g != null) Navigator.of(context).push(MaterialPageRoute(builder: (_) => g.builder()));
    }
  }

  Future<void> _leave() async {
    if (!await _mayLeave(context)) return;
    await mp.leave();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (!mp.inRoom) {
      return Scaffold(
        appBar: AppBar(title: const Text('PARTY')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(30),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.meeting_room_outlined, size: 46, color: VColors.muted),
              const SizedBox(height: 12),
              Text(mp.error ?? 'You left the party.', textAlign: TextAlign.center, style: VText.d(20, weight: FontWeight.w900)),
              const SizedBox(height: 14),
              FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('BACK')),
            ]),
          ),
        ),
      );
    }
    if (mp.intro) return _Intro(count: math.max(1, _count));
    return Live(builder: (context, _) {
      final coins = CardBook(s.data).coins;
      final wide = MediaQuery.sizeOf(context).width >= 980;
      final main = <Widget>[
        if (mp.error != null) _News(mp.error!, VColors.red),
        if (mp.news != null) _News(mp.news!, VColors.gold, onClose: () => mp.setNews(null)),
        if (mp.playing) const _LiveMatch() else if (mp.last != null) _Results(mp.last!) else const _Showcase(),
        if (mp.playing && mp.finished.contains(mp.me)) const Padding(padding: EdgeInsets.only(top: 12), child: Muted('You\'re done. The result shows when everyone has finished.', size: 13)),
        if (mp.playing && !mp.finished.contains(mp.me)) ...[
          const SizedBox(height: 12),
          Row(children: [
            if (mp.game.startsWith('gamble:')) ...[Expanded(child: FilledButton.icon(onPressed: _play, icon: const Icon(Icons.play_arrow), label: const Text('BACK TO THE TABLE'))), const SizedBox(width: 8)],
            Expanded(
              child: OutlinedButton(
                onPressed: () async {
                  if (await confirm(context, title: 'FINISH NOW?', message: 'Your score stays at ${fmt(mp.game.startsWith('gamble:') ? mp.chips : mp.scores[mp.me] ?? 0)}.', ok: 'FINISH')) mp.submit(mp.game.startsWith('gamble:') ? mp.chips : mp.scores[mp.me] ?? 0, final_: true);
                },
                child: const Text('FINISH NOW'),
              ),
            ),
          ]),
        ],
        const SizedBox(height: 18),
        if (!mp.playing) ...[
          if (mp.last != null) ...[const _Showcase(next: true), const SizedBox(height: 18)],
          _Players(onInvite: () => _invite(context)),
        ],
      ];
      final side = <Widget>[if (!mp.playing) ...[const _InviteList(), const SizedBox(height: 18), const _CodeCard()]];
      return Scaffold(
        appBar: AppBar(
          title: const Text('PARTY'),
          actions: [
            Center(child: CoinAmount(coins, size: 17)),
            const SizedBox(width: 6),
            IconButton(tooltip: 'Leave the party', onPressed: _leave, icon: const Icon(Icons.logout, color: VColors.red)),
          ],
        ),
        bottomNavigationBar: mp.playing ? null : _ReadyBar(coins: coins),
        body: ListView(padding: pagePad(context, top: 8, bottom: 30), children: [
          if (wide && !mp.playing)
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(flex: 3, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: main)), const SizedBox(width: 22), Expanded(flex: 2, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: side))])
          else ...[
            ...main,
            const SizedBox(height: 22),
            ...side,
          ],
        ]),
      );
    });
  }

  void _invite(BuildContext context) => showModalBottomSheet<void>(
        context: context,
        backgroundColor: VColors.bg,
        isScrollControlled: true,
        constraints: BoxConstraints(maxWidth: 620, maxHeight: MediaQuery.sizeOf(context).height * 0.86),
        builder: (c) => SafeArea(child: SingleChildScrollView(padding: EdgeInsets.fromLTRB(16, 18, 16, 16 + MediaQuery.viewInsetsOf(c).bottom), child: const Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [_InviteList(), SizedBox(height: 18), _CodeCard()]))),
      );
}

/// The game everyone is about to play, with the leader's controls.
class _Showcase extends StatelessWidget {
  const _Showcase({this.next = false});
  final bool next;
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: Listenable.merge([Mp.instance, People.instance]), builder: (context, _) => _body(context));

  Widget _body(BuildContext context) {
    final mp = Mp.instance;
    final c = _choice(mp.game);
    final t = _tint(mp.game);
    final pot = mp.fee * mp.players.length;
    Widget fact(String k, Widget v) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(k, style: VText.b(12, color: Colors.white70)), const SizedBox(height: 2), SizedBox(height: 26, child: Align(alignment: Alignment.centerLeft, widthFactor: 1, child: v))]);
    TextStyle big() => VText.d(20, weight: FontWeight.w900, color: Colors.white);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        constraints: const BoxConstraints(minHeight: 236),
        decoration: ShapeDecoration(shape: cutShape(cut: 20, side: BorderSide(color: t, width: 1.6)), shadows: [if (!liteEffects) BoxShadow(color: t.withValues(alpha: 0.25), blurRadius: 34)]),
        clipBehavior: Clip.antiAlias,
        child: Stack(children: [
          Positioned.fill(child: c == null ? const ColoredBox(color: Color(0xFF10151C)) : _GameArt(c, big: true)),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c == null ? 'Joining…' : next ? 'Next game' : mp.isHost ? 'Your pick' : '${nameOf(mp.leader)} picked', style: VText.b(14, color: t, weight: FontWeight.w800)),
              const SizedBox(height: 44),
              Text(mp.gameName.isEmpty ? 'Waiting for the leader' : mp.gameName, style: VText.d(40, weight: FontWeight.w900, color: Colors.white)),
              Text(c == null ? '' : '${c.sub}${c.sub.endsWith('.') || c.sub.endsWith('?') ? '' : '.'} ${_rule(mp.game)}', style: VText.b(14, color: Colors.white70)),
              const SizedBox(height: 16),
              Wrap(spacing: 28, runSpacing: 10, children: [
                fact('Entry', mp.fee == 0 ? Text('Free', style: big()) : CoinAmount(mp.fee, size: 20, color: Colors.white)),
                fact('Pot now', pot == 0 ? Text('For fun', style: big()) : CoinAmount(pot, size: 20, color: VColors.gold)),
                fact('Players', Text('${mp.players.length} of ${mp.maxPlayers}', style: big())),
                fact('Time', Text(mp.game.startsWith('gamble:') ? '3 min' : 'up to 5 min', style: big())),
              ]),
              if (mp.isHost) ...[
                const SizedBox(height: 16),
                FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: t, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13)), onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const _GamePicker())), icon: const Icon(Icons.swap_horiz), label: const Text('CHANGE GAME')),
              ],
            ]),
          ),
        ]),
      ),
      if (mp.isHost) ...[
        const SizedBox(height: 12),
        Panel(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Entry fee', style: VText.b(13, weight: FontWeight.w800)),
            const SizedBox(height: 7),
            Wrap(spacing: 7, runSpacing: 7, children: [
              for (final f in kMpFees) ChoiceChip(label: Text(f == 0 ? 'Free' : fmt(f)), selected: mp.fee == f, onSelected: (_) => mp.setFee(f)),
              ChoiceChip(
                avatar: const Icon(Icons.edit, size: 16),
                label: Text(kMpFees.contains(mp.fee) ? 'Your own' : fmt(mp.fee)),
                selected: !kMpFees.contains(mp.fee),
                onSelected: (_) async {
                  final v = await _customFee(context, mp.fee);
                  if (v != null) mp.setFee(v);
                },
              ),
            ]),
            const SizedBox(height: 12),
            Text('Party size', style: VText.b(13, weight: FontWeight.w800)),
            const SizedBox(height: 7),
            Wrap(spacing: 7, runSpacing: 7, children: [for (var n = 2; n <= 8; n++) ChoiceChip(label: Text('$n'), selected: mp.maxPlayers == n, onSelected: n < mp.players.length ? null : (_) => mp.setSize(n))]),
          ]),
        ),
      ],
    ]);
  }
}

/// Everyone in the party as cards: picture, crown, ready or not, wins.
class _Players extends StatelessWidget {
  const _Players({required this.onInvite});
  final VoidCallback onInvite;

  @override
  Widget build(BuildContext context) {
    final mp = Mp.instance, s = AppScope.of(context);
    final l = mp.byJoin;
    final ready = l.where((p) => p.ready || p.host).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DeckTitle('PLAYERS', icon: Icons.groups, color: VColors.green, sub: mp.roomBusy ? 'They\'re in a match: you\'re in for the next one' : l.length < 2 ? 'Invite someone to play' : ready == l.length ? 'Everyone is ready' : '$ready of ${l.length} ready'),
      LayoutBuilder(builder: (context, box) {
        final cols = (box.maxWidth / 165).floor().clamp(2, 4);
        final w = (box.maxWidth - (cols - 1) * 10) / cols;
        return Wrap(spacing: 10, runSpacing: 10, children: [
          for (final p in l) SizedBox(width: w, height: 196, child: _card(context, s, p)),
          for (var i = l.length; i < mp.maxPlayers; i++)
            SizedBox(
              width: w,
              height: i < (l.length / cols).ceil() * cols ? 196 : 90,
              child: Material(
                color: VColors.panel.withValues(alpha: 0.5),
                shape: cutShape(cut: 14, side: const BorderSide(color: VColors.lineHi)),
                clipBehavior: Clip.antiAlias,
                child: InkWell(onTap: onInvite, child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [const Icon(Icons.person_add_alt_1, color: VColors.muted, size: 28), const SizedBox(height: 7), Text('Invite', style: VText.d(16, weight: FontWeight.w800, color: VColors.muted))])),
              ),
            ),
        ]);
      }),
    ]);
  }

  Widget _card(BuildContext context, AppScope s, MpPlayer p) {
    final mp = Mp.instance;
    final me = p.name == mp.me;
    final c = p.host ? VColors.gold : p.ready ? VColors.green : VColors.muted;
    final w = mp.wins[p.name] ?? 0;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      decoration: ShapeDecoration(
        shape: cutShape(cut: 14, side: BorderSide(color: p.host || p.ready ? c : VColors.line, width: p.host || p.ready ? 2 : 1)),
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color.alphaBlend(c.withValues(alpha: p.host || p.ready ? 0.24 : 0.05), VColors.panel), VColors.panel]),
        shadows: [if ((p.host || p.ready) && !liteEffects) BoxShadow(color: c.withValues(alpha: 0.26), blurRadius: 20)],
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: me ? null : () => openPerson(context, p.name),
          child: Stack(children: [
            Positioned.fill(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                const SizedBox(height: 10),
                Stack(clipBehavior: Clip.none, alignment: Alignment.topCenter, children: [
                  me ? collectorPic(s, myPicture(s), size: 74, border: c) : PersonPic(p.name, pfp: p.pfp, size: 74, border: c),
                  if (p.host) const Positioned(top: -19, child: _Crown(size: 26)),
                ]),
                const SizedBox(height: 9),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Text(me ? 'You' : nameOf(p.name), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(17, weight: FontWeight.w900))),
                const SizedBox(height: 5),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(p.host ? Icons.verified : p.ready ? Icons.check_circle : Icons.hourglass_empty, size: 15, color: c),
                  const SizedBox(width: 5),
                  Text(p.host ? 'Leader' : p.ready ? 'Ready' : 'Not ready', style: VText.b(13, color: c, weight: FontWeight.w800)),
                ]),
              ]),
            ),
            if (w > 0) Positioned(left: 9, top: 9, child: Row(children: [const Icon(Icons.emoji_events, size: 15, color: VColors.gold), const SizedBox(width: 3), Text('$w', style: VText.d(15, weight: FontWeight.w900, color: VColors.gold))])),
            if (mp.isHost && !me)
              Positioned(
                right: 0,
                top: 0,
                child: PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert, size: 18, color: VColors.muted),
                  onSelected: (v) async {
                    if (v == 'crown') mp.crown(p.name);
                    if (v == 'kick' && await confirm(context, title: 'REMOVE ${nameOf(p.name)}?', message: 'They leave your party. You can invite them again.', ok: 'REMOVE', danger: true)) mp.kick(p.name);
                  },
                  itemBuilder: (_) => const [PopupMenuItem(value: 'crown', child: Text('Make leader')), PopupMenuItem(value: 'kick', child: Text('Remove from the party'))],
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

class _Crown extends StatelessWidget {
  const _Crown({this.size = 22});
  final double size;
  @override
  Widget build(BuildContext context) => CustomPaint(size: Size(size, size * 0.72), painter: _CrownPainter());
}

class _CrownPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size z) {
    final p = Path()
      ..moveTo(z.width * 0.1, z.height)
      ..lineTo(0, z.height * 0.2)
      ..lineTo(z.width * 0.28, z.height * 0.55)
      ..lineTo(z.width * 0.5, 0)
      ..lineTo(z.width * 0.72, z.height * 0.55)
      ..lineTo(z.width, z.height * 0.2)
      ..lineTo(z.width * 0.9, z.height)
      ..close();
    canvas.drawPath(p, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFE9A6), Color(0xFFE0A526)]).createShader(Offset.zero & z));
    canvas.drawPath(p, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = const Color(0xFF6B4A08));
  }

  @override
  bool shouldRepaint(_CrownPainter old) => false;
}

class _CodeCard extends StatelessWidget {
  const _CodeCard();
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: Listenable.merge([Mp.instance, People.instance]), builder: (context, _) => _body(context));

  Widget _body(BuildContext context) => Panel(
        padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Or share the party code', style: VText.b(13, color: VColors.muted)),
              FittedBox(fit: BoxFit.scaleDown, child: SelectableText(Mp.instance.code, style: VText.d(30, weight: FontWeight.w900, spacing: 6))),
            ]),
          ),
          IconButton.filledTonal(
            tooltip: 'Copy',
            icon: const Icon(Icons.copy, size: 19),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: Mp.instance.code));
              toast(context, 'Party code copied');
            },
          ),
        ]),
      );
}

/// READY for players, START for the leader.
class _ReadyBar extends StatelessWidget {
  const _ReadyBar({required this.coins});
  final int coins;
  @override
  Widget build(BuildContext context) {
    final mp = Mp.instance;
    final short = mp.fee - coins;
    final n = mp.players.length, not = mp.players.values.where((p) => !p.ready && !p.host).length;
    final (String label, String sub, Color c, bool on) = mp.isHost
        ? (
            'START',
            n < 2 ? 'You need at least 2 players' : not > 0 ? 'Waiting for $not player${not == 1 ? '' : 's'} to be ready' : short > 0 ? 'You need ${fmt(short)} more WishCoins' : mp.fee == 0 ? 'Free entry' : '${fmt(mp.fee)} WishCoins each, ${fmt(mp.fee * n)} for the winner',
            VColors.gold,
            n >= 2 && not == 0 && short <= 0,
          )
        : (
            mp.ready ? 'READY' : 'I\'M READY',
            mp.roomBusy ? 'A match is going on: you\'re in for the next one' : mp.ready ? 'Tap again if you\'re not' : short > 0 ? 'You need ${fmt(short)} more WishCoins' : mp.fee == 0 ? 'Free entry' : '${fmt(mp.fee)} WishCoins are taken when it starts',
            VColors.green,
            mp.gameName.isNotEmpty && (mp.ready || short <= 0),
          );
    final full = on && (!mp.ready || mp.isHost);
    return Container(
      decoration: const BoxDecoration(color: VColors.panel, border: Border(top: BorderSide(color: VColors.lineHi))),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Material(
                color: Colors.transparent,
                shape: cutShape(cut: 13, side: BorderSide(color: on ? c : VColors.lineHi, width: 2)),
                clipBehavior: Clip.antiAlias,
                child: Ink(
                  decoration: BoxDecoration(gradient: full ? LinearGradient(colors: [Color.lerp(c, Colors.white, 0.18)!, c]) : null, color: full ? null : (mp.ready && !mp.isHost ? c.withValues(alpha: 0.16) : VColors.panel2)),
                  child: InkWell(
                    onTap: !on
                        ? null
                        : () {
                            HapticFeedback.mediumImpact();
                            if (mp.isHost) {
                              final e = mp.hostStart();
                              if (e != null) toast(context, e);
                            } else {
                              sfxPlay(mp.ready ? 'chip' : 'hit_1');
                              mp.setReady(!mp.ready);
                            }
                          },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 14),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Icon(mp.isHost ? Icons.play_arrow : Icons.check_circle, size: 24, color: full ? Colors.black : on ? c : VColors.muted),
                          const SizedBox(width: 8),
                          Text(label, style: VText.d(25, weight: FontWeight.w900, color: full ? Colors.black : on ? c : VColors.muted)),
                        ]),
                        Text(sub, textAlign: TextAlign.center, style: VText.b(12.5, weight: FontWeight.w700, color: full ? Colors.black87 : VColors.muted)),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- before, during, after

/// The countdown: who plays, what, and for how much.
class _Intro extends StatelessWidget {
  const _Intro({required this.count});
  final int count;
  @override
  Widget build(BuildContext context) {
    final mp = Mp.instance, c = _choice(mp.game), t = _tint(mp.game);
    final small = MediaQuery.sizeOf(context).height < 620;
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: const Color(0xFF07090D),
        body: Stack(fit: StackFit.expand, children: [
          if (c != null) Opacity(opacity: 0.55, child: _GameArt(c, big: true)),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(children: [
                  Text(mp.gameName, textAlign: TextAlign.center, style: VText.d(42, weight: FontWeight.w900, color: Colors.white)),
                  const SizedBox(height: 4),
                  ConstrainedBox(constraints: const BoxConstraints(maxWidth: 460), child: Text(_rule(mp.game), textAlign: TextAlign.center, style: VText.b(14, color: Colors.white70))),
                  SizedBox(height: small ? 14 : 30),
                  Wrap(alignment: WrapAlignment.center, spacing: 18, runSpacing: 14, children: [
                    for (final p in mp.starters)
                      SizedBox(
                        width: 92,
                        child: Column(children: [
                          PersonPic(p, pfp: mp.players[p]?.pfp ?? '', size: 76, border: p == mp.me ? VColors.gold : t),
                          const SizedBox(height: 6),
                          Text(p == mp.me ? 'You' : nameOf(p), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(15, weight: FontWeight.w800, color: Colors.white)),
                        ]),
                      ),
                  ]),
                  SizedBox(height: small ? 10 : 26),
                  SizedBox(
                    height: 150,
                    child: TweenAnimationBuilder<double>(
                      key: ValueKey(count),
                      tween: Tween(begin: liteEffects ? 1 : 1.7, end: 1),
                      duration: const Duration(milliseconds: 360),
                      curve: Curves.easeOutCubic,
                      builder: (_, v, child) => Transform.scale(scale: v, child: child),
                      child: Text('$count', style: VText.d(130, weight: FontWeight.w900, color: t)),
                    ),
                  ),
                  if (mp.pot > 0) ...[
                    Text('The winner takes', style: VText.b(14, color: Colors.white70)),
                    const SizedBox(height: 4),
                    CoinAmount(mp.pot, size: 34, color: VColors.gold),
                    const SizedBox(height: 6),
                    Text('Your entry of ${fmt(mp.fee)} is paid', style: VText.b(12, color: Colors.white54)),
                  ] else
                    Text('Free entry, just for fun', style: VText.b(14, color: Colors.white70)),
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Everyone's score while the match runs.
class _LiveMatch extends StatelessWidget {
  const _LiveMatch();
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: Listenable.merge([Mp.instance, People.instance]), builder: (context, _) => _body(context));

  Widget _body(BuildContext context) {
    final mp = Mp.instance, t = _tint(mp.game);
    return _Glow(
      color: t,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(mp.gameName, style: VText.d(28, weight: FontWeight.w900)),
              if (mp.pot > 0) Row(children: [Text('For ', style: VText.b(14, color: VColors.muted)), CoinAmount(mp.pot, size: 15)]),
            ]),
          ),
          _TimeLeft(mp.secondsLeft),
        ]),
        const SizedBox(height: 14),
        const _Standings(),
      ]),
    );
  }
}

class _TimeLeft extends StatelessWidget {
  const _TimeLeft(this.s);
  final int s;
  @override
  Widget build(BuildContext context) => Text('${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}', style: VText.d(34, weight: FontWeight.w900, color: s <= 20 ? VColors.red : VColors.text));
}

class _Standings extends StatelessWidget {
  const _Standings({this.compact = false});
  final bool compact;
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: Listenable.merge([Mp.instance, People.instance]), builder: (context, _) => _body(context));

  Widget _body(BuildContext context) {
    final mp = Mp.instance, t = _tint(mp.game);
    final r = mp.ranking;
    final top = math.max(1, r.fold<int>(0, (a, p) => math.max(a, mp.scores[p] ?? 0)));
    return Column(children: [
      for (final (i, p) in r.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 7),
          child: Row(children: [
            SizedBox(width: compact ? 26 : 34, child: Text(_place(i), style: VText.d(compact ? 14 : 17, weight: FontWeight.w900, color: i == 0 ? VColors.gold : VColors.muted))),
            PersonPic(p, pfp: mp.players[p]?.pfp ?? '', size: compact ? 28 : 40, border: p == mp.me ? VColors.gold : VColors.lineHi),
            const SizedBox(width: 9),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p == mp.me ? 'You' : nameOf(p), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(compact ? 13 : 15, weight: FontWeight.w800)),
                const SizedBox(height: 4),
                ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(minHeight: compact ? 4 : 6, value: ((mp.scores[p] ?? 0) / top).clamp(0.0, 1.0), color: p == mp.me ? VColors.gold : t, backgroundColor: VColors.panel2)),
              ]),
            ),
            const SizedBox(width: 10),
            Text(fmt(mp.scores[p] ?? 0), style: VText.d(compact ? 16 : 21, weight: FontWeight.w900)),
            SizedBox(width: 22, child: mp.finished.contains(p) ? const Icon(Icons.check_circle, size: 16, color: VColors.green) : null),
          ]),
        ),
    ]);
  }
}

/// The podium, what it did to your WishCoins, and the next game.
class _Results extends StatelessWidget {
  const _Results(this.r);
  final MpResult r;

  @override
  Widget build(BuildContext context) {
    final mp = Mp.instance, t = _tint(r.game);
    final won = r.winners.contains(mp.me), nobody = r.winners.isEmpty;
    final c = nobody ? VColors.muted : won ? VColors.gold : VColors.red;
    final place = r.ranking.indexOf(mp.me);
    Widget step(int i, double h) {
      if (i >= r.ranking.length) return const Expanded(child: SizedBox());
      final p = r.ranking[i], w = r.winners.contains(p);
      final col = w ? VColors.gold : i == 1 ? const VColor(0xFFB8C4D2) : const VColor(0xFFC98A5B);
      return Expanded(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (w) const Padding(padding: EdgeInsets.only(bottom: 3), child: _Crown(size: 28)),
          PersonPic(p, pfp: mp.players[p]?.pfp ?? '', size: w ? 72 : 56, border: col),
          const SizedBox(height: 5),
          Text(p == mp.me ? 'You' : nameOf(p), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(16, weight: FontWeight.w900)),
          const SizedBox(height: 5),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: liteEffects ? h : 30, end: h),
            duration: Duration(milliseconds: 500 + i * 120),
            curve: Curves.easeOutCubic,
            builder: (_, v, child) => Container(
              height: v,
              width: double.infinity,
              margin: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [col.withValues(alpha: 0.55), col.withValues(alpha: 0.08)]), border: Border(top: BorderSide(color: col, width: 3))),
              alignment: Alignment.topCenter,
              padding: const EdgeInsets.only(top: 6),
              clipBehavior: Clip.hardEdge,
              child: child,
            ),
            child: FittedBox(fit: BoxFit.scaleDown, child: Column(children: [Text(fmt(r.scores[p] ?? 0), style: VText.d(24, weight: FontWeight.w900)), Text(r.gamble ? 'chips' : r.done.contains(p) ? 'score' : 'left', style: VText.b(11, color: VColors.muted))])),
          ),
        ]),
      );
    }

    return _Glow(
      color: c,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(nobody ? 'Nobody scored' : won ? (r.winners.length > 1 ? 'You share the win' : 'You won') : 'You came ${_place(place)}', style: VText.d(38, weight: FontWeight.w900, color: nobody ? VColors.text : c)),
              Text(r.name, style: VText.b(14, color: VColors.muted)),
            ]),
          ),
          IconButton(tooltip: 'Close', onPressed: mp.closeResult, icon: const Icon(Icons.close, color: VColors.muted)),
        ]),
        const SizedBox(height: 14),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [if (r.ranking.length > 2) step(1, 74), step(0, 104), step(r.ranking.length > 2 ? 2 : 1, r.ranking.length > 2 ? 54 : 74)]),
        if (r.ranking.length > 3)
          for (var i = 3; i < r.ranking.length; i++)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(children: [
                SizedBox(width: 34, child: Text(_place(i), style: VText.d(16, weight: FontWeight.w900, color: VColors.muted))),
                PersonPic(r.ranking[i], pfp: mp.players[r.ranking[i]]?.pfp ?? '', size: 34),
                const SizedBox(width: 10),
                Expanded(child: Text(r.ranking[i] == mp.me ? 'You' : nameOf(r.ranking[i]), style: VText.b(14, weight: FontWeight.w800))),
                Text(fmt(r.scores[r.ranking[i]] ?? 0), style: VText.d(18, weight: FontWeight.w900)),
              ]),
            ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          decoration: ShapeDecoration(color: VColors.bg.withValues(alpha: 0.6), shape: cutShape(cut: 10, side: const BorderSide(color: VColors.lineHi))),
          child: r.fee == 0
              ? Text('This one was free: no WishCoins changed hands.', style: VText.b(14))
              : Column(children: [
                  _line('Your entry', '-${fmt(r.fee)}', VColors.text),
                  _line(nobody ? 'Entry back' : r.winners.length > 1 ? 'Pot of ${fmt(r.pot)}, split ${r.winners.length} ways' : 'Pot', won || nobody ? '+${fmt(r.change + r.fee)}' : 'to ${nameOf(r.winners.first)}', won ? VColors.gold : VColors.muted),
                  const Divider(height: 16),
                  Row(children: [
                    Expanded(child: Text(r.change > 0 ? 'You earned' : r.change == 0 ? 'Even' : 'You lost', style: VText.b(15, weight: FontWeight.w800))),
                    Text(r.change >= 0 ? '+' : '-', style: VText.d(24, weight: FontWeight.w900, color: r.change >= 0 ? VColors.green : VColors.red)),
                    CoinAmount(r.change.abs(), size: 24, color: r.change >= 0 ? VColors.green : VColors.red),
                  ]),
                ]),
        ),
        if (mp.played > 1)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Wrap(spacing: 14, runSpacing: 6, children: [
              Text('This party, ${mp.played} games:', style: VText.b(13, color: VColors.muted)),
              for (final e in (mp.wins.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))) Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.emoji_events, size: 14, color: t), const SizedBox(width: 4), Text('${e.key == mp.me ? 'You' : nameOf(e.key)} ${e.value}', style: VText.b(13, weight: FontWeight.w800))]),
            ]),
          ),
      ]),
    );
  }

  Widget _line(String a, String b, Color c) => Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Row(children: [Expanded(child: Text(a, style: VText.b(14, color: VColors.muted))), Text(b, style: VText.d(18, weight: FontWeight.w800, color: c))]));
}

// ---------------------------------------------------------------- the party stays with you

/// A small pill on every page while you're in a party: open it again, see the
/// score during a match. A match that starts opens the party by itself.
class PartyPill extends StatefulWidget {
  const PartyPill({super.key});

  static OverlayEntry? _entry;

  /// Called once by the app when it opens.
  static void attach() {
    Mp.instance
      ..removeListener(_sync)
      ..addListener(_sync);
  }

  static void _sync() {
    final o = appNavigatorKey.currentState?.overlay;
    if (Mp.instance.inRoom && _entry == null && o != null) {
      _entry = OverlayEntry(builder: (_) => const PartyPill());
      o.insert(_entry!);
    } else if (!Mp.instance.inRoom && _entry != null) {
      _entry!.remove();
      _entry = null;
    }
    if (Mp.instance.intro && _lobbyUp == 0) {
      final c = appNavigatorKey.currentContext;
      if (c != null) WidgetsBinding.instance.addPostFrameCallback((_) => _lobbyUp == 0 && c.mounted ? _openLobby(c) : null);
    }
  }

  @override
  State<PartyPill> createState() => _PartyPillState();
}

class _PartyPillState extends State<PartyPill> {
  Offset? at;
  bool wide = false, hidden = true;
  Timer? t;

  @override
  void initState() {
    super.initState();
    Mp.instance.addListener(_look);
    t = Timer.periodic(const Duration(milliseconds: 600), (_) => _look());
  }

  @override
  void dispose() {
    Mp.instance.removeListener(_look);
    t?.cancel();
    super.dispose();
  }

  /// Hidden while the party itself is on screen.
  void _look() {
    if (!mounted) return;
    var top = '';
    var popup = false;
    appNavigatorKey.currentState?.popUntil((r) {
      top = r.settings.name ?? '';
      popup = r is PopupRoute;
      return true;
    });
    final h = top == 'mp-lobby' || (popup && _lobbyUp > 0 && !Mp.instance.playing);
    if (h != hidden || !h) setState(() => hidden = h);
  }

  @override
  Widget build(BuildContext context) {
    final mp = Mp.instance;
    if (hidden || !mp.inRoom) return const SizedBox.shrink();
    final z = MediaQuery.sizeOf(context);
    // Under the title during a match, so it never covers a game's buttons.
    final p = at ?? (mp.playing ? Offset(12, MediaQuery.paddingOf(context).top + 62) : Offset(12, z.height - 150));
    final c = _tint(mp.game);
    final rank = mp.playing ? mp.ranking.indexOf(mp.me) : 0;
    return Positioned(
      left: p.dx.clamp(6, math.max(6, z.width - 190)),
      top: p.dy.clamp(MediaQuery.paddingOf(context).top + 4, math.max(60, z.height - (wide ? 300 : 70))),
      child: GestureDetector(
        onPanUpdate: (d) => setState(() => at = (at ?? p) + d.delta),
        child: Material(
          color: VColors.raised,
          elevation: 12,
          shape: cutShape(cut: 12, side: BorderSide(color: c, width: 1.6)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              if (mp.playing) return setState(() => wide = !wide);
              final nav = appNavigatorKey.currentContext;
              if (nav != null) _openLobby(nav);
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 9, 13, 9),
              child: mp.playing && !mp.intro
                  ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        Text(_place(rank), style: VText.d(20, weight: FontWeight.w900, color: rank == 0 ? VColors.gold : VColors.text)),
                        const SizedBox(width: 10),
                        Text('${mp.secondsLeft ~/ 60}:${(mp.secondsLeft % 60).toString().padLeft(2, '0')}', style: VText.d(18, weight: FontWeight.w900, color: mp.secondsLeft <= 20 ? VColors.red : VColors.muted)),
                        if (mp.pot > 0) ...[const SizedBox(width: 10), CoinAmount(mp.pot, size: 14)],
                        const SizedBox(width: 4),
                        Icon(wide ? Icons.expand_less : Icons.expand_more, size: 18, color: VColors.muted),
                      ]),
                      if (wide) Padding(padding: const EdgeInsets.only(top: 10), child: SizedBox(width: math.min(250, z.width - 60), child: const _Standings(compact: true))),
                    ])
                  : Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.groups, size: 21, color: c),
                      const SizedBox(width: 9),
                      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Party ${mp.players.length}/${mp.maxPlayers}', style: VText.d(16, weight: FontWeight.w900)),
                        Text(mp.isHost ? 'You lead' : mp.ready ? 'Ready' : 'Not ready', style: VText.b(11, color: mp.isHost ? VColors.gold : mp.ready ? VColors.green : VColors.muted, weight: FontWeight.w700)),
                      ]),
                    ]),
            ),
          ),
        ),
      ),
    );
  }
}
