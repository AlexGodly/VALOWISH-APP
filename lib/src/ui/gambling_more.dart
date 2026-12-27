// 20.0: the card and risk games for Gambling: blackjack, poker, mines,
// crash, tower, plinko and hi-lo. WishCoins only.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../engine/engine.dart' show fmt;
import 'gambling.dart';
import 'pack_rip.dart' show sfxPlay;
import 'theme.dart';

final _r = math.Random();

// ---------------------------------------------------------------- cards

class PCard {
  const PCard(this.rank, this.suit);
  final int rank; // 2..14 (11 J, 12 Q, 13 K, 14 A)
  final int suit; // 0 ♠ 1 ♥ 2 ♦ 3 ♣
  String get r => switch (rank) { 11 => 'J', 12 => 'Q', 13 => 'K', 14 => 'A', _ => '$rank' };
  String get s => const ['♠', '♥', '♦', '♣'][suit];
  bool get red => suit == 1 || suit == 2;
}

List<PCard> newDeck() => [for (var s = 0; s < 4; s++) for (var r = 2; r <= 14; r++) PCard(r, s)]..shuffle(_r);

/// 28.1: a premium playing card. It slides in from the shoe when it first
/// shows (with a whoosh), and turns over in 3D when it's revealed. Corner
/// indices, pips laid out like a real card, and drawn court cards.
class CardView extends StatefulWidget {
  const CardView({super.key, required this.card, this.hidden = false, this.width = 72, this.selected = false, this.onTap, this.dealDelay = 0, this.deal = true});
  final PCard card;
  final bool hidden, selected;
  final double width;
  final VoidCallback? onTap;

  /// Milliseconds before the card is dealt (to deal several one by one).
  final int dealDelay;
  final bool deal;
  @override
  State<CardView> createState() => _CardViewState();
}

class _CardViewState extends State<CardView> with TickerProviderStateMixin {
  late final AnimationController _deal = AnimationController(vsync: this, duration: const Duration(milliseconds: 380), value: widget.deal ? 0 : 1);
  late final AnimationController _flip = AnimationController(vsync: this, duration: const Duration(milliseconds: 420), value: widget.hidden ? 0 : 1);

  @override
  void initState() {
    super.initState();
    if (widget.deal) {
      Future.delayed(Duration(milliseconds: widget.dealDelay), () {
        if (!mounted) return;
        sfxPlay('card_whoosh', volume: 0.35);
        _deal.forward();
      });
    }
  }

  @override
  void didUpdateWidget(CardView old) {
    super.didUpdateWidget(old);
    if (old.hidden != widget.hidden) {
      if (!widget.hidden) sfxPlay('card_flip', volume: 0.5);
      widget.hidden ? _flip.reverse() : _flip.forward();
    }
  }

  @override
  void dispose() {
    _deal.dispose();
    _flip.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.width;
    return GestureDetector(
      onTap: widget.onTap,
      child: AnimatedBuilder(
        animation: Listenable.merge([_deal, _flip]),
        builder: (context, _) {
          final d = Curves.easeOutCubic.transform(_deal.value);
          final f = _flip.value;
          final showFront = f >= 0.5;
          return Opacity(
            opacity: d.clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset((1 - d) * 160, (1 - d) * -220 + (widget.selected ? -14 : 0)),
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, 0.0015)
                  ..rotateZ((1 - d) * 0.6)
                  ..rotateY((1 - f) * math.pi),
                child: Container(
                  width: w,
                  height: w * 1.4,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(w * 0.09),
                    boxShadow: [
                      BoxShadow(color: Colors.black.withValues(alpha: 0.5), blurRadius: 10, offset: const Offset(0, 5)),
                      if (widget.selected) BoxShadow(color: VColors.gold.withValues(alpha: 0.7), blurRadius: 14),
                    ],
                  ),
                  child: showFront
                      ? Transform(alignment: Alignment.center, transform: Matrix4.rotationY(math.pi * (f < 1 ? 0 : 0)), child: _CardFront(card: widget.card, w: w, selected: widget.selected))
                      : _CardBack(w: w),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _CardBack extends StatelessWidget {
  const _CardBack({required this.w});
  final double w;
  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(w * 0.09),
          color: Colors.white,
        ),
        padding: EdgeInsets.all(w * 0.05),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(w * 0.06),
            gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFB01E32), Color(0xFF5A0A16)]),
          ),
          child: CustomPaint(
            painter: _LatticePainter(),
            child: Center(
              child: Container(
                padding: EdgeInsets.all(w * 0.06),
                decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFF3A0610), border: Border.all(color: const Color(0xFFFFD25A), width: 1.2)),
                child: Image.asset('assets/branding/valowish-mark-256.png', width: w * 0.34, color: const Color(0xFFFFD25A), colorBlendMode: BlendMode.srcIn),
              ),
            ),
          ),
        ),
      );
}

class _LatticePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Colors.white.withValues(alpha: 0.12)
      ..strokeWidth = 1;
    final step = size.width / 6;
    for (var x = -size.height; x < size.width + size.height; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x + size.height, size.height), p);
      canvas.drawLine(Offset(x + size.height, 0), Offset(x, size.height), p);
    }
  }

  @override
  bool shouldRepaint(_LatticePainter old) => false;
}

class _CardFront extends StatelessWidget {
  const _CardFront({required this.card, required this.w, required this.selected});
  final PCard card;
  final double w;
  final bool selected;

  static const _layouts = {
    2: [(0.5, 0.18), (0.5, 0.82)],
    3: [(0.5, 0.18), (0.5, 0.5), (0.5, 0.82)],
    4: [(0.3, 0.18), (0.7, 0.18), (0.3, 0.82), (0.7, 0.82)],
    5: [(0.3, 0.18), (0.7, 0.18), (0.5, 0.5), (0.3, 0.82), (0.7, 0.82)],
    6: [(0.3, 0.18), (0.7, 0.18), (0.3, 0.5), (0.7, 0.5), (0.3, 0.82), (0.7, 0.82)],
    7: [(0.3, 0.18), (0.7, 0.18), (0.5, 0.34), (0.3, 0.5), (0.7, 0.5), (0.3, 0.82), (0.7, 0.82)],
    8: [(0.3, 0.18), (0.7, 0.18), (0.5, 0.34), (0.3, 0.5), (0.7, 0.5), (0.5, 0.66), (0.3, 0.82), (0.7, 0.82)],
    9: [(0.3, 0.16), (0.7, 0.16), (0.3, 0.39), (0.7, 0.39), (0.5, 0.5), (0.3, 0.61), (0.7, 0.61), (0.3, 0.84), (0.7, 0.84)],
    10: [(0.3, 0.16), (0.7, 0.16), (0.5, 0.28), (0.3, 0.39), (0.7, 0.39), (0.3, 0.61), (0.7, 0.61), (0.5, 0.72), (0.3, 0.84), (0.7, 0.84)],
  };

  @override
  Widget build(BuildContext context) {
    final c = card.red ? const Color(0xFFD7263D) : const Color(0xFF15181D);
    final idx = Column(mainAxisSize: MainAxisSize.min, children: [
      Text(card.r, style: TextStyle(color: c, fontSize: w * 0.2, fontWeight: FontWeight.w900, height: 1)),
      Text(card.s, style: TextStyle(color: c, fontSize: w * 0.16, height: 1)),
    ]);
    Widget center;
    if (card.rank >= 11 && card.rank <= 13) {
      // Court cards: a framed panel with a crown and the letter.
      center = Container(
        margin: EdgeInsets.symmetric(horizontal: w * 0.2, vertical: w * 0.24),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(w * 0.05),
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [c.withValues(alpha: 0.14), const Color(0xFFFFE08A).withValues(alpha: 0.35), c.withValues(alpha: 0.14)]),
          border: Border.all(color: c.withValues(alpha: 0.6), width: 1.2),
        ),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(card.rank == 13 ? Icons.workspace_premium : card.rank == 12 ? Icons.auto_awesome : Icons.shield, color: const Color(0xFFB8860B), size: w * 0.26),
          Text(card.r, style: TextStyle(color: c, fontSize: w * 0.34, fontWeight: FontWeight.w900, height: 1)),
          Text(card.s, style: TextStyle(color: c, fontSize: w * 0.18, height: 1)),
        ]),
      );
    } else if (card.rank == 14) {
      center = Center(child: Text(card.s, style: TextStyle(color: c, fontSize: w * 0.6, height: 1, shadows: [Shadow(color: c.withValues(alpha: 0.3), blurRadius: 6)])));
    } else {
      final pts = _layouts[card.rank]!;
      center = Padding(
        padding: EdgeInsets.symmetric(horizontal: w * 0.14, vertical: w * 0.12),
        child: LayoutBuilder(builder: (context, b) => Stack(children: [
              for (final p in pts)
                Positioned(
                  left: p.$1 * b.maxWidth - w * 0.11,
                  top: p.$2 * b.maxHeight - w * 0.12,
                  child: Transform.rotate(angle: p.$2 > 0.55 ? math.pi : 0, child: Text(card.s, style: TextStyle(color: c, fontSize: w * 0.22, height: 1))),
                ),
            ])),
      );
    }
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(w * 0.09),
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Colors.white, Color(0xFFF1EDE4)]),
        border: Border.all(color: selected ? VColors.gold : Colors.black12, width: selected ? 3 : 1),
      ),
      child: Stack(children: [
        Positioned.fill(child: center),
        Positioned(left: w * 0.06, top: w * 0.05, child: idx),
        Positioned(right: w * 0.06, bottom: w * 0.05, child: Transform.rotate(angle: math.pi, child: idx)),
      ]),
    );
  }
}

/// 28.1: a total in a glowing pill (blackjack scores, hand names).
Widget scorePill(String t, Color c) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(20), border: Border.all(color: c.withValues(alpha: 0.8)), boxShadow: [BoxShadow(color: c.withValues(alpha: 0.35), blurRadius: 10)]),
      child: Text(t, style: VText.d(16, weight: FontWeight.w900, color: Colors.white)),
    );

/// The card shoe in the corner the cards are dealt from.
class CardShoe extends StatelessWidget {
  const CardShoe({super.key, this.left = 52});
  final int left;
  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          width: 52,
          height: 62,
          child: Stack(children: [
            for (var i = 0; i < 4; i++) Positioned(left: i * 2.0, top: i * 2.0, child: SizedBox(width: 38, height: 54, child: ClipRRect(borderRadius: BorderRadius.circular(4), child: const _CardBack(w: 38)))),
          ]),
        ),
        Text('$left', style: VText.m(8)),
      ]);
}

// ---------------------------------------------------------------- 5. blackjack

class BlackjackGame extends StatefulWidget {
  const BlackjackGame({super.key});
  @override
  State<BlackjackGame> createState() => _BlackjackGameState();
}

class _BlackjackGameState extends State<BlackjackGame> {
  int bet = 500, stake = 0, round = 0;
  List<PCard> deck = [], me = [], dealer = [];
  bool live = false;
  bool? win;
  String msg = '';

  static int total(List<PCard> h) {
    var t = 0, aces = 0;
    for (final c in h) {
      if (c.rank == 14) {
        aces++;
        t += 11;
      } else {
        t += c.rank > 10 ? 10 : c.rank;
      }
    }
    while (t > 21 && aces > 0) {
      t -= 10;
      aces--;
    }
    return t;
  }

  void _deal() {
    if (!takeBet(context, bet, 'Blackjack')) return;
    deck = newDeck();
    me = [deck.removeLast(), deck.removeLast()];
    dealer = [deck.removeLast(), deck.removeLast()];
    stake = bet;
    setState(() {
      round++;
      live = true;
      win = null;
      msg = '';
    });
    if (total(me) == 21) _finish(blackjack: true);
  }

  void _hit() {
    me.add(deck.removeLast());
    setState(() {});
    if (total(me) > 21) _finish();
  }

  void _double() {
    if (!takeBet(context, stake, 'Blackjack')) return;
    stake *= 2;
    me.add(deck.removeLast());
    setState(() {});
    _finish();
  }

  Future<void> _finish({bool blackjack = false}) async {
    if (total(me) <= 21 && !blackjack) {
      while (total(dealer) < 17) {
        await Future.delayed(const Duration(milliseconds: 450));
        if (!mounted) return;
        dealer.add(deck.removeLast());
        setState(() {});
      }
    }
    final m = total(me), d = total(dealer);
    var paid = 0;
    String t;
    if (m > 21) {
      t = 'BUST · LOST ${fmt(stake)}';
    } else if (blackjack && !(d == 21 && dealer.length == 2)) {
      paid = (stake * 2.5).round();
      t = 'BLACKJACK! +${fmt(paid - stake)}';
    } else if (d > 21 || m > d) {
      paid = stake * 2;
      t = '+${fmt(stake)}';
    } else if (m == d) {
      paid = stake;
      t = 'PUSH · BET BACK';
    } else {
      t = 'DEALER WINS · LOST ${fmt(stake)}';
    }
    settle(context, stake, paid, 'Blackjack');
    setState(() {
      live = false;
      win = paid >= stake;
      msg = t;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cw = math.min(78.0, (MediaQuery.sizeOf(context).width - 60) / 5.5);
    return GambleTable(
      title: 'Blackjack',
      color: const Color(0xFF2FD18B),
      bottom: Column(mainAxisSize: MainAxisSize.min, children: [
        if (!live) BetPicker(bet: bet, color: const Color(0xFF2FD18B), onChanged: (v) => setState(() => bet = v)),
        const SizedBox(height: 10),
        if (!live)
          SizedBox(width: double.infinity, child: FilledButton(style: playStyle(const Color(0xFF2FD18B)), onPressed: _deal, child: const Text('DEAL')))
        else
          Row(children: [
            Expanded(child: FilledButton(style: playStyle(const Color(0xFF2FD18B)), onPressed: _hit, child: const Text('HIT'))),
            const SizedBox(width: 6),
            Expanded(child: FilledButton(style: playStyle(VColors.gold), onPressed: () => _finish(), child: const Text('STAND'))),
            const SizedBox(width: 6),
            Expanded(child: FilledButton(style: playStyle(VColors.violet), onPressed: me.length == 2 ? _double : null, child: const Text('DOUBLE'))),
          ]),
      ]),
      child: Stack(children: [
        Positioned(right: 12, top: 8, child: CardShoe(left: deck.isEmpty ? 52 : deck.length)),
        Center(
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text('DEALER  ', style: VText.m(11, color: Colors.white70)),
              if (dealer.isNotEmpty) scorePill(live ? '${total([dealer.first])} + ?' : '${total(dealer)}', VColors.red),
            ]),
            const SizedBox(height: 8),
            SizedBox(
              height: cw * 1.4 + 8,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [for (var i = 0; i < dealer.length; i++) CardView(key: ValueKey('d$round-$i'), card: dealer[i], hidden: live && i == 1, width: cw, dealDelay: i < 2 ? 150 + i * 360 : 0)]),
            ),
            const SizedBox(height: 26),
            // The felt marking.
            Text('BLACKJACK PAYS 3 TO 2', style: VText.d(13, weight: FontWeight.w900, color: const Color(0xFFFFD25A).withValues(alpha: 0.55), spacing: 3)),
            Text('DEALER STANDS ON 17', style: VText.m(9, color: Colors.white38)),
            const SizedBox(height: 22),
            SizedBox(
              height: cw * 1.4 + 8,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [for (var i = 0; i < me.length; i++) CardView(key: ValueKey('m$round-$i'), card: me[i], width: cw, dealDelay: i < 2 ? i * 360 : 0)]),
            ),
            const SizedBox(height: 8),
            if (me.isNotEmpty) scorePill('YOU ${total(me)}', total(me) > 21 ? VColors.red : const Color(0xFF2FD18B)),
            const SizedBox(height: 10),
            ResultLine(text: msg, win: win),
          ]),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- 6. poker

/// A hand's strength: category (0 high card … 8 straight flush) and tie-breakers.
List<int> handRank(List<PCard> h) {
  final ranks = h.map((c) => c.rank).toList()..sort((a, b) => b.compareTo(a));
  final counts = <int, int>{};
  for (final r in ranks) {
    counts[r] = (counts[r] ?? 0) + 1;
  }
  final groups = counts.entries.toList()..sort((a, b) => b.value != a.value ? b.value.compareTo(a.value) : b.key.compareTo(a.key));
  final flush = h.every((c) => c.suit == h.first.suit);
  var straightHigh = 0;
  final u = counts.keys.toList()..sort((a, b) => b.compareTo(a));
  if (u.length == 5 && u.first - u.last == 4) straightHigh = u.first;
  if (u.length == 5 && u.first == 14 && u[1] == 5) straightHigh = 5;
  final tie = [for (final g in groups) g.key];
  if (straightHigh > 0 && flush) return [8, straightHigh];
  if (groups.first.value == 4) return [7, ...tie];
  if (groups.first.value == 3 && groups.length == 2) return [6, ...tie];
  if (flush) return [5, ...ranks];
  if (straightHigh > 0) return [4, straightHigh];
  if (groups.first.value == 3) return [3, ...tie];
  if (groups.first.value == 2 && groups[1].value == 2) return [2, ...tie];
  if (groups.first.value == 2) return [1, ...tie];
  return [0, ...ranks];
}

int compareHands(List<int> a, List<int> b) {
  for (var i = 0; i < math.min(a.length, b.length); i++) {
    if (a[i] != b[i]) return a[i].compareTo(b[i]);
  }
  return 0;
}

const _handNames = ['High card', 'Pair', 'Two pair', 'Three of a kind', 'Straight', 'Flush', 'Full house', 'Four of a kind', 'Straight flush'];

class PokerGame extends StatefulWidget {
  const PokerGame({super.key});
  @override
  State<PokerGame> createState() => _PokerGameState();
}

class _PokerGameState extends State<PokerGame> {
  static const bots = ['Jett_Bot', 'Sova_Bot', 'Reyna_Bot'];
  int bet = 500;
  List<PCard> deck = [], me = [];
  List<List<PCard>> them = [];
  final Set<int> swap = {};
  String stage = 'bet';
  bool? win;
  String msg = '';

  void _deal() {
    if (!takeBet(context, bet, 'Poker')) return;
    deck = newDeck();
    me = [for (var i = 0; i < 5; i++) deck.removeLast()];
    them = [
      for (var b = 0; b < 3; b++) [for (var i = 0; i < 5; i++) deck.removeLast()],
    ];
    swap.clear();
    sfxPlay('card_whoosh');
    setState(() {
      stage = 'draw';
      win = null;
      msg = '';
    });
  }

  /// Computer players keep pairs and better, and swap the rest.
  List<PCard> _botDraw(List<PCard> h) {
    final counts = <int, int>{};
    for (final c in h) {
      counts[c.rank] = (counts[c.rank] ?? 0) + 1;
    }
    if (handRank(h).first >= 4) return h;
    final keep = h.where((c) => counts[c.rank]! >= 2).toList();
    if (keep.isEmpty) keep.addAll((h.toList()..sort((a, b) => b.rank.compareTo(a.rank))).take(2));
    while (keep.length < 5) {
      keep.add(deck.removeLast());
    }
    return keep;
  }

  void _draw() {
    for (final i in swap) {
      me[i] = deck.removeLast();
    }
    them = [for (final h in them) _botDraw(h)];
    sfxPlay('card_flip');
    final mine = handRank(me);
    var best = true, tie = false;
    for (final h in them) {
      final c = compareHands(mine, handRank(h));
      if (c < 0) best = false;
      if (c == 0) tie = true;
    }
    final paid = best ? (tie ? bet * 2 : bet * 4) : 0;
    settle(context, bet, paid, 'Poker');
    setState(() {
      stage = 'show';
      win = best;
      msg = best ? '${_handNames[mine.first].toUpperCase()} · +${fmt(paid - bet)}' : '${_handNames[mine.first].toUpperCase()} · LOST ${fmt(bet)}';
    });
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final cw = math.min(74.0, (w - 50) / 5.6);
    final sw = math.min(34.0, (w - 60) / 16);
    return GambleTable(
      title: 'Poker',
      color: const Color(0xFF4FB8E8),
      bottom: Column(mainAxisSize: MainAxisSize.min, children: [
        if (stage != 'draw') BetPicker(bet: bet, color: const Color(0xFF4FB8E8), onChanged: (v) => setState(() => bet = v)),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            style: playStyle(const Color(0xFF4FB8E8)),
            onPressed: stage == 'draw' ? _draw : _deal,
            child: Text(stage == 'draw' ? (swap.isEmpty ? 'KEEP ALL · SHOWDOWN' : 'SWAP ${swap.length} · SHOWDOWN') : 'DEAL (ANTE)'),
          ),
        ),
      ]),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(children: [
          if (them.isNotEmpty)
            Wrap(spacing: 14, runSpacing: 10, alignment: WrapAlignment.center, children: [
              for (var b = 0; b < 3; b++)
                Column(children: [
                  Text(bots[b], style: VText.b(11, color: Colors.white70, weight: FontWeight.w800)),
                  Row(mainAxisSize: MainAxisSize.min, children: [for (final (i, c) in them[b].indexed) CardView(key: ValueKey('b$b-${c.rank}-${c.suit}'), card: c, hidden: stage != 'show', width: sw, dealDelay: 300 + b * 120 + i * 60)]),
                  if (stage == 'show') Padding(padding: const EdgeInsets.only(top: 4), child: scorePill(_handNames[handRank(them[b]).first], Colors.white54)),
                ]),
            ]),
          const SizedBox(height: 26),
          if (me.isNotEmpty) ...[
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (var i = 0; i < 5; i++)
                CardView(
                  key: ValueKey('m-${me[i].rank}-${me[i].suit}'),
                  card: me[i],
                  dealDelay: i * 120,
                  width: cw,
                  selected: swap.contains(i),
                  onTap: stage == 'draw' ? () => setState(() => swap.contains(i) ? swap.remove(i) : swap.add(i)) : null,
                ),
            ]),
            const SizedBox(height: 6),
            scorePill(_handNames[handRank(me).first].toUpperCase(), const Color(0xFF4FB8E8)),
            if (stage == 'draw') Padding(padding: const EdgeInsets.only(top: 6), child: Text('Tap the cards you want to swap', style: VText.b(12, color: Colors.white70))),
          ],
          const SizedBox(height: 12),
          ResultLine(text: msg, win: win),
          Text('Five-card draw against three computer players. Best hand wins the pot: 4× your ante (2× on a tie).', textAlign: TextAlign.center, style: VText.b(12, color: Colors.white60)),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- 7. mines

class MinesGame extends StatefulWidget {
  const MinesGame({super.key});
  @override
  State<MinesGame> createState() => _MinesGameState();
}

class _MinesGameState extends State<MinesGame> {
  int bet = 500, mines = 3;
  Set<int> bombs = {}, open = {};
  bool live = false, boom = false;
  bool? win;
  String msg = '';

  double get mult {
    var m = 1.0;
    for (var k = 0; k < open.length; k++) {
      m *= (25 - k) / (25 - mines - k);
    }
    return m * 0.97;
  }

  void _start() {
    if (!takeBet(context, bet, 'Mines')) return;
    final all = List<int>.generate(25, (i) => i)..shuffle(_r);
    setState(() {
      bombs = all.take(mines).toSet();
      open = {};
      live = true;
      boom = false;
      win = null;
      msg = '';
    });
  }

  void _tap(int i) {
    if (!live || open.contains(i)) return;
    if (bombs.contains(i)) {
      sfxPlay('lose', volume: 0.7);
      HapticFeedback.heavyImpact();
      settle(context, bet, 0, 'Mines');
      setState(() {
        open.add(i);
        live = false;
        boom = true;
        win = false;
        msg = 'BOOM · LOST ${fmt(bet)}';
      });
      return;
    }
    sfxPlay('spin_land', volume: 0.45);
    setState(() => open.add(i));
    if (open.length == 25 - mines) _cash();
  }

  void _cash() {
    if (!live || open.isEmpty) return;
    final paid = (bet * mult).round();
    settle(context, bet, paid, 'Mines');
    setState(() {
      live = false;
      win = true;
      msg = '${mult.toStringAsFixed(2)}× · +${fmt(paid - bet)}';
    });
  }

  @override
  Widget build(BuildContext context) {
    final size = math.min(420.0, MediaQuery.sizeOf(context).width - 40);
    return GambleTable(
      title: 'Mines',
      color: VColors.amber,
      bottom: Column(mainAxisSize: MainAxisSize.min, children: [
        if (!live)
          Row(children: [
            Text('MINES $mines', style: VText.b(13, weight: FontWeight.w800)),
            Expanded(child: Slider(value: mines.toDouble(), min: 1, max: 20, divisions: 19, onChanged: (v) => setState(() => mines = v.round()))),
          ]),
        if (!live) BetPicker(bet: bet, color: VColors.amber, onChanged: (v) => setState(() => bet = v)),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: live
              ? FilledButton(style: playStyle(VColors.green), onPressed: open.isEmpty ? null : _cash, child: Text('CASH OUT ${mult.toStringAsFixed(2)}× · ${fmt((bet * mult).round())}'))
              : FilledButton(style: playStyle(VColors.amber), onPressed: _start, child: const Text('START')),
        ),
      ]),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        SizedBox(
          width: size,
          height: size,
          child: GridView.count(
            crossAxisCount: 5,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            children: [
              for (var i = 0; i < 25; i++)
                GestureDetector(
                  onTap: () => _tap(i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      color: open.contains(i)
                          ? (bombs.contains(i) ? VColors.red : VColors.green.withValues(alpha: 0.3))
                          : (!live && (boom || win == true) && bombs.contains(i))
                              ? VColors.red.withValues(alpha: 0.35)
                              : const Color(0xFF232933),
                      border: Border.all(color: open.contains(i) && !bombs.contains(i) ? VColors.green : Colors.white12),
                    ),
                    child: Center(
                      child: open.contains(i) || (!live && (boom || win == true) && bombs.contains(i))
                          ? Icon(bombs.contains(i) ? Icons.brightness_7 : Icons.diamond, color: bombs.contains(i) ? Colors.white : VColors.green)
                          : null,
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        ResultLine(text: msg, win: win),
      ]),
    );
  }
}

// ---------------------------------------------------------------- 8. crash

class CrashGame extends StatefulWidget {
  const CrashGame({super.key});
  @override
  State<CrashGame> createState() => _CrashGameState();
}

class _CrashGameState extends State<CrashGame> {
  int bet = 500;
  double m = 1, crashAt = 1, auto = 0;
  bool live = false, crashed = false;
  bool? win;
  String msg = '';
  Timer? timer;
  final List<double> points = [];
  final List<double> history = [];

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  void _start() {
    if (!takeBet(context, bet, 'Crash')) return;
    // 3% of rounds crash at once; otherwise 0.97 / u (a fair-ish curve).
    final u = _r.nextDouble();
    crashAt = u < 0.03 ? 1.0 : math.max(1.0, 0.97 / (1 - u));
    setState(() {
      m = 1;
      live = true;
      crashed = false;
      win = null;
      msg = '';
      points.clear();
    });
    final start = DateTime.now();
    timer = Timer.periodic(const Duration(milliseconds: 50), (t) {
      if (!mounted) return t.cancel();
      final secs = DateTime.now().difference(start).inMilliseconds / 1000;
      final next = math.pow(math.e, 0.12 * secs).toDouble();
      if (next >= crashAt) {
        t.cancel();
        sfxPlay('lose', volume: 0.7);
        HapticFeedback.heavyImpact();
        settle(context, bet, 0, 'Crash');
        setState(() {
          m = crashAt;
          live = false;
          crashed = true;
          win = false;
          msg = 'CRASHED AT ${crashAt.toStringAsFixed(2)}× · LOST ${fmt(bet)}';
          history.insert(0, crashAt);
        });
        return;
      }
      setState(() {
        m = next;
        points.add(next);
      });
      if (auto > 1 && m >= auto) _cash();
    });
  }

  void _cash() {
    if (!live) return;
    timer?.cancel();
    final paid = (bet * m).round();
    settle(context, bet, paid, 'Crash');
    setState(() {
      live = false;
      win = true;
      msg = 'CASHED ${m.toStringAsFixed(2)}× · +${fmt(paid - bet)}';
      history.insert(0, crashAt);
    });
  }

  @override
  Widget build(BuildContext context) => GambleTable(
        title: 'Crash',
        color: VColors.red,
        bottom: Column(mainAxisSize: MainAxisSize.min, children: [
          if (!live) ...[
            Row(children: [
              Text(auto <= 1 ? 'AUTO CASH-OUT OFF' : 'AUTO AT ${auto.toStringAsFixed(1)}×', style: VText.b(12, weight: FontWeight.w800)),
              Expanded(child: Slider(value: auto.clamp(1.0, 10.0), min: 1, max: 10, divisions: 90, onChanged: (v) => setState(() => auto = v))),
            ]),
            BetPicker(bet: bet, color: VColors.red, onChanged: (v) => setState(() => bet = v)),
          ],
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: live
                ? FilledButton(style: playStyle(VColors.green), onPressed: _cash, child: Text('CASH OUT · ${fmt((bet * m).round())}'))
                : FilledButton(style: playStyle(VColors.red), onPressed: _start, child: const Text('LAUNCH')),
          ),
        ]),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            SizedBox(
              height: 30,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final h in history.take(12))
                  Container(
                    margin: const EdgeInsets.only(right: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(color: (h >= 2 ? VColors.green : VColors.red).withValues(alpha: 0.2), borderRadius: BorderRadius.circular(12)),
                    child: Text('${h.toStringAsFixed(2)}×', style: VText.b(11, color: h >= 2 ? VColors.green : VColors.red, weight: FontWeight.w800)),
                  ),
              ]),
            ),
            Expanded(
              child: Stack(children: [
                Positioned.fill(child: CustomPaint(painter: _CrashPainter(points, crashed))),
                Center(
                  child: Text('${m.toStringAsFixed(2)}×', style: VText.d(72, weight: FontWeight.w900, color: crashed ? VColors.red : win == true ? VColors.green : Colors.white).copyWith(shadows: [Shadow(color: (crashed ? VColors.red : VColors.green).withValues(alpha: 0.6), blurRadius: 20)])),
                ),
              ]),
            ),
            ResultLine(text: msg, win: win),
          ]),
        ),
      );
}

class _CrashPainter extends CustomPainter {
  _CrashPainter(this.points, this.crashed);
  final List<double> points;
  final bool crashed;
  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    final maxM = math.max(2.0, points.last * 1.15);
    final n = math.max(40, points.length);
    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final x = i / n * size.width;
      final y = size.height - (points[i] - 1) / (maxM - 1) * size.height * 0.9;
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    final color = crashed ? VColors.red : VColors.green;
    final fill = Path.from(path)
      ..lineTo((points.length - 1) / n * size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(fill, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [color.withValues(alpha: 0.35), color.withValues(alpha: 0)]).createShader(Offset.zero & size));
    canvas.drawPath(path, Paint()
      ..color = color
      ..strokeWidth = 4
      ..style = PaintingStyle.stroke);
  }

  @override
  bool shouldRepaint(_CrashPainter o) => true;
}

// ---------------------------------------------------------------- 9. tower

class TowerGame extends StatefulWidget {
  const TowerGame({super.key});
  @override
  State<TowerGame> createState() => _TowerGameState();
}

class _TowerGameState extends State<TowerGame> {
  static const floors = 8;
  int bet = 500, floor = 0;
  List<int> bombs = [];
  final Map<int, int> picks = {};
  bool live = false;
  bool? win;
  String msg = '';

  /// 3 doors a floor, 1 trap: each safe floor pays ×1.5 (×1.455 after the edge).
  double get mult => floor == 0 ? 1 : math.pow(1.5, floor).toDouble() * 0.97;

  void _start() {
    if (!takeBet(context, bet, 'Tower')) return;
    setState(() {
      bombs = [for (var i = 0; i < floors; i++) _r.nextInt(3)];
      picks.clear();
      floor = 0;
      live = true;
      win = null;
      msg = '';
    });
  }

  void _pick(int door) {
    if (!live) return;
    picks[floor] = door;
    if (bombs[floor] == door) {
      sfxPlay('lose', volume: 0.7);
      HapticFeedback.heavyImpact();
      settle(context, bet, 0, 'Tower');
      setState(() {
        live = false;
        win = false;
        msg = 'TRAPPED · LOST ${fmt(bet)}';
      });
      return;
    }
    sfxPlay('spin_land', volume: 0.45);
    setState(() => floor++);
    if (floor == floors) _cash();
  }

  void _cash() {
    if (!live || floor == 0) return;
    final paid = (bet * mult).round();
    settle(context, bet, paid, 'Tower');
    setState(() {
      live = false;
      win = true;
      msg = '${mult.toStringAsFixed(2)}× · +${fmt(paid - bet)}';
    });
  }

  @override
  Widget build(BuildContext context) => GambleTable(
        title: 'Tower',
        color: VColors.violet,
        bottom: Column(mainAxisSize: MainAxisSize.min, children: [
          if (!live) BetPicker(bet: bet, color: VColors.violet, onChanged: (v) => setState(() => bet = v)),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: live
                ? FilledButton(style: playStyle(VColors.green), onPressed: floor == 0 ? null : _cash, child: Text('CASH OUT ${mult.toStringAsFixed(2)}×'))
                : FilledButton(style: playStyle(VColors.violet), onPressed: _start, child: const Text('START CLIMBING')),
          ),
        ]),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: Column(children: [
            for (var f = floors - 1; f >= 0; f--)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  SizedBox(width: 64, child: Text('${(math.pow(1.5, f + 1) * 0.97).toStringAsFixed(2)}×', style: VText.b(11, color: f == floor && live ? VColors.gold : Colors.white54, weight: FontWeight.w800))),
                  for (var d = 0; d < 3; d++)
                    GestureDetector(
                      onTap: f == floor ? () => _pick(d) : null,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        width: 78,
                        height: 40,
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          color: picks[f] == d
                              ? (bombs.isNotEmpty && bombs[f] == d ? VColors.red : VColors.green.withValues(alpha: 0.4))
                              : (!live && bombs.isNotEmpty && bombs[f] == d && win != null)
                                  ? VColors.red.withValues(alpha: 0.3)
                                  : f == floor && live
                                      ? VColors.violet.withValues(alpha: 0.35)
                                      : const Color(0xFF232933),
                          border: Border.all(color: f == floor && live ? VColors.violet : Colors.white12, width: f == floor && live ? 2 : 1),
                        ),
                        child: Icon(
                          picks[f] == d ? (bombs[f] == d ? Icons.close : Icons.check) : (!live && bombs.isNotEmpty && bombs[f] == d && win != null ? Icons.close : Icons.door_front_door_outlined),
                          color: Colors.white70,
                          size: 20,
                        ),
                      ),
                    ),
                ]),
              ),
            const SizedBox(height: 10),
            ResultLine(text: msg, win: win),
          ]),
        ),
      );
}

// ---------------------------------------------------------------- 10. plinko

const _plinkoMults = [10.0, 3.0, 1.5, 1.1, 0.5, 0.3, 0.5, 1.1, 1.5, 3.0, 10.0];

class PlinkoGame extends StatefulWidget {
  const PlinkoGame({super.key});
  @override
  State<PlinkoGame> createState() => _PlinkoGameState();
}

class _PlinkoGameState extends State<PlinkoGame> with SingleTickerProviderStateMixin {
  static const rows = 10;
  int bet = 300;
  List<int> path = [];
  int bucket = -1;
  bool busy = false;
  bool? win;
  String msg = '';
  late final AnimationController ctl = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));

  @override
  void dispose() {
    ctl.dispose();
    super.dispose();
  }

  Future<void> _drop() async {
    if (busy || !takeBet(context, bet, 'Plinko')) return;
    path = [for (var i = 0; i < rows; i++) _r.nextBool() ? 1 : 0];
    final b = path.fold<int>(0, (a, x) => a + x);
    setState(() {
      busy = true;
      bucket = -1;
      win = null;
    });
    var last = -1;
    void tick() {
      final row = (ctl.value * rows).floor();
      if (row != last) {
        last = row;
        sfxPlay('spin_tick', volume: 0.3);
      }
    }

    ctl.addListener(tick);
    await ctl.forward(from: 0);
    ctl.removeListener(tick);
    if (!mounted) return;
    final paid = (bet * _plinkoMults[b]).round();
    settle(context, bet, paid, 'Plinko');
    setState(() {
      busy = false;
      bucket = b;
      win = paid >= bet;
      msg = paid >= bet ? '${_plinkoMults[b]}× · +${fmt(paid - bet)}' : '${_plinkoMults[b]}× · BACK ${fmt(paid)}';
    });
  }

  @override
  Widget build(BuildContext context) {
    final w = math.min(440.0, MediaQuery.sizeOf(context).width - 30);
    return GambleTable(
      title: 'Plinko',
      color: const Color(0xFF4FB8E8),
      bottom: Column(mainAxisSize: MainAxisSize.min, children: [
        BetPicker(bet: bet, enabled: !busy, color: const Color(0xFF4FB8E8), onChanged: (v) => setState(() => bet = v)),
        const SizedBox(height: 10),
        SizedBox(width: double.infinity, child: FilledButton(style: playStyle(const Color(0xFF4FB8E8)), onPressed: busy ? null : _drop, child: const Text('DROP BALL'))),
      ]),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        SizedBox(
          width: w,
          height: w * 0.9,
          child: AnimatedBuilder(animation: ctl, builder: (context, _) => CustomPaint(painter: _PlinkoPainter(rows, path, busy ? ctl.value : (bucket >= 0 ? 1 : -1), bucket))),
        ),
        const SizedBox(height: 8),
        ResultLine(text: msg, win: win),
      ]),
    );
  }
}

class _PlinkoPainter extends CustomPainter {
  _PlinkoPainter(this.rows, this.path, this.t, this.bucket);
  final int rows, bucket;
  final List<int> path;
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    final gap = size.width / (rows + 2);
    final top = gap * 0.6;
    final rowH = (size.height - gap * 1.4) / rows;
    Offset peg(int r, int i) => Offset(size.width / 2 + (i - r / 2) * gap, top + r * rowH);
    final pegPaint = Paint()..color = Colors.white70;
    for (var r = 0; r < rows; r++) {
      for (var i = 0; i <= r + 1; i++) {
        canvas.drawCircle(peg(r, i) + Offset(-gap / 2, 0), gap * 0.07, pegPaint);
      }
    }
    // Buckets.
    for (var b = 0; b <= rows; b++) {
      final x = size.width / 2 + (b - rows / 2) * gap;
      final rect = Rect.fromCenter(center: Offset(x, size.height - gap * 0.4), width: gap * 0.9, height: gap * 0.6);
      canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(4)), Paint()..color = _bucketColor(_plinkoMults[b]).withValues(alpha: b == bucket ? 1 : 0.7));
      final tp = TextPainter(text: TextSpan(text: '${_plinkoMults[b]}', style: TextStyle(color: Colors.black, fontSize: gap * 0.24, fontWeight: FontWeight.w900)), textDirection: TextDirection.ltr)..layout();
      tp.paint(canvas, rect.center - Offset(tp.width / 2, tp.height / 2));
    }
    // Ball.
    if (t >= 0 && path.isNotEmpty) {
      final pos = t * rows;
      final r = pos.floor().clamp(0, rows - 1);
      final f = pos - r;
      var col = 0.0;
      for (var k = 0; k < r; k++) {
        col += path[k];
      }
      final a = Offset(size.width / 2 + (col - r / 2) * gap, top + r * rowH - rowH * 0.5);
      final nextCol = col + path[r];
      final b = Offset(size.width / 2 + (nextCol - (r + 1) / 2) * gap, top + (r + 1) * rowH - rowH * 0.5);
      final bounce = math.sin(f * math.pi) * rowH * 0.35;
      final p = Offset.lerp(a, b, f)! - Offset(0, bounce);
      canvas.drawCircle(p, gap * 0.2, Paint()..color = VColors.gold);
      canvas.drawCircle(p, gap * 0.3, Paint()..color = VColors.gold.withValues(alpha: 0.25));
    }
  }

  Color _bucketColor(double m) => m >= 10 ? const Color(0xFFFF3D6E) : m >= 3 ? const Color(0xFFFF8A1F) : m >= 1.5 ? const Color(0xFFFFC23D) : m >= 1 ? const Color(0xFF9BE15D) : const Color(0xFF6FA8DC);

  @override
  bool shouldRepaint(_PlinkoPainter o) => true;
}

// ---------------------------------------------------------------- 11. hi-lo

class HiLoGame extends StatefulWidget {
  const HiLoGame({super.key});
  @override
  State<HiLoGame> createState() => _HiLoGameState();
}

class _HiLoGameState extends State<HiLoGame> {
  int bet = 500;
  List<PCard> deck = [];
  PCard? cur;
  double mult = 1;
  int streak = 0;
  bool live = false;
  bool? win;
  String msg = '';

  void _start() {
    if (!takeBet(context, bet, 'Hi-Lo')) return;
    deck = newDeck();
    setState(() {
      cur = deck.removeLast();
      mult = 1;
      streak = 0;
      live = true;
      win = null;
      msg = '';
    });
    sfxPlay('card_flip');
  }

  /// Chance the next card is higher (or lower), ties counting as a loss.
  double _p(bool higher) {
    final c = cur!.rank;
    final n = higher ? 14 - c : c - 2;
    return n / 13;
  }

  void _guess(bool higher) {
    if (!live) return;
    final p = _p(higher);
    if (p <= 0) return;
    final next = deck.removeLast();
    sfxPlay('card_flip');
    final ok = higher ? next.rank > cur!.rank : next.rank < cur!.rank;
    if (!ok) {
      settle(context, bet, 0, 'Hi-Lo');
      setState(() {
        cur = next;
        live = false;
        win = false;
        msg = 'WRONG · LOST ${fmt(bet)}';
      });
      return;
    }
    setState(() {
      cur = next;
      mult *= 0.97 / p;
      streak++;
    });
    if (deck.length < 5) _cash();
  }

  void _cash() {
    if (!live || streak == 0) return;
    final paid = (bet * mult).round();
    settle(context, bet, paid, 'Hi-Lo');
    setState(() {
      live = false;
      win = true;
      msg = '${mult.toStringAsFixed(2)}× · +${fmt(paid - bet)}';
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = cur;
    return GambleTable(
      title: 'Hi-Lo',
      color: VColors.green,
      bottom: Column(mainAxisSize: MainAxisSize.min, children: [
        if (!live) BetPicker(bet: bet, color: VColors.green, onChanged: (v) => setState(() => bet = v)),
        const SizedBox(height: 10),
        if (!live)
          SizedBox(width: double.infinity, child: FilledButton(style: playStyle(VColors.green), onPressed: _start, child: const Text('DEAL')))
        else
          Column(children: [
            Row(children: [
              Expanded(child: FilledButton(style: playStyle(const Color(0xFF4FB8E8)), onPressed: _p(true) > 0 ? () => _guess(true) : null, child: Text('HIGHER ${(0.97 / math.max(0.01, _p(true))).toStringAsFixed(2)}×'))),
              const SizedBox(width: 8),
              Expanded(child: FilledButton(style: playStyle(VColors.red), onPressed: _p(false) > 0 ? () => _guess(false) : null, child: Text('LOWER ${(0.97 / math.max(0.01, _p(false))).toStringAsFixed(2)}×'))),
            ]),
            const SizedBox(height: 8),
            SizedBox(width: double.infinity, child: FilledButton(style: playStyle(VColors.gold), onPressed: streak == 0 ? null : _cash, child: Text('CASH OUT ${mult.toStringAsFixed(2)}× · ${fmt((bet * mult).round())}'))),
          ]),
      ]),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        if (c != null)
          Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
            CardShoe(left: deck.length),
            const SizedBox(width: 18),
            CardView(key: ValueKey('${c.rank}${c.suit}${deck.length}'), card: c, width: 150),
          ]),
        const SizedBox(height: 14),
        if (live) Text('STREAK $streak · ${mult.toStringAsFixed(2)}×', style: VText.d(20, weight: FontWeight.w900, color: VColors.gold)),
        ResultLine(text: msg, win: win),
        Text('Equal cards lose. Each right guess multiplies your win; cash out any time.', textAlign: TextAlign.center, style: VText.b(12, color: Colors.white60)),
      ]),
    );
  }
}
