// 20.0: the card and risk games for Gambling: blackjack, poker, mines,
// crash, tower, plinko and hi-lo. WishCoins only.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../engine/engine.dart' show fmt;
import 'gambling.dart';
import 'pack_rip.dart' show sfxPlay;
import 'pack_sfx.dart';
import 'theme.dart';

final _r = math.Random();

// ---------------------------------------------------------------- cards

class PCard {
  const PCard(this.rank, this.suit);
  final int rank; // 2..14 (11 J, 12 Q, 13 K, 14 A)
  final int suit; // 0 ♠ 1 ♥ 2 ♦ 3 ♣
  String get r => switch (rank) { 11 => 'J', 12 => 'Q', 13 => 'K', 14 => 'A', _ => '$rank' };
  bool get red => suit == 1 || suit == 2;
}

List<PCard> newDeck() => [for (var s = 0; s < 4; s++) for (var r = 2; r <= 14; r++) PCard(r, s)]..shuffle(_r);

/// 46.0: a suit, drawn, so it looks the same everywhere.
class SuitMark extends StatelessWidget {
  const SuitMark(this.suit, this.size, this.color, {super.key});
  final int suit;
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _SuitPaint(suit, color));
}

class _SuitPaint extends CustomPainter {
  _SuitPaint(this.suit, this.color);
  final int suit;
  final Color color;
  static final _paths = [
    // Spade, heart, diamond, club.
    Path()..moveTo(50, 4)..cubicTo(56, 24, 92, 40, 92, 62)..cubicTo(92, 78, 72, 84, 57, 72)..cubicTo(58, 84, 62, 91, 68, 96)..lineTo(32, 96)..cubicTo(38, 91, 42, 84, 43, 72)..cubicTo(28, 84, 8, 78, 8, 62)..cubicTo(8, 40, 44, 24, 50, 4)..close(),
    Path()..moveTo(50, 94)..cubicTo(42, 74, 6, 58, 6, 32)..cubicTo(6, 8, 40, 2, 50, 26)..cubicTo(60, 2, 94, 8, 94, 32)..cubicTo(94, 58, 58, 74, 50, 94)..close(),
    Path()..moveTo(50, 3)..cubicTo(58, 20, 72, 38, 86, 50)..cubicTo(72, 62, 58, 80, 50, 97)..cubicTo(42, 80, 28, 62, 14, 50)..cubicTo(28, 38, 42, 20, 50, 3)..close(),
    Path()..addOval(const Rect.fromLTRB(29, 4, 71, 46))..addOval(const Rect.fromLTRB(5, 38, 47, 80))..addOval(const Rect.fromLTRB(53, 38, 95, 80))..moveTo(44, 40)..lineTo(56, 40)..cubicTo(54, 72, 59, 88, 68, 96)..lineTo(32, 96)..cubicTo(41, 88, 46, 72, 44, 40)..close(),
  ];
  @override
  void paint(Canvas c, Size s) {
    c.scale(s.width / 100);
    c.drawPath(_paths[suit], Paint()..color = color);
  }

  @override
  bool shouldRepaint(_SuitPaint o) => o.suit != suit || o.color != color;
}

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
                      BoxShadow(color: const VShadow(0xFF000000).withValues(alpha: 0.5), blurRadius: 10, offset: const Offset(0, 5)),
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
          color: VColors.white,
        ),
        padding: EdgeInsets.all(w * 0.05),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(w * 0.06),
            gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [VColor(0xFFB01E32), VColor(0xFF5A0A16)]),
          ),
          child: CustomPaint(
            painter: _LatticePainter(),
            child: Center(
              child: Container(
                padding: EdgeInsets.all(w * 0.06),
                decoration: BoxDecoration(shape: BoxShape.circle, color: const VColor(0xFF3A0610), border: Border.all(color: const VColor(0xFFFFD25A), width: 1.2)),
                child: Image.asset('assets/branding/valowish-mark-256.png', width: w * 0.34, color: const VColor(0xFFFFD25A), colorBlendMode: BlendMode.srcIn),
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
      ..color = VColors.white.withValues(alpha: 0.12)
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
    final c = card.red ? const VColor(0xFFD7263D) : const VColor(0xFF15181D);
    final idx = Column(mainAxisSize: MainAxisSize.min, children: [
      Text(card.r, style: TextStyle(color: c, fontSize: w * 0.2, fontWeight: FontWeight.w900, height: 1)),
      Padding(padding: EdgeInsets.only(top: w * 0.02), child: SuitMark(card.suit, w * 0.15, c)),
    ]);
    Widget center;
    if (card.rank >= 11 && card.rank <= 13) {
      // Court cards: a framed panel with a crown and the letter.
      center = Container(
        margin: EdgeInsets.symmetric(horizontal: w * 0.2, vertical: w * 0.24),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(w * 0.05),
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [c.withValues(alpha: 0.14), const VColor(0xFFFFE08A).withValues(alpha: 0.35), c.withValues(alpha: 0.14)]),
          border: Border.all(color: c.withValues(alpha: 0.6), width: 1.2),
        ),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(card.rank == 13 ? Icons.workspace_premium : card.rank == 12 ? Icons.auto_awesome : Icons.shield, color: const VColor(0xFFB8860B), size: w * 0.26),
          Text(card.r, style: TextStyle(color: c, fontSize: w * 0.34, fontWeight: FontWeight.w900, height: 1)),
          SuitMark(card.suit, w * 0.17, c),
        ]),
      );
    } else if (card.rank == 14) {
      center = Center(child: SuitMark(card.suit, w * 0.5, c));
    } else {
      final pts = _layouts[card.rank]!;
      center = Padding(
        padding: EdgeInsets.symmetric(horizontal: w * 0.14, vertical: w * 0.12),
        child: LayoutBuilder(builder: (context, b) => Stack(children: [
              for (final p in pts)
                Positioned(
                  left: p.$1 * b.maxWidth - w * 0.11,
                  top: p.$2 * b.maxHeight - w * 0.12,
                  child: Transform.rotate(angle: p.$2 > 0.55 ? math.pi : 0, child: SuitMark(card.suit, w * 0.21, c)),
                ),
            ])),
      );
    }
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(w * 0.09),
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [VColors.white, VColor(0xFFF1EDE4)]),
        border: Border.all(color: selected ? VColors.gold : VColors.black12, width: selected ? 3 : 1),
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
      decoration: BoxDecoration(color: VShadow(0x8A000000), borderRadius: BorderRadius.circular(20), border: Border.all(color: c.withValues(alpha: 0.8)), boxShadow: [BoxShadow(color: c.withValues(alpha: 0.35), blurRadius: 10)]),
      child: Text(t, style: VText.d(16, weight: FontWeight.w900, color: VColors.white)),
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
      t = 'Bust · lost ${fmt(stake)}';
    } else if (blackjack && !(d == 21 && dealer.length == 2)) {
      paid = (stake * 2.5).round();
      t = 'Blackjack! +${fmt(paid - stake)}';
    } else if (d > 21 || m > d) {
      paid = stake * 2;
      t = '+${fmt(stake)}';
    } else if (m == d) {
      paid = stake;
      t = 'PUSH · BET BACK';
    } else {
      t = 'Dealer wins · lost ${fmt(stake)}';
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
      color: const VColor(0xFF2FD18B),
      bottom: Column(mainAxisSize: MainAxisSize.min, children: [
        if (!live) BetPicker(bet: bet, color: const VColor(0xFF2FD18B), onChanged: (v) => setState(() => bet = v)),
        const SizedBox(height: 10),
        if (!live)
          SizedBox(width: double.infinity, child: FilledButton(style: playStyle(const VColor(0xFF2FD18B)), onPressed: _deal, child: const Text('Deal')))
        else
          Row(children: [
            Expanded(child: FilledButton(style: playStyle(const VColor(0xFF2FD18B)), onPressed: _hit, child: const Text('Hit'))),
            const SizedBox(width: 6),
            Expanded(child: FilledButton(style: playStyle(VColors.gold), onPressed: () => _finish(), child: const Text('Stand'))),
            const SizedBox(width: 6),
            Expanded(child: FilledButton(style: playStyle(VColors.violet), onPressed: me.length == 2 ? _double : null, child: const Text('Double'))),
          ]),
      ]),
      child: Stack(children: [
        Positioned(right: 12, top: 8, child: CardShoe(left: deck.isEmpty ? 52 : deck.length)),
        Center(
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text('Dealer  ', style: VText.m(11, color: VColors.white70)),
              if (dealer.isNotEmpty) scorePill(live ? '${total([dealer.first])} + ?' : '${total(dealer)}', VColors.red),
            ]),
            const SizedBox(height: 8),
            SizedBox(
              height: cw * 1.4 + 8,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [for (var i = 0; i < dealer.length; i++) CardView(key: ValueKey('d$round-$i'), card: dealer[i], hidden: live && i == 1, width: cw, dealDelay: i < 2 ? 150 + i * 360 : 0)]),
            ),
            const SizedBox(height: 26),
            // The felt marking.
            Text('Blackjack pays 3 to 2', style: VText.d(13, weight: FontWeight.w900, color: const VColor(0xFFFFD25A).withValues(alpha: 0.55), spacing: 3)),
            Text('Dealer stands on 17', style: VText.m(9, color: VColors.white38)),
            const SizedBox(height: 22),
            SizedBox(
              height: cw * 1.4 + 8,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [for (var i = 0; i < me.length; i++) CardView(key: ValueKey('m$round-$i'), card: me[i], width: cw, dealDelay: i < 2 ? i * 360 : 0)]),
            ),
            const SizedBox(height: 8),
            if (me.isNotEmpty) scorePill('You ${total(me)}', total(me) > 21 ? VColors.red : const VColor(0xFF2FD18B)),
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
      msg = best ? '${_handNames[mine.first].toUpperCase()} · +${fmt(paid - bet)}' : '${_handNames[mine.first].toUpperCase()} · lost ${fmt(bet)}';
    });
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final cw = math.min(74.0, (w - 50) / 5.6);
    final sw = math.min(34.0, (w - 60) / 16);
    return GambleTable(
      title: 'Poker',
      color: const VColor(0xFF4FB8E8),
      bottom: Column(mainAxisSize: MainAxisSize.min, children: [
        if (stage != 'draw') BetPicker(bet: bet, color: const VColor(0xFF4FB8E8), onChanged: (v) => setState(() => bet = v)),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            style: playStyle(const VColor(0xFF4FB8E8)),
            onPressed: stage == 'draw' ? _draw : _deal,
            child: Text(stage == 'draw' ? (swap.isEmpty ? 'Keep all · showdown' : 'Swap ${swap.length} · showdown') : 'Deal (ante)'),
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
                  Text(bots[b], style: VText.b(11, color: VColors.white70, weight: FontWeight.w800)),
                  Row(mainAxisSize: MainAxisSize.min, children: [for (final (i, c) in them[b].indexed) CardView(key: ValueKey('b$b-${c.rank}-${c.suit}'), card: c, hidden: stage != 'show', width: sw, dealDelay: 300 + b * 120 + i * 60)]),
                  if (stage == 'show') Padding(padding: const EdgeInsets.only(top: 4), child: scorePill(_handNames[handRank(them[b]).first], VColors.white54)),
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
            scorePill(_handNames[handRank(me).first].toUpperCase(), const VColor(0xFF4FB8E8)),
            if (stage == 'draw') Padding(padding: const EdgeInsets.only(top: 6), child: Text('Tap the cards you want to swap', style: VText.b(12, color: VColors.white70))),
          ],
          const SizedBox(height: 12),
          ResultLine(text: msg, win: win),
          Text('Five-card draw against three computer players. Best hand wins the pot: 4× your ante (2× on a tie).', textAlign: TextAlign.center, style: VText.b(12, color: VColors.white60)),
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
  int bet = 500, mines = 3, shake = 0, hitAt = -1;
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
      hitAt = -1;
      live = true;
      boom = false;
      win = null;
      msg = '';
    });
  }

  void _tap(int i) {
    if (!live || open.contains(i)) return;
    if (bombs.contains(i)) {
      sfxPlay('reveal_burst_5', volume: 0.8);
      HapticFeedback.heavyImpact();
      settle(context, bet, 0, 'Mines');
      setState(() {
        open.add(i);
        hitAt = i;
        shake++;
        live = false;
        boom = true;
        win = false;
        msg = 'Boom · lost ${fmt(bet)}';
      });
      return;
    }
    safeChime(open.length + 1);
    HapticFeedback.selectionClick();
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
            Text('Mines $mines', style: VText.b(13, weight: FontWeight.w800)),
            Expanded(child: Slider(value: mines.toDouble(), min: 1, max: 20, divisions: 19, onChanged: (v) => setState(() => mines = v.round()))),
          ]),
        if (!live) BetPicker(bet: bet, color: VColors.amber, onChanged: (v) => setState(() => bet = v)),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: live
              ? FilledButton(style: playStyle(VColors.green), onPressed: open.isEmpty ? null : _cash, child: Text('Cash out ${mult.toStringAsFixed(2)}× · ${fmt((bet * mult).round())}'))
              : FilledButton(style: playStyle(VColors.amber), onPressed: _start, child: const Text('Start')),
        ),
      ]),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        if (live && open.isNotEmpty)
          Padding(padding: const EdgeInsets.only(bottom: 10), child: scorePill('${mult.toStringAsFixed(2)}×  ·  ${fmt((bet * mult).round())}', VColors.green)),
        Shake(
          trigger: shake,
          child: SizedBox(
            width: size,
            height: size,
            child: Stack(clipBehavior: Clip.none, children: [
              GridView.count(
                crossAxisCount: 5,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 7,
                crossAxisSpacing: 7,
                children: [
                  for (var i = 0; i < 25; i++)
                    _MineTile(
                      open: open.contains(i),
                      bomb: bombs.contains(i),
                      show: !live && (boom || win == true) && bombs.contains(i),
                      enabled: live,
                      onTap: () => _tap(i),
                    ),
                ],
              ),
              if (hitAt >= 0)
                Positioned(
                  left: (hitAt % 5 + 0.5) * size / 5 - 90,
                  top: (hitAt ~/ 5 + 0.5) * size / 5 - 90,
                  child: Boom(key: ValueKey('b$shake'), size: 180),
                ),
            ]),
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
  int bet = 500, boomN = 0;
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
    PackSfx.instance.stopLoop('card-anticipate');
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
    sfxPlay('card_whoosh', volume: 0.5);
    PackSfx.instance.loop('card-anticipate', 0.3);
    timer = Timer.periodic(const Duration(milliseconds: 50), (t) {
      if (!mounted) return t.cancel();
      final secs = DateTime.now().difference(start).inMilliseconds / 1000;
      final next = math.pow(math.e, 0.12 * secs).toDouble();
      if (next >= crashAt) {
        t.cancel();
        PackSfx.instance.stopLoop('card-anticipate');
        sfxPlay('reveal_burst_5', volume: 0.8);
        boomN++;
        HapticFeedback.heavyImpact();
        settle(context, bet, 0, 'Crash');
        setState(() {
          m = crashAt;
          live = false;
          crashed = true;
          win = false;
          msg = 'Crashed at ${crashAt.toStringAsFixed(2)}× · lost ${fmt(bet)}';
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
    PackSfx.instance.stopLoop('card-anticipate');
    final paid = (bet * m).round();
    settle(context, bet, paid, 'Crash');
    setState(() {
      live = false;
      win = true;
      msg = 'Cashed ${m.toStringAsFixed(2)}× · +${fmt(paid - bet)}';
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
              Text(auto <= 1 ? 'Auto cash-out off' : 'Auto at ${auto.toStringAsFixed(1)}×', style: VText.b(12, weight: FontWeight.w800)),
              Expanded(child: Slider(value: auto.clamp(1.0, 10.0), min: 1, max: 10, divisions: 90, onChanged: (v) => setState(() => auto = v))),
            ]),
            BetPicker(bet: bet, color: VColors.red, onChanged: (v) => setState(() => bet = v)),
          ],
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: live
                ? FilledButton(style: playStyle(VColors.green), onPressed: _cash, child: Text('Cash out · ${fmt((bet * m).round())}'))
                : FilledButton(style: playStyle(VColors.red), onPressed: _start, child: const Text('Launch')),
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
              child: Shake(
                trigger: boomN,
                child: Stack(children: [
                Positioned.fill(child: CustomPaint(painter: _CrashPainter(points, crashed, live))),
                if (crashed && points.length > 1)
                  Positioned.fill(child: LayoutBuilder(builder: (context, b) {
                    final tip = _CrashPainter.tip(points, Size(b.maxWidth, b.maxHeight));
                    return Stack(children: [Positioned(left: tip.dx - 90, top: tip.dy - 90, child: Boom(key: ValueKey('c$boomN'), size: 180))]);
                  })),
                Center(
                  child: Text('${m.toStringAsFixed(2)}×', style: VText.d(72, weight: FontWeight.w900, color: crashed ? VColors.red : win == true ? VColors.green : VColors.white).copyWith(shadows: [Shadow(color: (crashed ? VColors.red : VColors.green).withValues(alpha: 0.6), blurRadius: 20)])),
                ),
              ]),
              ),
            ),
            ResultLine(text: msg, win: win),
          ]),
        ),
      );
}

/// 45.0: the curve on its own.
class CrashCurve extends StatelessWidget {
  const CrashCurve({super.key, required this.points, required this.crashed});
  final List<double> points;
  final bool crashed;
  @override
  Widget build(BuildContext context) => CustomPaint(painter: _CrashPainter(points, crashed, !crashed), size: Size.infinite);
}

class _CrashPainter extends CustomPainter {
  _CrashPainter(this.points, this.crashed, this.live);
  final List<double> points;
  final bool crashed, live;

  static Offset _at(List<double> points, int i, Size size) {
    final maxM = math.max(2.0, points.last * 1.15);
    final n = math.max(40, points.length);
    return Offset(i / n * size.width * 0.92, size.height - (points[i] - 1) / (maxM - 1) * size.height * 0.88);
  }

  static Offset tip(List<double> points, Size size) => _at(points, points.length - 1, size);

  @override
  void paint(Canvas canvas, Size size) {
    // Grid.
    final grid = Paint()..color = VColors.white.withValues(alpha: 0.05);
    for (var i = 1; i < 6; i++) {
      canvas.drawLine(Offset(0, size.height * i / 6), Offset(size.width, size.height * i / 6), grid);
      canvas.drawLine(Offset(size.width * i / 6, 0), Offset(size.width * i / 6, size.height), grid);
    }
    if (points.length < 2) return;
    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final p = _at(points, i, size);
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    final color = crashed ? VColors.red : VColors.green;
    final end = tip(points, size);
    final fill = Path.from(path)
      ..lineTo(end.dx, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(fill, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [color.withValues(alpha: 0.35), color.withValues(alpha: 0)]).createShader(Offset.zero & size));
    canvas.drawPath(path, Paint()..color = color.withValues(alpha: 0.35)..strokeWidth = 10..style = PaintingStyle.stroke..strokeCap = StrokeCap.round);
    canvas.drawPath(path, Paint()..color = color..strokeWidth = 4..style = PaintingStyle.stroke..strokeCap = StrokeCap.round);
    if (!crashed) {
      // The rocket at the tip, pointing along the curve, with a flame.
      final prev = _at(points, math.max(0, points.length - 4), size);
      final ang = math.atan2(end.dy - prev.dy, end.dx - prev.dx);
      canvas.save();
      canvas.translate(end.dx, end.dy);
      canvas.rotate(ang);
      final flick = live ? (DateTime.now().millisecond % 100) / 100 : 0.5;
      canvas.drawPath(
        Path()
          ..moveTo(-10, -5)
          ..lineTo(-28 - 10 * flick, 0)
          ..lineTo(-10, 5)
          ..close(),
        Paint()..shader = const LinearGradient(colors: [VColor(0xFFFFE08A), VColor(0xFFFF6A2A), VColor(0x00FF6A2A)]).createShader(const Rect.fromLTWH(-38, -6, 30, 12)),
      );
      final body = Path()
        ..moveTo(16, 0)
        ..quadraticBezierTo(6, -8, -10, -7)
        ..lineTo(-10, 7)
        ..quadraticBezierTo(6, 8, 16, 0)
        ..close();
      canvas.drawPath(body, Paint()..color = VColors.white);
      canvas.drawCircle(const Offset(4, 0), 3, Paint()..color = const VColor(0xFF3FA9E0));
      canvas.drawPath(Path()..moveTo(-6, -7)..lineTo(-12, -13)..lineTo(-10, -7)..close(), Paint()..color = VColors.red);
      canvas.drawPath(Path()..moveTo(-6, 7)..lineTo(-12, 13)..lineTo(-10, 7)..close(), Paint()..color = VColors.red);
      canvas.restore();
    }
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
  int bet = 500, floor = 0, shake = 0;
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
      sfxPlay('reveal_burst_5', volume: 0.8);
      HapticFeedback.heavyImpact();
      shake++;
      settle(context, bet, 0, 'Tower');
      setState(() {
        live = false;
        win = false;
        msg = 'Trapped · lost ${fmt(bet)}';
      });
      return;
    }
    safeChime(floor + 1);
    HapticFeedback.selectionClick();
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
                ? FilledButton(style: playStyle(VColors.green), onPressed: floor == 0 ? null : _cash, child: Text('Cash out ${mult.toStringAsFixed(2)}×'))
                : FilledButton(style: playStyle(VColors.violet), onPressed: _start, child: const Text('Start climbing')),
          ),
        ]),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: Shake(
            trigger: shake,
            child: Column(children: [
              // The tower's roof with a flag.
              Icon(Icons.flag, color: floor == floors ? VColors.gold : VColors.white38, size: 26),
              Container(width: 300, height: 14, decoration: const BoxDecoration(gradient: LinearGradient(colors: [VColor(0xFF4A3A7A), VColor(0xFF2A1E4A)]), borderRadius: BorderRadius.vertical(top: Radius.circular(10)))),
              Container(
                width: 320,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [VColor(0xFF2A2040), VColor(0xFF15101F)]),
                  border: Border.all(color: VColors.violet.withValues(alpha: 0.5)),
                ),
                child: Column(children: [
                  for (var f = floors - 1; f >= 0; f--)
                    Container(
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      decoration: BoxDecoration(
                        color: f == floor && live ? VColors.violet.withValues(alpha: 0.18) : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: f == floor && live ? VColors.violet : Colors.transparent),
                        boxShadow: f == floor && live ? [BoxShadow(color: VColors.violet.withValues(alpha: 0.4), blurRadius: 12)] : null,
                      ),
                      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        SizedBox(width: 54, child: Text('${(math.pow(1.5, f + 1) * 0.97).toStringAsFixed(2)}×', style: VText.b(11, color: f < floor ? VColors.green : f == floor && live ? VColors.gold : VColors.white54, weight: FontWeight.w800))),
                        for (var d = 0; d < 3; d++)
                          _Door(
                            state: picks[f] == d
                                ? (bombs[f] == d ? 'trap' : 'safe')
                                : (!live && bombs.isNotEmpty && bombs[f] == d && win != null)
                                    ? 'shownTrap'
                                    : 'closed',
                            active: f == floor && live,
                            onTap: f == floor && live ? () => _pick(d) : null,
                          ),
                      ]),
                    ),
                ]),
              ),
              Container(width: 340, height: 10, decoration: const BoxDecoration(color: VColor(0xFF3A3050), borderRadius: BorderRadius.vertical(bottom: Radius.circular(4)))),
              const SizedBox(height: 10),
              if (live && floor > 0) scorePill('Floor $floor · ${mult.toStringAsFixed(2)}×', VColors.gold),
              const SizedBox(height: 6),
              ResultLine(text: msg, win: win),
            ]),
          ),
        ),
      );
}

/// A tower door: opens to show coins (safe) or a trap.
class _Door extends StatelessWidget {
  const _Door({required this.state, required this.active, this.onTap});
  final String state;
  final bool active;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final open = state != 'closed';
    final trap = state == 'trap' || state == 'shownTrap';
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 70,
        height: 50,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24), bottom: Radius.circular(4)),
          color: open ? (trap ? const VColor(0xFF3A0E14) : const VColor(0xFF2A2210)) : const VColor(0xFF0E0A16),
          border: Border.all(color: active ? VColors.violet : VColors.white12, width: active ? 1.6 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(alignment: Alignment.center, children: [
          if (open) Icon(trap ? Icons.dangerous : Icons.toll, color: trap ? (state == 'trap' ? VColors.red : VColors.red.withValues(alpha: 0.5)) : VColors.gold, size: 26, shadows: [Shadow(color: trap ? VColors.red : VColors.gold, blurRadius: 10)]),
          // The door leaf swings open.
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: open ? 1 : 0),
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutCubic,
            builder: (context, v, _) => Transform(
              alignment: Alignment.centerLeft,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.004)
                ..rotateY(-v * 1.45),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(24), bottom: Radius.circular(4)),
                  gradient: LinearGradient(colors: active ? const [VColor(0xFF7A5AC8), VColor(0xFF4A2E8E)] : const [VColor(0xFF4A3A6A), VColor(0xFF2A1E44)]),
                ),
                child: Align(alignment: const Alignment(0.6, 0.2), child: Container(width: 6, height: 6, decoration: const BoxDecoration(shape: BoxShape.circle, color: VColor(0xFFFFD25A)))),
              ),
            ),
          ),
        ]),
      ),
    );
  }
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
    PackSfx.instance.preloadTicks();
    void tick() {
      final row = (ctl.value * rows).floor();
      if (row != last) {
        last = row;
        PackSfx.instance.tick(volume: 0.35);
      }
    }

    ctl.addListener(tick);
    await ctl.forward(from: 0);
    ctl.removeListener(tick);
    if (!mounted) return;
    final paid = (bet * _plinkoMults[b]).round();
    sfxPlay('spin_land', volume: 0.6);
    settle(context, bet, paid, 'Plinko');
    setState(() {
      busy = false;
      bucket = b;
      win = paid >= bet;
      msg = paid >= bet ? '${_plinkoMults[b]}× · +${fmt(paid - bet)}' : '${_plinkoMults[b]}× · back ${fmt(paid)}';
    });
  }

  @override
  Widget build(BuildContext context) {
    final w = math.min(440.0, MediaQuery.sizeOf(context).width - 30);
    return GambleTable(
      title: 'Plinko',
      color: const VColor(0xFF4FB8E8),
      bottom: Column(mainAxisSize: MainAxisSize.min, children: [
        BetPicker(bet: bet, enabled: !busy, color: const VColor(0xFF4FB8E8), onChanged: (v) => setState(() => bet = v)),
        const SizedBox(height: 10),
        SizedBox(width: double.infinity, child: FilledButton(style: playStyle(const VColor(0xFF4FB8E8)), onPressed: busy ? null : _drop, child: const Text('Drop ball'))),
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
    // 28.2: neon pegs; the ones the ball has hit stay lit.
    final hit = <(int, int)>{};
    if (t >= 0 && path.isNotEmpty) {
      var col = 0;
      final upto = (t * rows).floor().clamp(0, rows);
      for (var r = 0; r < upto; r++) {
        hit.add((r, col + 1));
        col += path[r];
      }
    }
    for (var r = 0; r < rows; r++) {
      for (var i = 0; i <= r + 1; i++) {
        final p = peg(r, i) + Offset(-gap / 2, 0);
        final lit = hit.contains((r, i));
        if (lit) canvas.drawCircle(p, gap * 0.2, Paint()..color = const VColor(0xFF4FB8E8).withValues(alpha: 0.35));
        canvas.drawCircle(p, gap * 0.08, Paint()..color = lit ? VColors.white : const VColor(0xFF8FA6C0));
      }
    }
    // Buckets.
    for (var b = 0; b <= rows; b++) {
      final x = size.width / 2 + (b - rows / 2) * gap;
      final rect = Rect.fromCenter(center: Offset(x, size.height - gap * 0.4), width: gap * 0.9, height: gap * 0.6);
      final rr = RRect.fromRectAndRadius(b == bucket ? rect.shift(const Offset(0, 4)) : rect, const Radius.circular(5));
      if (b == bucket) canvas.drawRRect(rr.inflate(4), Paint()..color = _bucketColor(_plinkoMults[b]).withValues(alpha: 0.4));
      canvas.drawRRect(rr, Paint()..color = _bucketColor(_plinkoMults[b]).withValues(alpha: b == bucket ? 1 : 0.75));
      final tp = TextPainter(text: TextSpan(text: '${_plinkoMults[b]}', style: TextStyle(color: VColors.black, fontSize: gap * 0.24, fontWeight: FontWeight.w900)), textDirection: TextDirection.ltr)..layout();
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
      canvas.drawCircle(p, gap * 0.34, Paint()..color = VColors.gold.withValues(alpha: 0.22));
      canvas.drawCircle(p, gap * 0.2, Paint()..shader = RadialGradient(center: const Alignment(-0.3, -0.4), colors: const [VColors.white, VColor(0xFFFFD25A), VColor(0xFFB8860B)]).createShader(Rect.fromCircle(center: p, radius: gap * 0.2)));
    }
  }

  Color _bucketColor(double m) => m >= 10 ? const VColor(0xFFFF3D6E) : m >= 3 ? const VColor(0xFFFF8A1F) : m >= 1.5 ? const VColor(0xFFFFC23D) : m >= 1 ? const VColor(0xFF9BE15D) : const VColor(0xFF6FA8DC);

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
        msg = 'Wrong · lost ${fmt(bet)}';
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
          SizedBox(width: double.infinity, child: FilledButton(style: playStyle(VColors.green), onPressed: _start, child: const Text('Deal')))
        else
          Column(children: [
            Row(children: [
              Expanded(child: FilledButton(style: playStyle(const VColor(0xFF4FB8E8)), onPressed: _p(true) > 0 ? () => _guess(true) : null, child: Text('Higher ${(0.97 / math.max(0.01, _p(true))).toStringAsFixed(2)}×'))),
              const SizedBox(width: 8),
              Expanded(child: FilledButton(style: playStyle(VColors.red), onPressed: _p(false) > 0 ? () => _guess(false) : null, child: Text('Lower ${(0.97 / math.max(0.01, _p(false))).toStringAsFixed(2)}×'))),
            ]),
            const SizedBox(height: 8),
            SizedBox(width: double.infinity, child: FilledButton(style: playStyle(VColors.gold), onPressed: streak == 0 ? null : _cash, child: Text('Cash out ${mult.toStringAsFixed(2)}× · ${fmt((bet * mult).round())}'))),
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
        if (live) Text('Streak $streak · ${mult.toStringAsFixed(2)}×', style: VText.d(20, weight: FontWeight.w900, color: VColors.gold)),
        ResultLine(text: msg, win: win),
        Text('Equal cards lose. Each right guess multiplies your win; cash out any time.', textAlign: TextAlign.center, style: VText.b(12, color: VColors.white60)),
      ]),
    );
  }
}


// ---------------------------------------------------------------- 28.2 shared

/// Shakes its child for a moment when [trigger] changes (explosions).
class Shake extends StatefulWidget {
  const Shake({super.key, required this.trigger, required this.child});
  final int trigger;
  final Widget child;
  @override
  State<Shake> createState() => _ShakeState();
}

class _ShakeState extends State<Shake> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 500));
  @override
  void didUpdateWidget(Shake old) {
    super.didUpdateWidget(old);
    if (old.trigger != widget.trigger) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (context, child) {
          final t = _c.value;
          final a = (1 - t) * 10;
          return Transform.translate(offset: Offset(math.sin(t * 50) * a, math.cos(t * 43) * a * 0.6), child: child);
        },
        child: widget.child,
      );
}

/// An explosion: a flash, a shockwave and sparks, once.
class Boom extends StatefulWidget {
  const Boom({super.key, this.size = 160, this.color = const VColor(0xFFFF6A2A)});
  final double size;
  final Color color;
  @override
  State<Boom> createState() => _BoomState();
}

class _BoomState extends State<Boom> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 750))..forward();
  final _sparks = [for (var i = 0; i < 16; i++) (_r.nextDouble() * 2 * math.pi, 0.5 + _r.nextDouble() * 0.5)];
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: SizedBox.square(
          dimension: widget.size,
          child: AnimatedBuilder(animation: _c, builder: (context, _) => CustomPaint(painter: _BoomPainter(_c.value, widget.color, _sparks))),
        ),
      );
}

class _BoomPainter extends CustomPainter {
  _BoomPainter(this.t, this.color, this.sparks);
  final double t;
  final Color color;
  final List<(double, double)> sparks;
  @override
  void paint(Canvas canvas, Size size) {
    if (t >= 1) return;
    final c = size.center(Offset.zero), r = size.width / 2;
    final e = Curves.easeOutCubic.transform(t);
    canvas.drawCircle(c, r * (0.3 + 0.5 * e), Paint()..shader = RadialGradient(colors: [VColors.white.withValues(alpha: (1 - t)), color.withValues(alpha: 0.8 * (1 - t)), color.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: c, radius: r * (0.3 + 0.5 * e))));
    canvas.drawCircle(c, r * e, Paint()..style = PaintingStyle.stroke..strokeWidth = 4 * (1 - t) + 0.5..color = VColors.white.withValues(alpha: 0.8 * (1 - t)));
    for (final sp in sparks) {
      final d = r * sp.$2 * e;
      final p = c + Offset(math.cos(sp.$1), math.sin(sp.$1)) * d;
      canvas.drawLine(p, p - Offset(math.cos(sp.$1), math.sin(sp.$1)) * 10 * (1 - t), Paint()..color = const VColor(0xFFFFE08A).withValues(alpha: 1 - t)..strokeWidth = 2.5..strokeCap = StrokeCap.round);
    }
  }

  @override
  bool shouldRepaint(_BoomPainter o) => o.t != t;
}

/// A rising chime for each safe pick (1 to 6).
void safeChime(int n) => PackSfx.instance.play('chime${n.clamp(1, 6)}', 0.5);


class _MineTile extends StatelessWidget {
  const _MineTile({required this.open, required this.bomb, required this.show, required this.enabled, required this.onTap});
  final bool open, bomb, show, enabled;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final revealed = open || show;
    return GestureDetector(
      onTap: onTap,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: revealed ? 1 : 0),
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeOutBack,
        builder: (context, v, _) {
          final front = v >= 0.5;
          return Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.002)
              ..rotateY(v * math.pi),
            child: Transform(
              alignment: Alignment.center,
              transform: Matrix4.rotationY(front ? math.pi : 0),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  gradient: front
                      ? (bomb
                          ? LinearGradient(colors: open ? const [VColor(0xFFFF4655), VColor(0xFF7A0E1A)] : const [VColor(0xFF5A1E26), VColor(0xFF2A0E12)])
                          : const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [VColor(0xFF1F7A4E), VColor(0xFF0E3A26)]))
                      : LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: enabled ? const [VColor(0xFF3A4352), VColor(0xFF1B2029)] : const [VColor(0xFF2A303B), VColor(0xFF171B22)]),
                  border: Border.all(color: front ? (bomb ? const VColor(0xFFFF8A8A) : const VColor(0xFF6FFFB0)) : VColors.white.withValues(alpha: 0.12), width: front ? 1.5 : 1),
                  boxShadow: [
                    BoxShadow(color: const VShadow(0xFF000000).withValues(alpha: 0.5), blurRadius: 4, offset: const Offset(0, 3)),
                    if (front && !bomb) BoxShadow(color: const VColor(0xFF2FD18B).withValues(alpha: 0.45), blurRadius: 12),
                  ],
                ),
                child: front
                    ? Center(
                        child: bomb
                            ? const Icon(Icons.brightness_7, color: VColors.white, size: 30, shadows: [Shadow(color: VColors.black, blurRadius: 6)])
                            : const Icon(Icons.diamond, color: VColor(0xFF7CFFC1), size: 30, shadows: [Shadow(color: VColor(0xFF2FD18B), blurRadius: 12)]),
                      )
                    : Align(
                        alignment: const Alignment(-0.6, -0.6),
                        child: Container(width: 10, height: 4, decoration: BoxDecoration(color: VColors.white.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(2))),
                      ),
              ),
            ),
          );
        },
      ),
    );
  }
}
