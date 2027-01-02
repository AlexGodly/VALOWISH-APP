// VALOWISH 29.0: the premium Minigames home: the level showcase at the top,
// the Daily Five tile, the gift code banner and Play this week.
//
// Light on purpose: one short entrance animation each, a slow sheen that only
// repaints its own layer, and nothing moving in Potato mode.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../data/card_book.dart';
import '../data/minigames.dart';
import '../data/perf.dart';
import '../engine/engine.dart' show fmt;
import 'card_shop.dart' show CoinAmount, ShopClock;
import 'pack_rip.dart' show sfxPlay;
import 'pack_sfx.dart';
import 'leaderboards.dart' show LevelPlaceChip;
import 'theme.dart';
import 'wishcoin.dart';

// ---------------------------------------------------------------- shared

/// A title for each stretch of levels.
String levelTitle(int level) => level >= 100
    ? 'Immortal Collector'
    : level >= 60
        ? 'Legend'
        : level >= 40
            ? 'Master'
            : level >= 25
                ? 'Elite'
                : level >= 12
                    ? 'Veteran'
                    : level >= 5
                        ? 'Contender'
                        : 'Rookie';

Color levelColor(int level) => level >= 100
    ? const VColor(0xFFFF4D6D)
    : level >= 60
        ? const VColor(0xFFFFC23D)
        : level >= 40
            ? const VColor(0xFFB56CFF)
            : level >= 25
                ? const VColor(0xFF4FB8E8)
                : level >= 12
                    ? const VColor(0xFF3DDC97)
                    : const VColor(0xFFC9D1DB);

/// A slow light sweep across its child, every few seconds. Off in Potato mode.
class Sheen extends StatefulWidget {
  const Sheen({super.key, required this.child, this.color = VColors.white, this.period = const Duration(milliseconds: 4200), this.strength = 0.16});
  final Widget child;
  final Color color;
  final Duration period;
  final double strength;
  @override
  State<Sheen> createState() => _SheenState();
}

class _SheenState extends State<Sheen> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: widget.period);

  @override
  void initState() {
    super.initState();
    if (!liteEffects) c.repeat();
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (liteEffects) return widget.child;
    return Stack(children: [
      widget.child,
      Positioned.fill(
        child: IgnorePointer(
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: c,
              builder: (context, _) {
                // The sweep takes the first 35% of the period, then rests.
                final t = (c.value / 0.35).clamp(0.0, 1.0);
                if (t >= 1) return const SizedBox.shrink();
                final x = -1.6 + t * 3.2;
                return DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment(x - 0.5, -1),
                      end: Alignment(x + 0.5, 1),
                      colors: [Colors.transparent, widget.color.withValues(alpha: widget.strength), Colors.transparent],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- level showcase

class MiniHero extends StatelessWidget {
  const MiniHero({super.key, required this.username, required this.st, required this.book, required this.plays, required this.onCoins});
  final String username;
  final MiniStats st;
  final CardBook book;
  final int plays;
  final VoidCallback onCoins;

  @override
  Widget build(BuildContext context) {
    final lvl = st.level;
    final c = levelColor(lvl);
    final toNext = MiniStats.xpFor(lvl + 1) - st.xp;
    final span = MiniStats.xpFor(lvl + 1) - MiniStats.xpFor(lvl);
    final wide = MediaQuery.sizeOf(context).width >= 760;
    final ring = _LevelRing(level: lvl, progress: st.levelProgress, color: c, size: wide ? 150 : 118);

    final info = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Minigames', style: VText.m(10, color: c)),
      Text(levelTitle(lvl).toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(wide ? 34 : 26, weight: FontWeight.w900)),
      const SizedBox(height: 8),
      // The XP bar, filling once when the page opens.
      TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: st.levelProgress),
        duration: Duration(milliseconds: liteEffects ? 0 : 900),
        curve: Curves.easeOutCubic,
        builder: (context, v, _) => Container(
          height: 10,
          decoration: BoxDecoration(color: VColors.black.withValues(alpha: 0.4), borderRadius: BorderRadius.circular(6), border: Border.all(color: VColors.line)),
          child: Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: v.clamp(0.02, 1.0),
              child: DecoratedBox(decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), gradient: LinearGradient(colors: [c.withValues(alpha: 0.7), c]))),
            ),
          ),
        ),
      ),
      const SizedBox(height: 5),
      Row(children: [
        Text('${fmt(span - toNext)} / ${fmt(span)} XP', style: VText.b(11, weight: FontWeight.w800)),
        const Spacer(),
        Text('${fmt(toNext)} to level ${lvl + 1}', style: VText.b(11, color: VColors.muted)),
      ]),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: [
        _Pill(
          color: VColors.red,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.local_fire_department, size: 17, color: VColors.red),
            const SizedBox(width: 4),
            Text('${st.streak} day streak', style: VText.b(12, weight: FontWeight.w900)),
          ]),
        ),
        _Pill(
          color: c,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.card_giftcard, size: 16, color: c),
            const SizedBox(width: 5),
            Text('Level ${lvl + 1} pays ', style: VText.b(11, weight: FontWeight.w800, color: VColors.muted)),
            CoinAmount(MiniStats.levelReward(lvl + 1), size: 13),
          ]),
        ),
        LevelPlaceChip(username),
      ]),
    ]);

    final stats = <(IconData, int, String, Color)>[
      (Icons.sports_esports_outlined, plays, 'Plays', VColors.violet),
      (Icons.collections_bookmark_outlined, book.unique, 'Cards', VColors.green),
      (Icons.copy_all, book.duplicates, 'Duplicates', VColors.amber),
      (Icons.sports_esports, st.count('valorant'), 'VALORANT games', VColors.red),
      (Icons.sell_outlined, st.count('sold'), 'Quick sold', VColors.amber),
      (Icons.storefront_outlined, st.count('market'), 'Sold to players', const VColor(0xFF4FB8E8)),
      (Icons.shopping_bag_outlined, st.count('bought'), 'Bought from players', VColors.violet),
      (Icons.swap_horiz, st.count('trades'), 'Trades', VColors.green),
      (Icons.casino_outlined, st.count('gamble'), 'Gambling plays', const VColor(0xFFFF6FB5)),
      (Icons.card_giftcard, st.count('gifts'), 'Gifts sent', VColors.gold),
      (Icons.redeem, st.count('giftsIn'), 'Gifts received', VColors.gold),
    ];

    return Container(
      decoration: ShapeDecoration(
        shape: cutShape(cut: 16, side: BorderSide(color: c.withValues(alpha: 0.55), width: 1.4)),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.alphaBlend(c.withValues(alpha: 0.16), VColors.panel), VColors.panel, Color.alphaBlend(VColors.red.withValues(alpha: 0.12), VColors.panel)]),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(children: [
        // A soft glow behind the ring (drawn once).
        Positioned(left: -60, top: -60, child: IgnorePointer(child: Container(width: 280, height: 280, decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [c.withValues(alpha: 0.22), Colors.transparent]))))),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.center, children: [ring, SizedBox(width: wide ? 22 : 14), Expanded(child: info)]),
            const SizedBox(height: 16),
            // The stats: a scrolling row on phones, a grid on wide screens.
            if (wide)
              Wrap(spacing: 8, runSpacing: 8, children: [for (final x in stats) SizedBox(width: 150, child: _StatTile(x))])
            else
              SizedBox(
                height: 74,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: stats.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, i) => SizedBox(width: 118, child: _StatTile(stats[i])),
                ),
              ),
          ]),
        ),
      ]),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.child, required this.color});
  final Widget child;
  final Color color;
  @override
  Widget build(BuildContext context) => Material(
        color: VColors.black.withValues(alpha: 0.35),
        shape: StadiumBorder(side: BorderSide(color: color.withValues(alpha: 0.6))),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: null,
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7), child: child),
        ),
      );
}

class _StatTile extends StatelessWidget {
  const _StatTile(this.s);
  final (IconData, int, String, Color) s;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(10, 9, 10, 8),
        decoration: ShapeDecoration(color: VColors.black.withValues(alpha: 0.28), shape: cutShape(cut: 8, side: BorderSide(color: s.$4.withValues(alpha: 0.35)))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
          Row(children: [
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(shape: BoxShape.circle, color: s.$4.withValues(alpha: 0.18)),
              child: Icon(s.$1, size: 14, color: s.$4),
            ),
            const SizedBox(width: 6),
            Flexible(child: Text(fmt(s.$2), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(20, weight: FontWeight.w900))),
          ]),
          const SizedBox(height: 3),
          Text(s.$3.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(8)),
        ]),
      );
}

class _LevelRing extends StatelessWidget {
  const _LevelRing({required this.level, required this.progress, required this.color, required this.size});
  final int level;
  final double progress, size;
  final Color color;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: progress),
        duration: Duration(milliseconds: liteEffects ? 0 : 1100),
        curve: Curves.easeOutCubic,
        builder: (context, v, _) => SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: _RingPainter(v, color),
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('Level', style: VText.m(size * 0.07, color: color)),
                Text('$level', style: VText.d(size * (level >= 100 ? 0.27 : 0.33), weight: FontWeight.w900, color: VColors.white)),
                Text('${(v * 100).round()}%', style: VText.b(size * 0.08, weight: FontWeight.w800, color: VColors.muted)),
              ]),
            ),
          ),
        ),
      );
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.v, this.c);
  final double v;
  final Color c;
  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2;
    final center = size.center(Offset.zero);
    final stroke = r * 0.13;
    final rect = Rect.fromCircle(center: center, radius: r - stroke);
    // Inner disc.
    canvas.drawCircle(center, r - stroke * 1.6, Paint()..color = VColors.black.withValues(alpha: 0.35));
    // Ticks round the ring.
    final tick = Paint()
      ..color = VColors.white.withValues(alpha: 0.12)
      ..strokeWidth = 1.5;
    for (var i = 0; i < 40; i++) {
      final a = i / 40 * 2 * math.pi;
      final d = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(center + d * (r - stroke * 0.25), center + d * (r - stroke * 0.05), tick);
    }
    canvas.drawArc(rect, 0, 2 * math.pi, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = VColors.white.withValues(alpha: 0.07));
    if (v <= 0) return;
    final sweep = 2 * math.pi * v.clamp(0.0, 1.0);
    canvas.drawArc(
      rect,
      -math.pi / 2,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = stroke
        ..shader = SweepGradient(
          startAngle: 0,
          endAngle: 2 * math.pi,
          transform: const GradientRotation(-math.pi / 2),
          colors: [c.withValues(alpha: 0.55), c, VColors.white],
          stops: const [0, 0.85, 1],
        ).createShader(rect),
    );
    // A bright dot at the tip.
    final a = -math.pi / 2 + sweep;
    canvas.drawCircle(center + Offset(math.cos(a), math.sin(a)) * (r - stroke), stroke * 0.42, Paint()..color = VColors.white);
  }

  @override
  bool shouldRepaint(_RingPainter o) => o.v != v || o.c != c;
}

// ---------------------------------------------------------------- WishCoin balance

/// 30.0: the WishCoin balance, big and clear, in its own section of the hub.
/// Big balances shrink to fit instead of being cut off.
class WalletCard extends StatelessWidget {
  const WalletCard({super.key, required this.st, required this.onHistory, required this.onShop, required this.onEarn});
  final MiniStats st;
  final VoidCallback onHistory, onShop, onEarn;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    var today = 0, spentToday = 0;
    for (final x in st.coinLog) {
      final at = DateTime.tryParse('${x['at']}')?.toLocal();
      if (at == null || at.year != now.year || at.month != now.month || at.day != now.day) continue;
      final n = (x['n'] as num?)?.toInt() ?? 0;
      n >= 0 ? today += n : spentToday -= n;
    }
    final wide = MediaQuery.sizeOf(context).width >= 700;
    Widget btn(IconData i, String t, VoidCallback f, {bool primary = false}) => Expanded(
          child: Material(
            color: primary ? VColors.gold : VColors.black.withValues(alpha: 0.35),
            shape: cutShape(cut: 8, side: BorderSide(color: VColors.gold.withValues(alpha: primary ? 1 : 0.55))),
            child: InkWell(
              onTap: () {
                sfxPlay('reveal_tap', volume: 0.45);
                f();
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 11),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(i, size: 17, color: primary ? VColors.black : VColors.gold),
                  const SizedBox(width: 6),
                  Text(t, style: VText.d(14, weight: FontWeight.w900, color: primary ? VColors.black : VColors.white)),
                ]),
              ),
            ),
          ),
        );
    return Material(
      color: Colors.transparent,
      shape: cutShape(cut: 16, side: BorderSide(color: VColors.gold.withValues(alpha: 0.85), width: 1.5)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onHistory,
        child: Sheen(
          color: const VColor(0xFFFFE6A3),
          strength: 0.14,
          child: Container(
            decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [VColor(0xFF3D2E0D), VColor(0xFF1B1609), VColor(0xFF2E2310)])),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Text('WishCoin balance', style: VText.m(10, color: VColors.gold)),
                const Spacer(),
                Text('History', style: VText.m(9, color: const VColor(0xFFD9C79A))),
                const Icon(Icons.chevron_right, size: 16, color: VColor(0xFFD9C79A)),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                // One big coin, glowing.
                Container(
                  decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: VColors.gold.withValues(alpha: 0.45), blurRadius: 22)]),
                  child: WishCoin(size: wide ? 60 : 50),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: st.coins.toDouble()),
                      duration: Duration(milliseconds: liteEffects ? 0 : 900),
                      curve: Curves.easeOutCubic,
                      builder: (context, v, _) => Text(
                        fmt(v.round()),
                        maxLines: 1,
                        style: VText.d(wide ? 60 : 50, weight: FontWeight.w900, color: const VColor(0xFFFFD873)).copyWith(shadows: [Shadow(color: VColors.gold.withValues(alpha: 0.5), blurRadius: 18)]),
                      ),
                    ),
                  ),
                ),
              ]),
              const SizedBox(height: 8),
              Wrap(spacing: 14, runSpacing: 4, children: [
                _walletStat(Icons.arrow_upward, '+${fmt(today)}', 'today', VColors.green),
                if (spentToday > 0) _walletStat(Icons.arrow_downward, '−${fmt(spentToday)}', 'spent today', VColors.red),
                _walletStat(Icons.savings_outlined, fmt(st.earned), 'earned all time', const VColor(0xFFD9C79A)),
              ]),
              const SizedBox(height: 12),
              Row(children: [
                btn(Icons.storefront, 'SHOP', onShop, primary: true),
                const SizedBox(width: 8),
                btn(Icons.savings_outlined, 'EARN MORE', onEarn),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

Widget _walletStat(IconData i, String v, String k, Color c) => Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(i, size: 14, color: c),
      const SizedBox(width: 3),
      Text(v, style: VText.b(13, weight: FontWeight.w900, color: c)),
      const SizedBox(width: 4),
      Text(k, style: VText.b(12, color: const VColor(0xFFBFAE84))),
    ]);

// ---------------------------------------------------------------- Daily Five tile

class DailyFiveTile extends StatelessWidget {
  const DailyFiveTile({super.key, required this.score, required this.done, required this.color, required this.onTap});
  final int score;
  final bool done;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = done ? VColors.green : color;
    return Material(
      color: VColors.panel,
      shape: cutShape(cut: 14, side: BorderSide(color: c.withValues(alpha: 0.8), width: 1.4)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          sfxPlay('reveal_tap', volume: 0.5);
          onTap();
        },
        child: Sheen(
          color: c,
          strength: done ? 0 : 0.14,
          child: Container(
            decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.centerLeft, end: Alignment.centerRight, colors: [c.withValues(alpha: 0.26), VColors.panel, VColors.panel])),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Row(children: [
              // Five question marks, or your five results.
              SizedBox(
                width: 92,
                height: 64,
                child: Stack(clipBehavior: Clip.none, children: [
                  for (var k = 0; k < 5; k++)
                    Positioned(
                      left: k * 15.0,
                      top: (k - 2).abs() * 4.0,
                      child: Transform.rotate(
                        angle: (k - 2) * 0.12,
                        child: Container(
                          width: 32,
                          height: 44,
                          alignment: Alignment.center,
                          decoration: ShapeDecoration(
                            color: done ? (k < score ? VColors.green : VColors.panel2) : Color.alphaBlend(c.withValues(alpha: 0.25 + k * 0.08), VColors.panel2),
                            shape: cutShape(cut: 5, side: BorderSide(color: done ? (k < score ? VColors.green : VColors.line) : c.withValues(alpha: 0.8))),
                            shadows: const [BoxShadow(color: VShadow(0x8A000000), blurRadius: 6, offset: Offset(0, 2))],
                          ),
                          child: done
                              ? Icon(k < score ? Icons.check : Icons.close, size: 16, color: k < score ? VColors.black : VColors.muted)
                              : Text('?', style: VText.d(18, weight: FontWeight.w900, color: VColors.white)),
                        ),
                      ),
                    ),
                ]),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Text(done ? 'Done today' : 'Today · ${MiniStats.today()}', style: VText.m(9, color: c)),
                    const SizedBox(width: 8),
                    Icon(Icons.schedule, size: 11, color: VColors.muted),
                    const SizedBox(width: 3),
                    ShopClock(seconds: CardBook.secondsToNextDay, color: VColors.muted),
                  ]),
                  Text('Daily five', style: VText.d(24, weight: FontWeight.w900)),
                  Text(done ? 'You got $score of 5. Tap to see your answers.' : 'Five questions, the same for everyone today.', maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(12, color: VColors.muted)),
                ]),
              ),
              const SizedBox(width: 10),
              done
                  ? Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: ShapeDecoration(color: VColors.green.withValues(alpha: 0.15), shape: cutShape(cut: 8, side: const BorderSide(color: VColors.green))),
                      child: Text('$score/5', style: VText.d(22, weight: FontWeight.w900, color: VColors.green)),
                    )
                  : Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: ShapeDecoration(color: c, shape: cutShape(cut: 8)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.play_arrow_rounded, color: VColors.white, size: 20),
                        Text('Play', style: VText.d(16, weight: FontWeight.w900, color: VColors.white)),
                      ]),
                    ),
            ]),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- gift code banner

class RedeemBanner extends StatelessWidget {
  const RedeemBanner({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        shape: cutShape(cut: 14, side: BorderSide(color: VColors.gold.withValues(alpha: 0.8), width: 1.4)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            sfxPlay('reveal_tap', volume: 0.5);
            onTap();
          },
          child: Sheen(
            color: const VColor(0xFFFFE6A3),
            strength: 0.2,
            child: Container(
              decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [VColor(0xFF3A2C0E), VColor(0xFF1C160B), VColor(0xFF2B2210)])),
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Row(children: [
                // A gift box with a ribbon.
                Container(
                  width: 54,
                  height: 54,
                  decoration: ShapeDecoration(
                    shape: cutShape(cut: 10),
                    gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [VColor(0xFFFFD873), VColors.gold, VColor(0xFF9C6B12)]),
                    shadows: [BoxShadow(color: VColors.gold.withValues(alpha: 0.45), blurRadius: 16)],
                  ),
                  child: const Icon(Icons.card_giftcard, color: VColors.black, size: 30),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Got a gift code?', style: VText.m(9, color: VColors.gold)),
                    Text('Redeem a code', style: VText.d(21, weight: FontWeight.w900, color: VColors.white)),
                    Text('WishCoins, XP, tokens, cards, pictures or badges', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(11, color: const VColor(0xFFD9C79A))),
                  ]),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  decoration: ShapeDecoration(color: VColors.gold, shape: cutShape(cut: 7)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.redeem, size: 17, color: VColors.black),
                    const SizedBox(width: 5),
                    Text('Redeem', style: VText.d(14, weight: FontWeight.w900, color: VColors.black)),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      );
}

// ---------------------------------------------------------------- Play this week

class WeekHeader extends StatelessWidget {
  const WeekHeader({super.key, required this.week});
  final String week;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Container(
            width: 6,
            height: 34,
            decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [VColors.gold, VColors.red])),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Week ${week.split('-W').last} · new every Monday', style: VText.m(9, color: VColors.gold)),
              Text('Play this week', style: VText.d(26, weight: FontWeight.w900)),
            ]),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: ShapeDecoration(color: VColors.black.withValues(alpha: 0.35), shape: StadiumBorder(side: BorderSide(color: VColors.gold.withValues(alpha: 0.5)))),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.timer_outlined, size: 13, color: VColors.gold),
              const SizedBox(width: 4),
              ShopClock(seconds: CardBook.secondsToNextWeek, color: VColors.gold),
            ]),
          ),
        ]),
      );
}

/// The four steps of the weekly World Cup, lit up as you play.
class CupSteps extends StatelessWidget {
  const CupSteps({super.key, required this.done, required this.finished});
  final int done;
  final bool finished;
  @override
  Widget build(BuildContext context) {
    // 8 entries: 4 quarter-finals, 2 semis, 1 final.
    final steps = [('QUARTERS', 4), ('SEMIS', 6), ('FINAL', 7), ('WINNER', 7)];
    return Row(children: [
      for (var k = 0; k < steps.length; k++) ...[
        if (k > 0) Expanded(child: Container(height: 2, color: done >= steps[k - 1].$2 ? VColors.gold : VColors.line)),
        Builder(builder: (context) {
          final lit = k == 3 ? finished : done >= steps[k].$2;
          final now = !lit && (k == 0 || done >= steps[k - 1].$2);
          return Column(mainAxisSize: MainAxisSize.min, children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: lit ? VColors.gold : (now ? VColors.gold.withValues(alpha: 0.2) : VColors.panel2),
                border: Border.all(color: lit || now ? VColors.gold : VColors.line, width: 2),
              ),
              child: Icon(k == 3 ? Icons.emoji_events : (lit ? Icons.check : Icons.circle), size: k == 3 ? 13 : (lit ? 13 : 6), color: lit ? VColors.black : (now ? VColors.gold : VColors.dim)),
            ),
            const SizedBox(height: 3),
            Text(steps[k].$1, style: VText.m(7, color: lit || now ? VColors.gold : VColors.dim)),
          ]);
        }),
      ],
    ]);
  }
}

/// The reward claim: a burst of coins, the win sound and a buzz.
void weeklyClaimFx() {
  PackSfx.instance.play('win-big', 0.6);
  HapticFeedback.mediumImpact();
}
