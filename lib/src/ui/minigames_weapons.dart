// VALOWISH 32.0: Shooting Range and Spike Timer, rebuilt.
//
// Taps are read the moment a finger touches the screen (several fingers at
// once count too), sounds each have their own player so quick kills overlap
// instead of cutting each other off, and the range is drawn on one light
// canvas instead of rebuilding widgets on every frame.
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/services.dart' show HapticFeedback;

import '../data/discover_data.dart';
import '../data/multiplayer.dart' show mpLive, mpRng;
import '../data/weapon_games.dart';
import 'minigames_screen.dart' show showRunResult, gamePad, confirmLeaveRun;
import 'minigames_v30.dart';
import 'theme.dart';
import 'ui_sfx.dart' show SfxTag;
import 'widgets.dart';

class _Frame extends ChangeNotifier {
  void next() => notifyListeners();
}

/// Loads a picture for drawing on a canvas.
Future<ui.Image?> _loadPicture(ImageProvider p) {
  final done = Completer<ui.Image?>();
  final s = p.resolve(ImageConfiguration.empty);
  late final ImageStreamListener l;
  l = ImageStreamListener((info, _) {
    if (!done.isCompleted) done.complete(info.image.clone());
    info.dispose();
    s.removeListener(l);
  }, onError: (_, __) {
    if (!done.isCompleted) done.complete(null);
    s.removeListener(l);
  });
  s.addListener(l);
  return done.future;
}

// ---------------------------------------------------------------- Shooting Range

class _Mark {
  _Mark(this.p, this.at, this.kind);
  final Offset p;
  final int at;

  /// 0 a miss, 1 a kill, 2 a headshot.
  final int kind;
}

class ShootingRange extends StatefulWidget {
  const ShootingRange({super.key});
  @override
  State<ShootingRange> createState() => _ShootingRangeState();
}

class _ShootingRangeState extends State<ShootingRange> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final Ticker ticker = createTicker((_) => _tick());
  final frame = _Frame();
  final sw = Stopwatch();
  final List<_Mark> marks = [];

  /// Each agent's face on its plate, drawn once.
  final List<ui.Image> plates = [];
  RangeGame game = RangeGame(math.Random());
  Size size = Size.zero;
  bool running = false, over = false, _loading = false;
  int _second = 30, _banner = 0, _shotNo = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ValSfx.preload(ValSfx.kRange);
    DiscoverData.instance.addListener(_faces);
    DiscoverData.instance.ensureAgents();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (var k = 1; k <= 5; k++) {
        precacheImage(AssetImage('assets/images/valorant/kill_banner_$k.png'), context);
      }
      _faces();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    DiscoverData.instance.removeListener(_faces);
    ticker.dispose();
    frame.dispose();
    for (final p in plates) {
      p.dispose();
    }
    super.dispose();
  }

  // Leaving the app pauses the clock.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!running) return;
    state == AppLifecycleState.resumed ? sw.start() : sw.stop();
    if (state == AppLifecycleState.resumed) ValSfx.preload(ValSfx.kRange);
  }

  Future<void> _faces() async {
    final urls = [for (final a in DiscoverData.instance.agents) if (a.icon.isNotEmpty) a.icon];
    if (_loading || urls.isEmpty) return;
    _loading = true;
    for (final u in urls..shuffle()) {
      final face = await _loadPicture(ResizeImage(NetworkImage(u), width: 192));
      if (!mounted) {
        face?.dispose();
        return;
      }
      if (face == null) continue;
      plates.add(await _plate(face));
      face.dispose();
      if (!mounted) return;
      game.faces = plates.length;
    }
  }

  /// The red-ringed plate with an agent's face, as one picture.
  static Future<ui.Image> _plate(ui.Image? face) async {
    const s = 200.0;
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    const o = Offset(s / 2, s / 2);
    c.drawCircle(o, s / 2, Paint()..color = const VColor(0xFFFF4655));
    c.drawCircle(o, s / 2 - 8, Paint()..color = const VColor(0xFF1B222C));
    final inner = Rect.fromCircle(center: o, radius: s / 2 - 14);
    if (face != null) {
      c.clipPath(Path()..addOval(inner));
      c.drawRect(inner, Paint()..shader = const RadialGradient(colors: [VColor(0xFF55616F), VColor(0xFF222A35)]).createShader(inner));
      c.drawImageRect(face, Rect.fromLTWH(0, 0, face.width.toDouble(), face.height.toDouble()), inner, Paint()..filterQuality = FilterQuality.medium);
    } else {
      c.drawOval(inner, Paint()..color = const VColor(0xFFFF4655));
    }
    return rec.endRecording().toImage(s.toInt(), s.toInt());
  }

  void _start() {
    setState(() {
      game = RangeGame(mpRng(), faces: math.max(1, plates.length));
      marks.clear();
      running = true;
      over = false;
      _second = RangeGame.length ~/ 1000;
      _banner = 0;
    });
    sw
      ..reset()
      ..start();
    if (!ticker.isActive) ticker.start();
  }

  void _tick() {
    if (!running) return;
    final t = sw.elapsedMilliseconds;
    if (game.finished(t)) {
      ticker.stop();
      sw.stop();
      setState(() {
        running = false;
        over = true;
        game.targets.clear();
        marks.clear();
      });
      showRunResult(context, game: 'range', title: 'Shooting Range', score: game.score, right: game.hits, total: game.shots, again: _start);
      return;
    }
    game.tick(t, size.width, size.height);
    marks.removeWhere((m) => t - m.at > 650);
    final s = (RangeGame.length - t + 999) ~/ 1000;
    if (s != _second) setState(() => _second = s);
    frame.next();
  }

  void _shoot(Offset p) {
    if (!running) return;
    final t = sw.elapsedMilliseconds;
    final shot = game.shoot(p.dx, p.dy, t, size.width, size.height);
    marks.add(_Mark(p, t, !shot.hit ? 0 : shot.head ? 2 : 1));
    if (shot.hit) {
      ValSfx.play(shot.sound, volume: shot.ace ? 0.95 : 0.85);
      shot.ace ? HapticFeedback.heavyImpact() : HapticFeedback.lightImpact();
      _banner = shot.kill;
      _shotNo++;
    }
    mpLive('range', game.score);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final g = game;
    return PopScope(
      canPop: !running,
      onPopInvokedWithResult: (did, _) async {
        if (!did && await confirmLeaveRun(context) && context.mounted) {
          ticker.stop();
          setState(() => running = false);
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('SHOOTING RANGE')),
        body: Padding(
          padding: gamePad(context, bottom: 16),
          child: Column(children: [
            GameTopBar(section: 'Weapons', color: VColors.amber, progress: running ? _second * 1000 / RangeGame.length : null, chips: [
              hudChip(Icons.timer_outlined, '$_second s', _second <= 5 ? VColors.red : VColors.amber, pulse: running && _second <= 5),
              hudChip(Icons.gps_fixed, '${g.hits} KILLS', VColors.green),
              hudChip(Icons.face_retouching_natural, '${g.heads} HEADSHOTS', VColors.red),
              if (g.aces > 0) hudChip(Icons.star, '${g.aces} ACE${g.aces == 1 ? '' : 'S'}', VColors.gold),
              hudChip(Icons.percent, g.shots == 0 ? '—' : '${g.accuracy}%', VColors.violet),
            ]),
            const SizedBox(height: 10),
            Expanded(
              child: LayoutBuilder(builder: (context, b) {
                size = Size(b.maxWidth, b.maxHeight);
                return Container(
                  decoration: ShapeDecoration(
                    shape: cutShape(cut: 12, side: const BorderSide(color: VColors.lineHi)),
                    gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [VColor(0xFF1C2533), VColor(0xFF10151D), VColor(0xFF0A0D12)]),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(fit: StackFit.expand, children: [
                    const RepaintBoundary(child: CustomPaint(painter: _FloorPainter())),
                    // Every finger that touches is a shot, at once.
                    SfxTag('none', child: Listener(
                      key: const ValueKey('range'),
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: (e) => _shoot(e.localPosition),
                      child: RepaintBoundary(child: CustomPaint(painter: _RangePainter(this), size: Size.infinite)),
                    )),
                    if (_banner > 0 && running)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 8,
                        child: IgnorePointer(child: _KillPop(key: ValueKey(_shotNo), kill: _banner, size: math.min(150.0, size.shortestSide * 0.38))),
                      ),
                    if (!running)
                      Center(
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          const HeadshotMarker(size: 64),
                          const SizedBox(height: 14),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(backgroundColor: VColors.red, padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 18)),
                            onPressed: _start,
                            icon: const Icon(Icons.gps_fixed),
                            label: Text(over ? 'GO AGAIN' : 'START · 30 SECONDS'),
                          ),
                          if (over) Padding(padding: const EdgeInsets.only(top: 10), child: Text('Best streak ${g.best}', style: VText.b(13, weight: FontWeight.w800, color: VColors.gold))),
                        ]),
                      ),
                  ]),
                );
              }),
            ),
            const SizedBox(height: 8),
            const Muted('Shoot the agents before they shrink away. The middle of the face is a headshot (double points). Five kills in a row is an ACE; a miss resets the streak.', size: 11),
          ]),
        ),
      ),
    );
  }
}

/// The targets and hit marks: repaints alone, nothing is rebuilt.
class _RangePainter extends CustomPainter {
  _RangePainter(this.s) : super(repaint: s.frame);
  final _ShootingRangeState s;
  static final _pic = Paint()..filterQuality = FilterQuality.medium;

  @override
  void paint(Canvas canvas, Size size) {
    if (!s.running) return;
    final t = s.sw.elapsedMilliseconds;
    final rad = RangeGame.radius(size.width, size.height);
    for (final x in s.game.targets) {
      final r = rad * x.scale(t);
      if (r <= 0) continue;
      final age = (t - x.born) / RangeGame.life;
      canvas.save();
      canvas.translate(x.x * size.width, x.y * size.height);
      canvas.drawCircle(Offset(0, r * 0.14), r * 1.04, Paint()..color = const VColor(0x66000000));
      // The plate turns in 3D as it hangs there.
      canvas.transform((Matrix4.identity()
            ..setEntry(3, 2, 0.002)
            ..rotateY(math.sin(age * math.pi * 2) * 0.5 * x.spin)
            ..rotateX(math.cos(age * math.pi * 2) * 0.16))
          .storage);
      final box = Rect.fromCircle(center: Offset.zero, radius: r);
      if (s.plates.isEmpty) {
        canvas.drawCircle(Offset.zero, r, Paint()..color = const VColor(0xFFFF4655));
        canvas.drawCircle(Offset.zero, r * 0.88, Paint()..color = const VColor(0xFF1B222C));
        canvas.drawCircle(Offset.zero, r * 0.8, Paint()..color = const VColor(0xFFFF4655));
      } else {
        final p = s.plates[x.face % s.plates.length];
        canvas.drawImageRect(p, Rect.fromLTWH(0, 0, p.width.toDouble(), p.height.toDouble()), box, _pic);
      }
      canvas.restore();
    }
    for (final m in s.marks) {
      final a = ((t - m.at) / 650).clamp(0.0, 1.0);
      final col = (m.kind == 2 ? const VColor(0xFFFF4655) : m.kind == 1 ? VColors.white : const VColor(0xFF8A94A3)).withValues(alpha: 1 - a);
      final p = Paint()
        ..color = col
        ..strokeWidth = m.kind == 2 ? 4 : 3
        ..strokeCap = StrokeCap.round;
      final i = 6 + a * 8, o = (m.kind == 2 ? 20.0 : 14.0) + a * 12;
      for (final d in const [Offset(1, 1), Offset(-1, 1), Offset(1, -1), Offset(-1, -1)]) {
        canvas.drawLine(m.p + d * i * 0.7, m.p + d * o * 0.7, p);
      }
      if (m.kind == 2) canvas.drawCircle(m.p, 4 * (1 - a), Paint()..color = col);
    }
  }

  @override
  bool shouldRepaint(_RangePainter old) => old.s != s;
}

class _FloorPainter extends CustomPainter {
  const _FloorPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = VColors.white.withValues(alpha: 0.04)
      ..strokeWidth = 1;
    final hz = size.height * 0.35;
    for (var i = 0; i <= 10; i++) {
      final x = size.width * i / 10;
      canvas.drawLine(Offset(size.width / 2 + (x - size.width / 2) * 0.25, hz), Offset(x, size.height), p);
    }
    for (var i = 1; i <= 6; i++) {
      final y = hz + (size.height - hz) * math.pow(i / 6, 1.6);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    }
  }

  @override
  bool shouldRepaint(_FloorPainter old) => false;
}

/// VALORANT's kill banner popping in (a bar per kill), with ACE on the fifth.
class _KillPop extends StatelessWidget {
  const _KillPop({super.key, required this.kill, required this.size});
  final int kill;
  final double size;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: kill == 5 ? 2000 : 1100),
        builder: (context, v, child) => Opacity(
          opacity: 1 - ((v - 0.65) / 0.35).clamp(0.0, 1.0),
          child: Transform.scale(scale: 0.7 + Curves.easeOutBack.transform((v * (kill == 5 ? 9 : 5)).clamp(0.0, 1.0)) * 0.3, child: child),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (kill == 5) Text('ACE', style: VText.d(72, weight: FontWeight.w900, color: const VColor(0xFFFFC23D), spacing: 8)),
          KillBanner(kill: kill, size: size),
        ]),
      );
}

// ---------------------------------------------------------------- Spike Timer

class SpikeTimer extends StatefulWidget {
  const SpikeTimer({super.key});
  @override
  State<SpikeTimer> createState() => _SpikeTimerState();
}

class _SpikeTimerState extends State<SpikeTimer> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final Ticker ticker = createTicker((_) => _tick());
  final frame = _Frame();
  final sw = Stopwatch();
  SpikeGame game = SpikeGame(mpRng());
  int _beepAt = -1000;

  /// When the last try ended: a double tap doesn't plant the next one.
  DateTime _ended = DateTime(2000);

  bool get armed => game.phase == SpikePhase.armed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ValSfx.preload(ValSfx.kSpike);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ticker.dispose();
    frame.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) ValSfx.preload(ValSfx.kSpike);
    if (!armed) return;
    state == AppLifecycleState.resumed ? sw.start() : sw.stop();
  }

  void _press() {
    if (game.over) return;
    if (armed) {
      final t = sw.elapsedMilliseconds;
      // A double tap on PLANT isn't a defuse.
      if (t < 250) return;
      game.defuse(t);
      _finishTry();
      return;
    }
    if (DateTime.now().difference(_ended).inMilliseconds < 500) return;
    game.plant();
    _beepAt = -1000;
    sw
      ..reset()
      ..start();
    ValSfx.play('spike_plant', volume: 0.85);
    HapticFeedback.mediumImpact();
    if (!ticker.isActive) ticker.start();
    setState(() {});
  }

  void _tick() {
    if (!armed) return;
    final t = sw.elapsedMilliseconds;
    if (game.tick(t)) {
      _beepAt = t;
      ValSfx.play('spike_beep', volume: 0.9);
    }
    if (!armed) {
      _finishTry();
      return;
    }
    frame.next();
  }

  void _finishTry() {
    ticker.stop();
    sw.stop();
    _ended = DateTime.now();
    if (game.phase == SpikePhase.detonated) {
      ValSfx.play('spike_explode', volume: 1);
      HapticFeedback.heavyImpact();
    } else {
      ValSfx.play('spike_defuse', volume: 0.95);
      HapticFeedback.lightImpact();
    }
    setState(() {});
    mpLive('spike', game.score);
    frame.next();
    if (!game.over) return;
    Future.delayed(const Duration(milliseconds: 1500), () {
      if (!mounted) return;
      showRunResult(context, game: 'spike', title: 'Spike Timer', score: game.score, right: game.diffs.where((x) => x.abs() < 100).length, total: SpikeGame.tries, again: () => setState(() => game = SpikeGame(mpRng())));
    });
  }

  Color _color(int i) => game.blown[i]
      ? VColors.red
      : game.diffs[i].abs() < 50
          ? VColors.green
          : game.diffs[i].abs() < 200
              ? VColors.amber
              : VColors.text;

  @override
  Widget build(BuildContext context) {
    final g = game;
    final n = g.diffs.length;
    final boom = g.phase == SpikePhase.detonated;
    return PopScope(
      canPop: g.over || (n == 0 && !armed),
      onPopInvokedWithResult: (did, _) async {
        if (!did && await confirmLeaveRun(context) && context.mounted) {
          ticker.stop();
          setState(() => game = SpikeGame(math.Random()));
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('SPIKE TIMER')),
        body: ListView(padding: gamePad(context), children: [
          GameTopBar(section: 'Weapons', color: VColors.red, progress: n / SpikeGame.tries, chips: [
            hudChip(Icons.flare, 'TRY ${math.min(n + 1, SpikeGame.tries)} / ${SpikeGame.tries}', VColors.red),
            hudChip(Icons.stars, '${g.score} PTS', VColors.gold),
          ]),
          const SizedBox(height: 16),
          Center(child: Text(armed || n == 0 ? 'DEFUSE AT' : 'IT WAS', style: VText.m(11))),
          Center(child: Text('${(g.target / 1000).toStringAsFixed(3)} s', style: VText.d(46, weight: FontWeight.w900, color: VColors.red))),
          const SizedBox(height: 10),
          Center(
            // Read the moment the finger lands, not when it lifts.
            child: SfxTag('none', child: Semantics(
              button: true,
              label: armed ? 'Defuse' : 'Plant',
              child: Listener(
                key: const ValueKey('spike'),
                behavior: HitTestBehavior.opaque,
                onPointerDown: (_) => _press(),
                child: SizedBox(
                  width: 260,
                  height: 290,
                  child: Stack(alignment: Alignment.center, children: [
                    RepaintBoundary(child: CustomPaint(size: const Size(260, 290), painter: _SpikePainter(this))),
                    if (boom)
                      TweenAnimationBuilder<double>(
                        key: ValueKey('boom$n'),
                        tween: Tween(begin: 0, end: 1),
                        duration: const Duration(milliseconds: 700),
                        curve: Curves.easeOutCubic,
                        builder: (context, v, _) => IgnorePointer(child: CustomPaint(size: const Size(260, 290), painter: _BoomPainter(v))),
                      ),
                    Positioned(
                      bottom: 6,
                      child: Container(
                        width: 170,
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: ShapeDecoration(color: VColors.black.withValues(alpha: 0.72), shape: cutShape(cut: 6, side: BorderSide(color: armed ? VColors.red : VColors.line))),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          ListenableBuilder(
                            listenable: frame,
                            // The clock hides after a second: count the rest in your head.
                            builder: (context, _) {
                              final ms = sw.elapsedMilliseconds;
                              return Text(armed && ms > 1000 ? '?.???' : (ms / 1000).toStringAsFixed(3), style: VText.d(28, weight: FontWeight.w900));
                            },
                          ),
                          Text(armed ? 'TAP TO DEFUSE' : g.over ? 'DONE' : n == 0 ? 'TAP TO PLANT' : 'TAP TO PLANT AGAIN', style: VText.m(9, color: armed ? VColors.red : VColors.muted)),
                        ]),
                      ),
                    ),
                  ]),
                ),
              ),
            )),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 30,
            child: g.verdict.isEmpty
                ? null
                : TweenAnimationBuilder<double>(
                    key: ValueKey(n),
                    tween: Tween(begin: 0.6, end: 1),
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutBack,
                    builder: (context, v, child) => Transform.scale(scale: v, child: child),
                    child: Text(g.verdict, textAlign: TextAlign.center, style: VText.d(24, weight: FontWeight.w900, color: _color(n - 1))),
                  ),
          ),
          const SizedBox(height: 8),
          const Center(child: Muted('Plant, then count: the clock hides after 1 second. 100 points for a perfect defuse, 1 less for every 10 ms off. 0.7 seconds too late and it goes off: no points.', size: 11)),
          const SizedBox(height: 14),
          Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
            for (var k = 0; k < n; k++)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: ShapeDecoration(color: VColors.black.withValues(alpha: 0.3), shape: cutShape(cut: 6, side: BorderSide(color: _color(k)))),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('TRY ${k + 1}', style: VText.m(7)),
                  Text(g.blown[k] ? 'BOOM' : '${g.diffs[k] >= 0 ? '+' : ''}${g.diffs[k]} ms', style: VText.b(13, weight: FontWeight.w900, color: _color(k))),
                ]),
              ),
          ]),
        ]),
      ),
    );
  }
}

/// The spike: a six-sided core on a base, its lights flashing with the beeps.
class _SpikePainter extends CustomPainter {
  _SpikePainter(this.s) : super(repaint: s.frame);
  final _SpikeTimerState s;
  @override
  void paint(Canvas canvas, Size size) {
    final armed = s.armed;
    final glow = armed ? 1 - ((s.sw.elapsedMilliseconds - s._beepAt) / 240).clamp(0.0, 1.0) : 0.0;
    final center = size.center(const Offset(0, -10));
    final halo = Rect.fromCircle(center: center, radius: 125);
    canvas.drawOval(halo, Paint()..shader = RadialGradient(colors: [const VColor(0xFFFF4655).withValues(alpha: armed ? 0.16 + 0.44 * glow : 0.07), Colors.transparent]).createShader(halo));
    canvas.save();
    canvas.translate((size.width - 150) / 2, 10);
    const w = 150.0, h = 230.0, cx = w / 2;
    final body = Paint()..shader = const LinearGradient(colors: [VColor(0xFF2B3038), VColor(0xFF66707D), VColor(0xFF2B3038)]).createShader(const Rect.fromLTWH(0, 0, w, h));
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: const Offset(cx, h * 0.88), width: w * 0.95, height: h * 0.12), const Radius.circular(8)), Paint()..color = const VColor(0xFF14171C));
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: const Offset(cx, h * 0.84), width: w * 0.82, height: h * 0.1), const Radius.circular(6)), body);
    const top = h * 0.06, bottom = h * 0.8, half = w * 0.3;
    final core = Path()
      ..moveTo(cx, top)
      ..lineTo(cx + half, top + h * 0.1)
      ..lineTo(cx + half, bottom - h * 0.06)
      ..lineTo(cx, bottom)
      ..lineTo(cx - half, bottom - h * 0.06)
      ..lineTo(cx - half, top + h * 0.1)
      ..close();
    canvas.drawPath(core, body);
    if (armed) canvas.drawPath(core, Paint()..color = const VColor(0xFFFF4655).withValues(alpha: 0.2 * glow));
    canvas.drawPath(
        core,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = VColors.black.withValues(alpha: 0.5));
    final light = Paint()
      ..color = Color.lerp(const VColor(0xFF5A0A12), const VColor(0xFFFF4655), armed ? 0.35 + 0.65 * glow : 0.15)!
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(cx, top + h * 0.08), const Offset(cx, bottom - h * 0.05), light);
    for (final f in const [0.32, 0.5, 0.68]) {
      final y = top + (bottom - top) * f;
      canvas.drawLine(Offset(cx - half * 0.65, y), Offset(cx + half * 0.65, y), light);
    }
    canvas.drawCircle(const Offset(cx, top + h * 0.12), 6, light);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SpikePainter old) => true;
}

class _BoomPainter extends CustomPainter {
  _BoomPainter(this.v);
  final double v;
  @override
  void paint(Canvas canvas, Size size) {
    if (v >= 1) return;
    final r = Rect.fromCircle(center: size.center(const Offset(0, -10)), radius: 30 + v * 170);
    canvas.drawOval(r, Paint()..shader = RadialGradient(colors: [VColors.white.withValues(alpha: 1 - v), const VColor(0xFFFF7A45).withValues(alpha: (1 - v) * 0.8), Colors.transparent], stops: const [0, 0.45, 1]).createShader(r));
  }

  @override
  bool shouldRepaint(_BoomPainter old) => old.v != v;
}
