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
import 'gambling_premium.dart';
import 'pack_sfx.dart';
import 'pack_rip.dart' show sfxPlay;
import 'theme.dart';
import '../data/multiplayer.dart' show Mp;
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
  // 28.0: casino sounds by how big the win is.
  if (paid > bet) {
    PackSfx.instance.play(paid >= bet * 10 ? 'win-huge' : paid >= bet * 3 ? 'win-big' : 'win-small', 0.55);
    sfxPlay('coin', volume: 0.6);
    HapticFeedback.mediumImpact();
  } else if (paid == 0) {
    PackSfx.instance.play('win-fail', 0.45);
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
  GameDef('blackjack', 'Blackjack', 'Beat the dealer to 21 without going over.', Icons.style, VColor(0xFF2FD18B), () => const BlackjackGame()),
  GameDef('poker', 'Poker', 'Five-card draw against three computer players.', Icons.diamond, VColor(0xFF4FB8E8), () => const PokerGame()),
  GameDef('mines', 'Mines', 'Pick safe tiles, dodge the mines, cash out.', Icons.grid_on, VColors.amber, () => const MinesGame(), risk: true),
  GameDef('crash', 'Crash', 'The multiplier climbs. Cash out before it crashes.', Icons.show_chart, VColors.red, () => const CrashGame(), risk: true),
  GameDef('tower', 'Tower', 'Climb floor by floor, picking the safe door.', Icons.apartment, VColors.violet, () => const TowerGame(), risk: true),
  GameDef('plinko', 'Plinko', 'Drop a ball and win where it lands.', Icons.scatter_plot, VColor(0xFF4FB8E8), () => const PlinkoGame(), risk: true),
  GameDef('hilo', 'Hi-Lo', 'Higher or lower than the last card?', Icons.swap_vert, VColors.green, () => const HiLoGame(), risk: true),
  GameDef('wheel', 'Wheel Spin', 'Spin a wheel of multipliers.', Icons.track_changes, VColors.gold, () => const WheelGame(), risk: true),
  GameDef('lucky', 'Lucky Number', 'Pick 1 to 100 and match the draw.', Icons.pin, VColor(0xFFFF6EC7), () => const LuckyNumberGame(), risk: true),
  GameDef('chest', 'Treasure Chest', 'Three chests: a prize, a little, or nothing.', Icons.inventory_2, VColors.amber, () => const ChestGame(), risk: true),
  GameDef('splat', 'Paint Roulette', 'Six chambers, one paint splat. Pull and cash out.', Icons.format_paint, VColor(0xFFFF6EC7), () => const SplatGame(), risk: true),
  GameDef('russian', 'Russian Roulette', 'Six chambers, one bullet. Survive pulls to multiply, cash out before the bang.', Icons.adjust, VColor(0xFFB0303C), () => const RussianRouletteGame(), risk: true),
];

// ---------------------------------------------------------------- hub

class GamblingHub extends StatelessWidget {
  const GamblingHub({super.key, this.embedded = false});
  final bool embedded;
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
          backgroundColor: embedded ? Colors.transparent : const VColor(0xFF07090D),
          appBar: embedded ? null : AppBar(title: const Text('Gambling'), actions: [Padding(padding: const EdgeInsets.only(right: 14), child: Center(child: CoinAmount(book.coins, size: 17)))]),
          body: ListView(padding: pagePad(context), children: [
            PremiumHero(
              icon: Icons.casino,
              title: 'Gambling',
              subtitle: 'Bet WishCoins on 15 games. Just for fun: WishCoins have no real value and can\'t be bought or cashed out.',
              color: VColors.gold,
              stats: [('YOUR WISHCOINS', fmt(book.coins))],
            ),
            const SizedBox(height: 16),
            Row(children: [Container(width: 4, height: 22, color: uniqueColor('gamble:tables')), const SizedBox(width: 8), Text('Table games', style: VText.d(20, weight: FontWeight.w900))]),
            const SizedBox(height: 8),
            grid(kGambleGames.where((g) => !g.risk)),
            const SizedBox(height: 18),
            Row(children: [Container(width: 4, height: 22, color: uniqueColor('gamble:risk')), const SizedBox(width: 8), Text('Risk games', style: VText.d(20, weight: FontWeight.w900))]),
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
                decoration: ShapeDecoration(shape: cutShape(cut: 9), gradient: LinearGradient(colors: [g.tint, Color.lerp(g.tint, VShadow(0xFF000000), 0.5)!]), shadows: [BoxShadow(color: g.tint.withValues(alpha: 0.5), blurRadius: 16)]),
                child: Icon(g.icon, color: VColors.white, size: 28),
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
          backgroundColor: const VColor(0xFF07090D),
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            title: Text(title.toUpperCase()),
            actions: [
              if (Mp.instance.tournament) ...[
                Center(child: Text('${Mp.instance.secondsLeft ~/ 60}:${(Mp.instance.secondsLeft % 60).toString().padLeft(2, '0')}  ', style: VText.d(18, weight: FontWeight.w900, color: Mp.instance.secondsLeft <= 20 ? VColors.red : VColors.white))),
                Center(child: Text('${fmt(Mp.instance.chips)} chips', style: VText.d(17, weight: FontWeight.w900, color: VColors.gold))),
                TextButton(onPressed: () => Mp.instance.submit(Mp.instance.chips, final_: true), child: const Text('Finish')),
              ] else
                Padding(padding: const EdgeInsets.only(right: 14), child: Center(child: CoinAmount(book.coins, size: 17))),
            ],
          ),
          extendBodyBehindAppBar: false,
          body: Container(
            decoration: BoxDecoration(gradient: RadialGradient(center: const Alignment(0, -0.3), radius: 1.2, colors: [Color.alphaBlend(color.withValues(alpha: 0.22), const VColor(0xFF101620)), const VColor(0xFF07090D)])),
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

/// 28.0: a casino chip, drawn: edge stripes, inner ring and its value.
class CasinoChip extends StatelessWidget {
  const CasinoChip({super.key, required this.label, required this.color, this.size = 46, this.selected = false});
  final String label;
  final Color color;
  final double size;
  final bool selected;
  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        transform: Matrix4.translationValues(0, selected ? -6 : 0, 0),
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(color: const VShadow(0xFF000000).withValues(alpha: 0.55), blurRadius: 6, offset: const Offset(0, 3)),
            if (selected) BoxShadow(color: color.withValues(alpha: 0.7), blurRadius: 14),
          ],
        ),
        child: CustomPaint(painter: _ChipPainter(color), child: Center(child: Text(label, style: VText.d(size * 0.28, weight: FontWeight.w900, color: VColors.white).copyWith(shadows: const [Shadow(color: VColors.black54, blurRadius: 3)])))),
      );
}

class _ChipPainter extends CustomPainter {
  _ChipPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero), r = size.width / 2;
    canvas.drawCircle(c, r, Paint()..shader = RadialGradient(colors: [Color.lerp(color, VColors.white, 0.2)!, color, Color.lerp(color, VColors.black, 0.35)!], stops: const [0, 0.7, 1]).createShader(Rect.fromCircle(center: c, radius: r)));
    // Edge stripes.
    final stripe = Paint()..color = VColors.white.withValues(alpha: 0.9);
    for (var i = 0; i < 8; i++) {
      final a = i * math.pi / 4;
      canvas.drawArc(Rect.fromCircle(center: c, radius: r * 0.92), a - 0.13, 0.26, false, stripe..style = PaintingStyle.stroke..strokeWidth = r * 0.16);
    }
    canvas.drawCircle(c, r * 0.66, Paint()..color = Color.lerp(color, VColors.black, 0.25)!);
    canvas.drawCircle(c, r * 0.66, Paint()..style = PaintingStyle.stroke..strokeWidth = r * 0.05..color = VColors.white.withValues(alpha: 0.7));
  }

  @override
  bool shouldRepaint(_ChipPainter old) => old.color != color;
}

/// Pick a bet with casino chips (28.0): tap a chip to set the bet, halve,
/// double or go max.
class BetPicker extends StatelessWidget {
  const BetPicker({super.key, required this.bet, required this.onChanged, this.enabled = true, this.color = VColors.gold});
  final int bet;
  final ValueChanged<int> onChanged;
  final bool enabled;
  final Color color;
  static const _chips = [(100, '100', VColor(0xFF3FA9E0)), (500, '500', VColor(0xFF2FB36B)), (1000, '1K', VColor(0xFFD7263D)), (5000, '5K', VColor(0xFF7A3FD8)), (25000, '25K', VColor(0xFF1B1F26))];
  @override
  Widget build(BuildContext context) {
    final coins = Mp.instance.tournament ? Mp.instance.chips : CardBook(AppScope.of(context).data).coins;
    void set(int v) {
      if (!enabled) return;
      sfxPlay('chip', volume: 0.5);
      HapticFeedback.selectionClick();
      onChanged(v.clamp(10, math.max(10, math.min(coins, 1000000))));
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: ShapeDecoration(
        gradient: LinearGradient(colors: [VColors.black.withValues(alpha: 0.6), Color.alphaBlend(color.withValues(alpha: 0.12), VColors.black.withValues(alpha: 0.5))]),
        shape: cutShape(cut: 12, side: BorderSide(color: color.withValues(alpha: 0.45))),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Text('Your bet', style: VText.m(9)),
          const SizedBox(width: 10),
          const WishCoin(size: 22),
          const SizedBox(width: 6),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
            child: Text(fmt(bet), key: ValueKey(bet), style: VText.d(26, weight: FontWeight.w900, color: color)),
          ),
          const Spacer(),
          _round(Icons.remove, enabled ? () => set(bet ~/ 2) : null),
          const SizedBox(width: 6),
          _round(Icons.add, enabled ? () => set(bet * 2) : null),
        ]),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final c in _chips)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: GestureDetector(onTap: enabled ? () => set(c.$1) : null, child: Opacity(opacity: enabled ? 1 : 0.5, child: CasinoChip(label: c.$2, color: c.$3, selected: bet == c.$1))),
              ),
            GestureDetector(onTap: enabled ? () => set(coins) : null, child: Opacity(opacity: enabled ? 1 : 0.5, child: CasinoChip(label: 'Max', color: const VColor(0xFFB8860B), selected: bet == coins))),
          ]),
        ),
      ]),
    );
  }

  Widget _round(IconData i, VoidCallback? f) => Material(
        color: VColors.white.withValues(alpha: 0.08),
        shape: const CircleBorder(),
        child: InkWell(customBorder: const CircleBorder(), onTap: f, child: Padding(padding: const EdgeInsets.all(6), child: Icon(i, size: 18, color: f == null ? VColors.white30 : VColors.white))),
      );
}

/// A big "+5,000" or "LOST" banner after a round (28.0: a glowing plate, and
/// a shower of coins on wins).
class ResultLine extends StatelessWidget {
  const ResultLine({super.key, required this.text, required this.win});
  final String text;
  final bool? win;
  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 320),
        transitionBuilder: (c, a) => ScaleTransition(scale: CurvedAnimation(parent: a, curve: Curves.easeOutBack), child: FadeTransition(opacity: a, child: c)),
        child: win == null
            ? const SizedBox(height: 50, key: ValueKey('none'))
            : Stack(key: ValueKey(text), clipBehavior: Clip.none, alignment: Alignment.center, children: [
                if (win!) const Positioned.fill(child: IgnorePointer(child: CoinShower())),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
                  decoration: ShapeDecoration(
                    gradient: LinearGradient(colors: win! ? const [VColor(0xFF0E5E3A), VColor(0xFF1FA463)] : const [VColor(0xFF5E0E1A), VColor(0xFFB0303C)]),
                    shape: cutShape(cut: 10, side: BorderSide(color: (win! ? VColors.green : VColors.red).withValues(alpha: 0.9))),
                    shadows: [BoxShadow(color: (win! ? VColors.green : VColors.red).withValues(alpha: 0.45), blurRadius: 22)],
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (win!) ...[const WishCoin(size: 24), const SizedBox(width: 8)],
                    Text(text, style: VText.d(28, weight: FontWeight.w900, color: VColors.white)),
                  ]),
                ),
              ]),
      );
}

/// Coins bursting out and falling, once.
class CoinShower extends StatefulWidget {
  const CoinShower({super.key});
  @override
  State<CoinShower> createState() => _CoinShowerState();
}

class _CoinShowerState extends State<CoinShower> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..forward();
  final _seeds = [for (var i = 0; i < 18; i++) (_rng.nextDouble() * 2 - 1, _rng.nextDouble(), _rng.nextDouble())];
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (context, _) => CustomPaint(painter: _ShowerPainter(_c.value, _seeds)),
      );
}

class _ShowerPainter extends CustomPainter {
  _ShowerPainter(this.t, this.seeds);
  final double t;
  final List<(double, double, double)> seeds;
  @override
  void paint(Canvas canvas, Size size) {
    if (t >= 1) return;
    final c = size.center(Offset.zero);
    for (final s in seeds) {
      final vx = s.$1 * 160, vy = -140 - s.$2 * 160;
      final p = c + Offset(vx * t, vy * t + 420 * t * t);
      final a = (1 - t).clamp(0.0, 1.0);
      final w = 9 * (0.4 + 0.6 * (math.cos((t * 12 + s.$3 * 6)).abs()));
      canvas.drawOval(Rect.fromCenter(center: p, width: w, height: 9), Paint()..color = const VColor(0xFFFFC94D).withValues(alpha: a));
      canvas.drawOval(Rect.fromCenter(center: p, width: w * 0.55, height: 5), Paint()..color = const VColor(0xFFB8860B).withValues(alpha: a));
    }
  }

  @override
  bool shouldRepaint(_ShowerPainter old) => old.t != t;
}

ButtonStyle playStyle(Color c) => FilledButton.styleFrom(backgroundColor: c, foregroundColor: VColors.black, padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16), textStyle: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16));

// ---------------------------------------------------------------- 12. wheel

const _wheelMults = [0.0, 1.5, 0.0, 2.0, 0.0, 1.2, 0.0, 3.0, 0.5, 1.5, 0.0, 5.0, 0.0, 1.2, 0.5, 2.0, 0.0, 10.0, 0.0, 1.5];

class WheelGame extends StatefulWidget {
  const WheelGame({super.key});
  @override
  State<WheelGame> createState() => _WheelGameState();
}

class _WheelGameState extends State<WheelGame> with SingleTickerProviderStateMixin {
  int bet = 500, landed = -1;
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
      landed = -1;
    });
    var last = -1;
    PackSfx.instance.preloadTicks();
    void tick() {
      final k = ((from + (to - from) * Curves.easeOutQuart.transform(ctl.value)) * _wheelMults.length).floor();
      if (k != last) {
        last = k;
        PackSfx.instance.tick(volume: 0.35);
      }
    }

    ctl.addListener(tick);
    await ctl.forward(from: 0);
    ctl.removeListener(tick);
    if (!mounted) return;
    final paid = (bet * _wheelMults[i]).round();
    sfxPlay('spin_land', volume: 0.6);
    settle(context, bet, paid, 'Wheel Spin');
    setState(() {
      landed = i;
      busy = false;
      win = paid > 0;
      msg = paid > bet ? '${_wheelMults[i]}× · +${fmt(paid - bet)}' : paid > 0 ? '${_wheelMults[i]}× · back ${fmt(paid)}' : 'Lost ${fmt(bet)}';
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
        SizedBox(width: double.infinity, child: FilledButton(style: playStyle(VColors.gold), onPressed: busy ? null : _spin, child: const Text('Spin the wheel'))),
      ]),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        AnimatedBuilder(
          animation: ctl,
          builder: (context, _) {
            final pos = from + (to - from) * Curves.easeOutQuart.transform(ctl.value);
            // The flapper is pushed by each pin and springs back.
            final frac = (pos * _wheelMults.length) % 1;
            final flap = busy ? -(1 - frac) * 0.5 : 0.0;
            return Stack(alignment: Alignment.topCenter, children: [
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Transform.rotate(
                  angle: pos * 2 * math.pi,
                  child: CustomPaint(size: Size.square(size), painter: MultWheelPainter([for (final m in _wheelMults) m == 0 ? '0×' : '$m×'], [for (final m in _wheelMults) _multColor(m)], highlight: landed)),
                ),
              ),
              Transform.rotate(
                angle: flap,
                alignment: Alignment.topCenter,
                child: CustomPaint(size: const Size(34, 48), painter: _FlapperPainter()),
              ),
            ]);
          },
        ),
        const SizedBox(height: 16),
        ResultLine(text: msg, win: win),
      ]),
    );
  }
}

Color _multColor(double m) => m == 0
    ? const VColor(0xFF2A2F37)
    : m < 1
        ? const VColor(0xFF5B6470)
        : m < 2
            ? const VColor(0xFF3FA9FF)
            : m < 4
                ? const VColor(0xFFB36BFF)
                : m < 8
                    ? const VColor(0xFFFF8A1F)
                    : const VColor(0xFFFFC23D);

/// 28.3: a casino prize wheel: gold rim with lights, glossy segments, pins
/// between them and a hub with the VALOWISH mark.
class MultWheelPainter extends CustomPainter {
  MultWheelPainter(this.labels, this.colors, {this.highlight = -1});
  final List<String> labels;
  final List<Color> colors;
  final int highlight;
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    final n = labels.length;
    final seg = 2 * math.pi / n;
    canvas.drawCircle(c, r, Paint()..shader = const SweepGradient(colors: [VColor(0xFFFFE08A), VColor(0xFFB8860B), VColor(0xFFFFF4C2), VColor(0xFFB8860B), VColor(0xFFFFE08A)]).createShader(Rect.fromCircle(center: c, radius: r)));
    canvas.drawCircle(c, r * 0.9, Paint()..color = const VColor(0xFF3A2600));
    final ring = Rect.fromCircle(center: c, radius: r * 0.88);
    for (var i = 0; i < n; i++) {
      final start = -math.pi / 2 - seg / 2 + i * seg;
      final col = colors[i];
      canvas.drawArc(ring, start, seg, true, Paint()..shader = RadialGradient(colors: [Color.lerp(col, VColors.black, 0.35)!, col, Color.lerp(col, VColors.white, 0.2)!], stops: const [0.2, 0.75, 1]).createShader(ring));
      if (i == highlight) canvas.drawArc(ring, start, seg, true, Paint()..color = VColors.white.withValues(alpha: 0.3));
      final tp = TextPainter(text: TextSpan(text: labels[i], style: TextStyle(color: VColors.white, fontSize: r * 0.08, fontWeight: FontWeight.w900, shadows: const [Shadow(color: VColors.black87, blurRadius: 4)])), textDirection: TextDirection.ltr)..layout();
      final a = start + seg / 2;
      canvas.save();
      canvas.translate(c.dx + math.cos(a) * r * 0.66, c.dy + math.sin(a) * r * 0.66);
      canvas.rotate(a + math.pi / 2);
      tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
      canvas.restore();
      canvas.drawLine(c + Offset(math.cos(start), math.sin(start)) * r * 0.25, c + Offset(math.cos(start), math.sin(start)) * r * 0.88, Paint()..color = VColors.black.withValues(alpha: 0.35)..strokeWidth = 1.5);
      // Pin and a light on the rim.
      final pin = c + Offset(math.cos(start), math.sin(start)) * r * 0.86;
      canvas.drawCircle(pin, r * 0.025, Paint()..color = const VColor(0xFFFFF4C2));
      final bulb = c + Offset(math.cos(a), math.sin(a)) * r * 0.95;
      canvas.drawCircle(bulb, r * 0.022, Paint()..color = i.isEven ? const VColor(0xFFFFF4C2) : const VColor(0xFFFF8A8A));
    }
    // Hub.
    canvas.drawCircle(c, r * 0.22, Paint()..shader = const RadialGradient(center: Alignment(-0.3, -0.3), colors: [VColor(0xFF3A3F47), VColor(0xFF111418)]).createShader(Rect.fromCircle(center: c, radius: r * 0.22)));
    canvas.drawCircle(c, r * 0.22, Paint()..style = PaintingStyle.stroke..strokeWidth = 3..color = const VColor(0xFFFFD25A));
    canvas.drawCircle(c, r * 0.08, Paint()..color = const VColor(0xFFFFD25A));
  }

  @override
  bool shouldRepaint(MultWheelPainter o) => o.highlight != highlight;
}

/// The wheel's pointer.
class _FlapperPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final path = Path()
      ..moveTo(w / 2, h)
      ..lineTo(0, h * 0.3)
      ..quadraticBezierTo(w / 2, -h * 0.1, w, h * 0.3)
      ..close();
    canvas.drawShadow(path, VColors.black, 4, false);
    canvas.drawPath(path, Paint()..shader = const LinearGradient(colors: [VColor(0xFFFF6A78), VColor(0xFFB0303C)]).createShader(Offset.zero & size));
    canvas.drawPath(path, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = VColors.white70);
    canvas.drawCircle(Offset(w / 2, h * 0.3), w * 0.12, Paint()..color = const VColor(0xFFFFD25A));
  }

  @override
  bool shouldRepaint(_FlapperPainter old) => false;
}

// ---------------------------------------------------------------- 13. lucky number

class LuckyNumberGame extends StatefulWidget {
  const LuckyNumberGame({super.key});
  @override
  State<LuckyNumberGame> createState() => _LuckyNumberGameState();
}

class _LuckyNumberGameState extends State<LuckyNumberGame> {
  int bet = 200, pick = 50, shown = 0, tumble = 0;
  bool busy = false;
  bool? win;
  String msg = '';

  Future<void> _draw() async {
    if (busy || !takeBet(context, bet, 'Lucky Number')) return;
    final n = _rng.nextInt(100) + 1;
    setState(() {
      busy = true;
      win = null;
      shown = 0;
    });
    // The balls tumble in the globe, then one pops out.
    PackSfx.instance.preloadTicks();
    for (var i = 0; i < 26; i++) {
      await Future.delayed(Duration(milliseconds: 45 + i * 5));
      if (!mounted) return;
      PackSfx.instance.tick(volume: 0.25);
      setState(() => tumble++);
    }
    sfxPlay('reveal_tap', volume: 0.8);
    HapticFeedback.mediumImpact();
    setState(() => shown = n);
    await Future.delayed(const Duration(milliseconds: 500));
    if (!mounted) return;
    final d = (n - pick).abs();
    final mult = d == 0 ? 90 : d <= 2 ? 8 : d <= 5 ? 2 : 0;
    settle(context, bet, bet * mult, 'Lucky Number');
    setState(() {
      busy = false;
      win = mult > 0;
      msg = mult > 0 ? '$mult× · +${fmt(bet * mult - bet)}' : 'Lost ${fmt(bet)}';
    });
  }

  @override
  Widget build(BuildContext context) => GambleTable(
        title: 'Lucky Number',
        color: const VColor(0xFFFF6EC7),
        bottom: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Text('Your number', style: VText.m(10)),
            Expanded(child: Slider(value: pick.toDouble(), min: 1, max: 100, divisions: 99, onChanged: busy ? null : (v) => setState(() => pick = v.round()))),
            Text('$pick', style: VText.d(22, weight: FontWeight.w900)),
          ]),
          BetPicker(bet: bet, enabled: !busy, color: const VColor(0xFFFF6EC7), onChanged: (v) => setState(() => bet = v)),
          const SizedBox(height: 10),
          SizedBox(width: double.infinity, child: FilledButton(style: playStyle(const VColor(0xFFFF6EC7)), onPressed: busy ? null : _draw, child: const Text('Draw'))),
        ]),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
            // The glass globe of numbered balls.
            SizedBox(width: 180, height: 180, child: CustomPaint(painter: _GlobePainter(tumble, busy))),
            const SizedBox(width: 16),
            // The drawn ball.
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 420),
              transitionBuilder: (c, a) => SlideTransition(position: Tween(begin: const Offset(-1.4, -0.6), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutBack)), child: RotationTransition(turns: Tween(begin: -0.5, end: 0.0).animate(a), child: c)),
              child: _LottoBall(key: ValueKey(shown), n: shown, size: 110),
            ),
          ]),
          const SizedBox(height: 14),
          // Where the draw landed against your number.
          _NumberLine(pick: pick, drawn: shown),
          const SizedBox(height: 12),
          ResultLine(text: msg, win: win),
          Text('Exact 90× · within 2: 8× · within 5: 2×', style: VText.b(12, color: VColors.white60)),
        ]),
      );
}

/// 45.0: a drawn ball (0: not drawn yet).
class LottoBall extends StatelessWidget {
  const LottoBall({super.key, required this.n, required this.size});
  final int n;
  final double size;
  @override
  Widget build(BuildContext context) => _LottoBall(n: n, size: size);
}

class _LottoBall extends StatelessWidget {
  const _LottoBall({super.key, required this.n, required this.size});
  final int n;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(center: const Alignment(-0.35, -0.4), colors: n == 0 ? const [VColor(0xFF8A919C), VColor(0xFF3A3F47)] : const [VColor(0xFFFFB8E6), VColor(0xFFFF6EC7), VColor(0xFF8A1F5E)]),
          boxShadow: [BoxShadow(color: const VColor(0xFFFF6EC7).withValues(alpha: n == 0 ? 0 : 0.5), blurRadius: 24)],
        ),
        alignment: Alignment.center,
        child: Container(
          width: size * 0.62,
          height: size * 0.62,
          alignment: Alignment.center,
          decoration: const BoxDecoration(shape: BoxShape.circle, color: VColors.white),
          child: Text(n == 0 ? '?' : '$n', style: VText.d(size * 0.3, color: const VColor(0xFF15181D), weight: FontWeight.w900)),
        ),
      );
}

class _GlobePainter extends CustomPainter {
  _GlobePainter(this.tumble, this.busy);
  final int tumble;
  final bool busy;
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero), r = size.width / 2;
    canvas.drawCircle(c, r, Paint()..shader = RadialGradient(center: const Alignment(-0.3, -0.4), colors: [VColors.white.withValues(alpha: 0.18), VColors.white.withValues(alpha: 0.04)]).createShader(Rect.fromCircle(center: c, radius: r)));
    final rng = math.Random(busy ? tumble : 7);
    for (var i = 0; i < 18; i++) {
      final a = rng.nextDouble() * 2 * math.pi, d = busy ? rng.nextDouble() * r * 0.72 : r * (0.45 + (i % 3) * 0.12);
      final p = busy ? c + Offset(math.cos(a), math.sin(a)) * d : Offset(c.dx - r * 0.6 + (i % 6) * r * 0.24, c.dy + r * 0.55 - (i ~/ 6) * r * 0.2);
      canvas.drawCircle(p, r * 0.11, Paint()..shader = RadialGradient(center: const Alignment(-0.3, -0.3), colors: [VColors.white, i.isEven ? const VColor(0xFFFF6EC7) : const VColor(0xFF7FD4FF)]).createShader(Rect.fromCircle(center: p, radius: r * 0.11)));
    }
    canvas.drawCircle(c, r, Paint()..style = PaintingStyle.stroke..strokeWidth = 3..color = VColors.white38);
    canvas.drawArc(Rect.fromCircle(center: c, radius: r * 0.85), -2.6, 0.9, false, Paint()..style = PaintingStyle.stroke..strokeWidth = 5..strokeCap = StrokeCap.round..color = VColors.white.withValues(alpha: 0.35));
    // The stand.
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: c + Offset(0, r + 4), width: r * 1.1, height: 12), const Radius.circular(6)), Paint()..color = const VColor(0xFFB8860B));
  }

  @override
  bool shouldRepaint(_GlobePainter o) => o.tumble != tumble || o.busy != busy;
}

/// A 1 to 100 line: your number, the bands that pay, and the draw.
class _NumberLine extends StatelessWidget {
  const _NumberLine({required this.pick, required this.drawn});
  final int pick, drawn;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, b) {
        final w = math.min(b.maxWidth - 32, 460.0);
        double x(num n) => (n - 1) / 99 * w;
        Widget band(int d, Color c) => Positioned(left: x(math.max(1, pick - d)), width: x(math.min(100, pick + d)) - x(math.max(1, pick - d)) + 2, top: 8, height: 12, child: Container(color: c));
        return SizedBox(
          width: w,
          height: 46,
          child: Stack(clipBehavior: Clip.none, children: [
            Positioned(left: 0, right: 0, top: 12, height: 4, child: Container(color: VColors.white12)),
            band(5, const VColor(0xFF3FA9FF).withValues(alpha: 0.5)),
            band(2, const VColor(0xFFB36BFF).withValues(alpha: 0.7)),
            Positioned(left: x(pick) - 2, top: 2, width: 4, height: 24, child: Container(color: const VColor(0xFFFFD25A))),
            Positioned(left: x(pick) - 20, top: 28, width: 40, child: Text('$pick', textAlign: TextAlign.center, style: VText.b(11, weight: FontWeight.w900, color: const VColor(0xFFFFD25A)))),
            if (drawn > 0) ...[
              Positioned(left: x(drawn) - 7, top: 7, child: Container(width: 14, height: 14, decoration: const BoxDecoration(shape: BoxShape.circle, color: VColor(0xFFFF6EC7), boxShadow: [BoxShadow(color: VColor(0xFFFF6EC7), blurRadius: 8)]))),
            ],
            Positioned(left: 0, top: 28, child: Text('1', style: VText.m(8))),
            Positioned(right: 0, top: 28, child: Text('100', style: VText.m(8))),
          ]),
        );
      });
}

// ---------------------------------------------------------------- 14. treasure chest

class ChestGame extends StatefulWidget {
  const ChestGame({super.key});
  @override
  State<ChestGame> createState() => _ChestGameState();
}

class _ChestGameState extends State<ChestGame> {
  int bet = 500, opened = -1, chosen = -1;
  List<double> prizes = const [];
  bool? win;
  String msg = '';

  void _deal() {
    if (!takeBet(context, bet, 'Treasure Chest')) return;
    final l = [2.5, 0.4, 0.0]..shuffle(_rng);
    setState(() {
      prizes = l;
      opened = -1;
      chosen = -1;
      win = null;
      msg = '';
    });
  }

  Future<void> _open(int i) async {
    if (prizes.isEmpty || opened >= 0 || chosen >= 0) return;
    setState(() => chosen = i);
    PackSfx.instance.play('crate-open', 0.6);
    HapticFeedback.mediumImpact();
    await Future.delayed(const Duration(milliseconds: 650));
    if (!mounted) return;
    final paid = (bet * prizes[i]).round();
    settle(context, bet, paid, 'Treasure Chest');
    setState(() {
      opened = i;
      win = paid > 0;
      msg = paid > bet ? '${prizes[i]}× · +${fmt(paid - bet)}' : paid > 0 ? '${prizes[i]}× · back ${fmt(paid)}' : 'Empty · lost ${fmt(bet)}';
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
        SizedBox(width: double.infinity, child: FilledButton(style: playStyle(VColors.amber), onPressed: waiting ? null : _deal, child: Text(waiting ? 'Pick a chest' : 'Place bet'))),
      ]),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (var i = 0; i < 3; i++)
            GestureDetector(
              onTap: () => _open(i),
              child: _Chest(
                width: w,
                waiting: waiting && chosen < 0,
                open: chosen == i || opened >= 0,
                mine: chosen == i,
                prize: prizes.isEmpty ? null : prizes[i],
              ),
            ),
        ]),
        const SizedBox(height: 18),
        ResultLine(text: msg, win: win),
        Text('One chest has 2.5×, one has 0.4×, one is empty.', style: VText.b(12, color: VColors.white60)),
      ]),
    );
  }
}

/// A treasure chest: wood and iron bands; the lid lifts with light, coins
/// and the prize, or dust when it's empty.
class _Chest extends StatefulWidget {
  const _Chest({required this.width, required this.waiting, required this.open, required this.mine, required this.prize});
  final double width;
  final bool waiting, open, mine;
  final double? prize;
  @override
  State<_Chest> createState() => _ChestState();
}

class _ChestState extends State<_Chest> with TickerProviderStateMixin {
  late final AnimationController _wobble = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat();
  late final AnimationController _lid = AnimationController(vsync: this, duration: const Duration(milliseconds: 700), value: widget.open ? 1 : 0);

  @override
  void didUpdateWidget(_Chest old) {
    super.didUpdateWidget(old);
    if (widget.open != old.open) widget.open ? _lid.forward() : _lid.reverse();
  }

  @override
  void dispose() {
    _wobble.dispose();
    _lid.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.width;
    final good = (widget.prize ?? 0) > 0;
    return AnimatedBuilder(
      animation: Listenable.merge([_wobble, _lid]),
      builder: (context, _) {
        final wob = widget.waiting ? math.sin(_wobble.value * 2 * math.pi) * 0.03 : 0.0;
        final lid = Curves.easeOutBack.transform(_lid.value);
        return Transform.rotate(
          angle: wob,
          child: Container(
            width: w,
            height: w * 1.25,
            margin: const EdgeInsets.all(6),
            child: Stack(alignment: Alignment.bottomCenter, clipBehavior: Clip.none, children: [
              // Light and the prize rising out.
              if (_lid.value > 0.3)
                Positioned(
                  bottom: w * 0.45,
                  child: Opacity(
                    opacity: ((_lid.value - 0.3) / 0.7).clamp(0.0, 1.0),
                    child: Column(children: [
                      if (good) Container(width: w * 0.9, height: w * 0.4, decoration: BoxDecoration(gradient: RadialGradient(colors: [const VColor(0xFFFFE08A).withValues(alpha: widget.mine ? 0.8 : 0.35), Colors.transparent]))),
                      Text(widget.prize == null ? '' : widget.prize == 0 ? 'Empty' : '${widget.prize}×', style: VText.d(w * 0.2, weight: FontWeight.w900, color: good ? (widget.mine ? VColors.white : VColors.white70) : VColors.white38).copyWith(shadows: [Shadow(color: good ? const VColor(0xFFFFC94D) : VColors.black, blurRadius: 12)])),
                    ]),
                  ),
                ),
              // Body.
              Container(
                width: w,
                height: w * 0.6,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [VColor(0xFF8A5426), VColor(0xFF4A2A0E)]),
                  border: Border.all(color: const VColor(0xFF2A1806), width: 2),
                  boxShadow: [
                    BoxShadow(color: const VShadow(0xFF000000).withValues(alpha: 0.6), blurRadius: 10, offset: const Offset(0, 6)),
                    if (widget.mine && good) BoxShadow(color: const VColor(0xFFFFC94D).withValues(alpha: 0.6), blurRadius: 24),
                  ],
                ),
                child: Stack(children: [
                  // Iron bands and the lock.
                  for (final x in [0.12, 0.88]) Positioned(left: w * x - 5, top: 0, bottom: 0, child: Container(width: 10, color: const VColor(0xFF6A6F78))),
                  Center(
                    child: Container(
                      width: w * 0.2,
                      height: w * 0.22,
                      decoration: BoxDecoration(color: const VColor(0xFFD9B23A), borderRadius: BorderRadius.circular(4), border: Border.all(color: const VColor(0xFF7A5418))),
                      child: Icon(widget.open ? Icons.lock_open : Icons.lock, size: w * 0.13, color: const VColor(0xFF5A3A12)),
                    ),
                  ),
                  if (widget.open && good) ...[
                    for (var k = 0; k < 6; k++)
                      Positioned(left: w * (0.2 + k * 0.11), top: -w * 0.04 - (k.isEven ? 4 : 0), child: Container(width: w * 0.12, height: w * 0.06, decoration: BoxDecoration(color: const VColor(0xFFFFC94D), borderRadius: BorderRadius.circular(10), border: Border.all(color: const VColor(0xFFB8860B))))),
                  ],
                ]),
              ),
              // Lid, hinged at the back.
              Positioned(
                bottom: w * 0.58,
                child: Transform(
                  alignment: Alignment.topCenter,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.003)
                    ..rotateX(lid * 1.9),
                  child: Container(
                    width: w,
                    height: w * 0.32,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.vertical(top: Radius.circular(w * 0.3)),
                      gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [VColor(0xFFA0663A), VColor(0xFF6A3E16)]),
                      border: Border.all(color: const VColor(0xFF2A1806), width: 2),
                    ),
                    child: Stack(children: [for (final x in [0.12, 0.88]) Positioned(left: w * x - 5, top: 0, bottom: 0, child: Container(width: 10, color: const VColor(0xFF6A6F78)))]),
                  ),
                ),
              ),
            ]),
          ),
        );
      },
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
      sfxPlay('reveal_burst_3', volume: 0.8);
      HapticFeedback.heavyImpact();
      settle(context, bet, 0, 'Paint Roulette');
      setState(() {
        live = false;
        splat = true;
        win = false;
        msg = 'Splat! Lost ${fmt(bet)}';
      });
      return;
    }
    setState(() => pulled++);
    sfxPlay('reveal_tap', volume: 0.7);
    PackSfx.instance.play('chime${pulled.clamp(1, 6)}', 0.45);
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
        color: const VColor(0xFFFF6EC7),
        bottom: Column(mainAxisSize: MainAxisSize.min, children: [
          BetPicker(bet: bet, enabled: !live, color: const VColor(0xFFFF6EC7), onChanged: (v) => setState(() => bet = v)),
          const SizedBox(height: 10),
          if (!live)
            SizedBox(width: double.infinity, child: FilledButton(style: playStyle(const VColor(0xFFFF6EC7)), onPressed: _start, child: const Text('Load the paint')))
          else
            Row(children: [
              Expanded(child: FilledButton(style: playStyle(const VColor(0xFFFF6EC7)), onPressed: _pull, child: Text('Pull (${multFor(pulled + 1).toStringAsFixed(2)}×)'))),
              const SizedBox(width: 8),
              Expanded(child: FilledButton(style: playStyle(VColors.green), onPressed: pulled == 0 ? null : _cash, child: Text('Cash out ${multFor(pulled).toStringAsFixed(2)}×'))),
            ]),
        ]),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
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
                      color: i < pulled ? VColors.green.withValues(alpha: 0.7) : splat && i == splatAt ? const VColor(0xFFFF6EC7) : const VColor(0xFF2A2F37),
                      border: Border.all(color: VColors.white24, width: 2),
                    ),
                    child: Icon(i < pulled ? Icons.check : splat && i == splatAt ? Icons.format_paint : Icons.circle_outlined, color: VColors.white),
                  ),
                ),
              Icon(Icons.format_paint, size: 60, color: splat ? const VColor(0xFFFF6EC7) : VColors.white38),
            ]),
          ),
          if (splat) const IgnorePointer(child: _Splat(size: 340)),
          ]),
          const SizedBox(height: 14),
          ResultLine(text: msg, win: win),
          Text('One of six chambers hides a paint splat. Each safe pull raises the multiplier; cash out any time.', textAlign: TextAlign.center, style: VText.b(12, color: VColors.white60)),
        ]),
      );
}



/// A paint splat bursting over the table.
class _Splat extends StatefulWidget {
  const _Splat({required this.size});
  final double size;
  @override
  State<_Splat> createState() => _SplatState();
}

class _SplatState extends State<_Splat> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 600))..forward();
  final _blobs = [for (var i = 0; i < 14; i++) (_rng.nextDouble() * 2 * math.pi, 0.25 + _rng.nextDouble() * 0.7, 0.05 + _rng.nextDouble() * 0.1)];
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(animation: _c, builder: (context, _) => CustomPaint(painter: _SplatPainter(Curves.easeOutBack.transform(_c.value), _blobs))),
      );
}

class _SplatPainter extends CustomPainter {
  _SplatPainter(this.t, this.blobs);
  final double t;
  final List<(double, double, double)> blobs;
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero), r = size.width / 2;
    final paint = Paint()..color = const VColor(0xFFFF4FB0).withValues(alpha: 0.85);
    canvas.drawCircle(c, r * 0.32 * t, paint);
    for (final b in blobs) {
      final p = c + Offset(math.cos(b.$1), math.sin(b.$1)) * r * b.$2 * t;
      canvas.drawCircle(p, r * b.$3 * t, paint);
      canvas.drawLine(c, p, paint..strokeWidth = r * b.$3 * 0.8 * t..strokeCap = StrokeCap.round);
    }
    canvas.drawCircle(c + Offset(-r * 0.1, -r * 0.1), r * 0.08 * t, Paint()..color = VColors.white.withValues(alpha: 0.35));
  }

  @override
  bool shouldRepaint(_SplatPainter o) => o.t != t;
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
  static const _c = VColor(0xFFB0303C);
  int bet = 500, pulled = 0, bullet = -1, shake = 0;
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
      // 46.0: a new place every round, in a match too (it was the match's one number).
      bullet = math.Random().nextInt(6);
      win = null;
      msg = '';
    });
    // Spin the cylinder; it lands on chamber 0 (the first one to fire).
    _from = turn;
    _to = (turn / (2 * math.pi)).ceilToDouble() * 2 * math.pi + 4 * 2 * math.pi;
    PackSfx.instance.play('case-spin', 0.4);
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
      sfxPlay('reveal_burst_5', volume: 0.9);
      shake++;
      HapticFeedback.heavyImpact();
      settle(context, bet, 0, 'Russian Roulette');
      setState(() {
        live = false;
        bang = true;
        busy = false;
        win = false;
        msg = 'Bang! Lost ${fmt(bet)}';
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
      msg = 'Survived ${pulled}× · ${multFor(pulled).toStringAsFixed(2)}× · +${fmt(paid - bet)}';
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
            SizedBox(width: double.infinity, child: FilledButton(style: playStyle(_c), onPressed: busy ? null : _start, child: const Text('Load & spin the cylinder')))
          else
            Row(children: [
              Expanded(child: FilledButton(style: playStyle(_c), onPressed: busy ? null : _pull, child: Text('Pull the trigger (${multFor(pulled + 1).toStringAsFixed(2)}×)'))),
              const SizedBox(width: 8),
              Expanded(child: FilledButton(style: playStyle(VColors.green), onPressed: pulled == 0 || busy ? null : _cash, child: Text('Cash out ${multFor(pulled).toStringAsFixed(2)}×'))),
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
                  child: Shake(
                    trigger: shake,
                    child: Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
                      SizedBox(
                        width: 250,
                        height: 250,
                        child: CustomPaint(painter: _CylinderPainter(angle: _angle, pulled: pulled, bullet: bullet, reveal: bang || (!live && win == true), bang: bang)),
                      ),
                      if (bang) Positioned(top: -70, child: Boom(key: ValueKey('r$shake'), size: 160)),
                    ]),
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
                      color: i < pulled ? VColors.green : (bang && i == pulled ? _c : VColors.white12),
                    ),
                  ),
              ]),
              const SizedBox(height: 12),
              ResultLine(text: msg, win: win),
              Text('One round in six chambers. Each empty click pays more; the odds get worse every pull.', textAlign: TextAlign.center, style: VText.b(12, color: VColors.white60)),
            ]),
            if (flash.value > 0 && flash.value < 1)
              Positioned.fill(child: IgnorePointer(child: ColoredBox(color: VColors.white.withValues(alpha: (1 - flash.value) * 0.55)))),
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
    canvas.drawCircle(c, r * 0.96, Paint()..shader = const RadialGradient(colors: [VColor(0xFF5A606A), VColor(0xFF2A2E35), VColor(0xFF15171B)], stops: [0, 0.7, 1]).createShader(Rect.fromCircle(center: c, radius: r)));
    canvas.drawCircle(c, r * 0.96, Paint()..style = PaintingStyle.stroke..strokeWidth = 3..color = VColors.white24);
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(angle);
    // Flutes between the chambers.
    for (var i = 0; i < 6; i++) {
      final a = i * math.pi / 3 + math.pi / 6;
      canvas.drawCircle(Offset(math.cos(a) * r * 0.93, math.sin(a) * r * 0.93), r * 0.16, Paint()..color = const VColor(0xFF0E1013));
    }
    for (var i = 0; i < 6; i++) {
      // Chamber i sits at the top (firing position) after i turns.
      final a = -math.pi / 2 - i * math.pi / 3;
      final p = Offset(math.cos(a) * r * 0.55, math.sin(a) * r * 0.55);
      canvas.drawCircle(p, r * 0.2, Paint()..color = const VColor(0xFF07080A));
      canvas.drawCircle(p, r * 0.2, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = VColors.white30);
      final fired = i < pulled;
      if (reveal && i == bullet) {
        // The round: brass case, copper tip.
        canvas.drawCircle(p, r * 0.16, Paint()..color = bang ? const VColor(0xFFB0303C) : const VColor(0xFFD4A84A));
        canvas.drawCircle(p, r * 0.07, Paint()..color = bang ? const VColor(0xFFFFC2C7) : const VColor(0xFFB8733A));
      } else if (fired) {
        canvas.drawCircle(p, r * 0.06, Paint()..color = const VColor(0xFF3FD18B));
      }
    }
    canvas.drawCircle(Offset.zero, r * 0.14, Paint()..color = const VColor(0xFF3A3F47));
    canvas.drawCircle(Offset.zero, r * 0.05, Paint()..color = const VColor(0xFF15171B));
    canvas.restore();
    // The firing pin marker at the top.
    final tri = Path()
      ..moveTo(c.dx - 10, c.dy - r - 4)
      ..lineTo(c.dx + 10, c.dy - r - 4)
      ..lineTo(c.dx, c.dy - r + 12)
      ..close();
    canvas.drawPath(tri, Paint()..color = const VColor(0xFFB0303C));
  }

  @override
  bool shouldRepaint(covariant _CylinderPainter old) => old.angle != angle || old.pulled != pulled || old.reveal != reveal || old.bang != bang || old.bullet != bullet;
}
