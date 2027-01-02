// 19.1: Cases and Crates. Cases open on a CS-style reel that races past a
// centre line and lands on your item; crates burst open in a dark hideout
// with light and smoke, then you flip the items. 10 of each every month,
// 42.0: every one of them is the player's own.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../data/card_book.dart';
import '../data/catalog.dart' show Item;
import '../data/monthly_packs.dart';
import '../data/tcg_book.dart';
import 'card_shop.dart' show CoinAmount, pagePad, gridCols, coins, DrawnCard;
import 'net_image.dart';
import 'pack_sfx.dart';
import 'pack_rip.dart' show PackCount, PackDetailScreen, PackCardFace, TiltCard, showTiltCard;
import 'theme.dart';
import 'widgets.dart';

Color _c(int v) => Color(v);
String _art(Item it) => it.icon.isNotEmpty ? it.icon : (it.hero.isNotEmpty ? it.hero : it.small);

// ---------------------------------------------------------------- art

/// A CS-style weapon case: a ribbed metal shell in the case's colours, two
/// latches, and its top item in the window.
class CaseArt extends StatelessWidget {
  const CaseArt({super.key, required this.pack, required this.width});
  final MonthlyPack pack;
  final double width;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final (dark, main, accent) = pack.palette;
    final w = width, h = w * 0.72;
    final best = cardItem(s.catalog, pack.best);
    return SizedBox(
      width: w,
      height: h,
      child: Stack(clipBehavior: Clip.none, children: [
        // Handle.
        Positioned(
          left: w * 0.36,
          right: w * 0.36,
          top: -h * 0.07,
          height: h * 0.14,
          child: DecoratedBox(decoration: BoxDecoration(border: Border.all(color: Color.lerp(_c(main), VColors.black, 0.4)!, width: w * 0.025), borderRadius: BorderRadius.circular(w * 0.04))),
        ),
        Positioned.fill(
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(w * 0.07),
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color.lerp(_c(main), VColors.white, 0.25)!, _c(main), _c(dark)]),
              boxShadow: [BoxShadow(color: const VShadow(0xFF000000).withValues(alpha: 0.55), blurRadius: 18, offset: const Offset(0, 10)), BoxShadow(color: _c(main).withValues(alpha: 0.35), blurRadius: 30)],
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(children: [
              // Ribs.
              for (var k = 0; k < 5; k++)
                Positioned(left: 0, right: 0, top: h * (0.12 + k * 0.17), height: h * 0.025, child: ColoredBox(color: VColors.black.withValues(alpha: 0.18))),
              // Shine.
              Positioned(left: 0, right: 0, top: 0, height: h * 0.35, child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [VColors.white.withValues(alpha: 0.28), VColors.white.withValues(alpha: 0)])))),
              // Window with the top item.
              Positioned(
                left: w * 0.14,
                right: w * 0.14,
                top: h * 0.18,
                height: h * 0.48,
                child: Container(
                  decoration: BoxDecoration(color: VColors.black.withValues(alpha: 0.45), borderRadius: BorderRadius.circular(w * 0.03), border: Border.all(color: _c(accent).withValues(alpha: 0.6), width: 1.5)),
                  padding: EdgeInsets.all(w * 0.02),
                  child: _art(best).isEmpty ? const SizedBox.shrink() : webImage(_art(best), fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                ),
              ),
              // Name plate.
              Positioned(
                left: w * 0.08,
                right: w * 0.08,
                bottom: h * 0.07,
                child: FittedBox(child: Text(pack.name.toUpperCase(), style: VText.d(w * 0.1, color: VColors.white, weight: FontWeight.w900).copyWith(shadows: const [Shadow(color: VColors.black, blurRadius: 6)]))),
              ),
              // Latches.
              for (final x in [0.08, 0.84])
                Positioned(left: w * x, top: h * 0.34, width: w * 0.08, height: h * 0.2, child: DecoratedBox(decoration: BoxDecoration(color: Color.lerp(_c(dark), VColors.black, 0.3), borderRadius: BorderRadius.circular(w * 0.015), border: Border.all(color: VColors.white24)))),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// A military supply crate: a dark frame with metal corners, straps and the
/// crate's name stencilled on, its colour on the trim.
class CrateArt extends StatelessWidget {
  const CrateArt({super.key, required this.pack, required this.width, this.lid = 0, this.glow});
  final MonthlyPack pack;
  final double width;

  /// 0 closed … 1 fully open.
  final double lid;
  final Color? glow;
  @override
  Widget build(BuildContext context) {
    final (dark, main, accent) = pack.palette;
    final w = width, h = w * 0.68;
    final lidH = h * 0.26;
    final body = Color.lerp(const VColor(0xFF2B3036), _c(dark), 0.35)!;
    Widget corners() => Stack(children: [
          for (final a in [Alignment.topLeft, Alignment.topRight, Alignment.bottomLeft, Alignment.bottomRight])
            Align(alignment: a, child: Container(width: w * 0.09, height: w * 0.09, decoration: BoxDecoration(color: const VColor(0xFF8C9096), border: Border.all(color: VColors.black54, width: 1)))),
        ]);
    return SizedBox(
      width: w,
      height: h + lidH * 0.9,
      child: Stack(clipBehavior: Clip.none, alignment: Alignment.bottomCenter, children: [
        // Light from inside.
        if (lid > 0 && glow != null)
          Positioned(
            bottom: h - h * 0.05,
            child: Opacity(
              opacity: lid.clamp(0.0, 1.0),
              child: Container(
                width: w * 0.9,
                height: h * 1.4,
                decoration: BoxDecoration(
                  gradient: RadialGradient(center: Alignment.bottomCenter, radius: 1.0, colors: [glow!.withValues(alpha: 0.9), glow!.withValues(alpha: 0.25), glow!.withValues(alpha: 0)]),
                ),
              ),
            ),
          ),
        // Body.
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: h,
          child: Container(
            decoration: BoxDecoration(
              color: body,
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color.lerp(body, VColors.white, 0.08)!, body, Color.lerp(body, VColors.black, 0.35)!]),
              border: Border.all(color: VColors.black, width: 2),
              boxShadow: [BoxShadow(color: const VShadow(0xFF000000).withValues(alpha: 0.6), blurRadius: 20, offset: const Offset(0, 10))],
            ),
            child: Stack(children: [
              for (var k = 1; k < 4; k++) Positioned(left: 0, right: 0, top: h * k / 4, height: 1.5, child: const ColoredBox(color: VColors.black38)),
              Positioned(left: w * 0.2, width: w * 0.06, top: 0, bottom: 0, child: ColoredBox(color: VColors.black.withValues(alpha: 0.35))),
              Positioned(right: w * 0.2, width: w * 0.06, top: 0, bottom: 0, child: ColoredBox(color: VColors.black.withValues(alpha: 0.35))),
              Positioned(left: 0, right: 0, bottom: h * 0.1, height: h * 0.07, child: ColoredBox(color: _c(main))),
              Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: w * 0.3),
                  child: FittedBox(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Image.asset('assets/branding/valowish-mark-256.png', width: w * 0.12, color: VColors.white70, colorBlendMode: BlendMode.srcIn),
                      Text(pack.name.toUpperCase(), style: VText.d(w * 0.08, color: VColors.white.withValues(alpha: 0.85), weight: FontWeight.w900, spacing: 2)),
                    ]),
                  ),
                ),
              ),
              corners(),
            ]),
          ),
        ),
        // Lid: hinged at the back, lifts and tilts open.
        Positioned(
          left: -w * 0.02,
          right: -w * 0.02,
          bottom: h - 2,
          height: lidH,
          child: Transform(
            alignment: Alignment.topCenter,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.002)
              ..translate(0.0, -lid * h * 0.5)
              ..rotateX(lid * 1.2),
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color.lerp(body, VColors.white, 0.15)!, Color.lerp(body, VColors.black, 0.1)!]),
                border: Border.all(color: VColors.black, width: 2),
              ),
              child: Stack(children: [
                Positioned(left: 0, right: 0, bottom: lidH * 0.18, height: lidH * 0.16, child: ColoredBox(color: _c(accent).withValues(alpha: 0.85))),
                corners(),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- tab

/// Store › Cases or Crates.
class BoxesTab extends StatelessWidget {
  const BoxesTab({super.key, required this.kind});
  final String kind;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: TcgBook.instance,
        builder: (context, _) => Live(builder: (context, s) {
          for (final k in ['skins', ...kAccessoryKinds]) {
            s.catalog.ensure(k);
          }
          final isCase = kind == 'case';
          final color = isCase ? VColors.amber : const VColor(0xFF9BA57A);
          final month = monthlyBoxes(s.data, s.catalog, kind);
          final mine = personalBoxes(s.data, s.catalog, kind, who: s.cloud.user?.id ?? 'this-device');
          final book = CardBook(s.data);
          final cols = gridCols(context, 240, min: 2);
          final wk = untilNextWeek(), mo = untilNextMonth();
          Widget grid(List<MonthlyPack> l) => GridView.count(
                crossAxisCount: cols,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.9,
                children: [for (final p in l) RepaintBoundary(child: _BoxTile(pack: p, all: l, affordable: book.coins >= p.price))],
              );
          return ListView(padding: pagePad(context), children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: ShapeDecoration(
                shape: cutShape(cut: 14, side: BorderSide(color: color.withValues(alpha: 0.7))),
                gradient: LinearGradient(colors: [color.withValues(alpha: 0.25), VColors.panel]),
              ),
              child: Row(children: [
                Icon(isCase ? Icons.work : Icons.inventory, size: 34, color: color),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(isCase ? 'CASES' : 'CRATES', style: VText.d(26, weight: FontWeight.w900)),
                  Text(
                    isCase
                        ? '10 cases a month and 6 more every week, all dealt only to you, 50 cards in each from every card game. Open one and watch the reel land: the top cards are very rare.'
                        : '10 supply crates a month and 6 more every week, all dealt only to you, 50 cards in each from every card game. Open 1 or 10 and flip what\'s inside: the top items are very rare.',
                    style: VText.b(12, color: VColors.muted),
                  ),
                ])),
              ]),
            ),
            const SizedBox(height: 16),
            Row(children: [
              const Icon(Icons.person, size: 18, color: VColors.gold),
              const SizedBox(width: 6),
              Expanded(child: Text('YOUR ${isCase ? 'CASES' : 'CRATES'} THIS WEEK', style: VText.d(18, weight: FontWeight.w900))),
              Text('NEW IN ${wk.inDays}D ${wk.inHours % 24}H', style: VText.m(9, color: VColors.gold)),
            ]),
            const Muted('Mixed from every card game. New every Monday.', size: 12),
            const SizedBox(height: 8),
            if (mine.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())) else grid(mine),
            const SizedBox(height: 20),
            Row(children: [
              Expanded(child: Text('YOUR ${isCase ? 'CASES' : 'CRATES'} THIS MONTH', style: VText.d(18, weight: FontWeight.w900))),
              Text('NEW IN ${mo.inDays}D ${mo.inHours % 24}H', style: VText.m(9, color: color)),
            ]),
            const SizedBox(height: 8),
            if (month.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())) else grid(month),
          ]);
        }),
      );
}

Widget boxArt(MonthlyPack p, double w) => p.kind == 'case' ? CaseArt(pack: p, width: w) : p.kind == 'jackpot' ? JackpotArt(pack: p, width: w * 0.75) : CrateArt(pack: p, width: w);

class _BoxTile extends StatelessWidget {
  const _BoxTile({required this.pack, required this.affordable, this.all = const []});
  final MonthlyPack pack;
  final List<MonthlyPack> all;
  final bool affordable;
  @override
  Widget build(BuildContext context) => Material(
        color: VColors.panel,
        shape: cutShape(cut: 12, side: const BorderSide(color: VColors.line)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PackDetailScreen(pack: pack, all: all))),
          child: Container(
            decoration: BoxDecoration(gradient: RadialGradient(center: const Alignment(0, -0.1), radius: 0.9, colors: [_c(pack.palette.$2).withValues(alpha: 0.28), Colors.transparent])),
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
            child: Column(children: [
              Text(pack.index >= 100 ? 'THIS WEEK' : pack.game == 'all' ? 'EVERY CARD GAME' : pack.game.isEmpty ? 'ONLY VALORANT' : 'ONLY ${(tcgGame(pack.game)?.name ?? 'ONE GAME').toUpperCase()}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.m(8, color: pack.index >= 100 ? VColors.gold : VColors.muted)),
              Text(pack.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(17, weight: FontWeight.w900)),
              Expanded(child: LayoutBuilder(builder: (context, b) => Center(child: boxArt(pack, math.min(b.maxWidth * 0.86, b.maxHeight * 1.2))))),
              Row(children: [
                CoinAmount(pack.price, size: 15, color: affordable ? VColors.gold : VColors.muted),
                const Spacer(),
                PackCount(pack),
                const Icon(Icons.chevron_right, size: 16, color: VColors.muted),
              ]),
            ]),
          ),
        ),
      );
}

// ---------------------------------------------------------------- case opening

class CaseOpenScreen extends StatefulWidget {
  const CaseOpenScreen({super.key, required this.pack, required this.pulls, this.demo = false});
  final MonthlyPack pack;
  final List<List<String>> pulls;
  final bool demo;
  @override
  State<CaseOpenScreen> createState() => _CaseOpenScreenState();
}

class _CaseOpenScreenState extends State<CaseOpenScreen> with TickerProviderStateMixin {
  static const _land = 52;
  late List<List<String>> pulls = widget.pulls;
  late List<List<String>> reels;
  late List<double> stops;
  late final AnimationController ctl = AnimationController(vsync: this)..addListener(_tick);
  bool done = false, fast = false;
  int _last = -1;
  DateTime _lastAt = DateTime(2000);
  int round = 0;

  MonthlyPack get p => widget.pack;

  @override
  void initState() {
    super.initState();
    PackSfx.instance.preload(PackSfx.kCase);
    PackSfx.instance.preloadTicks();
    _go();
  }

  void _go() {
    final r = math.Random();
    reels = [
      for (final pull in pulls) [for (var k = 0; k < _land + 6; k++) k == _land ? pull.first : p.roll(r).first],
    ];
    // Each reel stops a little off-centre on the winning tile, like a real reel.
    stops = [for (final _ in pulls) (r.nextDouble() - 0.5) * 0.7];
    setState(() => done = false);
    _last = -1;
    // 25.0: the case sounds: the unlock, then the reel (timed to it), then a
    // reveal for the rarity.
    // 27.1: then a reel tick as every tile passes the line, so the sound
    // always matches the movement; the spin lasts a little longer.
    final sfx = PackSfx.instance;
    sfx.play(fast ? 'case-unlock-quick' : 'case-unlock', 0.07);
    ctl.duration = Duration(milliseconds: fast ? 1600 : 7600);
    ctl.forward(from: 0).then((_) => _finish());
  }

  void _tick() {
    // The same curve the reel moves with, so each tick is a tile passing the line.
    final i = (const Cubic(0.08, 0.6, 0.1, 1).transform(ctl.value) * (_land + (stops.isEmpty ? 0 : stops.first)) + 0.5).floor();
    if (i != _last) {
      _last = i;
      final now = DateTime.now();
      if (now.difference(_lastAt).inMilliseconds > 28) {
        _lastAt = now;
        if (ctl.isAnimating) PackSfx.instance.tick(volume: 0.5);
      }
    }
  }

  void _finish() {
    if (!mounted) return;
    final best = pulls.map((x) => p.rarityOf(x.first)).reduce((a, b) => a.level >= b.level ? a : b);
    PackSfx.instance.caseReveal(best.level);
    HapticFeedback.heavyImpact();
    setState(() => done = true);
  }

  Future<void> _again() async {
    final s = AppScope.of(context);
    final book = CardBook(s.data);
    final n = pulls.length;
    if (widget.demo) {
      pulls = book.demoOf(p, n);
    } else {
      final no = p.drop == null ? '' : book.dropBlock(p, n);
      if (no.isNotEmpty) return toast(context, no);
      final cost = book.costOf(p, n);
      if (book.coins < cost) {
        toast(context, 'You need ${coins(cost - book.coins)} more.');
        return;
      }
      final got = book.openAny(p, n);
      if (got == null) return;
      pulls = got;
    }
    round++;
    _go();
  }

  @override
  void dispose() {
    PackSfx.instance.stopAll();
    ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final size = MediaQuery.sizeOf(context);
    final n = pulls.length;
    final tile = math.min(170.0, size.width / 4.6);
    final reelH = math.min(tile * 0.95, (size.height - 300) / n - 10);
    final tw = reelH / 0.95;
    final total = pulls.fold<int>(0, (a, x) => a + cardPrice(s.data, cardItem(s.catalog, x.first)));
    return PopScope(
      canPop: done,
      child: Scaffold(
        backgroundColor: const VColor(0xFF07090D),
        body: Container(
          decoration: BoxDecoration(gradient: RadialGradient(center: const Alignment(0, -0.3), radius: 1.2, colors: [Color.alphaBlend(_c(p.palette.$2).withValues(alpha: 0.35), const VColor(0xFF101626)), const VColor(0xFF07090D)])),
          child: SafeArea(
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                child: Row(children: [
                  IconButton.filledTonal(onPressed: done ? () => Navigator.pop(context) : null, icon: const Icon(Icons.arrow_back)),
                  Expanded(child: Text(p.name.toUpperCase(), textAlign: TextAlign.center, style: VText.d(22, color: VColors.white, weight: FontWeight.w900))),
                  if (widget.demo) const Badge2('DEMO', VColors.amber, small: true),
                  const SizedBox(width: 6),
                  IconButton.filled(
                    tooltip: 'Quick open',
                    style: IconButton.styleFrom(backgroundColor: fast ? VColors.gold : VColors.white24, foregroundColor: fast ? VColors.black : VColors.white),
                    onPressed: () => setState(() => fast = !fast),
                    icon: const Icon(Icons.bolt),
                  ),
                ]),
              ),
              Expanded(
                child: Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    for (var k = 0; k < n; k++) Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: _reel(s, k, tw, reelH, size.width)),
                  ]),
                ),
              ),
              // Result.
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: !done
                    ? const SizedBox(height: 150)
                    : Padding(
                        key: ValueKey('r$round'),
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        child: Column(children: [
                          if (n == 1) ...[
                            Builder(builder: (context) {
                              final it = cardItem(s.catalog, pulls.first.first);
                              final r = p.rarityOf(it.id);
                              return Column(children: [
                                Text(it.name.toUpperCase(), textAlign: TextAlign.center, style: VText.d(24, color: VColors.white, weight: FontWeight.w900)),
                                const SizedBox(height: 4),
                                Wrap(spacing: 6, alignment: WrapAlignment.center, children: [
                                  _chip(r.name, _c(r.color)),
                                  if (FreshPull.has(it.id)) _chip('New card', VColors.green),
                                  _chip('Worth ${cardPrice(s.data, it)}', VColors.white70),
                                ]),
                              ]);
                            }),
                          ] else
                            Wrap(spacing: 6, alignment: WrapAlignment.center, children: [
                              Text('Total pulled ', style: VText.b(13, color: VColors.white70)),
                              CoinAmount(total, size: 14),
                            ]),
                          const SizedBox(height: 12),
                          Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.center, children: [
                            FilledButton(
                              style: FilledButton.styleFrom(backgroundColor: VColors.amber, foregroundColor: VColors.black, padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14)),
                              onPressed: _again,
                              child: Row(mainAxisSize: MainAxisSize.min, children: [
                                Text(widget.demo ? 'DEMO AGAIN' : 'OPEN AGAIN  ', style: VText.d(15, color: VColors.black, weight: FontWeight.w900)),
                                if (!widget.demo) _boxCost(context, p, n, VColors.black),
                              ]),
                            ),
                            OutlinedButton(
                              style: OutlinedButton.styleFrom(foregroundColor: VColors.white, side: const BorderSide(color: VColors.white38), padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14)),
                              onPressed: () => Navigator.pop(context),
                              child: const Text('DONE'),
                            ),
                          ]),
                        ]),
                      ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _chip(String t, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: c.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(20), border: Border.all(color: c.withValues(alpha: 0.6))),
        child: Text(t, style: VText.b(12, color: c, weight: FontWeight.w800)),
      );

  Widget _reel(AppScope s, int k, double tw, double th, double width) => SizedBox(
        width: width,
        height: th,
        child: AnimatedBuilder(
          animation: ctl,
          builder: (context, _) {
            final v = const Cubic(0.08, 0.6, 0.1, 1).transform(ctl.value);
            final pos = v * (_land + stops[k]);
            final center = width / 2;
            final first = math.max(0, (pos - center / tw - 1).floor());
            final last = math.min(reels[k].length - 1, (pos + center / tw + 1).ceil());
            return Stack(clipBehavior: Clip.hardEdge, children: [
              Positioned.fill(child: ColoredBox(color: VColors.black.withValues(alpha: 0.35))),
              for (var i = first; i <= last; i++)
                Positioned(
                  left: center + (i - pos) * tw - tw / 2,
                  top: 0,
                  bottom: 0,
                  width: tw - 6,
                  child: _tile(s, reels[k][i], won: done && i == _land),
                ),
              // Fades at the edges.
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: [const VColor(0xFF07090D), const VColor(0x0007090D), const VColor(0x0007090D), const VColor(0xFF07090D)], stops: const [0, 0.18, 0.82, 1]),
                    ),
                  ),
                ),
              ),
              // Centre line.
              Positioned(
                left: center - 1,
                top: 0,
                bottom: 0,
                width: 2,
                child: DecoratedBox(decoration: BoxDecoration(color: VColors.red, boxShadow: [BoxShadow(color: VColors.red.withValues(alpha: 0.8), blurRadius: 10)])),
              ),
              // 27.1: crisp pointer triangles, exactly on the line.
              Positioned(left: center - 9, top: 0, child: const CustomPaint(size: Size(18, 11), painter: _Pointer(down: true))),
              Positioned(left: center - 9, bottom: 0, child: const CustomPaint(size: Size(18, 11), painter: _Pointer(down: false))),
            ]);
          },
        ),
      );

  Widget _tile(AppScope s, String id, {bool won = false}) {
    final it = cardItem(s.catalog, id);
    final r = p.rarityOf(id);
    final c = _c(r.color);
    final art = _art(it);
    return GestureDetector(
      onTap: won ? () => showTiltCard(context, it, r) : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        margin: EdgeInsets.all(won ? 0 : 3),
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [const VColor(0xFF1B2230), Color.alphaBlend(c.withValues(alpha: 0.35), const VColor(0xFF141A24))]),
          border: Border(bottom: BorderSide(color: c, width: 4)),
          boxShadow: won ? [BoxShadow(color: c.withValues(alpha: 0.8), blurRadius: 22, spreadRadius: 2)] : null,
        ),
        child: Column(children: [
          if (won && FreshPull.has(id)) Container(width: double.infinity, color: VColors.green, child: Text('NEW', textAlign: TextAlign.center, style: VText.b(12, weight: FontWeight.w900, color: VColors.black))),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: it.kind.startsWith('tcg:') && art.isEmpty ? DrawnCard(it) : art.isEmpty ? Center(child: Text(it.name, textAlign: TextAlign.center, style: VText.b(10))) : webImage(art, fit: BoxFit.contain, errorBuilder: (_, __, ___) => it.kind.startsWith('tcg:') ? DrawnCard(it) : const SizedBox.shrink()),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
            child: Text(it.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(9, color: VColors.white70)),
          ),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- crate opening

class CrateOpenScreen extends StatefulWidget {
  const CrateOpenScreen({super.key, required this.pack, required this.pulls, this.demo = false});
  final MonthlyPack pack;
  final List<List<String>> pulls;
  final bool demo;
  @override
  State<CrateOpenScreen> createState() => _CrateOpenScreenState();
}

class _CrateOpenScreenState extends State<CrateOpenScreen> with TickerProviderStateMixin {
  late List<String> items = [for (final x in widget.pulls) x.first];
  String stage = 'scene';
  final Set<int> flipped = {};
  late final AnimationController shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 90));
  late final AnimationController lid = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
  late final AnimationController smoke = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));

  MonthlyPack get p => widget.pack;
  int get best => items.map((x) => p.rarityOf(x).level).reduce(math.max);

  @override
  void initState() {
    super.initState();
    PackSfx.instance.preload(PackSfx.kCrate);
    _scene();
  }

  Future<void> _scene() async {
    setState(() {
      stage = 'scene';
      flipped.clear();
    });
    lid.value = 0;
    smoke.value = 0;
    // 27.1: the sound starts with the scene; the crate shakes while it builds
    // and the lid bursts open right on its hit (0.46 s, 3.9 s for epic).
    final epic = best >= 3;
    PackSfx.instance.play(epic ? 'crate-open-epic' : 'crate-open', 0.5);
    shake.repeat(reverse: true);
    HapticFeedback.mediumImpact();
    await Future.delayed(Duration(milliseconds: epic ? 3880 : 450));
    if (!mounted || stage != 'scene') return;
    shake.stop();
    shake.value = 0.5;
    HapticFeedback.heavyImpact();
    smoke.forward(from: 0);
    await lid.forward(from: 0);
    await Future.delayed(Duration(milliseconds: epic ? 1400 : 1500));
    if (mounted && stage == 'scene') setState(() => stage = 'items');
  }

  void _skip() {
    shake.stop();
    lid.value = 1;
    PackSfx.instance.stop('crate-open');
    PackSfx.instance.stop('crate-open-epic');
    setState(() => stage = 'items');
  }

  void _flip(int i) {
    if (flipped.contains(i)) return;
    PackSfx.instance.crateCard(p.rarityOf(items[i]).level);
    setState(() => flipped.add(i));
  }

  Future<void> _all() async {
    PackSfx.instance.play('click-confirm', 0.5);
    PackSfx.instance.play('crate-results', 0.5);
    for (var i = 0; i < items.length; i++) {
      if (!mounted) return;
      if (!flipped.contains(i)) {
        _flip(i);
        await Future.delayed(const Duration(milliseconds: 160));
      }
    }
  }

  Future<void> _again(int n) async {
    PackSfx.instance.play('click-confirm', 0.5);
    final s = AppScope.of(context);
    final book = CardBook(s.data);
    if (widget.demo) {
      items = [for (final x in book.demoOf(p, n)) x.first];
    } else {
      final no = p.drop == null ? '' : book.dropBlock(p, n);
      if (no.isNotEmpty) return toast(context, no);
      final cost = book.costOf(p, n);
      if (book.coins < cost) {
        toast(context, 'You need ${coins(cost - book.coins)} more.');
        return;
      }
      final got = book.openAny(p, n);
      if (got == null) return;
      items = [for (final x in got) x.first];
    }
    _scene();
  }

  @override
  void dispose() {
    PackSfx.instance.stopAll();
    shake.dispose();
    lid.dispose();
    smoke.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final size = MediaQuery.sizeOf(context);
    final glow = _c(rarityColorForLevel(best));
    final allOpen = flipped.length == items.length;
    final total = items.fold<int>(0, (a, id) => a + cardPrice(s.data, cardItem(s.catalog, id)));
    return PopScope(
      canPop: stage == 'items',
      child: Scaffold(
        backgroundColor: VColors.black,
        body: Container(
          decoration: const BoxDecoration(gradient: RadialGradient(center: Alignment(0, 0.25), radius: 1.1, colors: [VColor(0xFF2A2E33), VColor(0xFF0E1013), VColors.black])),
          child: SafeArea(
            child: Stack(children: [
              // Warehouse floor and shelves.
              Positioned(left: 0, right: 0, bottom: 0, height: size.height * 0.32, child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [VColors.black.withValues(alpha: 0), const VColor(0xFF1A1C1F)])))),
              for (final x in [0.04, 0.82])
                Positioned(left: size.width * x, bottom: size.height * 0.22, child: Opacity(opacity: 0.25, child: CrateArt(pack: p, width: size.width * 0.14))),
              if (stage == 'scene')
                Positioned.fill(
                  child: AnimatedBuilder(
                    animation: Listenable.merge([shake, lid, smoke]),
                    builder: (context, _) {
                      final cw = math.min(size.width * 0.6, 420.0);
                      return Stack(alignment: Alignment.center, children: [
                        Center(
                          child: Transform.translate(
                            offset: Offset((shake.value - 0.5) * 8, 40),
                            child: CrateArt(pack: p, width: cw, lid: Curves.easeOutBack.transform(lid.value.clamp(0.0, 1.0)), glow: glow),
                          ),
                        ),
                        // Smoke drifting out.
                        IgnorePointer(child: CustomPaint(size: Size(size.width, size.height), painter: _SmokePainter(smoke.value, Offset(size.width / 2, size.height / 2 + 60), cw))),
                        // A flash on opening.
                        if (lid.value > 0 && lid.value < 0.5)
                          Positioned.fill(child: IgnorePointer(child: ColoredBox(color: glow.withValues(alpha: 0.25 * (1 - lid.value * 2))))),
                      ]);
                    },
                  ),
                ),
              if (stage == 'items')
                Positioned.fill(
                  top: 60,
                  child: Column(children: [
                    Text(allOpen ? 'RESULT' : 'OPEN ${items.length == 1 ? 'CRATE' : 'CRATES'}', style: VText.d(30, color: VColors.white, weight: FontWeight.w900, spacing: 2)),
                    Container(width: 220, height: 1, margin: const EdgeInsets.symmetric(vertical: 6), color: VColors.amber.withValues(alpha: 0.6)),
                    Text(p.name, style: VText.b(12, color: VColors.white60)),
                    const SizedBox(height: 16),
                    Expanded(
                      child: Center(
                        child: SingleChildScrollView(
                          child: Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            alignment: WrapAlignment.center,
                            children: [
                              for (var i = 0; i < items.length; i++)
                                _CrateItem(
                                  key: ValueKey('${items[i]}-$i-${items.length}'),
                                  item: cardItem(s.catalog, items[i]),
                                  rarity: p.rarityOf(items[i]),
                                  open: flipped.contains(i),
                                  width: items.length == 1 ? math.min(220.0, size.width * 0.5) : math.min(130.0, (size.width - 80) / 5),
                                  onTap: () => flipped.contains(i) ? showTiltCard(context, cardItem(s.catalog, items[i]), p.rarityOf(items[i])) : _flip(i),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (allOpen)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [Text('Total ', style: VText.b(13, color: VColors.white70)), CoinAmount(total, size: 14)]),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 18),
                      child: Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.center, children: !allOpen
                          ? [
                              FilledButton(style: FilledButton.styleFrom(backgroundColor: VColors.amber, foregroundColor: VColors.black, padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 14)), onPressed: _all, child: const Text('OPEN ALL')),
                            ]
                          : [
                              OutlinedButton(style: OutlinedButton.styleFrom(foregroundColor: VColors.white, side: const BorderSide(color: VColors.white38), padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14)), onPressed: () => Navigator.pop(context), child: const Text('BACK')),
                              FilledButton(
                                style: FilledButton.styleFrom(backgroundColor: const VColor(0xFF3A3F45), padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14)),
                                onPressed: () => _again(1),
                                child: Row(mainAxisSize: MainAxisSize.min, children: [const Text('OPEN 1  '), if (!widget.demo) _boxCost(context, p, 1, VColors.white)]),
                              ),
                              FilledButton(
                                style: FilledButton.styleFrom(backgroundColor: VColors.amber, foregroundColor: VColors.black, padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14)),
                                onPressed: () => _again(10),
                                child: Row(mainAxisSize: MainAxisSize.min, children: [const Text('OPEN 10  '), if (!widget.demo) _boxCost(context, p, 10, VColors.black)]),
                              ),
                            ]),
                    ),
                  ]),
                ),
              Positioned(
                left: 8,
                top: 8,
                child: IconButton.filledTonal(onPressed: stage == 'items' ? () => Navigator.pop(context) : null, icon: const Icon(Icons.arrow_back)),
              ),
              if (widget.demo) const Positioned(right: 70, top: 18, child: Badge2('DEMO', VColors.amber, small: true)),
              if (stage == 'scene')
                Positioned(left: 0, right: 0, bottom: 30, child: Center(child: TextButton(onPressed: _skip, style: TextButton.styleFrom(foregroundColor: VColors.white70, backgroundColor: VColors.black45), child: const Text('SKIP')))),
            ]),
          ),
        ),
      ),
    );
  }
}

int rarityColorForLevel(int level) => switch (level) { 4 => 0xFFFFC23D, 3 => 0xFFB36BFF, 2 => 0xFF3FA9FF, 1 => 0xFF2FD18B, _ => 0xFFE8ECEF };

/// 27.1: a crate item turns over in time with its sound: it lifts and shakes
/// with a growing glow while the sound builds, then flips right on the hit
/// (basic 0.76 s, gold 1.62 s, prism 2.22 s, like the sounds) with a flash.
class _CrateItem extends StatefulWidget {
  const _CrateItem({super.key, required this.item, required this.rarity, required this.open, required this.width, required this.onTap});
  final Item item;
  final PackRarity rarity;
  final bool open;
  final double width;
  final VoidCallback onTap;
  @override
  State<_CrateItem> createState() => _CrateItemState();
}

class _CrateItemState extends State<_CrateItem> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, value: widget.open ? 1 : 0);

  /// When the sound hits, in ms.
  int get _hit => widget.rarity.level >= 4 ? 2220 : widget.rarity.level >= 3 ? 1620 : 760;
  static const _after = 450, _flipMs = 260;

  @override
  void didUpdateWidget(covariant _CrateItem old) {
    super.didUpdateWidget(old);
    if (widget.open && !old.open) {
      c.duration = Duration(milliseconds: _hit + _after);
      c.forward(from: 0);
    } else if (!widget.open && old.open) {
      c.value = 0;
    }
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.rarity, w = widget.width;
    final col = _c(r.color);
    return GestureDetector(
      onTap: widget.onTap,
      child: AnimatedBuilder(
        animation: c,
        builder: (context, _) {
          final total = (_hit + _after).toDouble();
          final ms = c.value * total;
          // Build-up: 0 → just before the hit; flip: the last 260 ms before it.
          final build = (ms / (_hit - _flipMs)).clamp(0.0, 1.0);
          final flip = ((ms - (_hit - _flipMs)) / _flipMs).clamp(0.0, 1.0);
          final after = ((ms - _hit) / _after).clamp(0.0, 1.0);
          final opened = widget.open && c.value >= 1;
          final front = flip >= 0.5;
          final shake = flip == 0 && widget.open && c.isAnimating ? math.sin(ms / 22) * 3 * build : 0.0;
          final lift = widget.open && !opened ? -10 * Curves.easeOut.transform(build) * (1 - after) : 0.0;
          final pop = after > 0 && after < 1 ? 1 + 0.1 * math.sin(after * math.pi) : 1.0;
          final face = front
              ? (opened ? TiltCard(glow: r.level >= 2 ? col : null, child: PackCardFace(item: widget.item, rarity: r, width: w, fresh: FreshPull.has(widget.item.id))) : PackCardFace(item: widget.item, rarity: r, width: w, fresh: FreshPull.has(widget.item.id)))
              : Container(
                  width: w,
                  height: w * 1.4,
                  decoration: BoxDecoration(
                    color: const VColor(0xFF2B2620),
                    border: Border.all(color: Color.lerp(const VColor(0xFF8A7350), col, build)!, width: 2),
                    boxShadow: [
                      BoxShadow(color: const VShadow(0xFF000000).withValues(alpha: 0.5), blurRadius: 10),
                      if (widget.open) BoxShadow(color: col.withValues(alpha: 0.7 * build), blurRadius: 8 + 22 * build, spreadRadius: 2 * build),
                    ],
                  ),
                  child: Center(child: Icon(Icons.help_outline, color: Color.lerp(const VColor(0xFF8A7350), col, build), size: w * 0.35)),
                );
          return Transform.translate(
            offset: Offset(shake, lift),
            child: Transform.scale(
              scale: pop,
              child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
                Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.0015)
                    ..rotateY(widget.open && c.value < 1 ? (front ? (flip - 1) * math.pi : flip * math.pi) : (widget.open ? 0 : 0)),
                  child: face,
                ),
                // The flash on the hit.
                if (after > 0 && after < 1)
                  IgnorePointer(
                    child: Container(
                      width: w * (1 + after * 0.6),
                      height: w * 1.4 * (1 + after * 0.6),
                      decoration: BoxDecoration(
                        border: Border.all(color: col.withValues(alpha: 1 - after), width: 3),
                        boxShadow: [BoxShadow(color: col.withValues(alpha: 0.6 * (1 - after)), blurRadius: 30)],
                      ),
                    ),
                  ),
              ]),
            ),
          );
        },
      ),
    );
  }
}

class _SmokePainter extends CustomPainter {
  _SmokePainter(this.t, this.origin, this.w);
  final double t, w;
  final Offset origin;
  static final _puffs = List.generate(26, (i) {
    final r = math.Random(i * 13 + 3);
    return (r.nextDouble() * 2 - 1, r.nextDouble(), 0.4 + r.nextDouble() * 0.8);
  });
  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0 || t >= 1) return;
    for (final p in _puffs) {
      final life = ((t - p.$2 * 0.3) / 0.8).clamp(0.0, 1.0);
      if (life <= 0) continue;
      final c = origin + Offset(p.$1 * w * 0.7 * life, -w * 0.15 * life + w * 0.05);
      final rad = w * 0.12 * p.$3 * (0.5 + life);
      final paint = Paint()
        ..color = VColors.white.withValues(alpha: 0.16 * (1 - life))
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18);
      canvas.drawCircle(c, rad, paint);
    }
  }

  @override
  bool shouldRepaint(_SmokePainter o) => o.t != t;
}

// ---------------------------------------------------------------- jackpot

/// The Jackpot's look: a gold-framed machine showing a 3×3 peek of its items.
class JackpotArt extends StatelessWidget {
  const JackpotArt({super.key, required this.pack, required this.width});
  final MonthlyPack pack;
  final double width;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final w = width, h = w * 1.05;
    final (dark, main, _) = pack.palette;
    return Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(w * 0.08),
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [VColor(0xFFFFE08A), VColor(0xFFB8860B), VColor(0xFF6B4A06)]),
        boxShadow: [BoxShadow(color: VColors.gold.withValues(alpha: 0.4), blurRadius: 26), BoxShadow(color: const VShadow(0xFF000000).withValues(alpha: 0.5), blurRadius: 14, offset: const Offset(0, 8))],
      ),
      padding: EdgeInsets.all(w * 0.05),
      child: Container(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(w * 0.05), gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [_c(main), _c(dark)])),
        padding: EdgeInsets.all(w * 0.04),
        child: Column(children: [
          Text('JACKPOT', style: VText.d(w * 0.11, color: VColors.gold, weight: FontWeight.w900, spacing: 2).copyWith(shadows: const [Shadow(color: VColors.black, blurRadius: 6)])),
          SizedBox(height: w * 0.02),
          Expanded(
            child: GridView.count(
              crossAxisCount: 3,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: w * 0.02,
              crossAxisSpacing: w * 0.02,
              children: [
                for (final id in pack.cards.take(9))
                  Container(
                    decoration: BoxDecoration(color: VColors.black.withValues(alpha: 0.4), borderRadius: BorderRadius.circular(w * 0.02), border: Border.all(color: _c(pack.rarityOf(id).color).withValues(alpha: 0.7))),
                    padding: EdgeInsets.all(w * 0.012),
                    child: Builder(builder: (context) {
                      final a = _art(cardItem(s.catalog, id));
                      return a.isEmpty ? const SizedBox.shrink() : webImage(a, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink());
                    }),
                  ),
              ],
            ),
          ),
          SizedBox(height: w * 0.02),
          FittedBox(child: Text(pack.name.toUpperCase(), style: VText.d(w * 0.08, color: VColors.white, weight: FontWeight.w900))),
        ]),
      ),
    );
  }
}

/// Store › Jackpot: 6 grids of 20 items every week, plus 2 just for you.
class JackpotTab extends StatelessWidget {
  const JackpotTab({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: TcgBook.instance, builder: (context, _) => Live(builder: (context, s) {
        for (final k in ['skins', ...kAccessoryKinds]) {
          s.catalog.ensure(k);
        }
        final list = jackpots(s.data, s.catalog);
        final mine = personalJackpots(s.data, s.catalog, who: s.cloud.user?.id ?? 'this-device');
        final book = CardBook(s.data);
        Widget grid(List<MonthlyPack> l) =>
            GridView.count(
              crossAxisCount: gridCols(context, 260, min: 1),
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 0.82,
              children: [
                for (final p in l)
                  RepaintBoundary(
                    child: Material(
                      color: VColors.panel,
                      shape: cutShape(cut: 12, side: BorderSide(color: VColors.gold.withValues(alpha: 0.4))),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PackDetailScreen(pack: p, all: l))),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(children: [
                            Expanded(child: LayoutBuilder(builder: (context, b) => Center(child: JackpotArt(pack: p, width: math.min(b.maxWidth * 0.9, b.maxHeight / 1.05))))),
                            const SizedBox(height: 8),
                            Row(children: [
                              CoinAmount(p.price, size: 15, color: book.coins >= p.price ? VColors.gold : VColors.muted),
                              const Spacer(),
                              PackCount(p),
                              const Icon(Icons.chevron_right, size: 16, color: VColors.muted),
                            ]),
                          ]),
                        ),
                      ),
                    ),
                  ),
              ],
            );
        final wk = untilNextWeek();
        return ListView(padding: pagePad(context), children: [
          PremiumHero(
            icon: Icons.casino,
            title: 'JACKPOT',
            subtitle: '8 grids of 20 items every Monday, dealt only to you. A highlight jumps around the grid and lands on your item. Spin 1, or 5 for the price of 3.',
            color: VColors.gold,
            stats: [('NEW IN', '${wk.inDays}D ${wk.inHours % 24}H'), ('YOUR WISHCOINS', '${book.coins}')],
          ),
          const SizedBox(height: 14),
          if (list.isEmpty)
            const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))
          else ...[
            if (mine.isNotEmpty) ...[
              Text('PICKED FOR YOU', style: VText.m(11)),
              const SizedBox(height: 8),
              grid(mine),
              const SizedBox(height: 18),
            ],
            Text('YOUR JACKPOTS THIS WEEK', style: VText.m(11)),
            const SizedBox(height: 8),
            grid(list),
          ],
        ]);
      }));
}

/// The Jackpot opening: all 20 items in a grid; a gold highlight jumps
/// around, slows down and lands. Several spins run one after another.
class JackpotScreen extends StatefulWidget {
  const JackpotScreen({super.key, required this.pack, required this.pulls, this.demo = false});
  final MonthlyPack pack;
  final List<List<String>> pulls;
  final bool demo;
  @override
  State<JackpotScreen> createState() => _JackpotScreenState();
}

class _JackpotScreenState extends State<JackpotScreen> {
  final r = math.Random();
  int cur = -1;
  final List<int> landed = [];
  bool running = true, skip = false;

  MonthlyPack get p => widget.pack;

  @override
  void initState() {
    super.initState();
    PackSfx.instance.preload(PackSfx.kSingle);
    PackSfx.instance.preloadTicks();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  @override
  void dispose() {
    skip = true;
    PackSfx.instance.stopAll();
    super.dispose();
  }

  Future<void> _run() async {
    for (final pull in widget.pulls) {
      final target = p.cards.indexOf(pull.first);
      if (!skip) {
        final steps = 24 + r.nextInt(10);
        for (var i = 0; i < steps && !skip; i++) {
          var next = r.nextInt(p.cards.length);
          if (next == cur) next = (next + 1) % p.cards.length;
          if (!mounted) return;
          setState(() => cur = next);
          // 27.1: a tick on every hop, so the sound always matches.
          PackSfx.instance.tick(volume: 0.5);
          final t = i / steps;
          await Future.delayed(Duration(milliseconds: (45 + 320 * t * t * t).round()));
        }
      }
      if (!mounted) return;
      setState(() {
        cur = target;
        landed.add(target);
      });
      final lv = p.rarityOf(pull.first).level;
      PackSfx.instance.stopSpin();
      lv >= 3 ? PackSfx.instance.play('card-spin-win-grand', 0.22) : PackSfx.instance.play('card-spin-win-normal', 0.18);
      HapticFeedback.mediumImpact();
      if (!skip) await Future.delayed(const Duration(milliseconds: 900));
    }
    if (mounted) setState(() => running = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final size = MediaQuery.sizeOf(context);
    final cols = size.width >= 900 ? 5 : 4;
    final total = landed.fold<int>(0, (a, i) => a + cardPrice(s.data, cardItem(s.catalog, p.cards[i])));
    return PopScope(
      canPop: !running,
      child: Scaffold(
        backgroundColor: const VColor(0xFF07090D),
        body: Container(
          decoration: BoxDecoration(gradient: RadialGradient(center: const Alignment(0, -0.4), radius: 1.2, colors: [Color.alphaBlend(VColors.gold.withValues(alpha: 0.18), _c(p.palette.$1)), const VColor(0xFF07090D)])),
          child: SafeArea(
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                child: Row(children: [
                  IconButton.filledTonal(onPressed: running ? null : () => Navigator.pop(context), icon: const Icon(Icons.arrow_back)),
                  Expanded(child: Text(p.name.toUpperCase(), textAlign: TextAlign.center, style: VText.d(22, color: VColors.gold, weight: FontWeight.w900, spacing: 1))),
                  if (widget.demo) const Badge2('DEMO', VColors.amber, small: true),
                  if (running) TextButton(onPressed: () => setState(() => skip = true), child: const Text('SKIP')),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text('${landed.length} of ${widget.pulls.length}, total ', style: VText.b(13, color: VColors.white70)),
                  CoinAmount(total, size: 14),
                ]),
              ),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: math.min(size.width, (size.height - 220) * cols / (20 / cols) * 0.72)),
                    child: GridView.count(
                      padding: const EdgeInsets.all(12),
                      crossAxisCount: cols,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      childAspectRatio: 0.72,
                      children: [
                        for (var i = 0; i < p.cards.length; i++)
                          Builder(builder: (context) {
                            final it = cardItem(s.catalog, p.cards[i]);
                            final rr = p.rarityOf(it.id);
                            final on = i == cur;
                            final won = landed.contains(i);
                            final rc = _c(rr.color);
                            return GestureDetector(
                              onTap: () => showTiltCard(context, it, rr),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 90),
                                transform: Matrix4.diagonal3Values(on ? 1.08 : 1, on ? 1.08 : 1, 1),
                                transformAlignment: Alignment.center,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(8),
                                  gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [const VColor(0xFF1B2230), Color.alphaBlend(rc.withValues(alpha: on || won ? 0.45 : 0.18), const VColor(0xFF141A24))]),
                                  border: Border.all(color: on ? VColors.gold : won ? rc : rc.withValues(alpha: 0.35), width: on ? 3 : won ? 2 : 1),
                                  boxShadow: on ? [BoxShadow(color: VColors.gold.withValues(alpha: 0.8), blurRadius: 22)] : won ? [BoxShadow(color: rc.withValues(alpha: 0.5), blurRadius: 14)] : null,
                                ),
                                padding: const EdgeInsets.all(6),
                                child: Column(children: [
                                  Expanded(child: _art(it).isEmpty ? const SizedBox.shrink() : webImage(_art(it), fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
                                  Text(it.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(9, color: VColors.white70)),
                                  Text('${(p.chance(i) * 100).toStringAsFixed(p.chance(i) < 0.01 ? 3 : 1)}%', style: VText.m(8, color: rc)),
                                  if (won && FreshPull.has(it.id)) Text('NEW', style: VText.b(12, color: VColors.green, weight: FontWeight.w900)),
                                  if (won) Text('×${landed.where((x) => x == i).length}', style: VText.b(10, color: VColors.gold, weight: FontWeight.w900)),
                                ]),
                              ),
                            );
                          }),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: running
                    ? const SizedBox(height: 48)
                    : FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: VColors.gold, foregroundColor: VColors.black, padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 14)),
                        onPressed: () => Navigator.pop(context),
                        child: Text(widget.demo ? 'DEMO DONE · GO BACK' : 'DONE'),
                      ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}


/// The reel's pointer: a small triangle on the centre line.
class _Pointer extends CustomPainter {
  const _Pointer({required this.down});
  final bool down;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Path();
    if (down) {
      p..moveTo(0, 0)..lineTo(size.width, 0)..lineTo(size.width / 2, size.height)..close();
    } else {
      p..moveTo(0, size.height)..lineTo(size.width, size.height)..lineTo(size.width / 2, 0)..close();
    }
    canvas.drawShadow(p, VColors.red, 4, false);
    canvas.drawPath(p, Paint()..color = VColors.red);
  }

  @override
  bool shouldRepaint(covariant _Pointer old) => old.down != down;
}


/// 27.4: a case or crate opening's cost after keys and Free Tokens.
Widget _boxCost(BuildContext context, MonthlyPack p, int n, Color color) {
  final book = CardBook(AppScope.of(context).data);
  final cost = book.costOf(p, n);
  return cost == 0 ? Text('FREE', style: VText.d(14, color: color, weight: FontWeight.w900)) : CoinAmount(cost, size: 13, color: color);
}
