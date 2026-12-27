// 20.0: Gambling, for WishCoins only (they have no real value). A premium
// hub and 15 games: coin flip, dice, roulette, slots, blackjack, poker,
// mines, crash, tower, plinko, hi-lo, wheel, lucky number, treasure chests
// and a harmless roulette with paint.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../data/card_book.dart';
import '../engine/engine.dart' show fmt;
import 'card_shop.dart' show CoinAmount, pagePad, gridCols;
import 'gambling_more.dart';
import 'pack_rip.dart' show sfxPlay;
import 'theme.dart';
import '../data/multiplayer.dart' show Mp, mpRng;
import 'unique_colors.dart';
import 'widgets.dart';
import 'wishcoin.dart';

final _rng = math.Random();

/// Takes the bet. False (with a message) when you can't afford it.
bool takeBet(BuildContext context, int bet, String game) {
  final book = CardBook(AppScope.of(context).data);
  if (bet <= 0) return false;
  // 23.0: tournament chips in a multiplayer room.
  if (Mp.instance.tournament) {
    if (!Mp.instance.takeChips(bet)) {
      toast(context, 'You need ${fmt(bet - Mp.instance.chips)} more tournament chips for that bet.');
      return false;
    }
    sfxPlay('chip', volume: 0.6);
    return true;
  }
  if (book.coins < bet) {
    toast(context, 'You need ${fmt(bet - book.coins)} more WishCoins for that bet.');
    return false;
  }
  if (!book.stats.spend(bet, 'Bet: $game')) return false;
  book.stats.bump('gamble');
  sfxPlay('chip', volume: 0.6);
  return true;
}

/// Pays a win (0 does nothing) and plays the win or lose sound.
void settle(BuildContext context, int bet, int paid, String game) {
  if (Mp.instance.tournament) {
    Mp.instance.addChips(paid);
  } else if (paid > 0) {
    CardBook(AppScope.of(context).data).stats.earn(paid, 'Won at $game', boost: false);
  }
  if (paid > bet) {
    sfxPlay(paid >= bet * 5 ? 'hit_3' : 'coin');
    HapticFeedback.mediumImpact();
  } else if (paid == 0) {
    sfxPlay('lose', volume: 0.5);
  }
}

class GameDef {
  const GameDef(this.id, this.name, this.blurb, this.icon, this.color, this.builder, {this.risk = false});
  final String id, name, blurb;
  final IconData icon;
  final Color color;
  final bool risk;
  final Widget Function() builder;
  /// 22.0: the game's own colour (no two games share one).
  Color get tint => uniqueColor('gamble:$id');
}

final kGambleGames = <GameDef>[
  GameDef('coin', 'Coin Flip', 'Heads or tails. 50/50 to double your bet.', Icons.toll, VColors.gold, () => const CoinFlipGame()),
  GameDef('dice', 'Dice Roll', 'Call the number, odd or even, or high or low.', Icons.casino, VColors.red, () => const DiceGame()),
  GameDef('roulette', 'Roulette', 'A number, a colour, odd or even, or a range.', Icons.blur_circular, VColors.green, () => const RouletteGame()),
  GameDef('slots', 'Slots', 'Spin three reels and match the symbols.', Icons.view_week, VColors.violet, () => const SlotsGame()),
  GameDef('blackjack', 'Blackjack', 'Beat the dealer to 21 without going over.', Icons.style, Color(0xFF2FD18B), () => const BlackjackGame()),
  GameDef('poker', 'Poker', 'Five-card draw against three computer players.', Icons.diamond, Color(0xFF4FB8E8), () => const PokerGame()),
  GameDef('mines', 'Mines', 'Pick safe tiles, dodge the mines, cash out.', Icons.grid_on, VColors.amber, () => const MinesGame(), risk: true),
  GameDef('crash', 'Crash', 'The multiplier climbs. Cash out before it crashes.', Icons.show_chart, VColors.red, () => const CrashGame(), risk: true),
  GameDef('tower', 'Tower', 'Climb floor by floor, picking the safe door.', Icons.apartment, VColors.violet, () => const TowerGame(), risk: true),
  GameDef('plinko', 'Plinko', 'Drop a ball and win where it lands.', Icons.scatter_plot, Color(0xFF4FB8E8), () => const PlinkoGame(), risk: true),
  GameDef('hilo', 'Hi-Lo', 'Higher or lower than the last card?', Icons.swap_vert, VColors.green, () => const HiLoGame(), risk: true),
  GameDef('wheel', 'Wheel Spin', 'Spin a wheel of multipliers.', Icons.track_changes, VColors.gold, () => const WheelGame(), risk: true),
  GameDef('lucky', 'Lucky Number', 'Pick 1 to 100 and match the draw.', Icons.pin, Color(0xFFFF6EC7), () => const LuckyNumberGame(), risk: true),
  GameDef('chest', 'Treasure Chest', 'Three chests: a prize, a little, or nothing.', Icons.inventory_2, VColors.amber, () => const ChestGame(), risk: true),
  GameDef('splat', 'Paint Roulette', 'Six chambers, one paint splat. Pull and cash out.', Icons.format_paint, Color(0xFFFF6EC7), () => const SplatGame(), risk: true),
  GameDef('russian', 'Russian Roulette', 'Six chambers, one bullet. Survive pulls to multiply, cash out before the bang.', Icons.adjust, Color(0xFFB0303C), () => const RussianRouletteGame(), risk: true),
];

// ---------------------------------------------------------------- hub

class GamblingHub extends StatelessWidget {
  const GamblingHub({super.key});
  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        final book = CardBook(s.data);
        final cols = gridCols(context, 210, min: 2);
        Widget grid(Iterable<GameDef> l) => GridView.count(
              crossAxisCount: cols,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 0.95,
              children: [for (final g in l) RepaintBoundary(child: _GameTile(g: g))],
            );
        return Scaffold(
          backgroundColor: const Color(0xFF07090D),
          appBar: AppBar(title: const Text('GAMBLING'), actions: [Padding(padding: const EdgeInsets.only(right: 14), child: Center(child: CoinAmount(book.coins, size: 17)))]),
          body: ListView(padding: pagePad(context), children: [
            PremiumHero(
              icon: Icons.casino,
              title: 'GAMBLING',
              subtitle: 'Bet WishCoins on 15 games. Just for fun: WishCoins have no real value and can\'t be bought or cashed out.',
              color: VColors.gold,
              stats: [('YOUR WISHCOINS', fmt(book.coins))],
            ),
            const SizedBox(height: 16),
            Row(children: [Container(width: 4, height: 22, color: uniqueColor('gamble:tables')), const SizedBox(width: 8), Text('TABLE GAMES', style: VText.d(20, weight: FontWeight.w900))]),
            const SizedBox(height: 8),
            grid(kGambleGames.where((g) => !g.risk)),
            const SizedBox(height: 18),
            Row(children: [Container(width: 4, height: 22, color: uniqueColor('gamble:risk')), const SizedBox(width: 8), Text('RISK GAMES', style: VText.d(20, weight: FontWeight.w900))]),
            const SizedBox(height: 8),
            grid(kGambleGames.where((g) => g.risk)),
          ]),
        );
      });
}

class _GameTile extends StatelessWidget {
  const _GameTile({required this.g});
  final GameDef g;
  @override
  Widget build(BuildContext context) => Material(
        color: VColors.panel,
        shape: cutShape(cut: 12, side: BorderSide(color: g.tint.withValues(alpha: 0.5))),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => g.builder())),
          child: Container(
            decoration: BoxDecoration(gradient: RadialGradient(center: const Alignment(0, -0.4), radius: 1, colors: [g.tint.withValues(alpha: 0.32), Colors.transparent])),
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 52,
                height: 52,
                decoration: ShapeDecoration(shape: cutShape(cut: 9), gradient: LinearGradient(colors: [g.tint, Color.lerp(g.tint, Colors.black, 0.5)!]), shadows: [BoxShadow(color: g.tint.withValues(alpha: 0.5), blurRadius: 16)]),
                child: Icon(g.icon, color: Colors.white, size: 28),
              ),
              const Spacer(),
              Text(g.name.toUpperCase(), style: VText.d(19, weight: FontWeight.w900)),
              Text(g.blurb, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(11, color: VColors.muted)),
            ]),
          ),
        ),
      );
}

// ---------------------------------------------------------------- shared

/// The premium table every game sits on: dark felt in the game's colour,
/// your balance on top and the bet picker at the bottom.
class GambleTable extends StatelessWidget {
  const GambleTable({super.key, required this.title, required this.color, required this.child, this.bottom});
  final String title;
  final Color color;
  final Widget child;
  final Widget? bottom;
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: Mp.instance, builder: (context, _) => Live(builder: (context, s) {
        final book = CardBook(s.data);
        return Scaffold(
          backgroundColor: const Color(0xFF07090D),
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            title: Text(title.toUpperCase()),
            actions: [
              if (Mp.instance.tournament) ...[
                Center(child: Text('${Mp.instance.secondsLeft ~/ 60}:${(Mp.instance.secondsLeft % 60).toString().padLeft(2, '0')}  ', style: VText.d(18, weight: FontWeight.w900, color: Mp.instance.secondsLeft <= 20 ? VColors.red : Colors.white))),
                Center(child: Text('${fmt(Mp.instance.chips)} chips', style: VText.d(17, weight: FontWeight.w900, color: VColors.gold))),
                TextButton(onPressed: () => Mp.instance.submit(Mp.instance.chips, final_: true), child: const Text('FINISH')),
              ] else
                Padding(padding: const EdgeInsets.only(right: 14), child: Center(child: CoinAmount(book.coins, size: 17))),
            ],
          ),
          extendBodyBehindAppBar: false,
          body: Container(
            decoration: BoxDecoration(gradient: RadialGradient(center: const Alignment(0, -0.3), radius: 1.2, colors: [Color.alphaBlend(color.withValues(alpha: 0.22), const Color(0xFF101620)), const Color(0xFF07090D)])),
            child: SafeArea(
              top: false,
              child: Column(children: [
                Expanded(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 900), child: child))),
                if (bottom != null) Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 12), child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 700), child: bottom!)),
              ]),
            ),
          ),
        );
      }));
}

/// Pick a bet: quick chips, half and double, and max.
class BetPicker extends StatelessWidget {
  const BetPicker({super.key, required this.bet, required this.onChanged, this.enabled = true, this.color = VColors.gold});
  final int bet;
  final ValueChanged<int> onChanged;
  final bool enabled;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final coins = Mp.instance.tournament ? Mp.instance.chips : CardBook(AppScope.of(context).data).coins;
    void set(int v) {
      if (!enabled) return;
      sfxPlay('chip', volume: 0.4);
      onChanged(v.clamp(10, math.max(10, math.min(coins, 1000000))));
    }

    Widget chip(String t, VoidCallback f) => Padding(
          padding: const EdgeInsets.only(right: 6),
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact, foregroundColor: color, side: BorderSide(color: color.withValues(alpha: 0.5)), padding: const EdgeInsets.symmetric(horizontal: 10)),
            onPressed: enabled ? f : null,
            child: Text(t, style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: ShapeDecoration(color: Colors.black.withValues(alpha: 0.45), shape: cutShape(cut: 10, side: BorderSide(color: color.withValues(alpha: 0.4)))),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Text('BET', style: VText.m(10)),
          const SizedBox(width: 10),
          const WishCoin(size: 20),
          const SizedBox(width: 6),
          Text(fmt(bet), style: VText.d(24, weight: FontWeight.w900, color: color)),
          const Spacer(),
          IconButton(onPressed: enabled ? () => set(bet ~/ 2) : null, icon: const Icon(Icons.remove_circle_outline)),
          IconButton(onPressed: enabled ? () => set(bet * 2) : null, icon: const Icon(Icons.add_circle_outline)),
        ]),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            chip('100', () => set(100)),
            chip('500', () => set(500)),
            chip('1K', () => set(1000)),
            chip('5K', () => set(5000)),
            chip('25K', () => set(25000)),
            chip('MAX', () => set(coins)),
          ]),
        ),
      ]),
    );
  }
}

/// A big "+5,000" or "LOST" line after a round.
class ResultLine extends StatelessWidget {
  const ResultLine({super.key, required this.text, required this.win});
  final String text;
  final bool? win;
  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
        child: win == null
            ? const SizedBox(height: 34, key: ValueKey('none'))
            : Text(text, key: ValueKey(text), style: VText.d(30, weight: FontWeight.w900, color: win! ? VColors.green : VColors.red).copyWith(shadows: [Shadow(color: (win! ? VColors.green : VColors.red).withValues(alpha: 0.6), blurRadius: 14)])),
      );
}

ButtonStyle playStyle(Color c) => FilledButton.styleFrom(backgroundColor: c, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16), textStyle: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16));

// ---------------------------------------------------------------- 1. coin flip

class CoinFlipGame extends StatefulWidget {
  const CoinFlipGame({super.key});
  @override
  State<CoinFlipGame> createState() => _CoinFlipGameState();
}

class _CoinFlipGameState extends State<CoinFlipGame> with SingleTickerProviderStateMixin {
  int bet = 500;
  bool heads = true, busy = false;
  bool? win;
  bool landedHeads = true;
  String msg = '';
  late final AnimationController spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));

  @override
  void dispose() {
    spin.dispose();
    super.dispose();
  }

  Future<void> _flip() async {
    if (busy || !takeBet(context, bet, 'Coin Flip')) return;
    setState(() {
      busy = true;
      win = null;
    });
    landedHeads = _rng.nextBool();
    sfxPlay('coin', volume: 0.5);
    await spin.forward(from: 0);
    if (!mounted) return;
    final w = landedHeads == heads;
    settle(context, bet, w ? bet * 2 : 0, 'Coin Flip');
    setState(() {
      busy = false;
      win = w;
      msg = w ? '+${fmt(bet)}' : 'LOST ${fmt(bet)}';
    });
  }

  @override
  Widget build(BuildContext context) => GambleTable(
        title: 'Coin Flip',
        color: VColors.gold,
        bottom: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            for (final h in [true, false])
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: ChoiceChip(label: SizedBox(width: double.infinity, child: Text(h ? 'HEADS' : 'TAILS', textAlign: TextAlign.center)), selected: heads == h, onSelected: busy ? null : (_) => setState(() => heads = h)),
                ),
              ),
          ]),
          const SizedBox(height: 8),
          BetPicker(bet: bet, enabled: !busy, onChanged: (v) => setState(() => bet = v)),
          const SizedBox(height: 10),
          SizedBox(width: double.infinity, child: FilledButton(style: playStyle(VColors.gold), onPressed: busy ? null : _flip, child: const Text('FLIP · WIN 2×'))),
        ]),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          AnimatedBuilder(
            animation: spin,
            builder: (context, _) {
              final t = Curves.easeOutCubic.transform(spin.value);
              final turns = 6 + (landedHeads ? 0 : 0.5);
              final a = t * turns * 2 * math.pi;
              final showHeads = math.cos(a) >= 0;
              final lift = math.sin(spin.value * math.pi) * 120;
              return Transform.translate(
                offset: Offset(0, -lift),
                child: Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.002)
                    ..rotateX(a),
                  child: _coinFace(showHeads),
                ),
              );
            },
          ),
          const SizedBox(height: 24),
          ResultLine(text: msg, win: win),
          if (win != null) Text(landedHeads ? 'HEADS' : 'TAILS', style: VText.m(12)),
        ]),
      );

  Widget _coinFace(bool h) => Container(
        width: 170,
        height: 170,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const RadialGradient(colors: [Color(0xFFFFE9A3), Color(0xFFE0A526), Color(0xFF8C5A0A)], stops: [0, 0.7, 1]),
          border: Border.all(color: const Color(0xFFFFD25A), width: 6),
          boxShadow: [BoxShadow(color: VColors.gold.withValues(alpha: 0.5), blurRadius: 30)],
        ),
        child: Center(
          child: h
              ? Image.asset('assets/branding/valowish-mark-256.png', width: 90, color: const Color(0xFF6B4300), colorBlendMode: BlendMode.srcIn)
              : Text('T', style: VText.d(90, weight: FontWeight.w900, color: const Color(0xFF6B4300))),
        ),
      );
}

// ---------------------------------------------------------------- 2. dice

class DiceGame extends StatefulWidget {
  const DiceGame({super.key});
  @override
  State<DiceGame> createState() => _DiceGameState();
}

class _DiceGameState extends State<DiceGame> {
  int bet = 500, face = 1, pick = 6;
  String mode = 'number', side = 'odd';
  bool busy = false;
  bool? win;
  String msg = '';

  double get mult => mode == 'number' ? 5.7 : 1.95;

  Future<void> _roll() async {
    if (busy || !takeBet(context, bet, 'Dice Roll')) return;
    setState(() {
      busy = true;
      win = null;
    });
    final result = _rng.nextInt(6) + 1;
    for (var i = 0; i < 14; i++) {
      await Future.delayed(Duration(milliseconds: 40 + i * 12));
      if (!mounted) return;
      sfxPlay('spin_tick', volume: 0.3);
      setState(() => face = i == 13 ? result : _rng.nextInt(6) + 1);
    }
    final w = switch (mode) {
      'number' => result == pick,
      'oddeven' => side == 'odd' ? result.isOdd : result.isEven,
      _ => side == 'high' ? result >= 4 : result <= 3,
    };
    final paid = w ? (bet * mult).round() : 0;
    settle(context, bet, paid, 'Dice Roll');
    setState(() {
      busy = false;
      win = w;
      msg = w ? '+${fmt(paid - bet)}' : 'LOST ${fmt(bet)}';
    });
  }

  @override
  Widget build(BuildContext context) => GambleTable(
        title: 'Dice Roll',
        color: VColors.red,
        bottom: Column(mainAxisSize: MainAxisSize.min, children: [
          SegmentedButton<String>(
            segments: const [ButtonSegment(value: 'number', label: Text('NUMBER')), ButtonSegment(value: 'oddeven', label: Text('ODD/EVEN')), ButtonSegment(value: 'highlow', label: Text('HIGH/LOW'))],
            selected: {mode},
            onSelectionChanged: busy ? null : (v) => setState(() {
                  mode = v.first;
                  side = mode == 'oddeven' ? 'odd' : 'high';
                }),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, alignment: WrapAlignment.center, children: [
            if (mode == 'number')
              for (var n = 1; n <= 6; n++) ChoiceChip(label: Text('$n'), selected: pick == n, onSelected: busy ? null : (_) => setState(() => pick = n))
            else
              for (final o in mode == 'oddeven' ? const ['odd', 'even'] : const ['high', 'low'])
                ChoiceChip(label: Text(o == 'high' ? 'HIGH (4-6)' : o == 'low' ? 'LOW (1-3)' : o.toUpperCase()), selected: side == o, onSelected: busy ? null : (_) => setState(() => side = o)),
          ]),
          const SizedBox(height: 8),
          BetPicker(bet: bet, enabled: !busy, color: VColors.red, onChanged: (v) => setState(() => bet = v)),
          const SizedBox(height: 10),
          SizedBox(width: double.infinity, child: FilledButton(style: playStyle(VColors.red), onPressed: busy ? null : _roll, child: Text('ROLL · WIN ${mult}×'))),
        ]),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          AnimatedRotation(turns: busy ? face * 0.07 : 0, duration: const Duration(milliseconds: 80), child: DieFace(value: face, size: 150)),
          const SizedBox(height: 24),
          ResultLine(text: msg, win: win),
        ]),
      );
}

class DieFace extends StatelessWidget {
  const DieFace({super.key, required this.value, this.size = 100});
  final int value;
  final double size;
  static const _pips = {
    1: [(0.5, 0.5)],
    2: [(0.25, 0.25), (0.75, 0.75)],
    3: [(0.25, 0.25), (0.5, 0.5), (0.75, 0.75)],
    4: [(0.25, 0.25), (0.75, 0.25), (0.25, 0.75), (0.75, 0.75)],
    5: [(0.25, 0.25), (0.75, 0.25), (0.5, 0.5), (0.25, 0.75), (0.75, 0.75)],
    6: [(0.25, 0.22), (0.75, 0.22), (0.25, 0.5), (0.75, 0.5), (0.25, 0.78), (0.75, 0.78)],
  };
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * 0.18),
          gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Colors.white, Color(0xFFD9DEE4)]),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.6), blurRadius: 20, offset: const Offset(0, 10)), BoxShadow(color: VColors.red.withValues(alpha: 0.3), blurRadius: 30)],
        ),
        child: Stack(children: [
          for (final p in _pips[value.clamp(1, 6)]!)
            Positioned(
              left: p.$1 * size - size * 0.08,
              top: p.$2 * size - size * 0.08,
              child: Container(width: size * 0.16, height: size * 0.16, decoration: BoxDecoration(shape: BoxShape.circle, color: value == 1 ? VColors.red : const Color(0xFF1B1F26))),
            ),
        ]),
      );
}

// ---------------------------------------------------------------- 3. roulette

const _reds = {1, 3, 5, 7, 9, 12, 14, 16, 18, 19, 21, 23, 25, 27, 30, 32, 34, 36};
const _wheelOrder = [0, 32, 15, 19, 4, 21, 2, 25, 17, 34, 6, 27, 13, 36, 11, 30, 8, 23, 10, 5, 24, 16, 33, 1, 20, 14, 31, 9, 22, 18, 29, 7, 28, 12, 35, 3, 26];

class RouletteGame extends StatefulWidget {
  const RouletteGame({super.key});
  @override
  State<RouletteGame> createState() => _RouletteGameState();
}

class _RouletteGameState extends State<RouletteGame> with SingleTickerProviderStateMixin {
  int bet = 500, number = 17, result = -1;
  String kind = 'red';
  bool busy = false;
  bool? win;
  String msg = '';
  double from = 0, to = 0;
  late final AnimationController ctl = AnimationController(vsync: this, duration: const Duration(milliseconds: 4200));

  @override
  void dispose() {
    ctl.dispose();
    super.dispose();
  }

  int get mult => switch (kind) { 'number' => 36, 'dozen1' || 'dozen2' || 'dozen3' => 3, _ => 2 };

  bool _wins(int n) => switch (kind) {
        'number' => n == number,
        'red' => _reds.contains(n),
        'black' => n != 0 && !_reds.contains(n),
        'odd' => n != 0 && n.isOdd,
        'even' => n != 0 && n.isEven,
        'low' => n >= 1 && n <= 18,
        'high' => n >= 19,
        'dozen1' => n >= 1 && n <= 12,
        'dozen2' => n >= 13 && n <= 24,
        _ => n >= 25,
      };

  Future<void> _spin() async {
    if (busy || !takeBet(context, bet, 'Roulette')) return;
    final n = _rng.nextInt(37);
    final slot = _wheelOrder.indexOf(n);
    from = to % 1;
    // The wheel turns so the winning pocket stops under the pointer at the top.
    to = 5 + (1 - slot / 37);
    setState(() {
      busy = true;
      win = null;
    });
    var last = -1;
    void tick() {
      final i = (((from + (to - from) * Curves.easeOutQuart.transform(ctl.value)) * 37).floor());
      if (i != last) {
        last = i;
        sfxPlay('spin_tick', volume: 0.25);
      }
    }

    ctl.addListener(tick);
    await ctl.forward(from: 0);
    ctl.removeListener(tick);
    if (!mounted) return;
    final w = _wins(n);
    settle(context, bet, w ? bet * mult : 0, 'Roulette');
    setState(() {
      busy = false;
      result = n;
      win = w;
      msg = w ? '+${fmt(bet * mult - bet)}' : 'LOST ${fmt(bet)}';
    });
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final size = math.min(320.0, w * 0.72);
    return GambleTable(
      title: 'Roulette',
      color: VColors.green,
      bottom: Column(mainAxisSize: MainAxisSize.min, children: [
        Wrap(spacing: 6, runSpacing: 6, alignment: WrapAlignment.center, children: [
          for (final o in const [('red', 'RED'), ('black', 'BLACK'), ('odd', 'ODD'), ('even', 'EVEN'), ('low', '1-18'), ('high', '19-36'), ('dozen1', '1st 12'), ('dozen2', '2nd 12'), ('dozen3', '3rd 12'), ('number', 'NUMBER')])
            ChoiceChip(label: Text(o.$2), selected: kind == o.$1, onSelected: busy ? null : (_) => setState(() => kind = o.$1)),
        ]),
        if (kind == 'number')
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(children: [
              Text('NUMBER $number', style: VText.b(13, weight: FontWeight.w800)),
              Expanded(child: Slider(value: number.toDouble(), min: 0, max: 36, divisions: 36, onChanged: busy ? null : (v) => setState(() => number = v.round()))),
            ]),
          ),
        const SizedBox(height: 8),
        BetPicker(bet: bet, enabled: !busy, color: VColors.green, onChanged: (v) => setState(() => bet = v)),
        const SizedBox(height: 10),
        SizedBox(width: double.infinity, child: FilledButton(style: playStyle(VColors.green), onPressed: busy ? null : _spin, child: Text('SPIN · WIN $mult×'))),
      ]),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Stack(alignment: Alignment.topCenter, children: [
          AnimatedBuilder(
            animation: ctl,
            builder: (context, _) => Transform.rotate(
              angle: (from + (to - from) * Curves.easeOutQuart.transform(ctl.value)) * 2 * math.pi,
              child: CustomPaint(size: Size.square(size), painter: _RoulettePainter()),
            ),
          ),
          const Icon(Icons.arrow_drop_down, size: 44, color: Colors.white),
        ]),
        const SizedBox(height: 14),
        if (result >= 0)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            decoration: BoxDecoration(color: result == 0 ? VColors.green : _reds.contains(result) ? VColors.red : const Color(0xFF1B1F26), borderRadius: BorderRadius.circular(20)),
            child: Text('$result', style: VText.d(26, color: Colors.white, weight: FontWeight.w900)),
          ),
        const SizedBox(height: 6),
        ResultLine(text: msg, win: win),
      ]),
    );
  }
}

class _RoulettePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFF5A3A12));
    final seg = 2 * math.pi / 37;
    for (var i = 0; i < 37; i++) {
      final n = _wheelOrder[i];
      final start = -math.pi / 2 - seg / 2 + i * seg;
      final paint = Paint()..color = n == 0 ? const Color(0xFF1E9E55) : _reds.contains(n) ? const Color(0xFFD7263D) : const Color(0xFF15181D);
      canvas.drawArc(Rect.fromCircle(center: c, radius: r * 0.94), start, seg, true, paint);
      final tp = TextPainter(text: TextSpan(text: '$n', style: TextStyle(color: Colors.white, fontSize: r * 0.075, fontWeight: FontWeight.w800)), textDirection: TextDirection.ltr)..layout();
      final a = start + seg / 2;
      canvas.save();
      canvas.translate(c.dx + math.cos(a) * r * 0.82, c.dy + math.sin(a) * r * 0.82);
      canvas.rotate(a + math.pi / 2);
      tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
      canvas.restore();
    }
    canvas.drawCircle(c, r * 0.62, Paint()..color = const Color(0xFF3A2610));
    canvas.drawCircle(c, r * 0.6, Paint()..shader = const RadialGradient(colors: [Color(0xFFE0B14A), Color(0xFF7A5418)]).createShader(Rect.fromCircle(center: c, radius: r * 0.6)));
    canvas.drawCircle(c, r * 0.12, Paint()..color = const Color(0xFFFFE08A));
  }

  @override
  bool shouldRepaint(_) => false;
}

// ---------------------------------------------------------------- 4. slots

const _symbols = ['🍒', '🍋', '🔔', '💎', '7️⃣', '⭐'];
const _symbolWeights = [30, 25, 18, 10, 5, 12];
const _triple = {'🍒': 5, '🍋': 8, '🔔': 12, '💎': 25, '7️⃣': 60, '⭐': 15};

class SlotsGame extends StatefulWidget {
  const SlotsGame({super.key});
  @override
  State<SlotsGame> createState() => _SlotsGameState();
}

class _SlotsGameState extends State<SlotsGame> {
  int bet = 500;
  List<String> reels = ['7️⃣', '💎', '7️⃣'];
  List<bool> stopped = [true, true, true];
  bool busy = false;
  bool? win;
  String msg = '';

  String _pick() {
    var x = _rng.nextInt(_symbolWeights.reduce((a, b) => a + b));
    for (var i = 0; i < _symbols.length; i++) {
      x -= _symbolWeights[i];
      if (x < 0) return _symbols[i];
    }
    return _symbols.first;
  }

  Future<void> _spin() async {
    if (busy || !takeBet(context, bet, 'Slots')) return;
    final result = [_pick(), _pick(), _pick()];
    setState(() {
      busy = true;
      win = null;
      stopped = [false, false, false];
    });
    for (var i = 0; i < 30; i++) {
      await Future.delayed(const Duration(milliseconds: 55));
      if (!mounted) return;
      sfxPlay('spin_tick', volume: 0.25);
      setState(() {
        for (var k = 0; k < 3; k++) {
          if (!stopped[k]) reels[k] = _symbols[_rng.nextInt(_symbols.length)];
        }
        if (i == 14) stopped[0] = true;
        if (i == 21) stopped[1] = true;
        if (i == 29) stopped[2] = true;
        for (var k = 0; k < 3; k++) {
          if (stopped[k]) reels[k] = result[k];
        }
      });
    }
    var paid = 0;
    if (result[0] == result[1] && result[1] == result[2]) {
      paid = bet * _triple[result[0]]!;
    } else if (result[0] == result[1] || result[1] == result[2] || result[0] == result[2]) {
      paid = (bet * 1.5).round();
    } else if (result.where((x) => x == '🍒').length == 1) {
      paid = (bet * 0.5).round();
    }
    settle(context, bet, paid, 'Slots');
    setState(() {
      busy = false;
      win = paid > bet ? true : paid == 0 ? false : null;
      msg = paid > bet ? '+${fmt(paid - bet)}' : paid == 0 ? 'LOST ${fmt(bet)}' : '';
      if (paid > 0 && paid <= bet) msg = 'BACK ${fmt(paid)}';
      if (paid > 0 && paid <= bet) win = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final cell = math.min(120.0, (w - 80) / 3);
    return GambleTable(
      title: 'Slots',
      color: VColors.violet,
      bottom: Column(mainAxisSize: MainAxisSize.min, children: [
        BetPicker(bet: bet, enabled: !busy, color: VColors.violet, onChanged: (v) => setState(() => bet = v)),
        const SizedBox(height: 10),
        SizedBox(width: double.infinity, child: FilledButton(style: playStyle(VColors.violet), onPressed: busy ? null : _spin, child: const Text('SPIN'))),
      ]),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: const LinearGradient(colors: [Color(0xFFFFE08A), Color(0xFFB8860B)]),
            boxShadow: [BoxShadow(color: VColors.violet.withValues(alpha: 0.5), blurRadius: 30)],
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (var k = 0; k < 3; k++)
              Container(
                width: cell,
                height: cell * 1.3,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(color: const Color(0xFF111418), borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.black, width: 2)),
                alignment: Alignment.center,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 50),
                  transitionBuilder: (c, a) => SlideTransition(position: Tween(begin: const Offset(0, -0.4), end: Offset.zero).animate(a), child: c),
                  child: Text(reels[k], key: ValueKey('$k${reels[k]}${_rng.nextInt(1 << 20)}'), style: TextStyle(fontSize: cell * 0.55)),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 20),
        ResultLine(text: msg, win: win),
        const SizedBox(height: 8),
        Wrap(spacing: 10, runSpacing: 4, alignment: WrapAlignment.center, children: [
          for (final e in _triple.entries) Text('${e.key * 3} ${e.value}×', style: VText.b(12, color: Colors.white70)),
          Text('any pair 1.5× · one 🍒 0.5×', style: VText.b(12, color: Colors.white70)),
        ]),
      ]),
    );
  }
}

// ---------------------------------------------------------------- 12. wheel

const _wheelMults = [0.0, 1.5, 0.0, 2.0, 0.0, 1.2, 0.0, 3.0, 0.5, 1.5, 0.0, 5.0, 0.0, 1.2, 0.5, 2.0, 0.0, 10.0, 0.0, 1.5];

class WheelGame extends StatefulWidget {
  const WheelGame({super.key});
  @override
  State<WheelGame> createState() => _WheelGameState();
}

class _WheelGameState extends State<WheelGame> with SingleTickerProviderStateMixin {
  int bet = 500;
  bool busy = false;
  bool? win;
  String msg = '';
  double from = 0, to = 0;
  late final AnimationController ctl = AnimationController(vsync: this, duration: const Duration(milliseconds: 4500));

  @override
  void dispose() {
    ctl.dispose();
    super.dispose();
  }

  Future<void> _spin() async {
    if (busy || !takeBet(context, bet, 'Wheel Spin')) return;
    final i = _rng.nextInt(_wheelMults.length);
    from = to % 1;
    to = 6 + (1 - i / _wheelMults.length);
    setState(() {
      busy = true;
      win = null;
    });
    var last = -1;
    void tick() {
      final k = ((from + (to - from) * Curves.easeOutQuart.transform(ctl.value)) * _wheelMults.length).floor();
      if (k != last) {
        last = k;
        sfxPlay('spin_tick', volume: 0.3);
      }
    }

    ctl.addListener(tick);
    await ctl.forward(from: 0);
    ctl.removeListener(tick);
    if (!mounted) return;
    final paid = (bet * _wheelMults[i]).round();
    settle(context, bet, paid, 'Wheel Spin');
    setState(() {
      busy = false;
      win = paid > 0;
      msg = paid > bet ? '${_wheelMults[i]}× · +${fmt(paid - bet)}' : paid > 0 ? '${_wheelMults[i]}× · BACK ${fmt(paid)}' : 'LOST ${fmt(bet)}';
    });
  }

  @override
  Widget build(BuildContext context) {
    final size = math.min(330.0, MediaQuery.sizeOf(context).width * 0.75);
    return GambleTable(
      title: 'Wheel Spin',
      color: VColors.gold,
      bottom: Column(mainAxisSize: MainAxisSize.min, children: [
        BetPicker(bet: bet, enabled: !busy, onChanged: (v) => setState(() => bet = v)),
        const SizedBox(height: 10),
        SizedBox(width: double.infinity, child: FilledButton(style: playStyle(VColors.gold), onPressed: busy ? null : _spin, child: const Text('SPIN THE WHEEL'))),
      ]),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Stack(alignment: Alignment.topCenter, children: [
          AnimatedBuilder(
            animation: ctl,
            builder: (context, _) => Transform.rotate(
              angle: (from + (to - from) * Curves.easeOutQuart.transform(ctl.value)) * 2 * math.pi,
              child: CustomPaint(size: Size.square(size), painter: MultWheelPainter([for (final m in _wheelMults) m == 0 ? '0×' : '$m×'], [for (final m in _wheelMults) _multColor(m)])),
            ),
          ),
          const Icon(Icons.arrow_drop_down, size: 48, color: Colors.white),
        ]),
        const SizedBox(height: 16),
        ResultLine(text: msg, win: win),
      ]),
    );
  }
}

Color _multColor(double m) => m == 0
    ? const Color(0xFF2A2F37)
    : m < 1
        ? const Color(0xFF5B6470)
        : m < 2
            ? const Color(0xFF3FA9FF)
            : m < 4
                ? const Color(0xFFB36BFF)
                : m < 8
                    ? const Color(0xFFFF8A1F)
                    : const Color(0xFFFFC23D);

class MultWheelPainter extends CustomPainter {
  MultWheelPainter(this.labels, this.colors);
  final List<String> labels;
  final List<Color> colors;
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    final n = labels.length;
    final seg = 2 * math.pi / n;
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFFFFD25A));
    for (var i = 0; i < n; i++) {
      final start = -math.pi / 2 - seg / 2 + i * seg;
      canvas.drawArc(Rect.fromCircle(center: c, radius: r * 0.95), start, seg, true, Paint()..color = colors[i]);
      canvas.drawLine(c, c + Offset(math.cos(start), math.sin(start)) * r * 0.95, Paint()
        ..color = Colors.black38
        ..strokeWidth = 1.5);
      final tp = TextPainter(text: TextSpan(text: labels[i], style: TextStyle(color: Colors.white, fontSize: r * 0.085, fontWeight: FontWeight.w900)), textDirection: TextDirection.ltr)..layout();
      final a = start + seg / 2;
      canvas.save();
      canvas.translate(c.dx + math.cos(a) * r * 0.7, c.dy + math.sin(a) * r * 0.7);
      canvas.rotate(a + math.pi / 2);
      tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
      canvas.restore();
    }
    canvas.drawCircle(c, r * 0.16, Paint()..color = const Color(0xFF111418));
    canvas.drawCircle(c, r * 0.1, Paint()..color = const Color(0xFFFFD25A));
  }

  @override
  bool shouldRepaint(MultWheelPainter o) => false;
}

// ---------------------------------------------------------------- 13. lucky number

class LuckyNumberGame extends StatefulWidget {
  const LuckyNumberGame({super.key});
  @override
  State<LuckyNumberGame> createState() => _LuckyNumberGameState();
}

class _LuckyNumberGameState extends State<LuckyNumberGame> {
  int bet = 200, pick = 50, shown = 0;
  bool busy = false;
  bool? win;
  String msg = '';

  Future<void> _draw() async {
    if (busy || !takeBet(context, bet, 'Lucky Number')) return;
    final n = _rng.nextInt(100) + 1;
    setState(() {
      busy = true;
      win = null;
    });
    for (var i = 0; i < 24; i++) {
      await Future.delayed(Duration(milliseconds: 30 + i * 6));
      if (!mounted) return;
      sfxPlay('spin_tick', volume: 0.25);
      setState(() => shown = i == 23 ? n : _rng.nextInt(100) + 1);
    }
    final d = (n - pick).abs();
    final mult = d == 0 ? 90 : d <= 2 ? 8 : d <= 5 ? 2 : 0;
    settle(context, bet, bet * mult, 'Lucky Number');
    setState(() {
      busy = false;
      win = mult > 0;
      msg = mult > 0 ? '$mult× · +${fmt(bet * mult - bet)}' : 'LOST ${fmt(bet)}';
    });
  }

  @override
  Widget build(BuildContext context) => GambleTable(
        title: 'Lucky Number',
        color: const Color(0xFFFF6EC7),
        bottom: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Text('YOUR NUMBER', style: VText.m(10)),
            Expanded(child: Slider(value: pick.toDouble(), min: 1, max: 100, divisions: 99, onChanged: busy ? null : (v) => setState(() => pick = v.round()))),
            Text('$pick', style: VText.d(22, weight: FontWeight.w900)),
          ]),
          BetPicker(bet: bet, enabled: !busy, color: const Color(0xFFFF6EC7), onChanged: (v) => setState(() => bet = v)),
          const SizedBox(height: 10),
          SizedBox(width: double.infinity, child: FilledButton(style: playStyle(const Color(0xFFFF6EC7)), onPressed: busy ? null : _draw, child: const Text('DRAW'))),
        ]),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Container(
            width: 190,
            height: 190,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const RadialGradient(colors: [Color(0xFFFF9BDA), Color(0xFF8A1F5E)]),
              boxShadow: [BoxShadow(color: const Color(0xFFFF6EC7).withValues(alpha: 0.5), blurRadius: 40)],
            ),
            child: Text(shown == 0 ? '?' : '$shown', style: VText.d(80, color: Colors.white, weight: FontWeight.w900)),
          ),
          const SizedBox(height: 18),
          ResultLine(text: msg, win: win),
          Text('Exact 90× · within 2: 8× · within 5: 2×', style: VText.b(12, color: Colors.white60)),
        ]),
      );
}

// ---------------------------------------------------------------- 14. treasure chest

class ChestGame extends StatefulWidget {
  const ChestGame({super.key});
  @override
  State<ChestGame> createState() => _ChestGameState();
}

class _ChestGameState extends State<ChestGame> {
  int bet = 500, opened = -1;
  List<double> prizes = const [];
  bool? win;
  String msg = '';

  void _deal() {
    if (!takeBet(context, bet, 'Treasure Chest')) return;
    final l = [2.5, 0.4, 0.0]..shuffle(_rng);
    setState(() {
      prizes = l;
      opened = -1;
      win = null;
      msg = '';
    });
  }

  void _open(int i) {
    if (prizes.isEmpty || opened >= 0) return;
    final paid = (bet * prizes[i]).round();
    settle(context, bet, paid, 'Treasure Chest');
    sfxPlay('crate_open', volume: 0.5);
    setState(() {
      opened = i;
      win = paid > 0;
      msg = paid > bet ? '${prizes[i]}× · +${fmt(paid - bet)}' : paid > 0 ? '${prizes[i]}× · BACK ${fmt(paid)}' : 'EMPTY · LOST ${fmt(bet)}';
    });
  }

  @override
  Widget build(BuildContext context) {
    final w = math.min(150.0, (MediaQuery.sizeOf(context).width - 60) / 3);
    final waiting = prizes.isNotEmpty && opened < 0;
    return GambleTable(
      title: 'Treasure Chest',
      color: VColors.amber,
      bottom: Column(mainAxisSize: MainAxisSize.min, children: [
        BetPicker(bet: bet, enabled: !waiting, color: VColors.amber, onChanged: (v) => setState(() => bet = v)),
        const SizedBox(height: 10),
        SizedBox(width: double.infinity, child: FilledButton(style: playStyle(VColors.amber), onPressed: waiting ? null : _deal, child: Text(waiting ? 'PICK A CHEST' : 'PLACE BET'))),
      ]),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var i = 0; i < 3; i++)
            GestureDetector(
              onTap: () => _open(i),
              child: AnimatedScale(
                scale: waiting ? 1.05 : 1,
                duration: const Duration(milliseconds: 300),
                child: Container(
                  width: w,
                  height: w,
                  margin: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: opened >= 0 && prizes[i] > 0 ? [const Color(0xFFFFE08A), const Color(0xFF8C5A0A)] : [const Color(0xFF7A4A1E), const Color(0xFF3B220C)]),
                    border: Border.all(color: VColors.gold, width: 2),
                    boxShadow: [if (opened == i) BoxShadow(color: VColors.gold.withValues(alpha: 0.7), blurRadius: 24)],
                  ),
                  child: Center(
                    child: opened >= 0
                        ? Text(prizes[i] == 0 ? '✖' : '${prizes[i]}×', style: VText.d(w * 0.25, color: opened == i ? Colors.white : Colors.white60, weight: FontWeight.w900))
                        : Icon(Icons.lock, color: VColors.gold, size: w * 0.3),
                  ),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 18),
        ResultLine(text: msg, win: win),
        Text('One chest has 2.5×, one has 0.4×, one is empty.', style: VText.b(12, color: Colors.white60)),
      ]),
    );
  }
}

// ---------------------------------------------------------------- 15. paint roulette

class SplatGame extends StatefulWidget {
  const SplatGame({super.key});
  @override
  State<SplatGame> createState() => _SplatGameState();
}

class _SplatGameState extends State<SplatGame> {
  int bet = 500, pulled = 0, splatAt = -1;
  bool live = false, splat = false;
  bool? win;
  String msg = '';

  static double multFor(int n) => n == 0 ? 1 : (math.pow(6 / 5, n) * 0.97).toDouble() * (n >= 5 ? 1.6 : 1);

  void _start() {
    if (!takeBet(context, bet, 'Paint Roulette')) return;
    setState(() {
      live = true;
      splat = false;
      pulled = 0;
      splatAt = _rng.nextInt(6);
      win = null;
      msg = '';
    });
  }

  Future<void> _pull() async {
    if (!live) return;
    sfxPlay('card_flip');
    await Future.delayed(const Duration(milliseconds: 400));
    if (!mounted) return;
    if (pulled == splatAt) {
      sfxPlay('lose', volume: 0.6);
      HapticFeedback.heavyImpact();
      settle(context, bet, 0, 'Paint Roulette');
      setState(() {
        live = false;
        splat = true;
        win = false;
        msg = 'SPLAT! LOST ${fmt(bet)}';
      });
      return;
    }
    setState(() => pulled++);
    sfxPlay('spin_land', volume: 0.5);
    if (pulled == 5) _cash();
  }

  void _cash() {
    if (!live || pulled == 0) return;
    final paid = (bet * multFor(pulled)).round();
    settle(context, bet, paid, 'Paint Roulette');
    setState(() {
      live = false;
      win = true;
      msg = '${multFor(pulled).toStringAsFixed(2)}× · +${fmt(paid - bet)}';
    });
  }

  @override
  Widget build(BuildContext context) => GambleTable(
        title: 'Paint Roulette',
        color: const Color(0xFFFF6EC7),
        bottom: Column(mainAxisSize: MainAxisSize.min, children: [
          BetPicker(bet: bet, enabled: !live, color: const Color(0xFFFF6EC7), onChanged: (v) => setState(() => bet = v)),
          const SizedBox(height: 10),
          if (!live)
            SizedBox(width: double.infinity, child: FilledButton(style: playStyle(const Color(0xFFFF6EC7)), onPressed: _start, child: const Text('LOAD THE PAINT')))
          else
            Row(children: [
              Expanded(child: FilledButton(style: playStyle(const Color(0xFFFF6EC7)), onPressed: _pull, child: Text('PULL (${multFor(pulled + 1).toStringAsFixed(2)}×)'))),
              const SizedBox(width: 8),
              Expanded(child: FilledButton(style: playStyle(VColors.green), onPressed: pulled == 0 ? null : _cash, child: Text('CASH OUT ${multFor(pulled).toStringAsFixed(2)}×'))),
            ]),
        ]),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          SizedBox(
            width: 240,
            height: 240,
            child: Stack(alignment: Alignment.center, children: [
              for (var i = 0; i < 6; i++)
                Transform.translate(
                  offset: Offset(math.cos(i * math.pi / 3 - math.pi / 2) * 80, math.sin(i * math.pi / 3 - math.pi / 2) * 80),
                  child: Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i < pulled ? VColors.green.withValues(alpha: 0.7) : splat && i == splatAt ? const Color(0xFFFF6EC7) : const Color(0xFF2A2F37),
                      border: Border.all(color: Colors.white24, width: 2),
                    ),
                    child: Icon(i < pulled ? Icons.check : splat && i == splatAt ? Icons.format_paint : Icons.circle_outlined, color: Colors.white),
                  ),
                ),
              Icon(Icons.format_paint, size: 60, color: splat ? const Color(0xFFFF6EC7) : Colors.white38),
            ]),
          ),
          const SizedBox(height: 14),
          ResultLine(text: msg, win: win),
          Text('One of six chambers hides a paint splat. Each safe pull raises the multiplier; cash out any time.', textAlign: TextAlign.center, style: VText.b(12, color: Colors.white60)),
        ]),
      );
}



// ---------------------------------------------------------------- russian roulette

/// 25.0: a six-chamber revolver with one round. Spin the cylinder, then pull
/// the trigger: every empty chamber raises the multiplier (6/5, 6/4, … with a
/// 3% edge); the bang loses the bet. Cash out any time; five clicks pays out
/// by itself. Works in multiplayer tournaments like every gambling game.
class RussianRouletteGame extends StatefulWidget {
  const RussianRouletteGame({super.key});
  @override
  State<RussianRouletteGame> createState() => _RussianRouletteGameState();
}

class _RussianRouletteGameState extends State<RussianRouletteGame> with TickerProviderStateMixin {
  static const _c = Color(0xFFB0303C);
  int bet = 500, pulled = 0, bullet = -1;
  bool live = false, bang = false, busy = false;
  bool? win;
  String msg = '';
  double turn = 0;
  late final AnimationController spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
  late final AnimationController step = AnimationController(vsync: this, duration: const Duration(milliseconds: 220));
  late final AnimationController flash = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
  late final AnimationController kick = AnimationController(vsync: this, duration: const Duration(milliseconds: 260));
  double _from = 0, _to = 0;

  static double multFor(int n) => n == 0 ? 1 : 6 / (6 - n) * 0.97;

  @override
  void dispose() {
    for (final c in [spin, step, flash, kick]) {
      c.dispose();
    }
    super.dispose();
  }

  double get _angle {
    if (spin.isAnimating) return _from + (_to - _from) * Curves.easeOutCubic.transform(spin.value);
    if (step.isAnimating) return _from + (_to - _from) * Curves.easeOutBack.transform(step.value);
    return turn;
  }

  Future<void> _start() async {
    if (busy || !takeBet(context, bet, 'Russian Roulette')) return;
    setState(() {
      busy = true;
      live = true;
      bang = false;
      pulled = 0;
      bullet = mpRng().nextInt(6);
      win = null;
      msg = '';
    });
    // Spin the cylinder; it lands on chamber 0 (the first one to fire).
    _from = turn;
    _to = (turn / (2 * math.pi)).ceilToDouble() * 2 * math.pi + 4 * 2 * math.pi;
    sfxPlay('spin_tick', volume: 0.5);
    HapticFeedback.mediumImpact();
    await spin.forward(from: 0);
    turn = _to;
    if (mounted) setState(() => busy = false);
  }

  Future<void> _pull() async {
    if (!live || busy) return;
    setState(() => busy = true);
    HapticFeedback.selectionClick();
    await Future.delayed(const Duration(milliseconds: 260));
    if (!mounted) return;
    if (pulled == bullet) {
      kick.forward(from: 0);
      flash.forward(from: 0);
      sfxPlay('lose', volume: 0.8);
      HapticFeedback.heavyImpact();
      settle(context, bet, 0, 'Russian Roulette');
      setState(() {
        live = false;
        bang = true;
        busy = false;
        win = false;
        msg = 'BANG! LOST ${fmt(bet)}';
      });
      return;
    }
    sfxPlay('reveal_tap', volume: 0.7);
    // The cylinder turns to the next chamber.
    _from = turn;
    _to = turn + math.pi / 3;
    await step.forward(from: 0);
    turn = _to;
    if (!mounted) return;
    setState(() {
      pulled++;
      busy = false;
    });
    if (pulled == 5) _cash();
  }

  void _cash() {
    if (!live || pulled == 0) return;
    final paid = (bet * multFor(pulled)).round();
    settle(context, bet, paid, 'Russian Roulette');
    sfxPlay('coin', volume: 0.7);
    setState(() {
      live = false;
      win = true;
      msg = 'SURVIVED ${pulled}× · ${multFor(pulled).toStringAsFixed(2)}× · +${fmt(paid - bet)}';
    });
  }

  @override
  Widget build(BuildContext context) => GambleTable(
        title: 'Russian Roulette',
        color: _c,
        bottom: Column(mainAxisSize: MainAxisSize.min, children: [
          BetPicker(bet: bet, enabled: !live, color: _c, onChanged: (v) => setState(() => bet = v)),
          const SizedBox(height: 10),
          if (!live)
            SizedBox(width: double.infinity, child: FilledButton(style: playStyle(_c), onPressed: busy ? null : _start, child: const Text('LOAD & SPIN THE CYLINDER')))
          else
            Row(children: [
              Expanded(child: FilledButton(style: playStyle(_c), onPressed: busy ? null : _pull, child: Text('PULL THE TRIGGER (${multFor(pulled + 1).toStringAsFixed(2)}×)'))),
              const SizedBox(width: 8),
              Expanded(child: FilledButton(style: playStyle(VColors.green), onPressed: pulled == 0 || busy ? null : _cash, child: Text('CASH OUT ${multFor(pulled).toStringAsFixed(2)}×'))),
            ]),
        ]),
        child: AnimatedBuilder(
          animation: Listenable.merge([spin, step, flash, kick]),
          builder: (context, _) => Stack(alignment: Alignment.center, children: [
            Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Transform.translate(
                offset: Offset(0, -math.sin(kick.value * math.pi) * 18),
                child: Transform.rotate(
                  angle: -math.sin(kick.value * math.pi) * 0.12,
                  child: SizedBox(
                    width: 250,
                    height: 250,
                    child: CustomPaint(painter: _CylinderPainter(angle: _angle, pulled: pulled, bullet: bullet, reveal: bang || (!live && win == true), bang: bang)),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(spacing: 6, children: [
                for (var i = 0; i < 6; i++)
                  Container(
                    width: 30,
                    height: 8,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(4),
                      color: i < pulled ? VColors.green : (bang && i == pulled ? _c : Colors.white12),
                    ),
                  ),
              ]),
              const SizedBox(height: 12),
              ResultLine(text: msg, win: win),
              Text('One round in six chambers. Each empty click pays more; the odds get worse every pull.', textAlign: TextAlign.center, style: VText.b(12, color: Colors.white60)),
            ]),
            if (flash.value > 0 && flash.value < 1)
              Positioned.fill(child: IgnorePointer(child: ColoredBox(color: Colors.white.withValues(alpha: (1 - flash.value) * 0.55)))),
          ]),
        ),
      );
}

class _CylinderPainter extends CustomPainter {
  _CylinderPainter({required this.angle, required this.pulled, required this.bullet, required this.reveal, required this.bang});
  final double angle;
  final int pulled, bullet;
  final bool reveal, bang;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    // Body: a dark steel cylinder with a soft rim light.
    canvas.drawCircle(c, r * 0.96, Paint()..shader = const RadialGradient(colors: [Color(0xFF5A606A), Color(0xFF2A2E35), Color(0xFF15171B)], stops: [0, 0.7, 1]).createShader(Rect.fromCircle(center: c, radius: r)));
    canvas.drawCircle(c, r * 0.96, Paint()..style = PaintingStyle.stroke..strokeWidth = 3..color = Colors.white24);
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(angle);
    // Flutes between the chambers.
    for (var i = 0; i < 6; i++) {
      final a = i * math.pi / 3 + math.pi / 6;
      canvas.drawCircle(Offset(math.cos(a) * r * 0.93, math.sin(a) * r * 0.93), r * 0.16, Paint()..color = const Color(0xFF0E1013));
    }
    for (var i = 0; i < 6; i++) {
      // Chamber i sits at the top (firing position) after i turns.
      final a = -math.pi / 2 - i * math.pi / 3;
      final p = Offset(math.cos(a) * r * 0.55, math.sin(a) * r * 0.55);
      canvas.drawCircle(p, r * 0.2, Paint()..color = const Color(0xFF07080A));
      canvas.drawCircle(p, r * 0.2, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = Colors.white30);
      final fired = i < pulled;
      if (reveal && i == bullet) {
        // The round: brass case, copper tip.
        canvas.drawCircle(p, r * 0.16, Paint()..color = bang ? const Color(0xFFB0303C) : const Color(0xFFD4A84A));
        canvas.drawCircle(p, r * 0.07, Paint()..color = bang ? const Color(0xFFFFC2C7) : const Color(0xFFB8733A));
      } else if (fired) {
        canvas.drawCircle(p, r * 0.06, Paint()..color = const Color(0xFF3FD18B));
      }
    }
    canvas.drawCircle(Offset.zero, r * 0.14, Paint()..color = const Color(0xFF3A3F47));
    canvas.drawCircle(Offset.zero, r * 0.05, Paint()..color = const Color(0xFF15171B));
    canvas.restore();
    // The firing pin marker at the top.
    final tri = Path()
      ..moveTo(c.dx - 10, c.dy - r - 4)
      ..lineTo(c.dx + 10, c.dy - r - 4)
      ..lineTo(c.dx, c.dy - r + 12)
      ..close();
    canvas.drawPath(tri, Paint()..color = const Color(0xFFB0303C));
  }

  @override
  bool shouldRepaint(covariant _CylinderPainter old) => old.angle != angle || old.pulled != pulled || old.reveal != reveal || old.bang != bang || old.bullet != bullet;
}
