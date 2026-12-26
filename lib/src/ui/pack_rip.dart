// 19.0: Packs and Singles. Monthly packs you tear open by dragging across the
// top, cards that flip one by one with a big reveal on the last one, and
// singles that spin on a 3D carousel. Pulled cards tilt and shine as you
// drag them.
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback, KeyDownEvent, LogicalKeyboardKey;

import '../data/card_book.dart';
import '../data/catalog.dart' show Item;
import '../data/monthly_packs.dart';
import '../data/store_prefs.dart';
import '../data/tcg_book.dart';
import 'card_shop.dart' show CoinAmount, coins, pagePad, gridCols;
import 'net_image.dart';
import 'pack_fx.dart';
import 'pack_sfx.dart';
import 'reveal_card.dart' show RevealSfx;
import 'theme.dart';
import 'wheel_reel.dart' show LuckToggle;
import 'widgets.dart';
import 'cases_crates.dart' show boxArt, CaseOpenScreen, CrateOpenScreen, JackpotScreen;

// ---------------------------------------------------------------- sound

class PackMusic {
  static AudioPlayer? _p;
  static bool muted = false;
  static Future<void> start() async {
    if (muted || !StorePrefs.instance.on('reveal.sound')) return;
    try {
      _p ??= AudioPlayer();
      await _p!.setReleaseMode(ReleaseMode.loop);
      await _p!.setVolume(0.35);
      await _p!.play(AssetSource('sounds/pack_music.wav'));
    } catch (_) {}
  }

  static Future<void> stop() async {
    try {
      await _p?.stop();
    } catch (_) {}
  }
}

void sfxPlay(String name, {double volume = 0.8}) {
  if (PackMusic.muted) return;
  RevealSfx.instance.play(name, volume: volume);
}

// ---------------------------------------------------------------- art

Color _c(int v) => Color(v);

/// The art for a card face: player cards and card games use their tall art.
String _faceArt(Item it) => it.icon.isNotEmpty ? it.icon : (it.hero.isNotEmpty ? it.hero : it.small);
bool _tallArt(Item it) => it.kind == 'playercards' || it.kind.startsWith('tcg:');

/// A pack or single wrapper: crimped foil, the month's colours, the top card's
/// art, its name and the card count. Every pack looks different.
class PackWrapper extends StatefulWidget {
  const PackWrapper({super.key, required this.pack, required this.width, this.shine = true});
  final MonthlyPack pack;
  final double width;
  final bool shine;
  @override
  State<PackWrapper> createState() => _PackWrapperState();
}

class _PackWrapperState extends State<PackWrapper> with SingleTickerProviderStateMixin {
  late final AnimationController shine = AnimationController(vsync: this, duration: const Duration(milliseconds: 3200));

  @override
  void initState() {
    super.initState();
    if (widget.shine) shine.repeat();
  }

  @override
  void dispose() {
    shine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.pack;
    final w = widget.width, h = w * (p.single ? 1.5 : 1.62);
    final (dark, main, accent) = p.palette;
    final s = AppScope.of(context);
    final best = cardItem(s.catalog, p.best);
    final art = _faceArt(best);
    final words = p.name.toUpperCase().split(' ');
    return SizedBox(
      width: w,
      height: h,
      child: ClipPath(
        clipper: _CrimpClipper(),
        child: Stack(fit: StackFit.expand, children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [_c(main), _c(dark), _c(main).withValues(alpha: 0.85)], stops: const [0, 0.55, 1]),
            ),
          ),
          // Rays behind the art.
          CustomPaint(painter: _RaysPainter(_c(accent).withValues(alpha: 0.16), stableHash(p.id) % 7 + 9)),
          if (art.isNotEmpty)
            Positioned(
              left: -w * 0.12,
              right: -w * 0.12,
              top: h * 0.10,
              height: h * 0.62,
              child: _tallArt(best)
                  ? Center(child: Transform.rotate(angle: -0.06, child: Container(
                      decoration: BoxDecoration(boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.5), blurRadius: 18)]),
                      child: webImage(art, height: h * 0.58, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                    )))
                  : Transform.rotate(angle: -0.32, child: webImage(art, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
            ),
          // Bottom band with the name.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: h * 0.34,
            child: DecoratedBox(
              decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, _c(dark).withValues(alpha: 0.92), _c(dark)])),
            ),
          ),
          Positioned(
            left: w * 0.08,
            right: w * 0.08,
            bottom: h * 0.075,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Image.asset('assets/branding/valowish-mark-256.png', width: w * 0.09, height: w * 0.09),
                SizedBox(width: w * 0.02),
                Text(p.spin ? 'SPIN' : p.single ? 'SINGLES' : 'PACKS', style: VText.d(w * 0.07, color: Colors.white, weight: FontWeight.w900, spacing: 1.5)),
              ]),
              SizedBox(height: h * 0.01),
              for (final word in words)
                FittedBox(
                  child: Text(word, style: VText.d(w * 0.16, color: Colors.white, weight: FontWeight.w900, height: 0.92).copyWith(shadows: [Shadow(color: _c(main), blurRadius: 0, offset: Offset(w * 0.012, w * 0.012)), const Shadow(color: Colors.black, blurRadius: 8)])),
                ),
              SizedBox(height: h * 0.008),
              Text(p.spin ? 'SPIN COLLECTION' : p.game.isEmpty ? 'VALORANT COLLECTION' : p.game == 'all' ? 'ALL CARDS · VALORANT + CARD GAMES' : p.game == 'games' ? 'CARD GAMES · NO VALORANT' : (tcgGame(p.game)?.name ?? '').toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(w * 0.04, color: _c(accent))),
            ]),
          ),
          // Card count badge.
          Positioned(
            right: w * 0.07,
            top: h * 0.075,
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: w * 0.035, vertical: w * 0.015),
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.85), borderRadius: BorderRadius.circular(w * 0.02)),
              child: Column(children: [
                Text(p.spin ? '50' : p.single ? '01' : '10', style: VText.d(w * 0.09, color: Colors.white, weight: FontWeight.w900, height: 1)),
                Text(p.single ? 'CARD' : 'CARDS', style: VText.m(w * 0.035, color: Colors.white, spacing: 1)),
              ]),
            ),
          ),
          // Foil crimps.
          Positioned(left: 0, right: 0, top: 0, height: h * 0.05, child: CustomPaint(painter: _CrimpPainter(Colors.white.withValues(alpha: 0.22)))),
          Positioned(left: 0, right: 0, bottom: 0, height: h * 0.05, child: CustomPaint(painter: _CrimpPainter(Colors.white.withValues(alpha: 0.22)))),
          // Moving foil shine.
          if (widget.shine)
            AnimatedBuilder(
              animation: shine,
              builder: (context, _) => IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment(-1.6 + shine.value * 3.2, -1),
                      end: Alignment(-0.9 + shine.value * 3.2, 1),
                      colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: 0.28), Colors.white.withValues(alpha: 0)],
                    ),
                  ),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

/// Zig-zag top and bottom edges like a sealed foil pack.
class _CrimpClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size s) {
    const teeth = 22;
    final tw = s.width / teeth, d = math.min(5.0, s.height * 0.012);
    final p = Path()..moveTo(0, d);
    for (var i = 0; i < teeth; i++) {
      p.lineTo(tw * i + tw / 2, 0);
      p.lineTo(tw * (i + 1), d);
    }
    p.lineTo(s.width, s.height - d);
    for (var i = teeth; i > 0; i--) {
      p.lineTo(tw * i - tw / 2, s.height);
      p.lineTo(tw * (i - 1), s.height - d);
    }
    return p..close();
  }

  @override
  bool shouldReclip(_) => false;
}

class _CrimpPainter extends CustomPainter {
  _CrimpPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (var x = 0.0; x < size.width; x += 4) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(_CrimpPainter o) => o.color != color;
}

class _RaysPainter extends CustomPainter {
  _RaysPainter(this.color, this.n);
  final Color color;
  final int n;
  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height * 0.4);
    final r = size.longestSide;
    final paint = Paint()..color = color;
    for (var i = 0; i < n; i++) {
      final a = i * 2 * math.pi / n;
      final path = Path()
        ..moveTo(c.dx, c.dy)
        ..lineTo(c.dx + r * math.cos(a), c.dy + r * math.sin(a))
        ..lineTo(c.dx + r * math.cos(a + math.pi / n / 1.6), c.dy + r * math.sin(a + math.pi / n / 1.6))
        ..close();
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_RaysPainter o) => false;
}

/// The VALOWISH card back.
class PackCardBack extends StatelessWidget {
  const PackCardBack({super.key, required this.width});
  final double width;
  @override
  Widget build(BuildContext context) {
    final h = width * 1.4;
    return Container(
      width: width,
      height: h,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(width * 0.06),
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF2A0E16), Color(0xFF12161D), Color(0xFF3A0F1A)]),
        border: Border.all(color: VColors.red, width: width * 0.025),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 14, offset: const Offset(0, 6))],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(fit: StackFit.expand, children: [
        CustomPaint(painter: _RaysPainter(VColors.red.withValues(alpha: 0.12), 14)),
        Center(child: Image.asset('assets/branding/valowish-mark-256.png', width: width * 0.45)),
        Positioned(
          left: 0,
          right: 0,
          bottom: h * 0.08,
          child: Text('VALOWISH', textAlign: TextAlign.center, style: VText.d(width * 0.11, color: Colors.white.withValues(alpha: 0.8), weight: FontWeight.w900, spacing: 3)),
        ),
      ]),
    );
  }
}

/// A pulled card's face, framed in its rarity colour.
class PackCardFace extends StatelessWidget {
  const PackCardFace({super.key, required this.item, required this.rarity, required this.width});
  final Item item;
  final PackRarity rarity;
  final double width;
  @override
  Widget build(BuildContext context) {
    final h = width * 1.4;
    final col = _c(rarity.color);
    final art = _faceArt(item);
    final tall = _tallArt(item);
    return Container(
      width: width,
      height: h,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(width * 0.06),
        border: Border.all(color: col, width: width * 0.025),
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color.alphaBlend(col.withValues(alpha: 0.35), VColors.panel), VColors.panel2]),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 14, offset: const Offset(0, 6))],
      ),
      clipBehavior: Clip.antiAlias,
      child: tall && art.isNotEmpty
          ? Stack(fit: StackFit.expand, children: [
              webImage(art, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
              if (item.kind == 'playercards') Positioned(left: 0, right: 0, bottom: 0, child: _nameBar(col)),
            ])
          : Column(children: [
              Padding(
                padding: EdgeInsets.fromLTRB(width * 0.06, width * 0.05, width * 0.06, 0),
                child: Row(children: [
                  Expanded(child: Text(item.kind == 'skins' ? item.weapon.toUpperCase() : (kKindLabel[item.kind] ?? '').toUpperCase(), style: VText.m(width * 0.05, color: col))),
                  Icon(Icons.auto_awesome, size: width * 0.07, color: col),
                ]),
              ),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.all(width * 0.07),
                  child: item.kind == 'playertitles' || art.isEmpty
                      ? Center(child: Text('"${item.name}"', textAlign: TextAlign.center, style: VText.d(width * 0.11, weight: FontWeight.w900)))
                      : Center(child: webImage(art, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
                ),
              ),
              _nameBar(col),
            ]),
    );
  }

  Widget _nameBar(Color col) => Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(horizontal: width * 0.06, vertical: width * 0.04),
        color: Colors.black.withValues(alpha: 0.6),
        child: Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.d(width * 0.075, color: Colors.white, weight: FontWeight.w800, height: 1.05)),
      );
}

const kKindLabel = {'buddies': 'Gun buddy', 'playercards': 'Player card', 'sprays': 'Spray', 'playertitles': 'Title', 'flex': 'Flex', 'skins': 'Weapon skin'};

/// Drag a card to tilt it in 3D; a holo shine follows your finger, and it
/// springs back when you let go.
class TiltCard extends StatefulWidget {
  const TiltCard({super.key, required this.child, this.glow, this.holo = true});
  final Widget child;
  final Color? glow;
  final bool holo;
  @override
  State<TiltCard> createState() => _TiltCardState();
}

class _TiltCardState extends State<TiltCard> with SingleTickerProviderStateMixin {
  Offset tilt = Offset.zero, from = Offset.zero;
  late final AnimationController back = AnimationController(vsync: this, duration: const Duration(milliseconds: 450))
    ..addListener(() => setState(() => tilt = Offset.lerp(from, Offset.zero, Curves.elasticOut.transform(back.value))!));

  @override
  void dispose() {
    back.dispose();
    super.dispose();
  }

  void _move(Offset local, Size size) {
    back.stop();
    setState(() => tilt = Offset((local.dx / size.width - 0.5) * 2, (local.dy / size.height - 0.5) * 2).clamp());
  }

  void _release() {
    from = tilt;
    back.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        return MouseRegion(
          onHover: (e) => _move(e.localPosition, box.biggest),
          onExit: (_) => _release(),
          child: GestureDetector(
            onPanStart: (d) => _move(d.localPosition, box.biggest),
            onPanUpdate: (d) => _move(d.localPosition, box.biggest),
            onPanEnd: (_) => _release(),
            onPanCancel: _release,
            child: Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.0012)
                ..rotateX(-tilt.dy * 0.32)
                ..rotateY(tilt.dx * 0.38),
              child: Stack(clipBehavior: Clip.none, children: [
                if (widget.glow != null)
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(boxShadow: [BoxShadow(color: widget.glow!.withValues(alpha: 0.75), blurRadius: 40, spreadRadius: 6)]),
                    ),
                  ),
                widget.child,
                if (widget.holo)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Opacity(
                        opacity: (tilt.distance * 0.55).clamp(0.0, 0.55),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment(-1 - tilt.dx, -1 - tilt.dy),
                              end: Alignment(1 - tilt.dx, 1 - tilt.dy),
                              colors: const [Color(0x00FFFFFF), Color(0x66FF6EC7), Color(0x6677E3FF), Color(0x66FFF27A), Color(0x00FFFFFF)],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        );
      });
}

extension on Offset {
  Offset clamp() => Offset(dx.clamp(-1.0, 1.0), dy.clamp(-1.0, 1.0));
}

/// Opens a card big, to tilt and look at.
Future<void> showTiltCard(BuildContext context, Item it, PackRarity r) => showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.85),
      builder: (c) => GestureDetector(
        onTap: () => Navigator.pop(c),
        child: Material(
          color: Colors.transparent,
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(it.name.toUpperCase(), textAlign: TextAlign.center, style: VText.d(24, color: Colors.white, weight: FontWeight.w900)),
              const SizedBox(height: 6),
              _RarityChip(r),
              const SizedBox(height: 16),
              GestureDetector(onTap: () {}, child: TiltCard(glow: r.level >= 2 ? _c(r.color) : null, child: PackCardFace(item: it, rarity: r, width: math.min(300, MediaQuery.sizeOf(c).width * 0.7)))),
              const SizedBox(height: 16),
              const Text('Drag the card to tilt it · tap outside to close', style: TextStyle(color: Colors.white54, fontSize: 12)),
            ]),
          ),
        ),
      ),
    );

class _RarityChip extends StatelessWidget {
  const _RarityChip(this.r);
  final PackRarity r;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(color: _c(r.color).withValues(alpha: 0.18), borderRadius: BorderRadius.circular(20), border: Border.all(color: _c(r.color).withValues(alpha: 0.7))),
        child: Text(r.name, style: VText.b(12, color: _c(r.color), weight: FontWeight.w800)),
      );
}

class _Pill extends StatelessWidget {
  const _Pill({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(20)),
        child: DefaultTextStyle(style: VText.b(12, color: Colors.white, weight: FontWeight.w700), child: child),
      );
}

/// Twinkling sparkles behind the stage.
class _Sparkles extends StatefulWidget {
  const _Sparkles({required this.color});
  final Color color;
  @override
  State<_Sparkles> createState() => _SparklesState();
}

class _SparklesState extends State<_Sparkles> with SingleTickerProviderStateMixin {
  late final AnimationController t = AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat();
  final pts = List.generate(22, (i) {
    final r = math.Random(i * 31 + 7);
    return (r.nextDouble(), r.nextDouble(), r.nextDouble(), 4 + r.nextDouble() * 10);
  });

  @override
  void dispose() {
    t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(child: AnimatedBuilder(
          animation: t,
          builder: (context, _) => CustomPaint(painter: _SparklePainter(pts, t.value, widget.color), size: Size.infinite),
        )),
      );
}

class _SparklePainter extends CustomPainter {
  _SparklePainter(this.pts, this.t, this.color);
  final List<(double, double, double, double)> pts;
  final double t;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    for (final p in pts) {
      final a = (math.sin((t + p.$3) * 2 * math.pi) + 1) / 2;
      final c = Offset(p.$1 * size.width, p.$2 * size.height);
      final r = p.$4 * (0.5 + a * 0.5);
      final paint = Paint()..color = Color.lerp(color, Colors.white, 0.6)!.withValues(alpha: 0.25 + a * 0.6);
      final path = Path()
        ..moveTo(c.dx, c.dy - r)
        ..quadraticBezierTo(c.dx, c.dy, c.dx + r, c.dy)
        ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy + r)
        ..quadraticBezierTo(c.dx, c.dy, c.dx - r, c.dy)
        ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy - r);
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_SparklePainter o) => o.t != t;
}

BoxDecoration _stageDeco(MonthlyPack p) {
  final (dark, main, _) = p.palette;
  return BoxDecoration(
    gradient: RadialGradient(center: const Alignment(0, -0.2), radius: 1.2, colors: [Color.alphaBlend(_c(main).withValues(alpha: 0.55), const Color(0xFF1A1030)), _c(dark), const Color(0xFF07090D)], stops: const [0, 0.6, 1]),
  );
}

// ---------------------------------------------------------------- shop tab

/// Store › Packs or Singles: this month's 10.
class MonthlyPacksTab extends StatelessWidget {
  const MonthlyPacksTab({super.key, required this.singles});
  final bool singles;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: TcgBook.instance,
        builder: (context, _) => Live(builder: (context, s) {
          for (final k in ['skins', ...kAccessoryKinds]) {
            s.catalog.ensure(k);
          }
          final packs = monthlyPacks(s.data, s.catalog, singles: singles);
          final left = untilNextMonth();
          final book = CardBook(s.data);
          final w = MediaQuery.sizeOf(context).width;
          final cols = gridCols(context, singles ? 210 : 230, min: 2);
          const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
          final now = DateTime.now().toUtc();
          return ListView(padding: pagePad(context), children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: ShapeDecoration(
                shape: cutShape(cut: 14, side: BorderSide(color: (singles ? VColors.gold : VColors.red).withValues(alpha: 0.6))),
                gradient: LinearGradient(colors: [(singles ? VColors.gold : VColors.red).withValues(alpha: 0.25), VColors.panel]),
              ),
              child: Row(children: [
                Icon(singles ? Icons.style : Icons.inventory_2, size: 34, color: singles ? VColors.gold : VColors.red),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${singles ? 'SINGLES' : 'PACKS'} · ${months[now.month - 1].toUpperCase()} ${now.year}', style: VText.d(w < 500 ? 20 : 26, weight: FontWeight.w900)),
                  Text(
                    singles
                        ? '18 singles this month: 10 regular, 4 All cards and 4 Card games. Each pull lands 1 card from its 40, and the top cards are very rare.'
                        : '18 packs this month: 10 regular, 4 All cards and 4 Card games, 100 cards in each. Every pack gives 10 cards: tear it open and flip them one by one. The top cards are extremely rare.',
                    style: VText.b(12, color: VColors.muted),
                  ),
                ])),
                const SizedBox(width: 8),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text('NEW ${singles ? 'SINGLES' : 'PACKS'} IN', style: VText.m(8)),
                  Text('${left.inDays}D ${left.inHours % 24}H', style: VText.d(20, weight: FontWeight.w900, color: singles ? VColors.gold : VColors.red)),
                ]),
              ]),
            ),
            const SizedBox(height: 14),
            // 19.0.2: made just for you, new every Monday.
            Builder(builder: (context) {
              final mine = personalPacks(s.data, s.catalog, singles: singles, who: s.cloud.user?.id ?? 'this-device');
              if (mine.isEmpty) return const SizedBox.shrink();
              final wk = untilNextWeek();
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  const Icon(Icons.person, size: 18, color: VColors.gold),
                  const SizedBox(width: 6),
                  Expanded(child: Text('YOUR WEEKLY ${singles ? 'SINGLES' : 'PACKS'}', style: VText.d(18, weight: FontWeight.w900))),
                  Text('NEW IN ${wk.inDays}D ${wk.inHours % 24}H', style: VText.m(9, color: VColors.gold)),
                ]),
                const Muted('Only for you: one VALORANT, one mixed with card games.', size: 11),
                const SizedBox(height: 8),
                GridView.count(
                  crossAxisCount: cols,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: singles ? 0.6 : 0.56,
                  children: [for (final p in mine) RepaintBoundary(child: _PackTile(pack: p, affordable: book.coins >= p.price))],
                ),
                const SizedBox(height: 18),
                Text('THIS MONTH\'S ${singles ? 'SINGLES' : 'PACKS'}', style: VText.d(18, weight: FontWeight.w900)),
                const SizedBox(height: 8),
              ]);
            }),
            if (packs.isEmpty)
              const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))
            else
              GridView.count(
                crossAxisCount: cols,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: singles ? 0.6 : 0.56,
                children: [for (final p in packs) RepaintBoundary(child: _PackTile(pack: p, affordable: book.coins >= p.price))],
              ),
            if (packs.isNotEmpty && packs.length < 18)
              Padding(padding: const EdgeInsets.only(top: 10), child: Muted('${18 - packs.length} ${singles ? 'singles' : 'packs'} with card-game cards are still downloading them.', size: 11)),
          ]);
        }),
      );
}

class _PackTile extends StatelessWidget {
  const _PackTile({required this.pack, required this.affordable});
  final MonthlyPack pack;
  final bool affordable;
  @override
  Widget build(BuildContext context) => Material(
        color: VColors.panel,
        shape: cutShape(cut: 12, side: const BorderSide(color: VColors.line)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PackDetailScreen(pack: pack))),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
            child: Column(children: [
              Text(pack.index >= 100 ? 'JUST FOR YOU' : pack.game == 'all' ? 'ALL CARDS' : pack.game == 'games' ? 'CARD GAMES' : pack.single ? 'SINGLE PULL' : 'CARDS FROM', style: VText.m(8, color: pack.game == 'all' ? VColors.gold : pack.game == 'games' ? const Color(0xFF4FB8E8) : VColors.muted)),
              Text(pack.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(17, weight: FontWeight.w900)),
              const SizedBox(height: 6),
              Expanded(
                child: LayoutBuilder(builder: (context, b) {
                  final pw = math.min(b.maxWidth * 0.62, b.maxHeight / 1.66);
                  return Stack(alignment: Alignment.center, children: [
                    // Fanned cards behind the pack.
                    for (final k in const [-1, 1])
                      Transform.translate(
                        offset: Offset(pw * 0.24 * k, pw * 0.06),
                        child: Transform.rotate(angle: 0.16 * k, child: Opacity(opacity: 0.7, child: PackCardBack(width: pw * 0.78))),
                      ),
                    PackWrapper(pack: pack, width: pw, shine: false),
                  ]);
                }),
              ),
              const SizedBox(height: 6),
              Row(children: [
                CoinAmount(pack.price, size: 15, color: affordable ? VColors.gold : VColors.muted),
                const Spacer(),
                Text('View', style: VText.b(12, color: VColors.muted)),
                const Icon(Icons.chevron_right, size: 16, color: VColors.muted),
              ]),
            ]),
          ),
        ),
      );
}

// ---------------------------------------------------------------- detail

class PackDetailScreen extends StatefulWidget {
  const PackDetailScreen({super.key, required this.pack});
  final MonthlyPack pack;
  @override
  State<PackDetailScreen> createState() => _PackDetailScreenState();
}

class _PackDetailScreenState extends State<PackDetailScreen> with SingleTickerProviderStateMixin {
  int qty = 1;
  String q = '', sort = 'rarity';
  Set<int> levels = {};
  late final AnimationController bob = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400))..repeat(reverse: true);

  @override
  void dispose() {
    bob.dispose();
    super.dispose();
  }

  Future<void> _open({bool demo = false}) async {
    final s = AppScope.of(context);
    final p = widget.pack;
    final book = CardBook(s.data);
    List<List<String>>? pulls;
    if (demo) {
      final r = math.Random();
      pulls = [for (var k = 0; k < qty; k++) p.roll(r)];
    } else {
      final cost = (p.spin || p.kind == 'jackpot') && qty == 5 ? p.price * 3 : p.price * qty;
      if (book.coins < cost) {
        toast(context, 'You need ${coins(cost - book.coins)} more. Play minigames or check Earn WishCoins.');
        return;
      }
      pulls = p.spin || p.kind == 'jackpot' ? book.openSpin(p, qty) : book.openMonthly(p, qty);
      if (pulls == null) return;
    }
    if (!mounted) return;
    await Navigator.of(context).push(PageRouteBuilder(
      opaque: true,
      transitionDuration: const Duration(milliseconds: 350),
      pageBuilder: (_, __, ___) => p.kind == 'jackpot'
          ? JackpotScreen(pack: p, pulls: pulls!, demo: demo)
          : p.kind == 'case'
          ? CaseOpenScreen(pack: p, pulls: pulls!, demo: demo)
          : p.kind == 'crate'
              ? CrateOpenScreen(pack: p, pulls: pulls!, demo: demo)
              : p.single
                  ? SingleSpinScreen(pack: p, pulls: pulls!, demo: demo)
                  : PackRipScreen(pack: p, pulls: pulls!, demo: demo),
      transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
    ));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        final p = widget.pack;
        final book = CardBook(s.data);
        final w = MediaQuery.sizeOf(context).width;
        final pw = math.min(260.0, w * 0.5);
        final topChance = p.chance(0);
        final idx = <int>[];
        final words = q.toLowerCase().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
        for (var i = 0; i < p.cards.length; i++) {
          final it = cardItem(s.catalog, p.cards[i]);
          if (!words.every('${it.name} ${it.weapon}'.toLowerCase().contains)) continue;
          if (levels.isNotEmpty && !levels.contains(rarityForTier(p.tiers[i]).level)) continue;
          idx.add(i);
        }
        if (sort == 'name') idx.sort((a, b) => cardItem(s.catalog, p.cards[a]).name.compareTo(cardItem(s.catalog, p.cards[b]).name));
        if (sort == 'common') idx.sort((a, b) => b.compareTo(a));
        final cols = gridCols(context, 150, min: 3);
        return Scaffold(
          backgroundColor: VColors.bg,
          body: CustomScrollView(slivers: [
            SliverToBoxAdapter(
              child: Container(
                decoration: _stageDeco(p),
                child: SafeArea(
                  bottom: false,
                  child: Stack(children: [
                    Positioned.fill(child: _Sparkles(color: _c(p.palette.$2))),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 18),
                      child: Column(children: [
                        Row(children: [
                          IconButton.filledTonal(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.arrow_back)),
                          const Spacer(),
                          CoinAmount(book.coins, size: 16),
                        ]),
                        Text(p.kind == 'jackpot' ? 'JACKPOT' : p.kind == 'case' ? 'WEAPON CASE' : p.kind == 'crate' ? 'SUPPLY CRATE' : p.spin ? 'SPIN COLLECTION' : p.single ? 'SINGLE PULL' : 'CARDS FROM', style: VText.m(10, color: Colors.white70)),
                        Text(p.name.toUpperCase(), textAlign: TextAlign.center, style: VText.d(w < 500 ? 26 : 34, color: Colors.white, weight: FontWeight.w900)),
                        const SizedBox(height: 8),
                        Wrap(spacing: 6, runSpacing: 6, alignment: WrapAlignment.center, children: [
                          _Pill(child: CoinAmount(p.price, size: 12, color: Colors.white)),
                          _Pill(child: Text(p.kind == 'jackpot' ? '1 item per spin' : p.kind == 'case' ? '1 skin per case' : p.kind == 'crate' ? '1 item per crate' : p.single ? '1 card per pull' : '10 cards')),
                          _Pill(child: Text('${p.cards.length} card set')),
                          _Pill(child: Text('Top card ${(topChance * 100).toStringAsFixed(topChance < 0.0001 ? 4 : 3)}%')),
                        ]),
                        const SizedBox(height: 16),
                        AnimatedBuilder(
                          animation: bob,
                          builder: (context, child) => Transform.translate(offset: Offset(0, -6 + 12 * Curves.easeInOut.transform(bob.value)), child: child),
                          // Several packs: they stack up behind.
                          child: p.kind.isNotEmpty ? boxArt(p, math.min(340.0, w * 0.6)) : SizedBox(
                            width: pw + (qty - 1) * 14,
                            height: pw * (p.single ? 1.5 : 1.62) + (qty - 1) * 6,
                            child: Stack(children: [
                              for (var k = qty - 1; k >= 1; k--)
                                Positioned(left: k * 14.0, top: k * 6.0, child: Opacity(opacity: 1 - k * 0.12, child: Transform.rotate(angle: k * 0.03, child: PackWrapper(pack: p, width: pw, shine: false)))),
                              Positioned(left: 0, top: 0, child: PackWrapper(pack: p, width: pw)),
                            ]),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
                          // 25.0: crates open 1 or 10 at a time, like PUBG.
                          if (p.kind == 'crate')
                            for (final n in const [1, 10])
                              FilledButton(
                                style: FilledButton.styleFrom(backgroundColor: n == 10 ? VColors.red : const Color(0xFF2A2F37), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16)),
                                onPressed: () {
                                  PackSfx.instance.play('click-confirm', 0.5);
                                  setState(() => qty = n);
                                  _open();
                                },
                                child: Row(mainAxisSize: MainAxisSize.min, children: [
                                  Text('OPEN ×$n  ', style: VText.d(16, color: Colors.white, weight: FontWeight.w900)),
                                  CoinAmount(p.price * n, size: 14, color: Colors.white),
                                ]),
                              ),
                          if (p.kind != 'crate')
                          Container(
                            decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(24)),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              IconButton(onPressed: qty > 1 ? () => setState(() => qty = p.kind == 'crate' ? 1 : qty - 1) : null, icon: const Icon(Icons.remove, color: Colors.white)),
                              Text('$qty', style: VText.d(18, color: Colors.white, weight: FontWeight.w900)),
                              IconButton(onPressed: qty < (p.kind == 'crate' ? 10 : p.kind == 'case' || p.kind == 'jackpot' ? 5 : p.spin ? 5 : p.single ? 7 : 4) ? () => setState(() => qty = p.kind == 'crate' ? 10 : qty + 1) : null, icon: const Icon(Icons.add, color: Colors.white)),
                            ]),
                          ),
                          if (p.kind != 'crate')
                          FilledButton(
                            style: FilledButton.styleFrom(backgroundColor: VColors.red, padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16)),
                            onPressed: () => _open(),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Text(p.kind == 'jackpot' ? (qty == 5 ? 'SPIN 5 · PAY FOR 3  ' : 'SPIN $qty  ') : p.kind == 'case' ? 'OPEN $qty CASE${qty == 1 ? '' : 'S'}  ' : p.kind == 'crate' ? 'OPEN $qty CRATE${qty == 1 ? '' : 'S'}  ' : p.spin ? (qty == 5 ? 'SPIN 5 · PAY FOR 3  ' : 'SPIN $qty  ') : p.single ? 'OPEN $qty SINGLE${qty == 1 ? '' : 'S'}  ' : 'RIP $qty PACK${qty == 1 ? '' : 'S'}  ', style: VText.d(16, color: Colors.white, weight: FontWeight.w900)),
                              CoinAmount((p.spin || p.kind == 'jackpot') && qty == 5 ? p.price * 3 : p.price * qty, size: 14, color: Colors.white),
                            ]),
                          ),
                          const LuckToggle(),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white38), padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16)),
                            onPressed: () => _open(demo: true),
                            icon: const Icon(Icons.replay, size: 18),
                            label: Text(p.single && p.kind.isEmpty ? 'DEMO SPIN' : 'DEMO OPEN'),
                          ),
                        ]),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
            SliverPadding(
              padding: pagePad(context, top: 16, bottom: 10),
              sliver: SliverList.list(children: [
                Row(children: [
                  Expanded(child: Text(p.kind == 'jackpot' ? 'JACKPOT CONTENTS' : p.kind == 'case' ? 'CASE CONTENTS' : p.kind == 'crate' ? 'CRATE CONTENTS' : p.spin ? 'SPIN CONTENTS' : p.single ? 'SINGLE PULL CONTENTS' : 'PACK CONTENTS', style: VText.d(20, weight: FontWeight.w900))),
                  Text('${p.cards.length} cards${p.single ? '' : ' · 10 per pack'}', style: VText.m(10)),
                ]),
                const SizedBox(height: 4),
                Muted(p.single ? 'The chance shown is for each pull.' : 'Slots 1 to 6 are common cards, 7 to 9 come from the lower half, and slot 10 can be anything: its chance is shown on each card.', size: 11),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search cards', isDense: true), onChanged: (v) => setState(() => q = v))),
                  PopupMenuButton<String>(
                    tooltip: 'Sort',
                    icon: const Icon(Icons.sort),
                    initialValue: sort,
                    onSelected: (v) => setState(() => sort = v),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'rarity', child: Text('Rarest first')),
                      PopupMenuItem(value: 'common', child: Text('Most common first')),
                      PopupMenuItem(value: 'name', child: Text('A to Z')),
                    ],
                  ),
                ]),
                const SizedBox(height: 6),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [
                    for (final r in const [PackRarity('Mythic & Secret', 0xFFFF3D6E, 4), PackRarity('Legendary & Ultra', 0xFFB36BFF, 3), PackRarity('Rare', 0xFF3FA9FF, 2), PackRarity('Uncommon', 0xFF2FD18B, 1), PackRarity('Common', 0xFF9AA4AE, 0)])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: FilterChip(
                          visualDensity: VisualDensity.compact,
                          avatar: CircleAvatar(radius: 5, backgroundColor: _c(r.color)),
                          label: Text(r.name),
                          selected: levels.contains(r.level),
                          onSelected: (v) => setState(() => v ? levels.add(r.level) : levels.remove(r.level)),
                        ),
                      ),
                  ]),
                ),
                const SizedBox(height: 10),
              ]),
            ),
            SliverPadding(
              padding: pagePad(context, top: 0, bottom: 40),
              sliver: SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 0.62),
                itemCount: idx.length,
                itemBuilder: (context, k) {
                  final i = idx[k];
                  final it = cardItem(s.catalog, p.cards[i]);
                  final r = rarityForTier(p.tiers[i]);
                  final ch = p.chance(i) * 100;
                  return GestureDetector(
                    onTap: () => showTiltCard(context, it, r),
                    child: Column(children: [
                      Row(children: [
                        Text(ch >= 1 ? '${ch.toStringAsFixed(1)}%' : ch >= 0.01 ? '${ch.toStringAsFixed(2)}%' : '${ch.toStringAsFixed(4)}%', style: VText.b(11, weight: FontWeight.w800, color: _c(r.color))),
                        const Spacer(),
                        if (book.has(it.id)) const Icon(Icons.check_circle, size: 14, color: VColors.green),
                      ]),
                      const SizedBox(height: 3),
                      Expanded(child: LayoutBuilder(builder: (context, b) => Center(child: PackCardFace(item: it, rarity: r, width: math.min(b.maxWidth, b.maxHeight / 1.4))))),
                      const SizedBox(height: 3),
                      Text(r.name.toUpperCase(), style: VText.m(8, color: _c(r.color))),
                    ]),
                  );
                },
              ),
            ),
          ]),
        );
      });
}

// ---------------------------------------------------------------- rip a pack

class PackRipScreen extends StatefulWidget {
  const PackRipScreen({super.key, required this.pack, required this.pulls, this.demo = false});
  final MonthlyPack pack;
  final List<List<String>> pulls;
  final bool demo;
  @override
  State<PackRipScreen> createState() => _PackRipScreenState();
}

enum _Stage { intro, peel, ripping, cards, done }

class _PackRipScreenState extends State<PackRipScreen> with TickerProviderStateMixin {
  _Stage stage = _Stage.intro;
  int packIndex = 0, card = 0;
  double peel = 0;
  bool flipped = false, banner = false;
  final List<String> revealed = [];
  late final AnimationController intro = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  late final AnimationController shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 120));
  late final AnimationController rip = AnimationController(vsync: this, duration: const Duration(milliseconds: 750));
  late final AnimationController flip = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));
  late final AnimationController slide = AnimationController(vsync: this, duration: const Duration(milliseconds: 380));
  late final AnimationController sweep = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
  late final AnimationController deal = AnimationController(vsync: this, duration: const Duration(milliseconds: 600));
  // 25.0: the top card follows your finger or mouse; let go far enough and it
  // flies off, otherwise it springs back. The last card flips as you drag it.
  late final AnimationController back = AnimationController(vsync: this, duration: const Duration(milliseconds: 320))
    ..addListener(() => setState(() => drag = Offset.lerp(_backFrom, Offset.zero, Curves.easeOutBack.transform(back.value))!));
  Offset drag = Offset.zero, _backFrom = Offset.zero, _flyFrom = Offset.zero, _flyDir = const Offset(-1, 0.55);
  double _flipDrag = 0, flipDir = 1;
  bool _peelSound = false;
  // 26.0: the last card's effects: charging while it waits, then the burst.
  bool charging = false, burst = false;
  int _fxKey = 0;
  Timer? _burstTimer;
  final _focus = FocusNode();
  Timer? _shakeTimer;
  PackSfx get _sfx => PackSfx.instance;

  List<String> get cards => widget.pulls[packIndex];
  MonthlyPack get p => widget.pack;

  @override
  void initState() {
    super.initState();
    PackSfx.instance.preload(PackSfx.kPack);
    PackSfx.instance.preloadTicks();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) PackFx.precache(context);
    });
    _startPack();
  }

  void _startPack() {
    stage = _Stage.intro;
    peel = 0;
    card = 0;
    flipped = false;
    banner = false;
    revealed.clear();
    flip.value = 0;
    slide.value = 0;
    rip.value = 0;
    deal.value = 0;
    drag = Offset.zero;
    _flipDrag = 0;
    _peelSound = false;
    charging = false;
    burst = false;
    intro.forward(from: 0).then((_) {
      if (!mounted) return;
      _sfx.loop('pack-pre-opening', 0.4);
      HapticFeedback.mediumImpact();
      shake.repeat(reverse: true);
      _shakeTimer = Timer(const Duration(milliseconds: 700), () {
        if (!mounted) return;
        shake.stop();
        shake.value = 0.5;
        setState(() => stage = _Stage.peel);
      });
    });
  }

  @override
  void dispose() {
    _shakeTimer?.cancel();
    _burstTimer?.cancel();
    _sfx.stopAll();
    _focus.dispose();
    for (final c in [intro, shake, rip, flip, slide, sweep, deal, back]) {
      c.dispose();
    }
    super.dispose();
  }

  void _doRip() {
    if (stage != _Stage.peel) return;
    setState(() => stage = _Stage.ripping);
    _sfx.stopLoop('pack-pre-opening');
    _sfx.stopLoop('pack-opening');
    _sfx.play('pack-opened', 0.7);
    HapticFeedback.heavyImpact();
    rip.forward(from: 0).then((_) {
      if (!mounted) return;
      setState(() => stage = _Stage.cards);
      _sfx.play('pack-shuffle', 0.6);
      deal.forward(from: 0).then((_) => _autoFlip());
    });
  }

  bool get _isLast => card == cards.length - 1;

  void _autoFlip() {
    if (!mounted || stage != _Stage.cards) return;
    if (_isLast) {
      // The last card waits face down, charging, with the anticipation loop.
      if (!flipped) {
        _sfx.loop('card-anticipate', 0.38);
        _sfx.play('god-pack-rise', 0.7);
        // The crackling lightning while the card charges.
        _sfx.loop('god-mode-on', 0.8);
        PackFx.restart(PackFx.charge);
        PackFx.restart(PackFx.sparks);
        setState(() {
          charging = true;
          _fxKey++;
        });
      }
      return;
    }
    Future.delayed(const Duration(milliseconds: 180), () {
      if (mounted && !flipped) _flip();
    });
  }

  void _flip() {
    if (flipped || (flip.isAnimating && flip.status == AnimationStatus.forward)) return;
    if (_isLast) {
      _sfx.stopLoop('card-anticipate');
      _sfx.stopLoop('god-mode-on');
    } else {
      _sfx.slide();
    }
    HapticFeedback.selectionClick();
    flip.forward().then((_) {
      if (!mounted || flipped) return;
      final r = p.rarityOf(cards[card]);
      setState(() {
        flipped = true;
        _flipDrag = 0;
        if (!revealed.contains('$card')) revealed.add('$card');
      });
      if (_isLast) {
        // The burst: vortex and lightning flash, the hit, then the win sound.
        PackFx.restart(PackFx.vortex);
        PackFx.restart(PackFx.flash);
        setState(() {
          charging = false;
          burst = true;
          _fxKey++;
        });
        _sfx.play('god-pack-hit', 0.9);
        _burstTimer?.cancel();
        _burstTimer = Timer(const Duration(milliseconds: 3200), () {
          if (mounted) setState(() => burst = false);
        });
        _sfx.win(r.level);
        if (r.level >= 2) HapticFeedback.heavyImpact();
        setState(() => banner = true);
        sweep.forward(from: 0).then((_) {
          if (mounted) setState(() => banner = false);
        });
      }
      if (_isLast) setState(() => stage = _Stage.done);
    });
  }

  /// Throws the top card off in [dir] (the button throws it down-left).
  void _next([Offset dir = const Offset(-1, 0.55)]) {
    if (!flipped || _isLast || slide.isAnimating) return;
    back.stop();
    _flyFrom = drag;
    _flyDir = dir.distance == 0 ? const Offset(-1, 0.55) : dir / dir.distance;
    _sfx.play('card-whoosh', 0.6);
    HapticFeedback.lightImpact();
    slide.forward(from: 0).then((_) {
      if (!mounted) return;
      setState(() {
        card++;
        flipped = false;
        drag = Offset.zero;
      });
      flip.value = 0;
      slide.value = 0;
      _autoFlip();
    });
  }

  // Dragging the top card.
  void _panUpdate(DragUpdateDetails d, double cw) {
    if (stage != _Stage.cards || slide.isAnimating) return;
    if (!flipped && _isLast) {
      // Turn the last card over as you drag it sideways.
      if (flip.isAnimating) return;
      _flipDrag += d.delta.dx;
      if (_flipDrag != 0) flipDir = _flipDrag.sign;
      flip.value = (_flipDrag.abs() / (cw * 1.1)).clamp(0.0, 1.0);
      // Pushing it up lifts it: let go high enough and it reveals.
      setState(() => drag = Offset(_flipDrag * 0.12, math.min(0.0, drag.dy + d.delta.dy)));
      return;
    }
    if (!flipped) return;
    back.stop();
    setState(() => drag += d.delta);
  }

  void _panEnd(DragEndDetails d, double cw) {
    if (stage != _Stage.cards || slide.isAnimating) return;
    final v = d.velocity.pixelsPerSecond;
    if (!flipped && _isLast) {
      final up = drag.dy < -cw * 0.25 || v.dy < -700;
      if (flip.value > 0.45 || v.dx.abs() > 700 || up) {
        if (v.dx.abs() > 700 && flip.value < 0.1) flipDir = v.dx.sign;
        _flip();
      } else {
        flip.animateBack(0, duration: const Duration(milliseconds: 260), curve: Curves.easeOut);
        _flipDrag = 0;
      }
      _springBack();
      return;
    }
    if (!flipped || _isLast) return;
    if (drag.distance > cw * 0.42 || v.distance > 900) {
      _next(v.distance > 900 ? v : drag);
    } else {
      _springBack();
    }
  }

  void _springBack() {
    _backFrom = drag;
    back.forward(from: 0);
  }

  void _key(LogicalKeyboardKey k) {
    if (k == LogicalKeyboardKey.space || k == LogicalKeyboardKey.enter) {
      if (stage == _Stage.peel) {
        _doRip();
      } else if (stage == _Stage.cards) {
        flipped ? _next() : _flip();
      }
    } else if (stage == _Stage.cards && flipped && !_isLast) {
      if (k == LogicalKeyboardKey.arrowLeft) _next(const Offset(-1, 0.2));
      if (k == LogicalKeyboardKey.arrowRight) _next(const Offset(1, 0.2));
    }
  }

  void _skip() {
    drag = Offset.zero;
    burst = false;
    if (stage == _Stage.intro || stage == _Stage.peel) {
      _shakeTimer?.cancel();
      shake.stop();
      intro.value = 1;
      setState(() => stage = _Stage.peel);
      _doRip();
      return;
    }
    if (stage != _Stage.cards) return;
    setState(() {
      for (var i = 0; i < cards.length - 1; i++) {
        if (!revealed.contains('$i')) revealed.add('$i');
      }
      card = cards.length - 1;
      flipped = false;
    });
    flip.value = 0;
    slide.value = 0;
    _autoFlip();
  }

  int _value(AppScope s, Iterable<int> idx) => idx.fold(0, (a, i) => a + cardPrice(s.data, cardItem(s.catalog, cards[i])));

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final size = MediaQuery.sizeOf(context);
    final stageH = size.height - (size.height < 700 ? 130 : 170) - 160;
    final pw = math.min(size.width * 0.52, stageH / 1.62 * 0.95);
    final cw = math.min(size.width * 0.56, stageH / 1.4 * 0.95);
    final cur = cards[card];
    final it = cardItem(s.catalog, cur);
    final r = p.rarityOf(cur);
    final revIdx = [for (final x in revealed) int.parse(x)];
    return PopScope(
      canPop: stage == _Stage.done || widget.demo,
      onPopInvokedWithResult: (did, _) {
        if (!did) toast(context, 'Finish opening first: tap the skip button to go straight to the last card.');
      },
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: (_, e) {
          if (e is! KeyDownEvent) return KeyEventResult.ignored;
          _key(e.logicalKey);
          return KeyEventResult.handled;
        },
        child: Scaffold(
        backgroundColor: const Color(0xFF07090D),
        body: Column(children: [
          // The stage.
          Expanded(
            child: Container(
            decoration: _stageDeco(p),
            child: SafeArea(
              bottom: false,
              child: Stack(children: [
                Positioned.fill(child: _Sparkles(color: _c(p.palette.$2))),
                // Title and chips.
                Positioned(
                  left: 60,
                  right: 60,
                  top: 10,
                  child: Column(children: [
                    if (stage == _Stage.cards || stage == _Stage.done) ...[
                      ImageFiltered(
                        imageFilter: ImageFilter.blur(sigmaX: flipped ? 0 : 7, sigmaY: flipped ? 0 : 7),
                        child: Text(flipped ? it.name.toUpperCase() : '????????', maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: VText.d(22, color: Colors.white, weight: FontWeight.w900)),
                      ),
                      const SizedBox(height: 6),
                      AnimatedOpacity(
                        opacity: flipped ? 1 : 0,
                        duration: const Duration(milliseconds: 250),
                        child: Wrap(spacing: 6, alignment: WrapAlignment.center, children: [
                          _RarityChip(r),
                          _Pill(child: Row(mainAxisSize: MainAxisSize.min, children: [const Text('Worth '), CoinAmount(cardPrice(s.data, it), size: 11, color: Colors.white)])),
                        ]),
                      ),
                    ] else ...[
                      Text('CARDS FROM', style: VText.m(9, color: Colors.white70)),
                      Text(p.name.toUpperCase(), textAlign: TextAlign.center, style: VText.d(22, color: Colors.white, weight: FontWeight.w900)),
                      if (stage == _Stage.peel)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.swipe_right_alt, color: Colors.white, size: 20),
                            const SizedBox(width: 6),
                            Text('Peel back to unlock cards', style: VText.b(15, color: Colors.white, weight: FontWeight.w800)),
                          ]),
                        ),
                    ],
                  ]),
                ),
                // The burst sits behind the card, so the card stays sharp on top.
                if (burst) ...[
                  Positioned.fill(child: FxImage(PackFx.flash, key: ValueKey('fl$_fxKey'), fit: BoxFit.cover, opacity: 0.7)),
                  Positioned.fill(top: 84, bottom: 100, child: Center(child: SizedBox(width: cw * 2.4, height: cw * 2.4, child: FxImage(PackFx.vortex, key: ValueKey('vx$_fxKey'))))),
                ],
                Positioned.fill(top: 84, bottom: 100, child: Center(child: _stageBody(s, pw, cw, it, r))),
                // Bottom controls.
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 14,
                  child: Center(child: _mainButton(s)),
                ),
                if (widget.pulls.length > 1)
                  Positioned(top: 12, right: 12, child: _Pill(child: Text('Pack ${packIndex + 1} / ${widget.pulls.length}'))),
                if (stage == _Stage.cards || stage == _Stage.done)
                  Positioned(bottom: 72, left: 0, right: 0, child: Center(child: _Pill(child: Text('${card + 1} / ${cards.length}')))),
                Positioned(
                  left: 10,
                  bottom: 14,
                  child: IconButton.filledTonal(
                    tooltip: PackSfx.muted ? 'Sound on' : 'Sound off',
                    onPressed: () => setState(() {
                      PackSfx.muted = !PackSfx.muted;
                      PackMusic.muted = PackSfx.muted;
                      if (PackSfx.muted) {
                        _sfx.stopAll();
                      } else if (stage == _Stage.peel) {
                        _sfx.loop('pack-pre-opening', 0.4);
                      } else if (stage == _Stage.cards && _isLast && !flipped) {
                        _sfx.loop('card-anticipate', 0.38);
                      }
                    }),
                    icon: Icon(PackSfx.muted ? Icons.volume_off : Icons.volume_up),
                  ),
                ),
                if (stage != _Stage.done)
                  Positioned(right: 10, bottom: 14, child: IconButton.filledTonal(tooltip: 'Skip to the last card', onPressed: _skip, icon: const Icon(Icons.skip_next))),
                if (stage == _Stage.done || widget.demo)
                  Positioned(left: 10, top: 10, child: IconButton.filledTonal(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.arrow_back))),
                if (charging && stage == _Stage.cards && _isLast && !flipped)
                  Positioned.fill(
                    top: 84,
                    bottom: 100,
                    child: Center(
                      child: SizedBox(
                        width: cw * 1.3,
                        height: cw * 1.4 + 20,
                        child: Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
                          // Sparks around the card, then the energy on it (the
                          // effect's card is cut to match ours, glow included).
                          // 27.2.2: the sparks move with the card too.
                          Transform.translate(offset: drag, child: SizedBox(width: cw * 2, height: cw * 2, child: OverflowBox(maxWidth: cw * 2, maxHeight: cw * 2, child: FxImage(PackFx.sparks, key: ValueKey('sp$_fxKey'), fit: BoxFit.contain)))),
                          Transform.translate(
                            offset: drag,
                            child: Transform(
                              alignment: Alignment.center,
                              transform: Matrix4.identity()
                                ..setEntry(3, 2, 0.0015)
                                ..rotateY(flip.value * math.pi * flipDir),
                              child: SizedBox(width: cw * 330 / 304, height: cw * 1.4 * 450 / 419, child: FxImage(PackFx.charge, key: ValueKey('ch$_fxKey'), fit: BoxFit.fill, opacity: 1 - flip.value * 1.6)),
                            ),
                          ),
                        ]),
                      ),
                    ),
                  ),
                if (banner) Positioned.fill(child: IgnorePointer(child: _HitBanner(anim: sweep, rarity: r, name: it.name))),
              ]),
            ),
          ),
          ),
          // Revealed cards.
          SizedBox(
            height: size.height < 700 ? 130 : 170,
            child: Container(
              color: VColors.bg,
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                  child: Row(children: [
                    Text('Revealed ${revealed.length}/${cards.length}', style: VText.b(12, color: VColors.muted, weight: FontWeight.w700)),
                    const Spacer(),
                    if (widget.demo) const Badge2('DEMO', VColors.amber, small: true),
                    const SizedBox(width: 8),
                    Text('Total pulled ', style: VText.b(12, color: VColors.muted)),
                    CoinAmount(_value(s, revIdx), size: 13),
                  ]),
                ),
                Expanded(
                  child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(12, 0, 12, 12), children: [
                    for (var i = 0; i < cards.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: LayoutBuilder(builder: (context, b) {
                          final ww = math.max(40.0, b.maxHeight / 1.4);
                          final shown = revealed.contains('$i');
                          final itx = cardItem(s.catalog, cards[i]);
                          return GestureDetector(
                            onTap: shown ? () => showTiltCard(context, itx, p.rarityOf(cards[i])) : null,
                            child: shown ? PackCardFace(item: itx, rarity: p.rarityOf(cards[i]), width: ww) : Opacity(opacity: 0.35, child: PackCardBack(width: ww)),
                          );
                        }),
                      ),
                  ]),
                ),
              ]),
            ),
          ),
        ]),
      ),
      ),
    );
  }

  Widget _mainButton(AppScope s) {
    ButtonStyle st(Color c) => FilledButton.styleFrom(backgroundColor: c, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 14));
    switch (stage) {
      case _Stage.intro:
      case _Stage.ripping:
        return const SizedBox(height: 48);
      case _Stage.peel:
        return FilledButton.icon(style: st(VColors.red), onPressed: _doRip, icon: const Icon(Icons.content_cut, size: 18), label: const Text('TEAR IT OPEN'));
      case _Stage.cards:
        if (_isLast) return FilledButton.icon(style: st(VColors.red), onPressed: _flip, icon: const Icon(Icons.flip, size: 18), label: const Text('FLIP IT!'));
        return FilledButton(style: st(VColors.green), onPressed: flipped ? _next : null, child: const Text('VIEW NEXT CARD'));
      case _Stage.done:
        if (packIndex < widget.pulls.length - 1) {
          return FilledButton(style: st(VColors.red), onPressed: () => setState(() {
                packIndex++;
                _startPack();
              }), child: Text('OPEN NEXT PACK (${packIndex + 2}/${widget.pulls.length})'));
        }
        return FilledButton(style: st(VColors.green), onPressed: () => Navigator.pop(context), child: Text(widget.demo ? 'DEMO DONE · GO BACK' : 'FINISHED · GO BACK'));
    }
  }

  Widget _stageBody(AppScope s, double pw, double cw, Item it, PackRarity r) {
    if (stage == _Stage.intro || stage == _Stage.peel || stage == _Stage.ripping) {
      return AnimatedBuilder(
        animation: Listenable.merge([intro, shake, rip]),
        builder: (context, _) {
          final drop = Curves.elasticOut.transform(intro.value.clamp(0.0, 1.0));
          final sh = (shake.value - 0.5) * 0.08;
          final rv = Curves.easeIn.transform(rip.value);
          final ph = pw * 1.62;
          final cut = ph * 0.15;
          // The pack body (below the tear line) and the strip being peeled off.
          final pack = PackWrapper(pack: p, width: pw);
          return Opacity(
            opacity: (intro.value * 3).clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset(0, (1 - drop) * -300 + rv * 420),
              child: Transform.rotate(
                angle: sh,
                child: GestureDetector(
                  onHorizontalDragUpdate: stage == _Stage.peel
                      ? (d) {
                          setState(() => peel = (peel + d.delta.dx.abs() / pw).clamp(0.0, 1.0));
                          if (!_peelSound) {
                            _peelSound = true;
                            _sfx.loop('pack-opening', 0, repeat: false);
                          }
                          // The waiting loop fades out as the peel sound grows.
                          _sfx.fade('pack-pre-opening', 0.4 * (1 - peel));
                          _sfx.fade('pack-opening', 0.5 * peel);
                          if (peel > 0.12 && peel < 0.16) HapticFeedback.selectionClick();
                          if (peel >= 0.92) _doRip();
                        }
                      : null,
                  onHorizontalDragEnd: stage == _Stage.peel
                      ? (_) => setState(() {
                            peel = peel > 0.5 ? peel : 0;
                            if (peel == 0) {
                              _sfx.fade('pack-pre-opening', 0.4);
                              _sfx.fade('pack-opening', 0);
                            }
                          })
                      : null,
                  child: SizedBox(
                    width: pw,
                    height: ph,
                    child: Stack(clipBehavior: Clip.none, children: [
                      // Body.
                      Positioned.fill(child: ClipRect(clipper: _BelowClip(stage == _Stage.ripping ? cut : (peel > 0 ? cut : 0)), child: Opacity(opacity: 1 - rv * 0.8, child: pack))),
                      // Top strip, still attached to the right of the tear.
                      if (stage != _Stage.ripping && peel > 0)
                        Positioned.fill(child: ClipRect(clipper: _StripClip(cut, peel, pw, attached: true), child: pack)),
                      // The peeled part, bending up and away.
                      if (stage == _Stage.ripping || peel > 0)
                        Positioned.fill(
                          child: Transform(
                            alignment: Alignment.topRight,
                            transform: Matrix4.identity()
                              ..translate(stage == _Stage.ripping ? rv * 260 : 0.0, stage == _Stage.ripping ? -rv * 240 : -peel * 16)
                              ..rotateZ(stage == _Stage.ripping ? rv * 0.9 : -peel * 0.18),
                            child: Opacity(opacity: 1 - rv, child: ClipRect(clipper: _StripClip(cut, stage == _Stage.ripping ? 1 : peel, pw, attached: false), child: pack)),
                          ),
                        ),
                      // The glow along the tear.
                      if (stage == _Stage.peel && peel > 0)
                        Positioned(left: 0, width: pw * peel, top: cut - 2, height: 4, child: DecoratedBox(decoration: BoxDecoration(color: Colors.white, boxShadow: [BoxShadow(color: _c(p.palette.$3), blurRadius: 12, spreadRadius: 2)]))),
                      if (stage == _Stage.peel && peel == 0)
                        Positioned(
                          left: 0,
                          right: 0,
                          top: cut - 1,
                          child: _DashedLine(color: Colors.white.withValues(alpha: 0.8)),
                        ),
                    ]),
                  ),
                ),
              ),
            ),
          );
        },
      );
    }
    // Cards: a stack of backs. The top card follows your finger or mouse:
    // throw it to see the next one; drag the last one sideways to flip it.
    final remaining = cards.length - card - 1;
    return AnimatedBuilder(
      animation: Listenable.merge([flip, slide, deal]),
      builder: (context, _) {
        final dealt = Curves.easeOutBack.transform(deal.value.clamp(0.0, 1.0));
        final a = flip.value * math.pi;
        final showFront = flip.value >= 0.5 || flipped;
        final sv = Curves.easeInCubic.transform(slide.value);
        final glow = flipped && r.level >= 2 ? _c(r.color) : null;
        Widget top = showFront ? PackCardFace(item: it, rarity: r, width: cw) : PackCardBack(width: cw);
        if (flipped && _isLast) top = TiltCard(glow: glow, child: top);
        // Where the card is: your drag, then the throw.
        final pos = Offset.lerp(drag, _flyFrom + _flyDir * cw * 2.6, sv)!;
        final lean = (pos.dx / cw) * 0.32;
        final lift = 1.0 + math.sin(flip.value * math.pi) * 0.08 + (drag.distance > 0 && flipped ? 0.03 : 0);
        // The next card rises as the top one leaves.
        final rise = flipped && !_isLast ? (drag.distance / (cw * 0.6)).clamp(0.0, 1.0) * 0.6 + sv * 0.4 : 0.0;
        return Transform.translate(
          offset: Offset(0, (1 - dealt) * 200),
          child: Opacity(
            opacity: deal.value.clamp(0.0, 1.0),
            child: SizedBox(
              width: cw * 1.3,
              height: cw * 1.4 + 20,
              child: Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
                for (var k = math.min(remaining, 3); k >= 1; k--)
                  Transform.translate(
                    offset: Offset((k - (k == 1 ? rise : 0)) * 7.0, -(k - (k == 1 ? rise : 0)) * 5.0),
                    child: Transform.rotate(angle: (k - (k == 1 ? rise : 0)) * 0.025, child: PackCardBack(width: cw)),
                  ),
                Transform.translate(
                  offset: pos,
                  child: Transform.rotate(
                    angle: lean + sv * 0.35 * (_flyDir.dx >= 0 ? 1 : -1),
                    child: Opacity(
                      opacity: (1 - sv * 1.2).clamp(0.0, 1.0),
                      child: MouseRegion(
                        cursor: flipped && _isLast ? MouseCursor.defer : SystemMouseCursors.grab,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: !flipped ? _flip : null,
                          onPanUpdate: flipped && _isLast ? null : (d) => _panUpdate(d, cw),
                          onPanEnd: flipped && _isLast ? null : (d) => _panEnd(d, cw),
                          child: Transform(
                            alignment: Alignment.center,
                            transform: Matrix4.identity()
                              ..setEntry(3, 2, 0.0015)
                              ..rotateY(flipped ? 0 : (showFront ? (a - math.pi) * flipDir : a * flipDir))
                              ..scale(lift),
                            child: top,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (_isLast && !flipped && flip.value == 0)
                  Positioned(
                    top: -34,
                    child: Row(children: [
                      const Icon(Icons.swipe, color: Colors.white, size: 18),
                      const SizedBox(width: 6),
                      Text('Swipe up, drag or tap the card to reveal it!', style: VText.b(14, color: Colors.white, weight: FontWeight.w800)),
                    ]),
                  ),
                if (!_isLast && flipped && drag == Offset.zero && slide.value == 0 && card == 0)
                  Positioned(
                    bottom: -6,
                    child: Text('Swipe the card away for the next one', style: VText.b(12, color: Colors.white70)),
                  ),
              ]),
            ),
          ),
        );
      },
    );
  }
}

class _BelowClip extends CustomClipper<Rect> {
  _BelowClip(this.top);
  final double top;
  @override
  Rect getClip(Size s) => Rect.fromLTRB(-50, top, s.width + 50, s.height + 50);
  @override
  bool shouldReclip(_BelowClip o) => o.top != top;
}

/// The strip above the tear: the peeled part (left of the tear point) or the
/// part still attached (right of it).
class _StripClip extends CustomClipper<Rect> {
  _StripClip(this.cut, this.peel, this.w, {required this.attached});
  final double cut, peel, w;
  final bool attached;
  @override
  Rect getClip(Size s) => attached ? Rect.fromLTRB(w * peel, -20, s.width + 20, cut) : Rect.fromLTRB(-20, -20, w * peel, cut);
  @override
  bool shouldReclip(_StripClip o) => o.peel != peel || o.cut != cut;
}

class _DashedLine extends StatelessWidget {
  const _DashedLine({required this.color});
  final Color color;
  @override
  Widget build(BuildContext context) => SizedBox(height: 2, child: CustomPaint(painter: _DashPainter(color)));
}

class _DashPainter extends CustomPainter {
  _DashPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 2;
    for (var x = 4.0; x < size.width - 4; x += 10) {
      canvas.drawLine(Offset(x, 1), Offset(x + 5, 1), p);
    }
  }

  @override
  bool shouldRepaint(_DashPainter o) => false;
}

/// The diagonal banner that sweeps across on a big hit.
class _HitBanner extends StatelessWidget {
  const _HitBanner({required this.anim, required this.rarity, required this.name});
  final Animation<double> anim;
  final PackRarity rarity;
  final String name;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: anim,
        builder: (context, _) {
          final v = anim.value;
          // In fast, hold, out fast.
          final x = v < 0.25 ? (1 - Curves.easeOutCubic.transform(v / 0.25)) * 1.4 : v > 0.8 ? -Curves.easeInCubic.transform((v - 0.8) / 0.2) * 1.4 : 0.0;
          final w = MediaQuery.sizeOf(context).width;
          return Stack(children: [
            Positioned.fill(child: ColoredBox(color: _c(rarity.color).withValues(alpha: 0.18 * (1 - (v - 0.5).abs() * 2).clamp(0.0, 1.0)))),
            Align(
              alignment: const Alignment(0, 0.3),
              child: Transform.translate(
                offset: Offset(x * w, 0),
                child: Transform.rotate(
                  angle: -0.14,
                  // A rarity band with the card's name on a dark band under it.
                  child: SizedBox(
                    width: w * 1.6,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(colors: [Color.lerp(_c(rarity.color), Colors.black, 0.25)!, _c(rarity.color), Color.lerp(_c(rarity.color), Colors.white, 0.15)!, _c(rarity.color), Color.lerp(_c(rarity.color), Colors.black, 0.25)!]),
                          boxShadow: [BoxShadow(color: _c(rarity.color).withValues(alpha: 0.55), blurRadius: 30)],
                        ),
                        child: Text(rarity.name.toUpperCase(), textAlign: TextAlign.center, style: VText.d(w < 500 ? 38 : 54, color: Colors.white, weight: FontWeight.w900, spacing: 2).copyWith(shadows: const [Shadow(color: Colors.black45, blurRadius: 10, offset: Offset(0, 2))])),
                      ),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        color: const Color(0xE61A1626),
                        child: Text('$name - ${rarity.name}', maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: VText.d(18, color: Colors.white, weight: FontWeight.w700).copyWith(fontStyle: FontStyle.italic)),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ]);
        },
      );
}

// ---------------------------------------------------------------- singles

class SingleSpinScreen extends StatefulWidget {
  const SingleSpinScreen({super.key, required this.pack, required this.pulls, this.demo = false});
  final MonthlyPack pack;
  final List<List<String>> pulls;
  final bool demo;
  @override
  State<SingleSpinScreen> createState() => _SingleSpinScreenState();
}

class _SingleSpinScreenState extends State<SingleSpinScreen> with TickerProviderStateMixin {
  static const _land = 46;
  int spin = 0;
  bool landed = false, spinning = false, fast = false, finished = false, burst = false;
  int _fxKey = 0;
  late List<String> reel;
  int _lastTick = -1;
  DateTime _lastTickAt = DateTime(2000);
  late final AnimationController ctl = AnimationController(vsync: this, duration: const Duration(milliseconds: 5600))..addListener(_tick);
  late final AnimationController pop = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
  final List<String> results = [];

  MonthlyPack get p => widget.pack;

  @override
  void initState() {
    super.initState();
    PackSfx.instance.preload(PackSfx.kSingle);
    PackSfx.instance.preloadTicks();
    _build();
    WidgetsBinding.instance.addPostFrameCallback((_) => _go());
  }

  void _build() {
    final r = math.Random();
    reel = [for (var k = 0; k < _land + 6; k++) p.roll(r).first];
    reel[_land] = widget.pulls[spin].first;
  }

  void _tick() {
    final i = (ctl.value * _land).floor();
    if (i != _lastTick) {
      _lastTick = i;
      final now = DateTime.now();
      // 27.1: a tick for every card that passes the line, so the sound
      // always matches the movement.
      if (spinning && now.difference(_lastTickAt).inMilliseconds > 28) {
        _lastTickAt = now;
        PackSfx.instance.tick(volume: 0.5);
      }
    }
  }

  void _go() {
    setState(() {
      spinning = true;
      landed = false;
    });
    pop.value = 0;
    final len = Duration(milliseconds: fast ? 1700 : 7200);
    PackSfx.instance.play('click-confirm', 1);
    ctl.animateTo(1, duration: len, curve: const Cubic(0.12, 0.72, 0.1, 1)).then((_) => _finish());
  }

  /// Speeds the spin up to land sooner.
  void _faster() {
    setState(() => fast = !fast);
    if (fast && spinning) {
      ctl.animateTo(1, duration: const Duration(milliseconds: 900), curve: Curves.easeOutCubic).then((_) => _finish());
    }
  }

  void _finish() {
    if (!mounted || landed || !spinning) return;
    final r = p.rarityOf(reel[_land]);
    final sfx = PackSfx.instance;
    sfx.stopSpin();
    if (spin >= widget.pulls.length - 1) {
      // 26.0: the last pull bursts: vortex, lightning flash and the hit.
      PackFx.restart(PackFx.vortex);
      PackFx.restart(PackFx.flash);
      setState(() {
        burst = true;
        _fxKey++;
      });
      sfx.play('god-pack-hit', 0.9);
      Future.delayed(const Duration(milliseconds: 3200), () {
        if (mounted) setState(() => burst = false);
      });
      // The last pull gets the win stinger; a big one for the top rarities.
      r.level >= 3 ? sfx.play('card-spin-win-grand', 0.22) : sfx.play('card-spin-win-normal', 0.18);
    } else {
      sfx.play('chime${math.min(spin, 5) + 1}', 0.05);
    }
    HapticFeedback.heavyImpact();
    setState(() {
      spinning = false;
      landed = true;
      results.add(reel[_land]);
    });
    pop.forward(from: 0);
    // Several pulls: the next one spins by itself.
    if (spin < widget.pulls.length - 1) {
      Future.delayed(Duration(milliseconds: fast ? 700 : 1400), () {
        if (mounted) _again();
      });
    } else if (widget.pulls.length > 1) {
      Future.delayed(Duration(milliseconds: fast ? 600 : 1200), () {
        if (mounted) setState(() => finished = true);
      });
    }
  }

  void _again() {
    if (spin >= widget.pulls.length - 1) return;
    setState(() {
      spin++;
      _build();
      _lastTick = -1;
    });
    ctl.value = 0;
    _go();
  }

  @override
  void dispose() {
    PackSfx.instance.stopAll();
    ctl.dispose();
    pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final size = MediaQuery.sizeOf(context);
    final cw = p.spin ? math.min(170.0, size.width * 0.26) : math.min(220.0, size.width * 0.34);
    final win = cardItem(s.catalog, reel[_land]);
    final wr = p.rarityOf(reel[_land]);
    final more = spin < widget.pulls.length - 1;
    return PopScope(
      canPop: !spinning,
      child: Scaffold(
        backgroundColor: const Color(0xFF07090D),
        body: Container(
          decoration: _stageDeco(p),
          child: SafeArea(
            child: Stack(children: [
              Positioned.fill(child: _Sparkles(color: _c(p.palette.$2))),
              // 26.0: the burst, behind the cards so they stay sharp.
              if (burst) ...[
                Positioned.fill(child: FxImage(PackFx.flash, key: ValueKey('fl$_fxKey'), fit: BoxFit.cover, opacity: 0.7)),
                Positioned.fill(child: Center(child: SizedBox(width: cw * 3, height: cw * 3, child: FxImage(PackFx.vortex, key: ValueKey('vx$_fxKey'))))),
              ],
              Positioned(
                left: 60,
                right: 60,
                top: 12,
                child: Column(children: [
                  Text(landed ? win.name.toUpperCase() : p.name.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: VText.d(24, color: Colors.white, weight: FontWeight.w900)),
                  const SizedBox(height: 6),
                  AnimatedOpacity(
                    opacity: landed ? 1 : 0,
                    duration: const Duration(milliseconds: 300),
                    child: Wrap(spacing: 6, alignment: WrapAlignment.center, children: [
                      _RarityChip(wr),
                      _Pill(child: Row(mainAxisSize: MainAxisSize.min, children: [const Text('Worth '), CoinAmount(cardPrice(s.data, win), size: 11, color: Colors.white)])),
                    ]),
                  ),
                ]),
              ),
              // The carousel.
              if (p.spin)
                Positioned(left: 0, right: 0, top: 90, bottom: 150, child: IgnorePointer(child: Center(child: Container(width: 3, decoration: BoxDecoration(color: VColors.gold, boxShadow: [BoxShadow(color: VColors.gold.withValues(alpha: 0.8), blurRadius: 12)]))))),
              Positioned.fill(
                top: 90,
                bottom: 150,
                child: AnimatedBuilder(
                  animation: Listenable.merge([ctl, pop]),
                  builder: (context, _) {
                    final pos = ctl.value * _land;
                    final center = size.width / 2;
                    final reach = p.spin ? 7 : 4;
                    final visible = <int>[for (var k = pos.floor() - reach; k <= pos.floor() + reach + 1; k++) if (k >= 0 && k < reel.length) k];
                    visible.sort((a, b) => (b - pos).abs().compareTo((a - pos).abs()));
                    return Stack(clipBehavior: Clip.none, children: [
                      for (final k in visible)
                        Builder(builder: (context) {
                          final d = k - pos;
                          final isWin = landed && k == _land;
                          final ad = d.abs();
                          // Spin: a flat reel; Singles: a curved 3D carousel.
                          final scale = (p.spin ? 1 - math.min(ad, 3) * 0.04 : 1 - math.min(ad, 3) * 0.13) * (isWin ? 1 + 0.16 * Curves.easeOutBack.transform(pop.value) : 1);
                          final it = cardItem(s.catalog, reel[k]);
                          final r = p.rarityOf(reel[k]);
                          Widget face = PackCardFace(item: it, rarity: r, width: cw);
                          if (isWin) face = TiltCard(glow: wr.level >= 1 ? _c(wr.color) : null, child: face);
                          return Positioned(
                            left: center + d * cw * (p.spin ? 1.06 : 0.82) - cw / 2,
                            top: 0,
                            bottom: 0,
                            child: Center(
                              child: Opacity(
                                opacity: landed && !isWin ? (1 - pop.value * 0.8) : (1 - math.max(0, ad - (p.spin ? 4.5 : 2.5)) * 0.4).clamp(0.0, 1.0),
                                child: ImageFiltered(
                                  imageFilter: ImageFilter.blur(sigmaX: landed && !isWin ? pop.value * 5 : 0, sigmaY: landed && !isWin ? pop.value * 5 : 0),
                                  child: Transform(
                                    alignment: Alignment.center,
                                    transform: Matrix4.identity()
                                      ..setEntry(3, 2, 0.0012)
                                      ..rotateY(p.spin ? 0 : (-d * 0.42).clamp(-1.0, 1.0))
                                      ..scale(scale),
                                    child: face,
                                  ),
                                ),
                              ),
                            ),
                          );
                        }),
                      // The pointer.
                      // 27.1: a crisp triangle, exactly on the line.
                      Positioned(
                        left: center - 10,
                        top: 0,
                        child: const CustomPaint(size: Size(20, 13), painter: _DownPointer()),
                      ),
                    ]);
                  },
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 80,
                child: Center(
                  child: landed && !more
                      ? Wrap(spacing: 10, alignment: WrapAlignment.center, children: [
                          FilledButton(
                            style: FilledButton.styleFrom(backgroundColor: VColors.green, padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 14)),
                            onPressed: () => Navigator.pop(context),
                            child: Text(widget.demo ? 'DEMO DONE · GO BACK' : 'DONE'),
                          ),
                        ])
                      : const SizedBox(height: 48),
                ),
              ),
              // Total pulled so far, and the spin count.
              if (results.isNotEmpty)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 140,
                  child: Center(
                    child: _Pill(child: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (widget.pulls.length > 1) Text('${results.length}/${widget.pulls.length} · '),
                      const Text('Total pulled '),
                      CoinAmount(results.fold(0, (a, id) => a + cardPrice(s.data, cardItem(s.catalog, id))), size: 11, color: Colors.white),
                    ])),
                  ),
                ),
              // Landed cards pile up on both sides while the rest spin.
              if (widget.pulls.length > 1 && !finished)
                for (var k = 0; k < results.length - (landed ? 1 : 0); k++)
                  Positioned(
                    left: k.isEven ? 12.0 + (k ~/ 2) * 10 : null,
                    right: k.isOdd ? 12.0 + (k ~/ 2) * 10 : null,
                    bottom: 190 + (k ~/ 2) * 6.0,
                    child: Transform.rotate(
                      angle: (k.isEven ? -1 : 1) * (0.12 + (k ~/ 2) * 0.05),
                      child: GestureDetector(
                        onTap: () => showTiltCard(context, cardItem(s.catalog, results[k]), p.rarityOf(results[k])),
                        child: PackCardFace(item: cardItem(s.catalog, results[k]), rarity: p.rarityOf(results[k]), width: math.min(90, size.width * 0.16)),
                      ),
                    ),
                  ),
              // All done: every pulled card fanned out.
              if (finished)
                Positioned.fill(
                  top: 90,
                  bottom: 160,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 650),
                    curve: Curves.easeOutBack,
                    builder: (context, v, _) {
                      final n = results.length;
                      final fw = math.min(cw * 0.9, (size.width - 40) / (n * 0.55 + 0.6));
                      return Container(
                        color: const Color(0xCC07090D),
                        child: Center(
                          child: SizedBox(
                            width: fw * (n * 0.55 + 0.5),
                            height: fw * 1.6,
                            child: Stack(clipBehavior: Clip.none, children: [
                              for (var k = 0; k < n; k++)
                                Positioned(
                                  left: fw * 0.55 * k * v,
                                  top: (k - (n - 1) / 2).abs() * fw * 0.05 * v,
                                  child: Transform.rotate(
                                    angle: (k - (n - 1) / 2) * 0.07 * v,
                                    child: TiltCard(
                                      glow: p.rarityOf(results[k]).level >= 2 ? _c(p.rarityOf(results[k]).color) : null,
                                      child: GestureDetector(
                                        onTap: () => showTiltCard(context, cardItem(s.catalog, results[k]), p.rarityOf(results[k])),
                                        child: PackCardFace(item: cardItem(s.catalog, results[k]), rarity: p.rarityOf(results[k]), width: fw),
                                      ),
                                    ),
                                  ),
                                ),
                            ]),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              Positioned(
                left: 10,
                top: 10,
                child: IconButton.filledTonal(onPressed: spinning ? null : () => Navigator.pop(context), icon: const Icon(Icons.arrow_back)),
              ),
              Positioned(
                right: 10,
                top: 10,
                child: IconButton.filledTonal(
                  onPressed: () => setState(() {
                    PackSfx.muted = !PackSfx.muted;
                    PackMusic.muted = PackSfx.muted;
                    if (PackSfx.muted) PackSfx.instance.stopAll();
                  }),
                  icon: Icon(PackSfx.muted ? Icons.volume_off : Icons.volume_up),
                ),
              ),
              if (widget.demo) const Positioned(right: 64, top: 18, child: Badge2('DEMO', VColors.amber, small: true)),
              if (!finished)
                Positioned(
                  right: 10,
                  bottom: 80,
                  child: IconButton.filled(
                    tooltip: fast ? 'Fast spins on' : 'Fast spins',
                    style: IconButton.styleFrom(backgroundColor: fast ? VColors.gold : Colors.white24, foregroundColor: fast ? Colors.black : Colors.white),
                    onPressed: _faster,
                    icon: const Icon(Icons.bolt),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- spin

/// Store › Spin: 6 collections of 50 cards, new every week.
class SpinTab extends StatelessWidget {
  const SpinTab({super.key});
  @override
  Widget build(BuildContext context) => Live(builder: (context, s) {
        for (final k in ['skins', ...kAccessoryKinds]) {
          s.catalog.ensure(k);
        }
        final list = spinCollections(s.data, s.catalog);
        final book = CardBook(s.data);
        final left = untilNextWeek();
        final w = MediaQuery.sizeOf(context).width;
        return ListView(padding: pagePad(context), children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: ShapeDecoration(
              shape: cutShape(cut: 14, side: BorderSide(color: VColors.violet.withValues(alpha: 0.7))),
              gradient: LinearGradient(colors: [VColors.violet.withValues(alpha: 0.3), VColors.panel]),
            ),
            child: Row(children: [
              const Icon(Icons.redeem, size: 34, color: VColors.violet),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('SPIN', style: VText.d(w < 500 ? 22 : 28, weight: FontWeight.w900)),
                Text('6 collections of 50 cards, new every Monday. Each spin lands 1 card, and the top ones are very rare. Spin 1, or 5 for the price of 3.', style: VText.b(12, color: VColors.muted)),
              ])),
              const SizedBox(width: 8),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text('NEW SPINS IN', style: VText.m(8)),
                Text('${left.inDays}D ${left.inHours % 24}H', style: VText.d(20, weight: FontWeight.w900, color: VColors.violet)),
              ]),
            ]),
          ),
          const SizedBox(height: 14),
          if (list.isEmpty)
            const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))
          else
            GridView.count(
              crossAxisCount: gridCols(context, 210, min: 2),
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 0.6,
              children: [
                for (final p in list)
                  Material(
                    color: VColors.panel,
                    shape: cutShape(cut: 12, side: const BorderSide(color: VColors.line)),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PackDetailScreen(pack: p))),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
                        child: Column(children: [
                          Text('SPIN COLLECTION', style: VText.m(8, color: VColors.violet)),
                          Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(17, weight: FontWeight.w900)),
                          const SizedBox(height: 6),
                          Expanded(child: LayoutBuilder(builder: (context, b) => Center(child: PackWrapper(pack: p, width: math.min(b.maxWidth * 0.7, b.maxHeight / 1.52), shine: false)))),
                          const SizedBox(height: 6),
                          Row(children: [
                            CoinAmount(p.price, size: 15, color: book.coins >= p.price ? VColors.gold : VColors.muted),
                            const Spacer(),
                            Text('${p.cards.where(book.has).length}/50', style: VText.b(12, color: VColors.muted)),
                            const Icon(Icons.chevron_right, size: 16, color: VColors.muted),
                          ]),
                        ]),
                      ),
                    ),
                  ),
              ],
            ),
        ]);
      });
}

// ---------------------------------------------------------------- 3D viewer

/// 25.0: any card as a real card, like a pulled one: drag to turn it all the
/// way round in 3D (the back shows when it faces away), tap to flip it over.
/// Used from the card page (Store, Night Market, Vault, Bundles, Collection).
Future<void> showCard3D(BuildContext context, Item it, PackRarity r) => showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.88),
      builder: (c) => _Card3D(item: it, rarity: r),
    );

class _Card3D extends StatefulWidget {
  const _Card3D({required this.item, required this.rarity});
  final Item item;
  final PackRarity rarity;
  @override
  State<_Card3D> createState() => _Card3DState();
}

class _Card3DState extends State<_Card3D> with SingleTickerProviderStateMixin {
  double ry = 0, rx = 0, _fromY = 0, _toY = 0, _fromX = 0;
  late final AnimationController settle = AnimationController(vsync: this, duration: const Duration(milliseconds: 520))
    ..addListener(() {
      final t = Curves.easeOutBack.transform(settle.value);
      setState(() {
        ry = _fromY + (_toY - _fromY) * t;
        rx = _fromX * (1 - t);
      });
    });

  @override
  void dispose() {
    settle.dispose();
    super.dispose();
  }

  void _snap([double extra = 0]) {
    _fromY = ry;
    _fromX = rx;
    _toY = ((ry + extra) / math.pi).roundToDouble() * math.pi;
    settle.forward(from: 0);
  }

  void _flip() {
    sfxPlay('card_flip', volume: 0.6);
    HapticFeedback.selectionClick();
    _fromY = ry;
    _fromX = rx;
    _toY = (ry / math.pi).roundToDouble() * math.pi + math.pi;
    settle.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final w = math.min(340.0, math.min(size.width * 0.7, (size.height - 220) / 1.4));
    final r = widget.rarity;
    final facing = math.cos(ry) * math.cos(rx) >= 0;
    final glow = r.level >= 2 ? _c(r.color) : null;
    return GestureDetector(
      onTap: () => Navigator.pop(context),
      child: Material(
        color: Colors.transparent,
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(widget.item.name.toUpperCase(), textAlign: TextAlign.center, style: VText.d(24, color: Colors.white, weight: FontWeight.w900)),
            const SizedBox(height: 6),
            _RarityChip(r),
            const SizedBox(height: 18),
            GestureDetector(
              onTap: _flip,
              onPanStart: (_) => settle.stop(),
              onPanUpdate: (d) => setState(() {
                ry += d.delta.dx / w * math.pi;
                rx = (rx - d.delta.dy / w * 1.2).clamp(-0.6, 0.6);
              }),
              onPanEnd: (d) => _snap(d.velocity.pixelsPerSecond.dx / 2400),
              child: MouseRegion(
                cursor: SystemMouseCursors.grab,
                child: Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.0012)
                    ..rotateX(rx)
                    ..rotateY(ry),
                  child: Stack(clipBehavior: Clip.none, children: [
                    if (glow != null && facing)
                      Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(boxShadow: [BoxShadow(color: glow.withValues(alpha: 0.7), blurRadius: 40, spreadRadius: 6)]))),
                    facing
                        ? PackCardFace(item: widget.item, rarity: r, width: w)
                        : Transform(alignment: Alignment.center, transform: Matrix4.identity()..rotateY(math.pi), child: PackCardBack(width: w)),
                    // A holo sheen that moves as the card turns.
                    if (facing)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: Opacity(
                            opacity: (math.sin(ry).abs() * 0.6 + rx.abs() * 0.5).clamp(0.0, 0.55),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(w * 0.06),
                                gradient: LinearGradient(
                                  begin: Alignment(-1 - math.sin(ry), -1 - rx),
                                  end: Alignment(1 - math.sin(ry), 1 - rx),
                                  colors: const [Color(0x00FFFFFF), Color(0x66FF6EC7), Color(0x6677E3FF), Color(0x66FFF27A), Color(0x00FFFFFF)],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ]),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Wrap(spacing: 10, children: [
              FilledButton.icon(onPressed: _flip, icon: const Icon(Icons.flip, size: 18), label: const Text('FLIP')),
              OutlinedButton(
                style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white38)),
                onPressed: () => Navigator.pop(context),
                child: const Text('CLOSE'),
              ),
            ]),
            const SizedBox(height: 10),
            const Text('Drag to turn the card in 3D · tap it to flip', style: TextStyle(color: Colors.white54, fontSize: 12)),
          ]),
        ),
      ),
    );
  }
}


class _DownPointer extends CustomPainter {
  const _DownPointer();
  @override
  void paint(Canvas canvas, Size size) {
    final p = Path()..moveTo(0, 0)..lineTo(size.width, 0)..lineTo(size.width / 2, size.height)..close();
    canvas.drawShadow(p, VColors.gold, 4, false);
    canvas.drawPath(p, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
