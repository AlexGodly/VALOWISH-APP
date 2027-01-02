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
import '../data/together.dart';
import '../data/notices.dart';
import '../data/perf.dart';
import '../data/vw_friends.dart';
import '../engine/engine.dart' show fmt;
import 'card_deck.dart' show DeckPill, DeckTitle;
import 'card_shop.dart' show CoinAmount, pagePad;
import 'gambling.dart' show kGambleGames;
import 'minigames_screen.dart' show kMiniGames, miniDef, miniArt, QuestionGame;
import 'net_image.dart';
import 'pack_rip.dart' show sfxPlay;
import 'pack_sfx.dart';
import 'online_ui.dart' show enterParty;
import 'person.dart';
import 'profile_picture.dart' show PicArt, myPicture, pictureId;
import 'theme.dart';
import 'together_ui.dart';
import 'unique_colors.dart';
import 'board_page.dart' show boardStuff;
import 'lobby_look.dart';
import 'notices_screen.dart';
import 'widgets.dart';
import 'wishcoin.dart' show WishCoin;

part 'multiplayer_lobby.dart';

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
      for (final g in kMiniGames) if (g.mode != 'ranking' && g.mode != 'explore') _Choice('mini:${g.id}', g.title, g.sub, g.icon, g.tint, g.section),
      for (final g in kGambleGames) _Choice('gamble:${g.id}', g.name, g.blurb, g.icon, g.tint, 'Gambling'),
    ];

_Choice? _choice(String key) => _choices().where((c) => c.key == key).firstOrNull;
Color _tint(String key) => vivid(_choice(key)?.color ?? uniqueColor('hub:multi'));

String _rule(String key) => Mp.boardOf(key) != null
    ? 'Everyone at one table. ${Mp.boardOf(key)!.seats.length == 1 ? 'For ${Mp.boardOf(key)!.seats.first}' : 'For ${Mp.boardOf(key)!.seats.first} to ${Mp.boardOf(key)!.seats.last}'}, and bots take empty seats.'
    : Mp.instance.together && canTogether(key)
    ? key == 'mini:range'
        ? 'Everyone sees the same targets. The first shot takes it. One minute.'
        : !key.startsWith('gamble:')
            ? 'Everyone has the same question. The faster you are right, the more points.'
            : Mp.instance.bank == 'pot'
                ? 'One table, ${fmt(kMpChips)} chips each. Everyone puts in the same, the best pick takes the pot.'
                : 'One table, ${fmt(kMpChips)} chips each. The house pays, the biggest stack at the end wins.'
    : key.startsWith('gamble:')
    ? 'Everyone starts with ${fmt(kMpChips)} chips. The biggest stack after 3 minutes wins.'
    : 'Everyone gets the same questions. The best score wins.';

/// A team's colour.
Color _team(int? t) => t == 0 ? VColors.green : VColors.red;

/// A team's average, as the result counts it.
String _mean(MpResult r, int t) {
  final l = [for (final p in r.ranking) if (r.teams[p] == t) r.done.contains(p) ? r.scores[p] ?? 0 : 0];
  if (l.isEmpty) return '0';
  final m = l.reduce((a, b) => a + b) / l.length;
  return m >= 100 || m == m.roundToDouble() ? fmt(m.round()) : m.toStringAsFixed(1);
}

String _place(int i) => switch (i) { 0 => '1st', 1 => '2nd', 2 => '3rd', _ => '${i + 1}th' };

// ---------------------------------------------------------------- getting in

/// The entry fee and the winnings go through your own WishCoins, wherever you
/// are in the app when a match starts or ends.
void _bindMoney(AppScope s) {
  final mp = Mp.instance, stats = CardBook(s.data).stats;
  mp.isBlocked = VwFriends.instance.isBlocked;
  mp.boardStuff = boardStuff;
  mp.allGames = () => [for (final c in _choices()) (c.key, c.name)];
  // Bots play around your best at a game, or a usual score before you have one.
  mp.botBase = (game) {
    if (!game.startsWith('mini:')) return 0;
    final id = game.substring(5), best = (stats.game(id)['best'] as num?)?.toInt() ?? 0;
    final usual = const {'callout': 60, 'bounty': 60, 'ladder': 24, 'buddy': 80, 'wordle': 40, 'abilityTiles': 60, 'range': 60, 'spike': 300}[id] ?? switch (miniDef(id).mode) { 'streak' => 6, 'lives' => 9, 'timed' => 14, _ => 7 };
    return math.max(best, usual);
  };
  mp.pay = (fee) {
    if (fee > 0) stats.spend(fee, 'Multiplayer entry: ${mp.gameName}');
  };
  mp.collect = (won) {
    if (won > 0) stats.earn(won, 'Won a multiplayer ${mp.gameName}', boost: false);
  };
  mp.learn = (xp, won) => stats.earn(0, '${won ? 'Won' : 'Played'} a multiplayer ${mp.gameName}', xp: xp, boost: false);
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
  if (!mp.inRoom || (!mp.playing && mp.people.length < 2)) return true;
  return confirm(context, title: 'Leave your party?', message: mp.playing ? (mp.entry > 0 ? 'You\'re in a match: leaving now loses your entry fee.' : 'You\'re in a match.') : 'You\'re in a party with ${mp.people.length - 1} other${mp.people.length == 2 ? '' : 's'}.', ok: 'Leave');
}

void _openLobby(BuildContext context) {
  closeInviteBanner();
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
  await Mp.instance.open(Mp.newCode(), s.cloud.username.toLowerCase(), host: true, gameKey: old.key, title: old.name, entry: math.min(Mp.instance.fee, CardBook(s.data).coins), size: Mp.instance.maxPlayers, picture: myPicture(s));
  if (open && context.mounted) _openLobby(context);
  return true;
}

/// 46.0: a party for this game: yours if you lead one, or a new one.
Future<void> partyFor(BuildContext context, String key, String name) async {
  final mp = Mp.instance;
  if (!(mp.inRoom && mp.isHost && !mp.playing) && !await startParty(context, open: false)) return;
  mp.setGame(key, name);
  if (context.mounted) _openLobby(context);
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
  // 43.0: you asked to join, and they said yes.
  if (n.m['ask'] != null) {
    if (yes) return enterParty(n);
    Notices.instance.change(n.id, {'answer': 'no', 'read': true});
    return;
  }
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
  if ((!mp.inRoom || mp.local) && !await startParty(context)) return;
  mp.invited[u] = 'sent';
  mp.touch();
  var r = 'bad';
  try {
    r = '${await Supabase.instance.client.rpc('vw_party_invite', params: {'to_name': u, 'room': mp.code, 'game': mp.game, 'title': mp.gameName, 'fee': mp.entry})}';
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
        title: const Text('Your own entry fee'),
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
        actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')), FilledButton(onPressed: done, child: const Text('Set fee'))],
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

/// Whether the Multiplayer page is what you're looking at: the party is on it.
bool Function()? _hubShown;

class _MultiplayerScreenState extends State<MultiplayerScreen> {
  bool _onScreen() => mounted && TickerMode.of(context) && (ModalRoute.of(context)?.isCurrent ?? true);

  final codeC = TextEditingController();
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _hubShown = _onScreen;
    VwFriends.instance.load();
    Notices.instance.refresh(force: true);
  }

  @override
  void dispose() {
    if (_hubShown == _onScreen) _hubShown = null;
    codeC.dispose();
    _scroll.dispose();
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
                  decoration: const InputDecoration(hintText: 'Abc123', counterText: ''),
                  onSubmitted: (v) => joinParty(context, v),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)), onPressed: () => joinParty(context, codeC.text), icon: const Icon(Icons.login, size: 18), label: const Text('Join with the code')),
              ]),
            );
            return Scaffold(
              backgroundColor: widget.embedded ? Colors.transparent : null,
              appBar: widget.embedded ? null : AppBar(title: const Text('Multiplayer'), actions: [Padding(padding: const EdgeInsets.only(right: 14), child: Center(child: CoinAmount(coins, size: 17)))]),
              body: ListView(controller: _scroll, padding: pagePad(context, top: widget.embedded ? 14 : 4, bottom: widget.embedded ? 180 : 90), children: [
                if (mp.error != null && !mp.inRoom) _News(mp.error!, VColors.amber, onClose: () {
                  mp.error = null;
                  mp.touch();
                }),
                for (final n in inv) Padding(padding: const EdgeInsets.only(bottom: 10), child: _InviteCard(n)),
                if (mp.news != null) _News(mp.news!, VColors.gold, onClose: () => mp.setNews(null)),
                const _LobbyStage(),
                if (!mp.inRoom) ...[const SizedBox(height: 14), Align(alignment: Alignment.centerLeft, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 520), child: join))],
                const SizedBox(height: 22),
                DeckTitle('GAMES', icon: Icons.sports_esports_outlined, color: accent, sub: '${_choices().length} games to play together'),
                _GameGrid(onPick: () => _scroll.hasClients ? _scroll.animateTo(0, duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic) : null),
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
            OutlinedButton(onPressed: () => answerInvite(context, n, false), child: const Text('Deny')),
            const SizedBox(width: 8),
            FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: VColors.green, foregroundColor: Colors.black), onPressed: () => answerInvite(context, n, true), icon: const Icon(Icons.login, size: 18), label: const Text('Accept')),
          ]),
        ]),
      );
}

// ---------------------------------------------------------------- the games

/// Every game with its art, what it is, and how you win. In a party you lead,
/// a tap picks it and everyone sees it at once.
class _GameGrid extends StatefulWidget {
  const _GameGrid({required this.onPick});
  final VoidCallback onPick;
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
                  icon: switch (g) { 'Agents' => Icons.person_outline, 'Maps' => Icons.map_outlined, 'Skins' => Icons.auto_awesome, 'Weapons' => Icons.gps_fixed, 'Ranks' => Icons.military_tech_outlined, 'Words' => Icons.abc, 'Puzzles' => Icons.extension_outlined, 'VALORANT dailies' => Icons.today, 'Board games' => Icons.grid_view, 'Card games' => Icons.style_outlined, 'Party games' => Icons.celebration_outlined, 'Duels and arcade' => Icons.sports_esports_outlined, _ => Icons.casino_outlined },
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
                      on: mp.game == c.key && !(mp.mode == 'players' && mp.anyGame),
                      onTap: () {
                        if (mp.inRoom && !mp.isHost) return toast(context, '${nameOf(mp.leader)} leads the party and picks the games.');
                        mp.anyGame = false;
                        HapticFeedback.selectionClick();
                        sfxPlay('chip', volume: 0.5);
                        mp.setGame(c.key, c.name);
                        widget.onPick();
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

// ---------------------------------------------------------------- the party

int _lobbyUp = 0;

class MpLobby extends StatefulWidget {
  const MpLobby({super.key});
  @override
  State<MpLobby> createState() => _MpLobbyState();
}

class _MpLobbyState extends State<MpLobby> {
  final mp = Mp.instance;
  final _scroll = ScrollController();
  int launched = 0, _count = -1;
  MpResult? _shown;
  Timer? tick;

  @override
  void initState() {
    super.initState();
    _lobbyUp++;
    _lobby = this;
    VwFriends.instance.load();
    _shown = mp.last;
    mp.addListener(_changed);
    tick = Timer.periodic(const Duration(milliseconds: 200), (_) => _beat());
  }

  @override
  void dispose() {
    _lobbyUp--;
    if (_lobby == this) _lobby = null;
    _scroll.dispose();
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

  /// 42.1: the game stays open behind the match page, so going back to it goes on
  /// where you were.
  void _play() {
    if (!mounted || !mp.playing) return;
    Navigator.of(context).push(MaterialPageRoute(settings: const RouteSettings(name: 'mp-game'), builder: (_) => _MatchGame(mp.game)));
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
        appBar: AppBar(title: const Text('Party')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(30),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.meeting_room_outlined, size: 46, color: VColors.muted),
              const SizedBox(height: 12),
              Text(mp.error ?? 'You left the party.', textAlign: TextAlign.center, style: VText.d(20, weight: FontWeight.w900)),
              const SizedBox(height: 14),
              FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Back')),
            ]),
          ),
        ),
      );
    }
    if (mp.intro) return _Intro(count: math.max(1, _count));
    return Live(builder: (context, _) {
      final coins = CardBook(s.data).coins;
      final main = <Widget>[
        if (mp.error != null) _News(mp.error!, VColors.red),
        if (mp.news != null) _News(mp.news!, VColors.gold, onClose: () => mp.setNews(null)),
        if (mp.playing) const _LiveMatch() else if (mp.last != null) _Results(mp.last!),
        if (mp.playing && mp.finished.contains(mp.me)) _DoneWaiting(onAway: () => Navigator.of(context).pop()),
        if (mp.playing && !mp.finished.contains(mp.me)) ...[
          const SizedBox(height: 12),
          _MatchButtons(onBack: _play),
        ],
        if (!mp.playing) ...[
          if (mp.last != null) const SizedBox(height: 18),
          const _LobbyStage(),
          // 42.1: every game under the party too, like in Multiplayer.
          const SizedBox(height: 22),
          DeckTitle('GAMES', icon: Icons.sports_esports_outlined, color: uniqueColor('hub:multi'), sub: mp.isHost ? 'Tap one to play it with your party' : '${nameOf(mp.leader)} picks the game'),
          _GameGrid(onPick: () => _scroll.hasClients ? _scroll.animateTo(0, duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic) : null),
        ],
      ];
      return Scaffold(
        appBar: AppBar(
          title: const Text('Party'),
          actions: [
            Center(child: CoinAmount(coins, size: 17)),
            const SizedBox(width: 6),
            IconButton(tooltip: 'Leave the party', onPressed: _leave, icon: const Icon(Icons.logout, color: VColors.red)),
          ],
        ),
        body: ListView(controller: _scroll, padding: pagePad(context, top: 8, bottom: 30), children: [
          Center(child: ConstrainedBox(constraints: BoxConstraints(maxWidth: mp.playing ? 760 : 1600), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: main))),
        ]),
      );
    });
  }
}

/// Back to the game, or out of the match.
class _MatchButtons extends StatelessWidget {
  const _MatchButtons({required this.onBack, this.small = false});
  final VoidCallback onBack;
  final bool small;
  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
          child: FilledButton.icon(
            style: small ? FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6), minimumSize: const Size(0, 40)) : null,
            onPressed: onBack,
            icon: Icon(Icons.play_arrow, size: small ? 17 : 20),
            label: FittedBox(child: Text(small ? 'Game' : 'Back to the game')),
          ),
        ),
        SizedBox(width: small ? 7 : 9),
        Expanded(
          child: OutlinedButton.icon(
            style: small ? OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6), minimumSize: const Size(0, 40)) : null,
            onPressed: _askLeaveMatch,
            icon: Icon(Icons.logout, size: small ? 16 : 19, color: VColors.red),
            label: FittedBox(child: Text(small ? 'Leave' : 'Leave the match')),
          ),
        ),
      ]);
}

/// 42.1: leaves the match, never the party: your score so far counts.
Future<void> _askLeaveMatch() async {
  final mp = Mp.instance, c = appNavigatorKey.currentContext;
  if (c == null || !mp.playing || mp.finished.contains(mp.me)) return;
  final wait = mp.stillPlaying.length;
  final ok = await confirm(c,
      title: 'Leave the match?',
      message: 'Your score stays at ${fmt(mp.myScore)}${mp.game.startsWith('gamble:') ? ' chips' : ''}. ${wait == 0 ? mp.starters.any(isBot) ? 'Only bots are left, so the result shows right away.' : 'Nobody else is playing anymore, so the result shows right away.' : 'You can do something else, and the result comes when ${wait == 1 ? '${nameOf(mp.stillPlaying.first)} is' : 'the other $wait are'} done.'} You stay in the party.',
      ok: 'Leave');
  if (ok) mp.leaveMatch();
}

/// The lobby on screen, or under the game.
_MpLobbyState? _lobby;

/// From anywhere: back into the game you were playing.
void _backToGame() {
  final nav = appNavigatorKey.currentState;
  if (nav == null) return;
  if (_lobby == null) return _openLobby(nav.context);
  var top = '';
  nav.popUntil((r) {
    top = r.settings.name ?? '';
    return top == 'mp-game' || top == 'mp-lobby' || r.isFirst;
  });
  if (top == 'mp-lobby') _lobby?._play();
}

/// You finished before the others: no need to stay and look at the clock.
class _DoneWaiting extends StatelessWidget {
  const _DoneWaiting({required this.onAway});
  final VoidCallback onAway;
  @override
  Widget build(BuildContext context) {
    final l = Mp.instance.stillPlaying;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.check_circle, size: 20, color: VColors.green),
          const SizedBox(width: 9),
          Expanded(child: Text(l.isEmpty ? 'You\'re done' : 'You\'re done. Still playing: ${l.map(nameOf).join(', ')}', style: VText.b(14, weight: FontWeight.w700))),
        ]),
        const SizedBox(height: 12),
        OutlinedButton.icon(onPressed: onAway, icon: const Icon(Icons.open_in_new, size: 18), label: const Text('Do something else meanwhile')),
        const SizedBox(height: 6),
        const Muted('You hear the result wherever you are, and what you win is yours.', size: 12.5),
      ]),
    );
  }
}

/// A match's game. Going back from it opens the match page over it instead of
/// closing it.
class _MatchGame extends StatefulWidget {
  const _MatchGame(this.game);
  final String game;
  @override
  State<_MatchGame> createState() => _MatchGameState();
}

class _MatchGameState extends State<_MatchGame> {
  final _nav = GlobalKey<NavigatorState>();
  late final _depth = _Depth(() {
    // The game closed itself: the party is where the match goes on.
    if (mounted && _started) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? Navigator.of(context).popUntil((r) => r.settings.name == 'mp-lobby' || r.isFirst) : null);
  });
  bool _started = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final n = _nav.currentState;
      if (n == null) return;
      final key = widget.game;
      if (Mp.instance.sharing) {
        // 45.0: everyone in the same round.
        n.push(MaterialPageRoute<void>(builder: (_) => const TogetherGame()));
      } else if (key.startsWith('mini:')) {
        final def = miniDef(key.substring(5));
        def.open != null ? def.open!(_depth.inside ?? n.context) : n.push(MaterialPageRoute<void>(builder: (_) => QuestionGame(def: def)));
      } else {
        final g = kGambleGames.where((x) => x.id == key.substring(7)).firstOrNull;
        if (g != null) n.push(MaterialPageRoute<void>(builder: (_) => g.builder()));
      }
      _started = true;
    });
  }

  void _back() {
    if (!mounted || !Mp.instance.playing) return;
    Navigator.of(context).push(MaterialPageRoute<void>(settings: const RouteSettings(name: 'mp-match'), builder: (_) => const _MatchPage()));
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (did, _) {
          if (!did) _nav.currentState?.maybePop();
        },
        child: _MatchNav(
          key: _nav,
          observers: [_depth],
          onBack: _back,
          depth: () => _depth.n,
          onGenerateRoute: (_) => PageRouteBuilder<void>(pageBuilder: (c, _, __) {
            _depth.inside = c;
            return const ColoredBox(color: Color(0xFF07090D), child: SizedBox.expand());
          }),
        ),
      );
}

class _Depth extends NavigatorObserver {
  _Depth(this.closed);
  final VoidCallback closed;
  BuildContext? inside;
  int n = 0;
  @override
  void didPush(Route route, Route? previousRoute) => n++;
  @override
  void didRemove(Route route, Route? previousRoute) => _less();
  @override
  void didPop(Route route, Route? previousRoute) => _less();
  void _less() {
    n--;
    if (n == 1) closed();
  }
}

class _MatchNav extends Navigator {
  const _MatchNav({super.key, super.observers, super.onGenerateRoute, required this.onBack, required this.depth});
  final VoidCallback onBack;
  final int Function() depth;
  @override
  NavigatorState createState() => _MatchNavState();
}

class _MatchNavState extends NavigatorState {
  @override
  Future<bool> maybePop<T extends Object?>([T? result]) async {
    final w = widget as _MatchNav;
    if (w.depth() > 2) return super.maybePop(result);
    w.onBack();
    return true;
  }
}

/// The match while your game waits behind it.
class _MatchPage extends StatelessWidget {
  const _MatchPage();
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Match')),
        body: ListView(padding: pagePad(context, top: 8, bottom: 30), children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const _LiveMatch(),
                const SizedBox(height: 14),
                _MatchButtons(onBack: () => Navigator.of(context).pop()),
                const SizedBox(height: 8),
                const Muted('Your game goes on where you left it. The clock keeps running.', size: 12.5),
              ]),
            ),
          ),
        ]),
      );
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
                  ConstrainedBox(constraints: const BoxConstraints(maxWidth: 460), child: Text(mp.teams.isEmpty ? _rule(mp.game) : 'Two teams. The better average wins.', textAlign: TextAlign.center, style: VText.b(14, color: Colors.white70))),
                  SizedBox(height: small ? 14 : 30),
                  Wrap(alignment: WrapAlignment.center, spacing: 18, runSpacing: 14, children: [
                    for (final p in mp.starters)
                      SizedBox(
                        width: 92,
                        child: Column(children: [
                          PersonPic(p, pfp: mp.players[p]?.pfp ?? '', size: 76, border: mp.teams.isEmpty ? (p == mp.me ? VColors.gold : t) : _team(mp.teams[p])),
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
                    Text(mp.entry == 0 ? 'Free entry' : 'Your entry of ${fmt(mp.entry)} is paid', style: VText.b(12, color: Colors.white54)),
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
            PersonPic(p, pfp: mp.players[p]?.pfp ?? '', size: compact ? 28 : 40, border: mp.teams.isEmpty ? (p == mp.me ? VColors.gold : VColors.lineHi) : _team(mp.teams[p])),
            const SizedBox(width: 9),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p == mp.me ? 'You' : nameOf(p), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(compact ? 13 : 15, weight: FontWeight.w800)),
                const SizedBox(height: 4),
                ClipRRect(borderRadius: BorderRadius.circular(3), child: TweenAnimationBuilder<double>(
                    tween: Tween(end: ((mp.scores[p] ?? 0) / top).clamp(0.0, 1.0)),
                    duration: const Duration(milliseconds: 420),
                    curve: Curves.easeOutCubic,
                    builder: (_, v, __) => LinearProgressIndicator(minHeight: compact ? 5 : 7, value: v, color: p == mp.me ? VColors.gold : t, backgroundColor: VColors.panel2),
                  )),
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
              Text(nobody ? 'Nobody scored' : r.teams.isNotEmpty ? (won ? 'Your team won' : 'The other team won') : won ? (r.winners.length > 1 ? 'You share the win' : 'You won') : 'You came ${_place(place)}', style: VText.d(38, weight: FontWeight.w900, color: nobody ? VColors.text : c)),
              Text(r.name, style: VText.b(14, color: VColors.muted)),
              if (r.teams.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Wrap(spacing: 14, children: [
                    for (final t in const [0, 1])
                      Text('${r.teams[mp.me] == t ? 'Your team' : 'Other team'} ${_mean(r, t)}', style: VText.b(14, weight: FontWeight.w800, color: _team(t))),
                  ]),
                ),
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
          child: r.fee == 0 && r.change <= 0
              ? Text(r.pot > 0 && !nobody ? 'It was free. The prize of ${fmt(r.pot)} went to ${nameOf(r.winners.first)}.' : 'This one was free: no WishCoins changed hands.', style: VText.b(14))
              : Column(children: [
                  _line('Your entry', r.fee == 0 ? 'Free' : '-${fmt(r.fee)}', VColors.text),
                  _line(nobody ? 'Entry back' : r.winners.length > 1 ? 'Pot of ${fmt(r.pot)}, split ${r.winners.length} ways' : 'Pot', won || nobody ? '+${fmt(r.change + r.fee)}' : 'to ${nameOf(r.winners.first)}', won ? VColors.gold : VColors.muted),
                  const Divider(height: 16),
                  Row(children: [
                    Expanded(child: Text(r.change > 0 ? 'You earned' : r.change == 0 ? 'Even' : 'You lost', style: VText.b(15, weight: FontWeight.w800))),
                    Text(r.change >= 0 ? '+' : '-', style: VText.d(24, weight: FontWeight.w900, color: r.change >= 0 ? VColors.green : VColors.red)),
                    CoinAmount(r.change.abs(), size: 24, color: r.change >= 0 ? VColors.green : VColors.red),
                  ]),
                ]),
        ),
        if (r.xp > 0)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: ShapeDecoration(color: VColors.green.withValues(alpha: 0.12), shape: cutShape(cut: 9, side: BorderSide(color: VColors.green.withValues(alpha: 0.5)))),
              child: Row(children: [
                const Icon(Icons.trending_up, color: VColors.green, size: 21),
                const SizedBox(width: 11),
                Expanded(child: Text(won ? 'XP for winning and how well you played' : 'XP for how well you played', style: VText.b(14, weight: FontWeight.w700))),
                Text('+${fmt(r.xp)} XP', style: VText.d(21, weight: FontWeight.w900, color: VColors.green)),
              ]),
            ),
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
  static MpResult? _told;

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
    // 42.1: the result of a match you didn't wait for.
    final done = Mp.instance.last;
    if (done != null && done != _told && _lobbyUp == 0) {
      final c = appNavigatorKey.currentContext, won = done.winners.contains(Mp.instance.me);
      if (c != null) WidgetsBinding.instance.addPostFrameCallback((_) => c.mounted ? toast(c, '${done.name}: ${won ? done.winners.length > 1 ? 'you share the win' : 'you won' : done.winners.isEmpty ? 'nobody won' : '${nameOf(done.winners.first)} won'}${done.change == 0 ? '' : ', ${done.change > 0 ? '+' : ''}${fmt(done.change)} WishCoins'}') : null);
    }
    _told = done;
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
  bool hidden = true, inGame = false;

  /// 42.1: open from the start where there is room (not on a phone), until you
  /// choose yourself.
  bool? _wide;
  bool get wide => _wide ?? (!Mp.instance.sharing && MediaQuery.sizeOf(context).width >= 900 && MediaQuery.sizeOf(context).height >= 560);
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
    final g = top == 'mp-game';
    final h = top == 'mp-lobby' || top == 'mp-match' || (!Mp.instance.playing && ((popup && _lobbyUp > 0) || (_hubShown?.call() ?? false)));
    if (h != hidden || !h) {
      setState(() {
        hidden = h;
        // A question over the game doesn't mean you left it.
        if (!popup) inGame = g;
      });
    }
  }

  Widget _pillButton(IconData i, String tip, Color c, VoidCallback tap) => Semantics(
        button: true,
        label: tip,
        child: InkResponse(onTap: tap, radius: 20, child: Padding(padding: const EdgeInsets.fromLTRB(9, 4, 3, 4), child: Icon(i, size: 20, color: c))),
      );

  @override
  Widget build(BuildContext context) {
    final mp = Mp.instance;
    if (hidden || !mp.inRoom) return const SizedBox.shrink();
    final z = MediaQuery.sizeOf(context);
    // Under the title during a match, so it never covers a game's buttons.
    // Open on a big screen: in the bottom corner, off the game.
    final tall = 122.0 + 37 * mp.starters.length;
    final p = at ?? (mp.playing ? (wide && z.width >= 900 ? Offset(12, z.height - tall - 16) : Offset(12, MediaQuery.paddingOf(context).top + 62)) : Offset(12, z.height - 150));
    final c = _tint(mp.game);
    final rank = mp.playing ? mp.ranking.indexOf(mp.me) : 0;
    return Positioned(
      left: p.dx.clamp(6, math.max(6, z.width - 190)),
      top: p.dy.clamp(MediaQuery.paddingOf(context).top + 4, math.max(60, z.height - (wide ? tall : 70))),
      child: GestureDetector(
        onPanUpdate: (d) => setState(() => at = (at ?? p) + d.delta),
        child: Material(
          color: VColors.raised,
          elevation: 12,
          shape: cutShape(cut: 12, side: BorderSide(color: c, width: 1.6)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              if (mp.playing) return setState(() => _wide = !wide);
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
                        // 42.1: back to the game and out of it, without opening the pill.
                        if (!mp.finished.contains(mp.me)) ...[
                          if (!inGame) _pillButton(Icons.play_arrow, 'Back to the game', VColors.green, _backToGame),
                          _pillButton(Icons.logout, 'Leave the match', VColors.red, _askLeaveMatch),
                        ],
                      ]),
                      if (mp.finished.contains(mp.me)) Padding(padding: const EdgeInsets.only(top: 3), child: Text(mp.stillPlaying.isEmpty ? 'You\'re done' : 'You\'re done, ${mp.stillPlaying.length} still playing', style: VText.b(12, color: VColors.green, weight: FontWeight.w700))),
                      if (wide) ...[
                        Padding(padding: const EdgeInsets.only(top: 10), child: SizedBox(width: math.min(250, z.width - 60), child: const _Standings(compact: true))),
                        SizedBox(
                          width: math.min(250, z.width - 60),
                          child: mp.finished.contains(mp.me)
                              ? OutlinedButton(
                                  onPressed: () {
                                    final nav = appNavigatorKey.currentContext;
                                    if (nav != null) _openLobby(nav);
                                  },
                                  child: const Text('Open the party'),
                                )
                              : inGame
                                  ? OutlinedButton.icon(onPressed: _askLeaveMatch, icon: const Icon(Icons.logout, size: 17, color: VColors.red), label: const Text('Leave the match'))
                                  : const _MatchButtons(onBack: _backToGame, small: true),
                        ),
                      ],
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
