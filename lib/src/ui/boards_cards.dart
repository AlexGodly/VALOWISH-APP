// VALOWISH 46.0: the card tables. Everyone else's cards show their back.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../engine/engine.dart' show fmt;
import '../games/board_match.dart';
import '../games/cards.dart';
import '../games/table_game.dart' show cardRank, cardSuit, kCardRanks;
import 'board_page.dart';
import 'boards_grid.dart';
import 'gambling_more.dart' show CardView, PCard, SuitMark;
import 'theme.dart';

/// Our cards in the look of the gambling tables.
Widget playCard(int c, double w, {bool hidden = false, bool selected = false, VoidCallback? onTap, bool deal = false, Key? key, bool dim = false}) => c == 52
    ? ZombieCard(w, key: key, selected: selected, onTap: onTap)
    : Opacity(opacity: dim ? 0.5 : 1, child: CardView(key: key ?? ValueKey('c$c$hidden'), card: PCard(cardRank(c) + 2, const [3, 2, 1, 0][cardSuit(c)]), hidden: hidden, width: w, selected: selected, onTap: onTap, deal: deal));

class ZombieCard extends StatelessWidget {
  const ZombieCard(this.w, {super.key, this.selected = false, this.onTap});
  final double w;
  final bool selected;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: w,
          height: w * 1.4,
          margin: const EdgeInsets.symmetric(horizontal: 3),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(w * 0.09), gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF7CB342), Color(0xFF2E5023)]), border: Border.all(color: const Color(0xFFCCE8A0), width: 1.5), boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 8, offset: Offset(0, 4))]),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(Icons.sentiment_very_dissatisfied, size: w * 0.6, color: const Color(0xFF142610)),
            FittedBox(child: Text('Zombie', style: VText.d(w * 0.24, weight: FontWeight.w900, color: const Color(0xFF142610)))),
          ]),
        ),
      );
}

/// The back of a card.
class CardBack extends StatelessWidget {
  const CardBack(this.w, {super.key, this.color = const Color(0xFFB3323E), this.onTap});
  final double w;
  final Color color;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: w,
          height: w * 1.4,
          decoration: BoxDecoration(color: const Color(0xFFF4EFE4), borderRadius: BorderRadius.circular(w * 0.1), boxShadow: const [BoxShadow(color: Color(0x77000000), blurRadius: 5, offset: Offset(0, 2))]),
          padding: EdgeInsets.all(w * 0.07),
          child: DecoratedBox(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(w * 0.05), gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [color, Color.lerp(color, Colors.black, 0.45)!])),
            child: Center(child: Text('V', style: VText.d(w * 0.5, weight: FontWeight.w900, color: Colors.white.withValues(alpha: 0.85)))),
          ),
        ),
      );
}

/// Cards next to each other, closer together when there are many.
class Fan extends StatelessWidget {
  const Fan(this.n, this.card, {super.key, this.w = 72, this.most = 1, this.height});
  final int n;
  final Widget Function(int i, double w) card;
  final double w;

  /// How much of a card shows at most, 1 is all of it.
  final double most;
  final double? height;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        if (n == 0) return SizedBox(height: height ?? w * 1.4);
        final full = w + 6, step = n < 2 ? 0.0 : math.min(full * most, (box.maxWidth - full - 4) / (n - 1));
        return SizedBox(
          width: full + step * (n - 1),
          height: (height ?? w * 1.4) + 16,
          child: Stack(clipBehavior: Clip.none, children: [for (var i = 0; i < n; i++) Positioned(left: i * step, top: 16, child: card(i, w))]),
        );
      });
}

double _cw(BuildContext context, {double phone = 58, double desk = 84}) {
  final s = MediaQuery.sizeOf(context);
  return s.height < 640 ? phone * 0.86 : s.width < 620 ? phone : desk;
}

/// The cloth all card games lie on.
class Felt extends StatelessWidget {
  const Felt({super.key, required this.child, this.color = const Color(0xFF14513C)});
  final Widget child;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.fromLTRB(10, 4, 10, 6),
        width: math.min(1040, MediaQuery.sizeOf(context).width - 20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          gradient: RadialGradient(radius: 0.95, colors: [Color.lerp(color, Colors.white, 0.1)!, color, Color.lerp(color, Colors.black, 0.5)!], stops: const [0, 0.5, 1]),
          border: Border.all(color: const Color(0xFF6B4A2C), width: 5),
          boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 22, offset: Offset(0, 10))],
        ),
        child: ClipRRect(borderRadius: BorderRadius.circular(20), child: child),
      );
}

/// Smaller when there isn't enough height.
class Shrink extends StatelessWidget {
  const Shrink({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, b) => FittedBox(fit: BoxFit.scaleDown, child: SizedBox(width: b.maxWidth, child: child)));
}

/// How many cards the others still hold.
class OtherHands extends StatelessWidget {
  const OtherHands(this.t, this.n, {super.key, this.extra, this.color = const Color(0xFFB3323E), this.onTap, this.lit = const {}});
  final BoardTable t;
  final int Function(int s) n;
  final String Function(int s)? extra;
  final Color color;
  final void Function(int s)? onTap;
  final Set<int> lit;
  @override
  Widget build(BuildContext context) {
    final phone = MediaQuery.sizeOf(context).width < 620, most = phone && t.names.length > 2 ? 2 : 8;
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
          child: Wrap(alignment: WrapAlignment.center, spacing: phone ? 6 : 12, runSpacing: 5, children: [
            for (var k = 1; k < t.names.length; k++)
              () {
                final s = (t.me + k) % t.names.length, c = n(s), on = lit.contains(s);
                return GestureDetector(
                  onTap: onTap == null ? null : () => onTap!(s),
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: phone ? 7 : 10, vertical: 5),
                    decoration: ShapeDecoration(color: on ? seatColor(s).withValues(alpha: 0.28) : const Color(0x33000000), shape: cutShape(cut: 8, side: BorderSide(color: on ? VColors.gold : seatColor(s).withValues(alpha: 0.6), width: on ? 2 : 1))),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      SizedBox(
                        width: 24.0 + math.min(most - 1, math.max(0, c - 1)) * 7,
                        height: 34,
                        child: Stack(children: [for (var i = 0; i < math.min(most, c); i++) Positioned(left: i * 7.0, child: CardBack(24, color: color))]),
                      ),
                      SizedBox(width: phone ? 6 : 8),
                      Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text(seatName(t, s), style: VText.b(13, weight: FontWeight.w800, color: seatColor(s))),
                        Text(extra?.call(s) ?? '$c card${c == 1 ? '' : 's'}', style: VText.b(12.5, color: Colors.white70)),
                      ]),
                    ]),
                  ),
                );
              }(),
          ]),
      );
  }
}

// ---------------------------------------------------------------- ocho

const _ocho = [Color(0xFFE5383B), Color(0xFF2F7FE8), Color(0xFF2FAF5B), Color(0xFFF2B705)];

class OchoCard extends StatelessWidget {
  const OchoCard(this.c, this.w, {super.key, this.onTap, this.dim = false, this.up = false});
  final int c;
  final double w;
  final VoidCallback? onTap;
  final bool dim, up;
  @override
  Widget build(BuildContext context) {
    final wild = Ocho.wild(c), col = wild ? const Color(0xFF1B1E25) : _ocho[c ~/ 13], v = Ocho.value(c);
    Widget face(double s, Color k) => c == 53
        ? Text('+4', style: VText.d(s, weight: FontWeight.w900, color: k))
        : c == 52
            ? Icon(Icons.palette, size: s, color: k)
            : switch (v) {
                10 => Icon(Icons.block, size: s, color: k),
                11 => Icon(Icons.sync, size: s, color: k),
                12 => Text('+2', style: VText.d(s, weight: FontWeight.w900, color: k)),
                _ => Text('$v', style: VText.d(s, weight: FontWeight.w900, color: k)),
              };
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        transform: Matrix4.translationValues(0, up ? -12 : 0, 0),
        width: w,
        height: w * 1.45,
        margin: const EdgeInsets.symmetric(horizontal: 3),
        padding: EdgeInsets.all(w * 0.065),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(w * 0.13), boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 7, offset: Offset(0, 3))]),
        foregroundDecoration: dim ? BoxDecoration(color: const Color(0x99101318), borderRadius: BorderRadius.circular(w * 0.13)) : null,
        child: DecoratedBox(
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(w * 0.08), gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.lerp(col, Colors.white, 0.16)!, col, Color.lerp(col, Colors.black, 0.22)!])),
          child: Stack(children: [
            Center(
              child: Transform.rotate(
                angle: -0.45,
                child: Container(
                  width: w * 0.52,
                  height: w * 0.98,
                  decoration: BoxDecoration(borderRadius: BorderRadius.all(Radius.elliptical(w * 0.3, w * 0.52)), color: wild ? null : Colors.white, gradient: wild ? const SweepGradient(colors: [Color(0xFFE5383B), Color(0xFFE5383B), Color(0xFF2F7FE8), Color(0xFF2F7FE8), Color(0xFF2FAF5B), Color(0xFF2FAF5B), Color(0xFFF2B705), Color(0xFFF2B705)], stops: [0, 0.25, 0.25, 0.5, 0.5, 0.75, 0.75, 1]) : null),
                ),
              ),
            ),
            Center(child: face(w * 0.56, wild ? Colors.white : col)),
            Positioned(left: w * 0.05, top: w * 0.03, child: face(w * 0.24, Colors.white)),
          ]),
        ),
      ),
    );
  }
}

class OchoView extends StatelessWidget {
  const OchoView(this.t, {super.key});
  final BoardTable t;

  Future<void> _wild(BuildContext context, int c) async {
    final k = await showDialog<int>(
      context: context,
      builder: (x) => Dialog(
        backgroundColor: VColors.panel,
        shape: cutShape(cut: 14, side: const BorderSide(color: VColors.gold)),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Which colour?', style: VText.d(24, weight: FontWeight.w900)),
            const SizedBox(height: 14),
            Row(mainAxisSize: MainAxisSize.min, children: [for (var i = 0; i < 4; i++) Padding(padding: const EdgeInsets.all(5), child: Material(color: _ocho[i], shape: cutShape(cut: 9), clipBehavior: Clip.antiAlias, child: InkWell(onTap: () => Navigator.pop(x, i), child: const SizedBox(width: 56, height: 56))))]),
          ]),
        ),
      ),
    );
    if (k != null) t.play('c$c:$k');
  }

  @override
  Widget build(BuildContext context) {
    final g = t.g! as Ocho, me = t.me, mine = t.myTurn, can = mine ? g.moves(me) : const <String>[], w = _cw(context);
    final hand = [...g.hands[me]]..sort();
    bool ok(int c) => can.any((m) => m == 'c$c' || m.startsWith('c$c:')) && (!g.drew || c == g.hands[me].last);
    return Column(children: [
      TableNote(t, mine: g.drew ? 'Play the card you drew, or pass' : can.length == 1 ? 'Nothing fits: draw a card' : 'Your turn'),
      OtherHands(t, (s) => g.hands[s].length, color: const Color(0xFF22262F)),
      Expanded(
        child: Felt(
          color: Color.lerp(const Color(0xFF1C222C), _ocho[g.color.clamp(0, 3)], 0.35)!,
          child: Center(
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Stack(clipBehavior: Clip.none, children: [Positioned(left: 4, top: 4, child: CardBack(w * 1.15, color: const Color(0xFF22262F))), CardBack(w * 1.15, color: const Color(0xFF22262F), onTap: can.contains('draw') ? () => t.play('draw') : null)]),
              SizedBox(width: w * 0.5),
              PopIn(key: ValueKey('p${g.pile.length} ${g.pile.last}'), child: OchoCard(g.pile.last, w * 1.3)),
              SizedBox(width: w * 0.4),
              Column(mainAxisSize: MainAxisSize.min, children: [
                Container(width: 34, height: 34, decoration: BoxDecoration(color: _ocho[g.color.clamp(0, 3)], shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2.5))),
                const SizedBox(height: 10),
                if (t.names.length > 2) Icon(g.dir > 0 ? Icons.rotate_right : Icons.rotate_left, size: 30, color: Colors.white70),
              ]),
            ]),
          ),
        ),
      ),
      TableActions([
        if (can.contains('draw')) tableButton('Draw a card', () => t.play('draw'), main: can.length == 1, icon: Icons.add),
        if (can.contains('pass')) tableButton('Pass', () => t.play('pass'), icon: Icons.skip_next),
      ]),
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
        child: Fan(hand.length, (i, w) {
          final c = hand[i], o = ok(c);
          return OchoCard(c, w, dim: mine && !o, up: o, onTap: o ? () => Ocho.wild(c) ? _wild(context, c) : t.play('c$c') : null);
        }, w: w, height: w * 1.45),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- hold'em

class HoldemView extends StatefulWidget {
  const HoldemView(this.t, {super.key});
  final BoardTable t;
  @override
  State<HoldemView> createState() => _HoldemViewState();
}

class _HoldemViewState extends State<HoldemView> {
  double to = 0;
  @override
  Widget build(BuildContext context) {
    final t = widget.t, g = t.g! as Holdem, me = t.me, mine = t.myTurn, can = mine ? g.moves(me) : const <String>[], w = _cw(context, desk: 78, phone: 52);
    final all = g.bets[me] + g.chips[me], low = math.min(all, g.minRaise), raise = can.any((m) => m.startsWith('raise')), owe = g.top - g.bets[me], n = t.names.length;
    final v = to.clamp(low.toDouble(), math.max(low, all).toDouble());
    final last = g.result.isNotEmpty;
    Widget seat(int s) {
      final out = g.chips[s] == 0 && g.put[s] == 0, showing = last && g.shown.length == n && g.shown[s].length == 2;
      return Container(
        margin: const EdgeInsets.all(3),
        padding: const EdgeInsets.fromLTRB(8, 5, 8, 5),
        width: 138,
        decoration: ShapeDecoration(color: g.turn == s && !g.over ? seatColor(s).withValues(alpha: 0.3) : const Color(0x55000000), shape: cutShape(cut: 8, side: BorderSide(color: g.turn == s && !g.over ? seatColor(s) : Colors.white24, width: g.turn == s ? 1.8 : 1))),
        child: Opacity(
          opacity: out || (!last && g.folded[s]) ? 0.45 : 1,
          child: Row(children: [
            SizedBox(
              width: 46,
              height: 44,
              child: out
                  ? const Icon(Icons.close, color: Colors.white38)
                  : Stack(children: [
                      for (var i = 0; i < 2; i++) Positioned(left: i * 17.0, child: showing ? miniCard(g.shown[s][i]) : const CardBack(28)),
                    ]),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text('${seatName(t, s)}${g.dealer == s ? ' (D)' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12.5, weight: FontWeight.w800, color: seatColor(s))),
                Text(out ? 'Out' : g.folded[s] && !last ? 'Folded' : g.bets[s] > 0 ? 'Bets ${fmt(g.bets[s])}' : fmt(g.chips[s]), maxLines: 1, style: VText.b(12.5, color: Colors.white70)),
              ]),
            ),
          ]),
        ),
      );
    }

    final board = last && g.shownBoard.isNotEmpty && g.board.isEmpty ? g.shownBoard : g.board;
    final hand = g.hands[me], name = hand.length == 2 && g.board.isNotEmpty ? pokerName([...hand, ...g.board]) : '';
    return Column(children: [
      TableNote(t, mine: owe > 0 ? 'Your turn: ${fmt(owe)} to call' : 'Your turn'),
      Expanded(
        child: Felt(
          child: Shrink(child: Column(mainAxisSize: MainAxisSize.min, children: [
            const SizedBox(height: 6),
            Wrap(alignment: WrapAlignment.center, children: [for (var k = 1; k < n; k++) seat((me + k) % n)]),
            const SizedBox(height: 10),
            Text('Pot ${fmt(g.pot)}', style: VText.d(28, weight: FontWeight.w900, color: VColors.gold)),
            Text('Hand ${g.hand} of 40, blinds ${g.small} and ${g.small * 2}', style: VText.b(12.5, color: Colors.white70)),
            const SizedBox(height: 10),
            SizedBox(
              height: w * 1.4 + 4,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (var i = 0; i < 5; i++)
                  i < board.length
                      ? playCard(board[i], w, deal: true, key: ValueKey('b${g.hand}$i${board[i]}'))
                      : Container(width: w, height: w * 1.4, margin: const EdgeInsets.symmetric(horizontal: 3), decoration: BoxDecoration(borderRadius: BorderRadius.circular(w * 0.09), border: Border.all(color: Colors.white24, width: 1.5))),
              ]),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 40,
              child: last
                  ? Text(g.result.map((r) => '${seatName(t, r.$1)} ${r.$1 == me ? 'get' : 'gets'} ${fmt(r.$2)}${r.$3.isEmpty ? '' : ' with ${r.$3.toLowerCase()}'}').join('. '), textAlign: TextAlign.center, maxLines: 2, style: VText.b(14.5, weight: FontWeight.w800, color: VColors.gold))
                  : null,
            ),
          ])),
        ),
      ),
      SizedBox(
        height: w * 1.4 + 10,
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (final c in hand) Opacity(opacity: g.folded[me] ? 0.4 : 1, child: playCard(c, w, deal: true, key: ValueKey('h${g.hand}$c'))),
          const SizedBox(width: 12),
          Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${fmt(g.chips[me])} chips', style: VText.d(23, weight: FontWeight.w900, color: VColors.gold)),
            if (name.isNotEmpty) Text(name, style: VText.b(14, weight: FontWeight.w700)),
            if (g.bets[me] > 0) Text('You bet ${fmt(g.bets[me])}', style: VText.b(13, color: VColors.white70)),
          ]),
        ]),
      ),
      if (raise)
        ConstrainedBox(constraints: const BoxConstraints(maxWidth: 620), child: Row(children: [
          const SizedBox(width: 14),
          Expanded(child: Slider(value: v, min: low.toDouble(), max: math.max(low, all).toDouble(), divisions: all > low ? math.max(1, (all - low) ~/ 10) : null, onChanged: all > low ? (x) => setState(() => to = x) : null)),
          SizedBox(width: 84, child: Text(v.round() >= all ? 'All in' : fmt(v.round()), style: VText.d(21, weight: FontWeight.w900, color: VColors.gold))),
        ])),
      TableActions([
        if (can.contains('fold')) tableButton('Fold', () => t.play('fold'), main: false, icon: Icons.close),
        tableButton(owe > 0 ? 'Call ${fmt(math.min(owe, g.chips[me]))}' : 'Check', mine ? () => t.play('call') : null, icon: Icons.check),
        if (raise) tableButton(v.round() >= all ? 'All in' : 'Raise', () => t.play('raise:${v.round() >= all ? all : v.round()}'), icon: Icons.trending_up, color: VColors.red),
      ]),
    ]);
  }

}

/// A card as small as it can still be read.
Widget miniCard(int c) => Container(
        width: 28,
        height: 40,
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(3), border: Border.all(color: const Color(0x66000000))),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text(kCardRanks[cardRank(c)], style: VText.d(16, weight: FontWeight.w900, color: cardSuit(c) == 1 || cardSuit(c) == 2 ? const Color(0xFFD02B35) : const Color(0xFF14171D))),
          SuitMark(const [3, 2, 1, 0][cardSuit(c)], 13, cardSuit(c) == 1 || cardSuit(c) == 2 ? const Color(0xFFD02B35) : const Color(0xFF14171D)),
        ]),
      );

// ---------------------------------------------------------------- gin rummy

class GinView extends StatefulWidget {
  const GinView(this.t, {super.key});
  final BoardTable t;
  @override
  State<GinView> createState() => _GinViewState();
}

class _GinViewState extends State<GinView> {
  int picked = -1;
  @override
  Widget build(BuildContext context) {
    final t = widget.t, g = t.g! as GinRummy, me = t.me, mine = t.myTurn, can = mine ? g.moves(me) : const <String>[], w = _cw(context);
    final (points, melds) = bestMelds(g.hands[me]);
    final inMeld = {for (final m in melds) ...m}, hand = [for (final m in melds) ...m, ...(g.hands[me].where((c) => !inMeld.contains(c)).toList()..sort(byRank))];
    if (!hand.contains(picked)) picked = -1;
    return Column(children: [
      TableNote(t, mine: g.drew ? 'Your turn: pick a card to put down' : 'Your turn: take a card'),
      OtherHands(t, (s) => g.hands[s].length),
      Expanded(
        child: Felt(
          child: Center(
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Column(mainAxisSize: MainAxisSize.min, children: [CardBack(w * 1.15, onTap: can.contains('deck') ? () => t.play('deck') : null), const SizedBox(height: 6), Text('${g.deck.length} left', style: VText.b(13, color: Colors.white70))]),
              SizedBox(width: w * 0.5),
              Column(mainAxisSize: MainAxisSize.min, children: [
                g.pile.isEmpty ? SizedBox(width: w * 1.15, height: w * 1.6) : playCard(g.pile.last, w * 1.15, key: ValueKey('p${g.pile.last}'), onTap: can.contains('pile') ? () => t.play('pile') : null),
                const SizedBox(height: 6),
                Text('The pile', style: VText.b(13, color: Colors.white70)),
              ]),
            ]),
          ),
        ),
      ),
      Text(points == 0 ? 'Everything is in a group' : '$points points outside your groups', style: VText.b(14, weight: FontWeight.w700, color: points <= 10 ? VColors.gold : VColors.white70)),
      TableActions([
        if (can.contains('deck')) tableButton('From the deck', () => t.play('deck'), icon: Icons.layers_outlined),
        if (can.contains('pile')) tableButton('From the pile', () => t.play('pile'), main: false, icon: Icons.filter_none),
        if (g.drew) tableButton('Put it down', can.contains('c$picked') ? () => t.play('c$picked') : null, icon: Icons.arrow_upward),
        if (g.drew && can.contains('k$picked')) tableButton(bestMelds([...g.hands[me]]..remove(picked)).$1 == 0 ? 'Gin!' : 'Knock', () => t.play('k$picked'), color: VColors.red, icon: Icons.front_hand),
      ]),
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
        child: Fan(hand.length, (i, w) => playCard(hand[i], w, selected: hand[i] == picked, dim: g.drew && inMeld.contains(hand[i]) && hand[i] != picked, onTap: mine && g.drew ? () => setState(() => picked = hand[i] == picked ? -1 : hand[i]) : null), w: w),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- go fish

class GoFishView extends StatefulWidget {
  const GoFishView(this.t, {super.key});
  final BoardTable t;
  @override
  State<GoFishView> createState() => _GoFishViewState();
}

class _GoFishViewState extends State<GoFishView> {
  int who = -1;
  @override
  Widget build(BuildContext context) {
    final t = widget.t, g = t.g! as GoFish, me = t.me, mine = t.myTurn, can = mine ? g.moves(me) : const <String>[], w = _cw(context), n = t.names.length;
    final ask = {for (final m in can) if (m[0] == 'a') int.parse(m.substring(1).split(':')[0])};
    if (!ask.contains(who)) who = ask.length == 1 ? ask.first : -1;
    final hand = [...g.hands[me]]..sort(byRank);
    return Column(children: [
      TableNote(t, mine: can.contains('draw') ? 'No cards: draw one' : who < 0 ? 'Who do you ask?' : 'Tap the rank you want from ${seatName(t, who)}'),
      OtherHands(t, (s) => g.hands[s].length, lit: {who}, onTap: mine ? (s) => ask.contains(s) ? setState(() => who = s) : null : null),
      Expanded(
        child: Felt(
          color: const Color(0xFF14486B),
          child: Shrink(child: Column(mainAxisSize: MainAxisSize.min, children: [
            CardBack(w, onTap: can.contains('draw') ? () => t.play('draw') : null, color: const Color(0xFF2F7FE8)),
            const SizedBox(height: 6),
            Text('${g.deck.length} in the pond', style: VText.b(13.5, color: Colors.white70)),
            const SizedBox(height: 12),
            for (var s = 0; s < n; s++)
              if (g.books[s].isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Text('${seatName(t, s)}: ${g.books[s].map((k) => kCardRanks[k]).join('  ')}', style: VText.d(20, weight: FontWeight.w900, color: seatColor(s))),
                ),
          ])),
        ),
      ),
      TableActions([if (can.contains('draw')) tableButton('Draw', () => t.play('draw'), icon: Icons.add)], height: 10),
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
        child: Fan(hand.length, (i, w) => playCard(hand[i], w, dim: mine && who < 0, onTap: mine && who >= 0 ? () => t.play('a$who:${cardRank(hand[i])}') : null), w: w),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- hearts and spades

class TrickView extends StatefulWidget {
  const TrickView(this.t, {super.key});
  final BoardTable t;
  @override
  State<TrickView> createState() => _TrickViewState();
}

class _TrickViewState extends State<TrickView> {
  final give = <int>{};
  int bid = 3;
  @override
  Widget build(BuildContext context) {
    final t = widget.t, g = t.g! as TrickGame, me = t.me, mine = t.myTurn, w = _cw(context);
    final hearts = g is Hearts ? g : null, spades = g is Spades ? g : null;
    final passing = hearts?.passing != null, bidding = spades?.bidding ?? false;
    final ok = mine && !passing && !bidding ? g.playable(me).toSet() : const <int>{};
    // Red and black in turn.
    int key(int c) => const [0, 1, 3, 2][cardSuit(c)] * 13 + cardRank(c);
    final hand = [...g.hands[me]]..sort((a, b) => key(a).compareTo(key(b)));
    give.removeWhere((c) => !hand.contains(c));
    // A full trick stays until the next card.
    final show = g.trick.isNotEmpty ? g.trick : g.before;
    Widget spot(int k) {
      final s = (me + k) % 4, c = show[s];
      return Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(width: w + 8, height: w * 1.4, child: c == null ? Container(margin: const EdgeInsets.symmetric(horizontal: 4), decoration: BoxDecoration(borderRadius: BorderRadius.circular(w * 0.09), border: Border.all(color: Colors.white24, width: 1.5))) : PopIn(key: ValueKey('t$s$c'), child: playCard(c, w, dim: g.trick.isEmpty && g.beforeWon != s))),
        Text(seatName(t, s), style: VText.b(12.5, weight: FontWeight.w800, color: seatColor(s))),
      ]);
    }

    String line(int s) => hearts != null ? '${hearts.total[s]} points, ${hearts.points[s]} now' : '${spades!.took[s]} of ${spades.bids[s] < 0 ? '?' : spades.bids[s]} tricks';
    return Column(children: [
      TableNote(t,
          mine: passing
              ? 'Pick three cards to give away'
              : bidding
                  ? 'How many tricks will you take?'
                  : g.trick.isEmpty
                      ? 'Your turn: lead a card'
                      : 'Your turn'),
      OtherHands(t, (s) => g.hands[s].length, extra: line),
      Expanded(
        child: Felt(
          child: Center(
            child: FittedBox(
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(children: [
                  spot(2),
                  Row(children: [spot(1), SizedBox(width: w * 1.5), spot(3)]),
                  spot(0),
                ]),
              ),
            ),
          ),
        ),
      ),
      Text(hearts != null ? 'You: ${line(me)}' : 'You: ${line(me)}. Your team ${spades!.total[me % 2]}, them ${spades.total[1 - me % 2]}', style: VText.b(14, weight: FontWeight.w700, color: VColors.white70)),
      if (mine && passing) TableActions([tableButton('Give them away', give.length == 3 ? () => t.play('p${give.join(',')}') : null, icon: Icons.redo)]),
      if (mine && bidding)
        TableActions([
          IconButton(tooltip: 'One less', onPressed: bid > 0 ? () => setState(() => bid--) : null, icon: const Icon(Icons.remove)),
          Text(bid == 0 ? 'Nil' : '$bid', style: VText.d(34, weight: FontWeight.w900, color: VColors.gold)),
          IconButton(tooltip: 'One more', onPressed: bid < 13 ? () => setState(() => bid++) : null, icon: const Icon(Icons.add)),
          tableButton('Say it', () => t.play('b$bid'), icon: Icons.check),
        ]),
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
        child: Fan(
            hand.length,
            (i, w) => playCard(hand[i], w,
                selected: give.contains(hand[i]),
                dim: mine && !passing && !bidding && !ok.contains(hand[i]),
                onTap: !mine
                    ? null
                    : passing
                        ? () => setState(() => give.contains(hand[i]) ? give.remove(hand[i]) : give.length < 3 ? give.add(hand[i]) : null)
                        : ok.contains(hand[i])
                            ? () => t.play('c${hand[i]}')
                            : null),
            w: w),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- cribbage

class CribbageView extends StatefulWidget {
  const CribbageView(this.t, {super.key});
  final BoardTable t;
  @override
  State<CribbageView> createState() => _CribbageViewState();
}

class _CribbageViewState extends State<CribbageView> {
  final give = <int>{};
  @override
  Widget build(BuildContext context) {
    final t = widget.t, g = t.g! as Cribbage, me = t.me, mine = t.myTurn, can = mine ? g.moves(me) : const <String>[], w = _cw(context), laying = g.up < 0;
    final hand = [...g.hands[me]]..sort(byRank);
    give.removeWhere((c) => !hand.contains(c));
    Widget track(int s) => Row(children: [
          SizedBox(width: 74, child: Text(seatName(t, s), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, weight: FontWeight.w800, color: seatColor(s)))),
          Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(4), child: TweenAnimationBuilder<double>(tween: Tween(end: (g.total[s] / g.goal).clamp(0.0, 1.0)), duration: const Duration(milliseconds: 500), builder: (_, v, __) => LinearProgressIndicator(value: v, minHeight: 9, color: seatColor(s), backgroundColor: const Color(0x55000000))))),
          SizedBox(width: 44, child: Text('${g.total[s]}', textAlign: TextAlign.right, style: VText.d(20, weight: FontWeight.w900))),
        ]);
    return Column(children: [
      TableNote(t, mine: laying ? 'Two cards for ${g.dealer == me ? 'your' : 'their'} crib' : can.contains('go') ? 'No card fits under 31' : 'Your turn'),
      OtherHands(t, (s) => g.hands[s].length),
      Expanded(
        child: Felt(
          color: const Color(0xFF3A4A1E),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(children: [
              track(me),
              const SizedBox(height: 5),
              track(1 - me),
              Expanded(
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  laying ? CardBack(w) : playCard(g.up, w),
                  const SizedBox(width: 18),
                  SizedBox(
                    width: math.min(420, MediaQuery.sizeOf(context).width - w - 90),
                    child: g.line.isEmpty && g.counted.isNotEmpty
                        ? SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [for (final c in g.counted.map((c) => c.split(':'))) Text('${seatName(t, int.parse(c[0]))}, ${c[1]}: ${c[2]}', style: VText.b(14.5, weight: FontWeight.w700, color: seatColor(int.parse(c[0]))))]))
                        : Shrink(child: Column(mainAxisSize: MainAxisSize.min, children: [
                            Fan(g.line.length, (i, w) => playCard(g.line[i], w), w: w * 0.9, most: 0.5),
                            if (!laying) Text('${g.count}', style: VText.d(34, weight: FontWeight.w900, color: VColors.gold)),
                          ])),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      ),
      TableActions([
        if (mine && laying) tableButton('Into the crib', give.length == 2 && can.any((m) => m == 'd${give.first},${give.last}' || m == 'd${give.last},${give.first}') ? () => t.play('d${give.join(',')}') : null, icon: Icons.archive_outlined),
        if (can.contains('go')) tableButton('Go', () => t.play('go'), icon: Icons.skip_next),
      ]),
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
        child: Fan(
            hand.length,
            (i, w) => playCard(hand[i], w,
                selected: give.contains(hand[i]),
                dim: mine && !laying && !can.contains('c${hand[i]}'),
                onTap: !mine
                    ? null
                    : laying
                        ? () => setState(() => give.contains(hand[i]) ? give.remove(hand[i]) : give.length < 2 ? give.add(hand[i]) : null)
                        : can.contains('c${hand[i]}')
                            ? () => t.play('c${hand[i]}')
                            : null),
            w: w),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- truco

class TrucoCard extends StatelessWidget {
  const TrucoCard(this.c, this.w, {super.key, this.onTap});
  final int c;
  final double w;
  final VoidCallback? onTap;
  static const _c = [Color(0xFF2F6FD0), Color(0xFF2E8B45), Color(0xFFC93A3A), Color(0xFFD9961A)], _n = ['Swords', 'Clubs', 'Cups', 'Coins'];
  @override
  Widget build(BuildContext context) {
    final s = c ~/ 10, n = Truco.faces[c % 10], col = _c[s];
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: w,
        height: w * 1.5,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        padding: EdgeInsets.all(w * 0.07),
        decoration: BoxDecoration(color: const Color(0xFFFBF6EA), borderRadius: BorderRadius.circular(w * 0.1), border: Border.all(color: col, width: 2), boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 7, offset: Offset(0, 3))]),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$n', style: VText.d(w * 0.36, weight: FontWeight.w900, color: const Color(0xFF1A1D22))),
          Expanded(child: Center(child: CustomPaint(size: Size.square(w * 0.56), painter: _SuitPaint(s, col)))),
          Align(alignment: Alignment.centerRight, child: FittedBox(child: Text(_n[s], style: VText.b(math.max(12, w * 0.16), weight: FontWeight.w800, color: col)))),
        ]),
      ),
    );
  }
}

class _SuitPaint extends CustomPainter {
  _SuitPaint(this.s, this.c);
  final int s;
  final Color c;
  @override
  void paint(Canvas k, Size z) {
    k.scale(z.width / 100);
    final p = Paint()..color = c, d = Paint()..color = Color.lerp(c, Colors.black, 0.4)!;
    switch (s) {
      case 0:
        k.drawPath(
            Path()
              ..moveTo(50, 2)
              ..lineTo(59, 16)
              ..lineTo(56, 68)
              ..lineTo(44, 68)
              ..lineTo(41, 16)
              ..close(),
            p);
        k.drawRRect(RRect.fromLTRBR(24, 66, 76, 75, const Radius.circular(4)), d);
        k.drawRRect(RRect.fromLTRBR(45, 75, 55, 94, const Radius.circular(3)), d);
        k.drawCircle(const Offset(50, 95), 5, p);
      case 1:
        k.drawPath(
            Path()
              ..moveTo(62, 4)
              ..cubicTo(82, 6, 82, 30, 70, 44)
              ..lineTo(50, 92)
              ..cubicTo(47, 99, 36, 96, 38, 88)
              ..lineTo(46, 40)
              ..cubicTo(42, 20, 48, 3, 62, 4)
              ..close(),
            p);
        for (final o in const [Offset(62, 20), Offset(58, 40), Offset(51, 60)]) {
          k.drawCircle(o, 5, d);
        }
      case 2:
        k.drawPath(
            Path()
              ..moveTo(20, 10)
              ..lineTo(80, 10)
              ..cubicTo(80, 44, 68, 58, 56, 60)
              ..lineTo(56, 80)
              ..lineTo(74, 92)
              ..lineTo(26, 92)
              ..lineTo(44, 80)
              ..lineTo(44, 60)
              ..cubicTo(32, 58, 20, 44, 20, 10)
              ..close(),
            p);
        k.drawOval(const Rect.fromLTRB(20, 4, 80, 17), d);
      default:
        k.drawCircle(const Offset(50, 50), 44, p);
        k.drawCircle(const Offset(50, 50), 33, d);
        k.drawCircle(const Offset(50, 50), 27, p);
        k.drawPath(
            Path()
              ..moveTo(50, 30)
              ..lineTo(56, 44)
              ..lineTo(70, 50)
              ..lineTo(56, 56)
              ..lineTo(50, 70)
              ..lineTo(44, 56)
              ..lineTo(30, 50)
              ..lineTo(44, 44)
              ..close(),
            d);
    }
  }

  @override
  bool shouldRepaint(_SuitPaint o) => o.s != s;
}

class TrucoView extends StatelessWidget {
  const TrucoView(this.t, {super.key});
  final BoardTable t;
  @override
  Widget build(BuildContext context) {
    final g = t.g! as Truco, me = t.me, mine = t.myTurn, can = mine ? g.moves(me) : const <String>[], w = _cw(context, phone: 66, desk: 88), n = t.names.length, show = g.trick.isNotEmpty ? g.trick : g.before, my = g.team(me);
    return Column(children: [
      TableNote(t, mine: g.asking ? 'They raise: do you want it?' : 'Your turn'),
      OtherHands(t, (s) => g.hands[s].length, color: const Color(0xFF2E6B3C), extra: n == 4 ? (s) => g.team(s) == my ? 'With you' : 'Against you' : null),
      Expanded(
        child: Felt(
          color: const Color(0xFF5B2A22),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text('${n == 4 ? 'Us' : 'You'} ${g.total[my]}, ${n == 4 ? 'them' : seatName(t, 1 - me)} ${g.total[1 - my]}', style: VText.d(26, weight: FontWeight.w900, color: VColors.gold)),
            Text('This hand is worth ${g.stake}. First to ${g.goal}', style: VText.b(13.5, color: Colors.white70)),
            const SizedBox(height: 8),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (var i = 0; i < 3; i++) Padding(padding: const EdgeInsets.all(3), child: Icon(i >= g.won.length ? Icons.circle_outlined : g.won[i] < 0 ? Icons.remove_circle : g.won[i] == my ? Icons.check_circle : Icons.cancel, size: 21, color: i >= g.won.length ? Colors.white38 : g.won[i] < 0 ? VColors.amber : g.won[i] == my ? VColors.green : VColors.red)),
            ]),
            const SizedBox(height: 8),
            Flexible(
              child: FittedBox(
                child: Row(children: [
                  for (var k = 0; k < n; k++)
                    () {
                      final s = (me + k) % n, c = show[s];
                      return Padding(
                        padding: const EdgeInsets.all(4),
                        child: Column(children: [
                          SizedBox(width: w + 8, height: w * 1.5, child: c == null ? null : PopIn(key: ValueKey('t$s$c'), child: TrucoCard(c, w))),
                          const SizedBox(height: 4),
                          Text(seatName(t, s), style: VText.b(13, weight: FontWeight.w800, color: seatColor(s))),
                        ]),
                      );
                    }(),
                ]),
              ),
            ),
          ]),
        ),
      ),
      TableActions([
        if (can.contains('yes')) tableButton('I want it', () => t.play('yes'), icon: Icons.check),
        if (can.contains('no')) tableButton('No', () => t.play('no'), main: false),
        if (can.contains('truco')) tableButton('${g.asking ? const ['Retruco', 'Vale cuatro', 'Vale cuatro'][(g.stake - 1).clamp(0, 2)] : g.nextRaise}!', () => t.play('truco'), color: VColors.red, icon: Icons.campaign),
        if (can.contains('fold')) tableButton('Give up the hand', () => t.play('fold'), main: false),
      ]),
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 14),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [for (final c in g.hands[me]) Opacity(opacity: can.contains('c$c') || !mine ? 1 : 0.5, child: TrucoCard(c, w, onTap: can.contains('c$c') ? () => t.play('c$c') : null))]),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- big two

class BigTwoView extends StatefulWidget {
  const BigTwoView(this.t, {super.key});
  final BoardTable t;
  @override
  State<BigTwoView> createState() => _BigTwoViewState();
}

class _BigTwoViewState extends State<BigTwoView> {
  final pick = <int>{};
  @override
  Widget build(BuildContext context) {
    final t = widget.t, g = t.g! as BigTwo, me = t.me, mine = t.myTurn, w = _cw(context);
    final hand = [...g.hands[me]]..sort((a, b) => BigTwo.power(a).compareTo(BigTwo.power(b)));
    pick.removeWhere((c) => !hand.contains(c));
    final l = pick.toList(), ok = mine && l.isNotEmpty && g.beats(l), can = mine && g.table.isNotEmpty;
    return Column(children: [
      TableNote(t, mine: g.table.isEmpty ? 'Your turn: play what you like' : 'Beat it with ${g.table.length} card${g.table.length == 1 ? '' : 's'}, or pass'),
      OtherHands(t, (s) => g.hands[s].length),
      Expanded(
        child: Felt(
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text('Round ${math.min(BigTwo.rounds, g.round + 1)} of ${BigTwo.rounds}', style: VText.b(13.5, color: Colors.white70)),
            const SizedBox(height: 8),
            if (g.table.isEmpty)
              Text('The table is free', style: VText.b(15, color: Colors.white70))
            else ...[
              PopIn(key: ValueKey('${g.table}'), child: FittedBox(child: Row(children: [for (final c in g.table) playCard(c, w)]))),
              const SizedBox(height: 6),
              Text(seatName(t, g.tableBy), style: VText.b(14, weight: FontWeight.w800, color: seatColor(g.tableBy))),
            ],
          ]),
        ),
      ),
      TableActions([
        tableButton('Pass', can ? () => t.play('pass') : null, main: false, icon: Icons.skip_next),
        tableButton('Play', ok ? () => t.play('p${l.join(',')}') : null, icon: Icons.arrow_upward),
      ]),
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
        child: Fan(hand.length, (i, w) => playCard(hand[i], w, selected: pick.contains(hand[i]), onTap: () => setState(() => pick.contains(hand[i]) ? pick.remove(hand[i]) : pick.add(hand[i]))), w: w),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- bluff

class BluffView extends StatefulWidget {
  const BluffView(this.t, {super.key});
  final BoardTable t;
  @override
  State<BluffView> createState() => _BluffViewState();
}

class _BluffViewState extends State<BluffView> {
  final pick = <int>{};
  @override
  Widget build(BuildContext context) {
    final t = widget.t, g = t.g! as Bluff, me = t.me, mine = t.myTurn, w = _cw(context);
    final hand = [...g.hands[me]]..sort(byRank), rank = kCardRanks[g.rank];
    pick.removeWhere((c) => !hand.contains(c));
    final called = g.called;
    return Column(children: [
      TableNote(t, mine: g.asking ? 'Do you believe ${seatName(t, g.by)}?' : 'Your turn: put down ${rank}s. Or say so'),
      OtherHands(t, (s) => g.hands[s].length),
      Expanded(
        child: Felt(
          color: const Color(0xFF3B1F4D),
          child: Shrink(child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (called != null) ...[
              Text('${seatName(t, called.$1)} called ${seatName(t, called.$2)}. ${g.note}', textAlign: TextAlign.center, style: VText.b(15, weight: FontWeight.w800, color: VColors.gold)),
              const SizedBox(height: 6),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [for (final c in called.$3) Padding(padding: const EdgeInsets.all(3), child: miniCard(c))]),
              const SizedBox(height: 10),
            ],
            SizedBox(
              width: w * 2.4,
              height: w * 1.7,
              child: Stack(children: [for (var i = 0; i < math.min(14, g.pile.length); i++) Positioned(left: w * 0.7 + math.sin(i * 2.1) * w * 0.35, top: w * 0.1 + math.cos(i * 1.7) * w * 0.1, child: Transform.rotate(angle: math.sin(i * 3.3) * 0.5, child: CardBack(w * 0.9)))]),
            ),
            Text('${g.pile.length} in the pile', style: VText.b(13.5, color: Colors.white70)),
            if (g.asking) Padding(padding: const EdgeInsets.only(top: 6), child: Text('${seatName(t, g.by)} ${g.by == me ? 'say' : 'says'}: ${g.lastCards.length} × $rank', style: VText.d(28, weight: FontWeight.w900))),
          ])),
        ),
      ),
      TableActions([
        if (mine && g.asking) ...[
          tableButton('That\'s a lie!', () => t.play('call'), color: VColors.red, icon: Icons.front_hand),
          tableButton('I believe it', () => t.play('ok'), main: false),
        ] else if (mine)
          tableButton(pick.isEmpty ? 'Pick one to four cards' : 'Put down ${pick.length} as $rank', pick.isNotEmpty && pick.length < 5 ? () => t.play('p${pick.join(',')}') : null, icon: Icons.arrow_upward),
      ]),
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
        child: Fan(hand.length, (i, w) => playCard(hand[i], w, selected: pick.contains(hand[i]), onTap: () => setState(() => pick.contains(hand[i]) ? pick.remove(hand[i]) : pick.length < 4 ? pick.add(hand[i]) : null)), w: w),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- old zombie

class ZombieView extends StatelessWidget {
  const ZombieView(this.t, {super.key});
  final BoardTable t;
  @override
  Widget build(BuildContext context) {
    final g = t.g! as OldZombie, me = t.me, mine = t.myTurn, w = _cw(context), o = g.over ? -1 : g.from(g.turn), hand = g.hands[me];
    return Column(children: [
      TableNote(t, mine: 'Your turn: draw one from ${o < 0 ? '' : seatName(t, o)}'),
      OtherHands(t, (s) => g.hands[s].length, color: const Color(0xFF3E6B2A), lit: {o}, extra: (s) => g.hands[s].isEmpty ? 'Safe' : '${g.hands[s].length} cards'),
      Expanded(
        child: Felt(
          color: const Color(0xFF26351D),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Shrink(child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (o >= 0) ...[
                  Text(o == me ? '${seatName(t, g.turn)} draws from you' : '${seatName(t, o)}\'s cards', style: VText.b(15, weight: FontWeight.w800, color: seatColor(o))),
                  const SizedBox(height: 6),
                  Fan(g.hands[o].length, (i, w) => CardBack(w, color: const Color(0xFF3E6B2A), onTap: mine ? () => t.play('d$i') : null), w: w),
                ],
                const SizedBox(height: 12),
                SizedBox(
                  height: w * 1.1,
                  child: g.lastPair.isEmpty ? null : PopIn(key: ValueKey('${g.lastPair}'), child: Row(mainAxisSize: MainAxisSize.min, children: [for (final c in g.lastPair) playCard(c, w * 0.72)])),
                ),
              ])),
            ),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 14),
        child: hand.isEmpty ? Padding(padding: const EdgeInsets.all(20), child: Text('No cards left: you\'re safe', style: VText.b(16, weight: FontWeight.w800, color: VColors.green))) : Fan(hand.length, (i, w) => playCard(hand[i], w), w: w),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- card legions

class LegionCard extends StatelessWidget {
  const LegionCard(this.c, this.owner, {super.key, this.lit = false});
  final (int, List<int>) c;
  final int owner;
  final bool lit;
  static const _icon = [Icons.directions_run, Icons.gps_fixed, Icons.shield, Icons.navigation, Icons.sports_martial_arts, Icons.security, Icons.auto_fix_high, Icons.landscape, Icons.flutter_dash, Icons.military_tech];
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, b) {
        final q = b.maxWidth, col = seatColor(owner), s = c.$2;
        Widget n(int i, Alignment a) => Align(alignment: a, child: Padding(padding: EdgeInsets.all(q * 0.05), child: Text(s[i] > 9 ? 'A' : '${s[i]}', style: VText.d(q * 0.24, weight: FontWeight.w900, color: Colors.white).copyWith(shadows: const [Shadow(blurRadius: 4, color: Colors.black)]))));
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(q * 0.09),
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.lerp(col, Colors.white, 0.15)!, Color.lerp(col, Colors.black, 0.55)!]),
            border: Border.all(color: lit ? VColors.gold : Color.lerp(col, Colors.white, 0.35)!, width: lit ? 3 : 1.6),
            boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 6, offset: Offset(0, 3))],
          ),
          child: Stack(children: [
            Align(alignment: const Alignment(0, -0.05), child: Icon(_icon[c.$1 % 10], size: q * 0.42, color: Colors.white.withValues(alpha: 0.55))),
            n(0, Alignment.topCenter),
            n(1, Alignment.centerRight),
            n(2, Alignment.bottomCenter),
            n(3, Alignment.centerLeft),
          ]),
        );
      });
}

class LegionsView extends StatefulWidget {
  const LegionsView(this.t, {super.key});
  final BoardTable t;
  @override
  State<LegionsView> createState() => _LegionsViewState();
}

class _LegionsViewState extends State<LegionsView> {
  int pick = -1;
  @override
  Widget build(BuildContext context) {
    final t = widget.t, g = t.g! as Legions, me = t.me, mine = t.myTurn, w = _cw(context, phone: 62, desk: 96);
    if (pick >= g.hands[me].length) pick = -1;
    final row = [for (var i = 0; i < 9; i++) pick >= 0 && g.at[i] == null ? g.takes(me, g.hands[me][pick].$2, i).length : 0];
    Widget hand(int s) => SizedBox(
          height: w + 14,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (final (i, c) in g.hands[s].indexed)
              GestureDetector(
                onTap: s == me && mine ? () => setState(() => pick = pick == i ? -1 : i) : null,
                child: AnimatedContainer(duration: const Duration(milliseconds: 140), width: w, height: w, margin: const EdgeInsets.symmetric(horizontal: 3), transform: Matrix4.translationValues(0, s == me && pick == i ? -8 : 0, 0), child: LegionCard(c, s, lit: s == me && pick == i)),
              ),
          ]),
        );
    return Column(children: [
      TableNote(t, mine: pick < 0 ? 'Your turn: pick a card' : 'Where does ${Legions.names[g.hands[me][pick].$1 % 10]} go?'),
      hand(1 - me),
      Expanded(
        child: Fitted(
          most: 560,
          build_: (s) => Container(
            padding: const EdgeInsets.all(9),
            decoration: boardFrame(const Color(0xFF1B222C), radius: 14),
            child: LayoutBuilder(
              builder: (_, b) => GridTable(
                w: 3,
                h: 3,
                gap: 8,
                radius: 9,
                size: b.biggest,
                color: (i) => pick >= 0 && g.at[i] == null && mine ? Color.alphaBlend(VColors.gold.withValues(alpha: 0.12 + row[i] * 0.12), const Color(0xFF232C38)) : const Color(0xFF232C38),
                onTap: (i) {
                  if (!mine || pick < 0 || g.at[i] != null) return;
                  if (t.play('$pick:$i')) setState(() => pick = -1);
                },
                on: (i, q) => g.at[i] == null
                    ? (row[i] > 0 ? Center(child: Text('Takes ${row[i]}', style: VText.b(14, weight: FontWeight.w800, color: VColors.gold))) : null)
                    : PopIn(key: ValueKey('$i ${g.at[i]!.$1} ${g.at[i]!.$2.$2}'), child: LegionCard(g.at[i]!.$2, g.at[i]!.$1, lit: i == g.last)),
              ),
            ),
          ),
        ),
      ),
      Text('Rounds won: you ${g.won[me]}, ${seatName(t, 1 - me)} ${g.won[1 - me]}', style: VText.b(14, weight: FontWeight.w700, color: VColors.white70)),
      const SizedBox(height: 4),
      hand(me),
      const SizedBox(height: 12),
    ]);
  }
}
