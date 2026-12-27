// 23.0: Multiplayer: make or join a room, wait in the lobby, play the same
// minigame or a gambling tournament together, and the winner takes the pot.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import '../data/card_book.dart';
import '../data/multiplayer.dart';
import '../engine/engine.dart' show fmt;
import 'card_shop.dart' show CoinAmount, pagePad;
import 'gambling.dart' show kGambleGames;
import 'minigames_screen.dart' show kMiniGames, miniDef, QuestionGame;
import 'pack_rip.dart' show sfxPlay;
import 'theme.dart';
import 'unique_colors.dart';
import 'widgets.dart';
import 'wishcoin.dart' show WishCoin;

const kMpFees = [0, 500, 1000, 5000, 25000];

class _Choice {
  const _Choice(this.key, this.name, this.icon, this.color, this.group);
  final String key, name, group;
  final IconData icon;
  final Color color;
}

List<_Choice> _choices() => [
      for (final g in kMiniGames) _Choice('mini:${g.id}', g.title, g.icon, g.tint, 'Minigames · ${g.section}'),
      for (final g in kGambleGames) _Choice('gamble:${g.id}', g.name, g.icon, g.tint, 'Gambling tournament'),
    ];

class _GameTile extends StatelessWidget {
  const _GameTile({required this.choice, required this.width, required this.selected, required this.onTap});
  final _Choice choice;
  final double width;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = choice.color;
    return SizedBox(
      width: width,
      height: 104,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.withValues(alpha: selected ? 0.42 : 0.18), VColors.panel2]),
              border: Border.all(color: selected ? c : c.withValues(alpha: 0.28), width: selected ? 2 : 1),
              boxShadow: selected ? [BoxShadow(color: c.withValues(alpha: 0.35), blurRadius: 16)] : null,
            ),
            child: Stack(children: [
              Positioned(right: -10, bottom: -14, child: Icon(choice.icon, size: 70, color: c.withValues(alpha: 0.12))),
              Padding(
                padding: const EdgeInsets.all(10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(color: c.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(6)),
                    child: Icon(choice.icon, size: 20, color: c),
                  ),
                  const Spacer(),
                  Text(choice.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.d(15, color: VColors.white, weight: FontWeight.w800)),
                ]),
              ),
              if (selected) Positioned(top: 8, right: 8, child: Icon(Icons.check_circle, size: 18, color: c)),
            ]),
          ),
        ),
      ),
    );
  }
}

class MultiplayerScreen extends StatefulWidget {
  const MultiplayerScreen({super.key});
  @override
  State<MultiplayerScreen> createState() => _MultiplayerScreenState();
}

class _MultiplayerScreenState extends State<MultiplayerScreen> {
  final codeC = TextEditingController();
  String pick = 'mini:wordle', q = '';
  int fee = 1000, size = 4;

  /// 27.2.1: type your own entry fee (up to 10,000,000 WishCoins).
  Future<void> _customFee() async {
    final c = TextEditingController(text: kMpFees.contains(fee) ? '' : '$fee');
    final v = await showDialog<int>(
      context: context,
      builder: (d) {
        void done() => Navigator.pop(d, int.tryParse(c.text.replaceAll(RegExp(r'[^0-9]'), '')));
        return AlertDialog(
          title: const Text('CUSTOM ENTRY FEE'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(
              controller: c,
              autofocus: true,
              keyboardType: TextInputType.number,
              onSubmitted: (_) => done(),
              decoration: const InputDecoration(labelText: 'WishCoins per player', prefixIcon: Padding(padding: EdgeInsets.all(12), child: WishCoin(size: 20))),
            ),
            const SizedBox(height: 8),
            const Muted('0 makes it free. Up to 10,000,000. Everyone pays it when the match starts and the winner takes the pot.', size: 11),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('CANCEL')),
            FilledButton(onPressed: done, child: const Text('SET FEE')),
          ],
        );
      },
    );
    c.dispose();
    if (v == null || !mounted) return;
    setState(() => fee = v.clamp(0, 10000000));
  }

  @override
  void dispose() {
    codeC.dispose();
    super.dispose();
  }

  Future<void> _go({required bool host}) async {
    final s = AppScope.of(context);
    final me = s.cloud.username;
    if (me.isEmpty) {
      toast(context, 'Log in to your VALOWISH account to play with others.');
      return;
    }
    final book = CardBook(s.data);
    String code;
    if (host) {
      if (book.coins < fee) {
        toast(context, 'You need ${fmt(fee - book.coins)} more WishCoins for that entry fee.');
        return;
      }
      code = Mp.newCode();
      final c = _choices().firstWhere((x) => x.key == pick);
      await Mp.instance.open(code, me, host: true, gameKey: pick, title: c.name, entry: fee, size: size);
    } else {
      code = codeC.text.trim().toUpperCase();
      if (!RegExp(r'^[A-Z0-9]{6}$').hasMatch(code)) {
        toast(context, 'Room codes are 6 letters and numbers.');
        return;
      }
      await Mp.instance.open(code, me, host: false);
    }
    if (!mounted) return;
    Navigator.of(context).push(MaterialPageRoute(settings: const RouteSettings(name: 'mp-lobby'), builder: (_) => const MpLobby()));
  }

  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        final book = CardBook(s.data);
        final choices = _choices();
        final groups = <String, List<_Choice>>{};
        for (final c in choices) {
          groups.putIfAbsent(c.group, () => []).add(c);
        }
        final accent = uniqueColor('hub:multi');
        return Scaffold(
          appBar: AppBar(title: const Text('MULTIPLAYER'), actions: [Padding(padding: const EdgeInsets.only(right: 14), child: Center(child: CoinAmount(book.coins, size: 17)))]),
          body: ListView(padding: pagePad(context), children: [
            PremiumHero(
              icon: Icons.people_alt,
              title: 'MULTIPLAYER',
              subtitle: 'Play any minigame or a gambling tournament with friends. Everyone pays the entry fee and the best score takes the whole pot.',
              color: accent,
              stats: [('YOUR WISHCOINS', fmt(book.coins)), ('PLAYERS', '2 to 8')],
            ),
            const SizedBox(height: 16),
            Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('JOIN A ROOM', style: VText.d(20, weight: FontWeight.w900)),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: codeC,
                      textCapitalization: TextCapitalization.characters,
                      textAlign: TextAlign.center,
                      maxLength: 6,
                      style: VText.d(24, weight: FontWeight.w900, spacing: 6),
                      decoration: const InputDecoration(hintText: 'ROOM CODE', counterText: ''),
                      onSubmitted: (_) => _go(host: false),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(onPressed: () => _go(host: false), icon: const Icon(Icons.login), label: const Text('JOIN')),
                ]),
              ]),
            ),
            const SizedBox(height: 14),
            Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('MAKE A ROOM', style: VText.d(20, weight: FontWeight.w900)),
                const SizedBox(height: 10),
                Text('ENTRY FEE', style: VText.m(10)),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final f in kMpFees) ChoiceChip(label: Text(f == 0 ? 'Free' : fmt(f)), selected: fee == f, onSelected: (_) => setState(() => fee = f)),
                  // 27.2.1: any entry fee you like.
                  ChoiceChip(
                    avatar: const Icon(Icons.edit, size: 16),
                    label: Text(kMpFees.contains(fee) ? 'Custom' : 'Custom: ${fmt(fee)}'),
                    selected: !kMpFees.contains(fee),
                    onSelected: (_) => _customFee(),
                  ),
                ]),
                const SizedBox(height: 12),
                Text('PLAYERS', style: VText.m(10)),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (var n = 2; n <= 8; n++) ChoiceChip(label: Text('$n'), selected: size == n, onSelected: (_) => setState(() => size = n)),
                ]),
                const SizedBox(height: 12),
                Row(children: [
                  Text('GAME', style: VText.m(10)),
                  const Spacer(),
                  SizedBox(
                    width: 200,
                    child: TextField(
                      decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search, size: 18), hintText: 'Find a game'),
                      onChanged: (v) => setState(() => q = v.trim().toLowerCase()),
                    ),
                  ),
                ]),
                // 25.0: every game as a tile with its icon and colour, grouped.
                LayoutBuilder(builder: (context, box) {
                  final cols = (box.maxWidth / 150).floor().clamp(2, 8);
                  final w = (box.maxWidth - (cols - 1) * 8) / cols;
                  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    for (final g in groups.entries)
                      if (g.value.any((c) => q.isEmpty || c.name.toLowerCase().contains(q))) ...[
                        Padding(
                          padding: const EdgeInsets.only(top: 14, bottom: 8),
                          child: Row(children: [
                            Text(g.key.toUpperCase(), style: VText.b(11, color: VColors.muted, weight: FontWeight.w800)),
                            const SizedBox(width: 8),
                            Expanded(child: Container(height: 1, color: VColors.line)),
                          ]),
                        ),
                        Wrap(spacing: 8, runSpacing: 8, children: [
                          for (final c in g.value)
                            if (q.isEmpty || c.name.toLowerCase().contains(q)) _GameTile(choice: c, width: w, selected: pick == c.key, onTap: () => setState(() => pick = c.key)),
                        ]),
                      ],
                  ]);
                }),
                const SizedBox(height: 14),
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: accent, foregroundColor: VColors.black, padding: const EdgeInsets.symmetric(vertical: 16)),
                  onPressed: () => _go(host: true),
                  icon: const Icon(Icons.add),
                  label: const Text('MAKE THE ROOM'),
                ),
                const SizedBox(height: 6),
                const Muted('Minigames: everyone gets the same questions and the top score wins. Gambling: everyone starts with 10,000 tournament chips for 3 minutes and the biggest stack wins.', size: 11),
              ]),
            ),
          ]),
        );
      });
}

// ---------------------------------------------------------------- lobby

class MpLobby extends StatefulWidget {
  const MpLobby({super.key});
  @override
  State<MpLobby> createState() => _MpLobbyState();
}

class _MpLobbyState extends State<MpLobby> {
  final mp = Mp.instance;
  bool launched = false;
  Timer? tick;

  @override
  void initState() {
    super.initState();
    mp.addListener(_changed);
    tick = Timer.periodic(const Duration(milliseconds: 250), (_) => _maybeLaunch());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final book = CardBook(AppScope.of(context).data);
      mp.pay = (fee) {
        if (fee > 0) book.stats.spend(fee, 'Multiplayer entry: ${mp.gameName}');
      };
      mp.collect = (won) {
        if (won > 0) book.stats.earn(won, 'Won a multiplayer ${mp.gameName}', boost: false);
        sfxPlay('hit_4');
      };
    });
  }

  @override
  void dispose() {
    tick?.cancel();
    mp.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    // Back to the lobby when your game is over (time ran out, or you finished).
    final route = ModalRoute.of(context);
    if (launched && (mp.finished.contains(mp.me) || mp.state == 'done') && route != null && !route.isCurrent) {
      Navigator.of(context).popUntil((r) => r.settings.name == 'mp-lobby' || r.isFirst);
    }
    setState(() {});
  }

  void _maybeLaunch() {
    if (!mounted || !mp.playing || launched) {
      if (mounted && mp.playing && !launched) setState(() {});
      return;
    }
    if (DateTime.now().millisecondsSinceEpoch < mp.startAt) {
      setState(() {});
      return;
    }
    launched = true;
    sfxPlay('spin_land');
    final key = mp.game;
    if (key.startsWith('mini:')) {
      final def = miniDef(key.substring(5));
      if (def.open != null) {
        def.open!(context);
      } else {
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => QuestionGame(def: def)));
      }
    } else if (key.startsWith('gamble:')) {
      final g = kGambleGames.firstWhere((x) => x.id == key.substring(7));
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => g.builder()));
    }
  }

  Future<void> _leave() async {
    await mp.leave();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final book = CardBook(s.data);
    final accent = uniqueColor('hub:multi');
    final players = mp.players.values.toList()..sort((a, b) => a.joined.compareTo(b.joined));
    final countdown = mp.playing ? ((mp.startAt - DateTime.now().millisecondsSinceEpoch) / 1000).ceil() : 0;
    final gamble = mp.game.startsWith('gamble:');
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (did, _) async {
        if (did) return;
        final ok = await confirm(context, title: 'LEAVE THE ROOM?', message: mp.playing ? 'You\'re in a match: leaving now loses your entry fee.' : 'You can join again with the code.', ok: 'LEAVE');
        if (ok) await _leave();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('ROOM')),
        body: ListView(padding: pagePad(context), children: [
          if (mp.error != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(mp.error!, style: VText.b(13, color: VColors.red))),
          if (mp.hostLeft) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text('The host left, so this room is closed.', style: VText.b(13, color: VColors.red, weight: FontWeight.w800))),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: ShapeDecoration(
              shape: cutShape(cut: 16, side: BorderSide(color: accent, width: 1.5)),
              gradient: LinearGradient(colors: [accent.withValues(alpha: 0.3), VColors.panel]),
            ),
            child: Column(children: [
              Text('ROOM CODE', style: VText.m(10)),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                SelectableText(mp.code, style: VText.d(44, weight: FontWeight.w900, spacing: 8)),
                IconButton(
                  tooltip: 'Copy',
                  icon: const Icon(Icons.copy),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: mp.code));
                    toast(context, 'Room code copied');
                  },
                ),
              ]),
              Text(mp.gameName.isEmpty ? 'Waiting for the host…' : '${mp.gameName}${gamble ? ' tournament' : ''}', style: VText.d(20, weight: FontWeight.w900)),
              const SizedBox(height: 6),
              Wrap(spacing: 8, alignment: WrapAlignment.center, children: [
                Badge2(mp.fee == 0 ? 'FREE ENTRY' : 'ENTRY ${fmt(mp.fee)}', VColors.gold),
                Badge2('${players.length} / ${mp.maxPlayers} PLAYERS', accent),
                if (mp.state != 'lobby') Badge2('POT ${fmt(mp.pot)}', VColors.green),
              ]),
            ]),
          ),
          const SizedBox(height: 14),
          if (mp.playing && countdown > 0)
            Center(child: Text('STARTING IN $countdown', style: VText.d(40, weight: FontWeight.w900, color: accent))),
          if (mp.state != 'lobby') ...[
            Text(mp.state == 'done' ? 'RESULTS' : 'LIVE SCORES', style: VText.d(20, weight: FontWeight.w900)),
            const SizedBox(height: 6),
            for (final (i, p) in mp.ranking.indexed)
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: ShapeDecoration(
                  color: mp.state == 'done' && mp.winners.contains(p) ? VColors.gold.withValues(alpha: 0.18) : VColors.panel,
                  shape: cutShape(cut: 6, side: BorderSide(color: mp.state == 'done' && mp.winners.contains(p) ? VColors.gold : VColors.line)),
                ),
                child: Row(children: [
                  SizedBox(width: 28, child: Text('${i + 1}', style: VText.d(18, weight: FontWeight.w900))),
                  Expanded(child: Text('@$p${p == mp.me ? ' (you)' : ''}', style: VText.b(14, weight: FontWeight.w800))),
                  if (!mp.finished.contains(p) && mp.state == 'playing') const Padding(padding: EdgeInsets.only(right: 8), child: Muted('playing…', size: 11)),
                  Text('${fmt(mp.scores[p] ?? 0)}${gamble ? ' chips' : ''}', style: VText.d(18, weight: FontWeight.w900, color: VColors.gold)),
                  if (mp.state == 'done' && mp.winners.contains(p)) const Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.emoji_events, color: VColors.gold)),
                ]),
              ),
            if (mp.state == 'playing' && mp.finished.contains(mp.me)) Muted('Waiting for the others… ${mp.secondsLeft ~/ 60}:${(mp.secondsLeft % 60).toString().padLeft(2, '0')} left at most.', size: 12),
            if (mp.state == 'done') ...[
              const SizedBox(height: 6),
              Text(
                mp.winners.isEmpty
                    ? 'Nobody scored, so nobody wins the pot.'
                    : mp.winners.contains(mp.me)
                        ? 'You win ${fmt(mp.pot ~/ mp.winners.length)} WishCoins!'
                        : '@${mp.winners.join(', @')} won the pot.',
                style: VText.d(20, weight: FontWeight.w900, color: mp.winners.contains(mp.me) ? VColors.green : VColors.text),
              ),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: OutlinedButton(onPressed: _leave, child: const Text('LEAVE'))),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: () {
                      launched = false;
                      mp.backToLobby();
                    },
                    child: const Text('PLAY AGAIN'),
                  ),
                ),
              ]),
            ],
          ] else ...[
            Text('PLAYERS', style: VText.d(20, weight: FontWeight.w900)),
            const SizedBox(height: 6),
            if (!mp.connected) const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())),
            for (final p in players)
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 6, side: BorderSide(color: p.ready ? VColors.green : VColors.line))),
                child: Row(children: [
                  Icon(p.host ? Icons.star : Icons.person, color: p.host ? VColors.gold : VColors.muted, size: 20),
                  const SizedBox(width: 10),
                  Expanded(child: Text('@${p.name}${p.name == mp.me ? ' (you)' : ''}', style: VText.b(14, weight: FontWeight.w800))),
                  Badge2(p.host ? 'HOST' : p.ready ? 'READY' : 'NOT READY', p.host ? VColors.gold : p.ready ? VColors.green : VColors.muted),
                ]),
              ),
            const SizedBox(height: 12),
            if (mp.isHost)
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: accent, foregroundColor: VColors.black, padding: const EdgeInsets.symmetric(vertical: 16)),
                onPressed: () {
                  if (book.coins < mp.fee) return toast(context, 'You need ${fmt(mp.fee - book.coins)} more WishCoins for the entry fee.');
                  final e = mp.hostStart();
                  if (e != null) toast(context, e);
                },
                icon: const Icon(Icons.play_arrow),
                label: const Text('START THE MATCH'),
              )
            else
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: mp.ready ? VColors.panel2 : VColors.green, foregroundColor: mp.ready ? VColors.text : VColors.black, padding: const EdgeInsets.symmetric(vertical: 16)),
                onPressed: mp.hostLeft || mp.gameName.isEmpty
                    ? null
                    : () {
                        if (!mp.ready && book.coins < mp.fee) return toast(context, 'You need ${fmt(mp.fee - book.coins)} more WishCoins for the entry fee.');
                        mp.setReady(!mp.ready);
                      },
                icon: Icon(mp.ready ? Icons.close : Icons.check),
                label: Text(mp.ready ? 'NOT READY' : 'I\'M READY · ${mp.fee == 0 ? 'FREE' : '${fmt(mp.fee)} ENTRY'}'),
              ),
            const SizedBox(height: 8),
            Muted(mp.isHost ? 'Share the code. Start when everyone is ready: the entry fee is taken from each player then.' : 'The host starts the match when everyone is ready. Your entry fee is taken when it starts.', size: 11),
          ],
        ]),
      ),
    );
  }
}
