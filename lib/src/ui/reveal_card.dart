// Click to reveal: store cards start face down and turn over when tapped, like
// the game's Night Market (a lift, a half turn, a flash in the tier colour).
// Used by the Daily Store and the Night Market; each store has its own switch
// on the Store Experience page, and both are on by default.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/perf.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';

import '../data/catalog.dart';
import '../data/store_prefs.dart';
import 'cosmetics.dart';
import 'theme.dart';

/// Reveal sounds (generated, in assets/sounds), on by default; the switch is on
/// the Store Experience page. Players are kept ready so the sound starts with the
/// animation.
class RevealSfx {
  RevealSfx._();
  static final RevealSfx instance = RevealSfx._();
  final Map<String, AudioPlayer> _players = {};

  /// 31.0: frees the players when the app goes to the background.
  void releaseAll() {
    for (final p in _players.values) {
      p.dispose().catchError((_) {});
    }
    _players.clear();
  }

  Future<void> play(String name, {double volume = 0.8}) async {
    if (!StorePrefs.instance.on('reveal.sound')) return;
    try {
      final p = _players.putIfAbsent(name, () => AudioPlayer()..setPlayerMode(PlayerMode.lowLatency));
      await p.stop();
      await p.setVolume(volume);
      await p.play(AssetSource('sounds/$name.wav'));
    } catch (_) {
      // No audio device or the platform can't play it: the reveal still works.
    }
  }
}

/// Asks the cards of a store to turn over one after another ("Reveal all").
final ValueNotifier<({String scope, List<String> keys, int stamp})?> revealRequest = ValueNotifier(null);

class RevealCard extends StatefulWidget {
  const RevealCard({
    super.key,
    required this.scope,
    required this.cardKey,
    required this.item,
    required this.child,
    this.night = false,
    this.label = 'TAP TO REVEAL',
    this.minHeight = 170,
    this.queue,
    this.enabled = true,
  });

  /// 17.0: false shows the card face straight away (Minigames' tap to reveal
  /// is off by default, Settings › Minigames).
  final bool enabled;

  /// The store's cards in order, for one-by-one reveal: only the first card
  /// still face down can be opened.
  final List<String>? queue;

  final double minHeight;

  /// Where the reveal is remembered: "<account>:<store>:<day>".
  final String scope;
  final String cardKey;
  final Item item;
  final Widget child;
  /// Night Market look (violet sky) instead of the Daily Store look.
  final bool night;
  final String label;

  @override
  State<RevealCard> createState() => _RevealCardState();
}

class _RevealCardState extends State<RevealCard> with TickerProviderStateMixin {
  /// The reveal itself.
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
  /// The face-down card's idle life: light sweep, twinkles, emblem pulse.
  late final AnimationController _idle = AnimationController(vsync: this, duration: const Duration(milliseconds: 3600));
  bool _flipSound = false, _burstSound = false;
  int _lastStamp = 0;

  int get _tier => (widget.item.editionInfo?.rank ?? 1) + 1; // 1 Select … 5 Ultra
  /// Per-edition sounds (higher tier, bigger sound) or one sound for every reveal.
  /// Accessories have no edition, so they get the standard reveal sound.
  String get _burst => StorePrefs.instance.on('reveal.tierSound') && widget.item.editionInfo != null ? 'reveal_burst_${_tier.clamp(1, 5)}' : 'reveal_burst_0';

  @override
  void initState() {
    super.initState();
    revealRequest.addListener(_onRequest);
    _c.addListener(_sounds);
  }

  @override
  void dispose() {
    revealRequest.removeListener(_onRequest);
    _c.dispose();
    _idle.dispose();
    _tiltN.dispose();
    _pressN.dispose();
    super.dispose();
  }

  void _onRequest() {
    final r = revealRequest.value;
    if (r == null || r.stamp == _lastStamp || r.scope != widget.scope) return;
    _lastStamp = r.stamp;
    final i = r.keys.indexOf(widget.cardKey);
    if (i < 0 || StorePrefs.instance.isRevealed(widget.scope, widget.cardKey)) return;
    Future.delayed(Duration(milliseconds: 260 * i), () {
      if (mounted) _open();
    });
  }

  void _sounds() {
    final t = _c.value;
    if (!_flipSound && t >= 0.26) {
      _flipSound = true;
      RevealSfx.instance.play('reveal_flip', volume: 0.7);
    }
    if (!_burstSound && t >= 0.52) {
      _burstSound = true;
      RevealSfx.instance.play(_burst);
    }
  }

  void _open() {
    if (_c.isAnimating) return;
    final p = StorePrefs.instance;
    if (p.isRevealed(widget.scope, widget.cardKey)) return;
    HapticFeedback.mediumImpact();
    if (!p.on('reveal.effects')) {
      RevealSfx.instance.play(_burst);
      p.reveal(widget.scope, [widget.cardKey]);
      return;
    }
    RevealSfx.instance.play('reveal_tap', volume: 0.6);
    _flipSound = false;
    _burstSound = false;
    _c.forward(from: 0).whenComplete(() {
      p.reveal(widget.scope, [widget.cardKey]);
      if (mounted) _c.reset();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return ListenableBuilder(
      listenable: StorePrefs.instance,
      builder: (context, _) {
        final p = StorePrefs.instance;
        if (p.isRevealed(widget.scope, widget.cardKey) && !_c.isAnimating) {
          // A revealed card has no idle life: stop its loop (it kept the app drawing 60 frames a second).
          if (_idle.isAnimating) _idle.stop();
          return afterglow(widget.item, widget.child, revealed: true);
        }
        // 16.0: no idle loop in potato mode.
        if (liteEffects) {
          if (_idle.isAnimating) _idle.stop();
        } else if (!_idle.isAnimating) {
          _idle.repeat();
        }
        final tier = p.on('reveal.hideTier') ? null : widget.item.editionInfo;
        final glow = cardTheme(widget.item, night: widget.night, hideTier: tier == null);
        final q = widget.queue;
        final waiting = p.on('reveal.oneByOne') && q != null && q.takeWhile((k) => k != widget.cardKey).any((k) => !p.isRevealed(widget.scope, k));
        if (waiting) return IgnorePointer(child: _sized(_back(glow, tier?.name ?? '', locked: true)));
        if (p.revealMode(widget.night ? 'night' : 'daily') == 'scratch' && !_c.isAnimating) {
          return _Scratch(color: glow, night: widget.night, tier: _tier, onDone: () {
            RevealSfx.instance.play(_burst);
            p.reveal(widget.scope, [widget.cardKey]);
          }, child: widget.child);
        }
        // 18.0: the face-down card takes exactly the size of the card it hides,
        // so nothing jumps when it turns over.
        final idleBack = _sized(_back(glow, tier?.name ?? ''));
        return AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            final t = _c.value;
            if (t == 0) return _hoverable(idleBack);
            // 0 – .15 anticipation (shake, glow) · .15 – .28 lift · .28 – .58 turn
            // · .52 – 1 burst: rays, shockwave, sparkles · .58 – 1 the front lands.
            double seg(double a, double b) => ((t - a) / (b - a)).clamp(0.0, 1.0);
            final shake = t < 0.15 ? math.sin(seg(0, 0.15) * math.pi * 6) * (1 - seg(0, 0.15)) * 5 : 0.0;
            final lift = Curves.easeOutCubic.transform(seg(0.12, 0.28)) * (1 - Curves.easeIn.transform(seg(0.6, 0.85)));
            final turn = Curves.easeInOutCubic.transform(seg(0.28, 0.58));
            final front = turn > 0.5;
            final angle = front ? (1 - turn) * math.pi : turn * math.pi;
            final land = front ? Curves.elasticOut.transform(seg(0.58, 1.0)) : 0.0;
            final scale = front ? 1.12 - 0.12 * land : 1 + 0.06 * lift;
            final burst = seg(0.52, 1.0);
            final card = Transform.translate(
              offset: Offset(shake, -14.0 * lift),
              child: Transform.scale(
                scale: scale,
                child: Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.0014)
                    ..rotateY(angle),
                  child: front
                      ? Stack(fit: StackFit.passthrough, children: [
                          RepaintBoundary(child: widget.child),
                          // A sweep of light across the new card.
                          Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _ShinePainter(seg(0.66, 0.95), VColors.white)))),
                        ])
                      : _sized(_back(glow, tier?.name ?? '', charge: seg(0, 0.28))),
                ),
              ),
            );
            return Stack(clipBehavior: Clip.none, fit: StackFit.passthrough, children: [
              if (burst > 0) Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _RaysPainter(burst, glow, _tier)))),
              card,
              if (burst > 0) Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _BurstPainter(burst, glow, _tier, widget.cardKey.hashCode)))),
            ]);
          },
        );
      },
    );
  }

  /// The back drawn over an invisible copy of the front, so both are one size.
  Widget _sized(Widget back) => Stack(children: [
        Visibility(visible: false, maintainSize: true, maintainAnimation: true, maintainState: true, child: IgnorePointer(child: widget.child)),
        Positioned.fill(child: back),
      ]);

  /// Tilts toward the mouse and presses down on touch (only the transform
  /// follows the mouse; the card itself isn't rebuilt).
  final ValueNotifier<Offset> _tiltN = ValueNotifier(Offset.zero);
  final ValueNotifier<bool> _pressN = ValueNotifier(false);
  Widget _hoverable(Widget child) => MouseRegion(
        cursor: SystemMouseCursors.click,
        onHover: (e) {
          final size = context.size;
          if (size == null || size.isEmpty) return;
          _tiltN.value = Offset(e.localPosition.dx / size.width - 0.5, e.localPosition.dy / size.height - 0.5);
        },
        onExit: (_) => _tiltN.value = Offset.zero,
        child: GestureDetector(
          onTapDown: (_) => _pressN.value = true,
          onTapCancel: () => _pressN.value = false,
          onTapUp: (_) => _pressN.value = false,
          onTap: _open,
          child: ValueListenableBuilder<bool>(
            valueListenable: _pressN,
            child: child,
            builder: (context, pressed, child) => AnimatedScale(
              scale: pressed ? 0.96 : 1,
              duration: const Duration(milliseconds: 120),
              child: ValueListenableBuilder<Offset>(
                valueListenable: _tiltN,
                child: child,
                builder: (context, tilt, child) => Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.0012)
                    ..rotateX(-tilt.dy * 0.18)
                    ..rotateY(tilt.dx * 0.18),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      );

  Widget _back(Color glow, String tierName, {bool locked = false, double charge = 0}) {
    final flair = StorePrefs.instance.get<String>('card.flair');
    // The card is built once; only the painter and the emblem follow the idle
    // loop (the whole card used to rebuild, shadows included, every frame).
    final pulse = _idle.drive(const _Wave());
    return RepaintBoundary(
      child: Container(
        constraints: BoxConstraints(minHeight: widget.minHeight),
        decoration: ShapeDecoration(
          shape: cutShape(cut: 12, side: BorderSide(color: glow.withValues(alpha: locked ? 0.35 : 0.7 + 0.3 * charge), width: 1.5)),
          shadows: locked ? const [] : [BoxShadow(color: glow.withValues(alpha: 0.26 + 0.45 * charge), blurRadius: 18 + 22 * charge, spreadRadius: 1)],
        ),
        child: ClipPath(
          clipper: ShapeBorderClipper(shape: cutShape(cut: 12)),
          child: Stack(fit: StackFit.passthrough, children: [
            // The still parts (sky, hex pattern, moon) are drawn once and cached.
            Positioned.fill(child: RepaintBoundary(child: CustomPaint(painter: _StaticBack(glow: glow, night: widget.night, charge: charge)))),
            Positioned.fill(
                child: RepaintBoundary(
                    child: CustomPaint(
                        painter: _BackPainter(anim: _idle, glow: glow, night: widget.night, sparkle: flair != 'none', extra: flair == 'sparkle', charge: charge, dim: locked, still: false)))),
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  // The emblem: a diamond frame with the VALOWISH mark, breathing.
                  RepaintBoundary(
                    child: SizedBox(
                      width: 78,
                      height: 78,
                      child: Stack(alignment: Alignment.center, children: [
                        AnimatedBuilder(
                          animation: _idle,
                          builder: (context, _) {
                            final t = _idle.value, p = pulse.value;
                            final size = 52 + 4 * p + 10 * charge;
                            return Transform.rotate(
                              angle: math.pi / 4 + t * math.pi * 2 * 0.05,
                              child: Container(
                                width: size,
                                height: size,
                                decoration: BoxDecoration(
                                  border: Border.all(color: glow.withValues(alpha: 0.9), width: 1.6),
                                  gradient: RadialGradient(colors: [glow.withValues(alpha: 0.35 + 0.3 * charge), glow.withValues(alpha: 0.04)]),
                                  boxShadow: [BoxShadow(color: glow.withValues(alpha: 0.45 + 0.4 * charge), blurRadius: 22)],
                                ),
                              ),
                            );
                          },
                        ),
                        Transform.rotate(
                          angle: math.pi / 4,
                          child: Container(width: 66, height: 66, decoration: BoxDecoration(border: Border.all(color: glow.withValues(alpha: 0.35), width: 1))),
                        ),
                        locked
                            ? Icon(Icons.lock_outline, color: glow, size: 26)
                            : widget.night
                                ? Icon(Icons.nightlight_round, color: VColors.white.withValues(alpha: 0.95), size: 26)
                                : Image.asset('assets/branding/valowish-mark-256.png', width: 30, height: 30, errorBuilder: (_, __, ___) => Icon(Icons.auto_awesome, color: glow)),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    if (!locked) FadeTransition(opacity: pulse.drive(Tween(begin: 0.35, end: 1.0)), child: Icon(Icons.chevron_right, size: 14, color: glow)),
                    Text(locked ? 'Next' : widget.label, style: VText.m(10, color: VColors.text, spacing: 2)),
                    if (!locked) FadeTransition(opacity: pulse.drive(Tween(begin: 0.35, end: 1.0)), child: Icon(Icons.chevron_left, size: 14, color: glow)),
                  ]),
                  if (tierName.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(color: glow.withValues(alpha: 0.16), border: Border.all(color: glow.withValues(alpha: 0.7))),
                      child: Text('${tierName.toUpperCase()} edition', style: VText.m(8, color: glow, spacing: 1.6)),
                    ),
                  ],
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// 0 → 1 → 0 over one loop (the old sine pulse).
class _Wave extends Animatable<double> {
  const _Wave();
  @override
  double transform(double t) => 0.5 + 0.5 * math.sin(t * math.pi * 2);
}

/// The face-down card: sky, hex grid, twinkles, a moving light sweep and HUD corners.
class _BackPainter extends CustomPainter {
  _BackPainter({double t = 0, this.anim, required this.glow, required this.night, required this.sparkle, required this.extra, required this.charge, required this.dim, this.still = true})
      : _t = t,
        super(repaint: anim);
  final double _t, charge;
  /// Drives the painter straight from the idle loop (repaints without rebuilding the card).
  final Animation<double>? anim;
  double get t => anim?.value ?? _t;
  final Color glow;
  final bool night, sparkle, extra, dim;
  /// Also draw the still layer (used where nothing is cached, like the scratch cover).
  final bool still;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    if (still) _StaticBack(glow: glow, night: night, charge: charge).paint(canvas, size);
    _animated(canvas, size, r);
  }

  void _animated(Canvas canvas, Size size, Rect r) {
    // Twinkling sparkles.
    if (sparkle) {
      final rnd = math.Random(7);
      final n = extra ? 26 : 14;
      for (var i = 0; i < n; i++) {
        final pos = Offset(rnd.nextDouble() * size.width, rnd.nextDouble() * size.height);
        final phase = rnd.nextDouble();
        final tw = (0.5 + 0.5 * math.sin((t + phase) * math.pi * 2 * (1 + i % 3))).clamp(0.0, 1.0);
        final rad = (0.6 + rnd.nextDouble() * 1.4) * (0.4 + tw);
        final c = (i % 4 == 0 ? VColors.white : (night ? const VColor(0xFFFFD58A) : glow)).withValues(alpha: (dim ? 0.3 : 0.9) * tw);
        _star(canvas, pos, rad * (extra ? 2.2 : 1.6), c);
      }
    }
    // A diagonal light sweep that crosses every few seconds.
    final sweep = ((t * 1.0) % 1.0) * 1.8 - 0.4;
    final band = Rect.fromLTWH(size.width * sweep - size.width * 0.25, 0, size.width * 0.5, size.height);
    canvas.save();
    canvas.clipRect(r);
    canvas.drawRect(
      band,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [VColors.white.withValues(alpha: 0), VColors.white.withValues(alpha: dim ? 0.02 : 0.07), VColors.white.withValues(alpha: 0)],
        ).createShader(band),
    );
    canvas.restore();
    // HUD corner brackets.
    final hud = Paint()
      ..color = glow.withValues(alpha: dim ? 0.35 : 0.85)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    const l = 14.0, m = 8.0;
    for (final (x, y, dx, dy) in [(m, m, 1.0, 1.0), (size.width - m, m, -1.0, 1.0), (m, size.height - m, 1.0, -1.0), (size.width - m, size.height - m, -1.0, -1.0)]) {
      canvas.drawLine(Offset(x, y), Offset(x + l * dx, y), hud);
      canvas.drawLine(Offset(x, y), Offset(x, y + l * dy), hud);
    }
  }

  static void _star(Canvas c, Offset p, double r, Color color) {
    final paint = Paint()..color = color;
    final path = Path()
      ..moveTo(p.dx, p.dy - r * 2.2)
      ..quadraticBezierTo(p.dx, p.dy, p.dx + r * 2.2, p.dy)
      ..quadraticBezierTo(p.dx, p.dy, p.dx, p.dy + r * 2.2)
      ..quadraticBezierTo(p.dx, p.dy, p.dx - r * 2.2, p.dy)
      ..quadraticBezierTo(p.dx, p.dy, p.dx, p.dy - r * 2.2);
    c.drawPath(path, paint);
    c.drawCircle(p, r * 0.9, paint);
  }

  @override
  bool shouldRepaint(_BackPainter o) => o.anim != anim || o.t != t || o.charge != charge || o.glow != glow;
}

/// The still layer of a face-down card: sky, glow, hex pattern and the moon.
class _StaticBack extends CustomPainter {
  _StaticBack({required this.glow, required this.night, required this.charge});
  final Color glow;
  final bool night;
  final double charge;
  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    final sky = night
        ? [const VColor(0xFF41205F), const VColor(0xFF1B0F33), const VColor(0xFF0B0716)]
        : [Color.lerp(glow, const VColor(0xFF0F1419), 0.72)!, const VColor(0xFF141A22), const VColor(0xFF0B0F14)];
    canvas.drawRect(r, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: sky).createShader(r));
    // Glow from the middle.
    canvas.drawRect(r, Paint()..shader = RadialGradient(colors: [glow.withValues(alpha: 0.22 + 0.3 * charge), glow.withValues(alpha: 0)], radius: 0.75).createShader(r));
    // Hex grid.
    final hex = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6
      ..color = glow.withValues(alpha: 0.09);
    const hs = 14.0;
    // One path for the whole pattern: a single draw call.
    final path = Path();
    for (var y = -hs; y < size.height + hs; y += hs * 1.5) {
      final odd = ((y / (hs * 1.5)).round()).isOdd;
      for (var x = -hs; x < size.width + hs; x += hs * 1.732) {
        final cx = x + (odd ? hs * 0.866 : 0);
        for (var k = 0; k < 6; k++) {
          final a = math.pi / 3 * k + math.pi / 6;
          final pt = Offset(cx + hs * 0.55 * math.cos(a), y + hs * 0.55 * math.sin(a));
          k == 0 ? path.moveTo(pt.dx, pt.dy) : path.lineTo(pt.dx, pt.dy);
        }
        path.close();
      }
    }
    canvas.drawPath(path, hex);
    // Night: a moon and lanterns along the top, like the game's market sky.
    if (night) {
      canvas.drawCircle(Offset(size.width * 0.82, size.height * 0.16), 11, Paint()..color = const VColor(0xFFFFE6B0).withValues(alpha: 0.85));
      canvas.drawCircle(Offset(size.width * 0.82, size.height * 0.16), 22, Paint()..color = const VColor(0xFFFFE6B0).withValues(alpha: 0.10));
    }
  }

  @override
  bool shouldRepaint(_StaticBack o) => o.glow != glow || o.night != night || (o.charge - charge).abs() > 0.05;
}

/// Light rays and a shockwave ring behind the card as it lands.
class _RaysPainter extends CustomPainter {
  _RaysPainter(this.t, this.color, this.tier);
  final double t;
  final Color color;
  final int tier;
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final fade = (t < 0.2 ? t / 0.2 : 1 - (t - 0.2) / 0.8).clamp(0.0, 1.0);
    final reach = size.longestSide * (0.6 + 0.5 * t) * (tier >= 4 ? 1.3 : 1.0);
    final rays = 10 + tier * 2;
    final rot = t * math.pi * 0.35;
    final gold = tier >= 4 ? const VColor(0xFFFFD866) : color;
    for (var i = 0; i < rays; i++) {
      final a = rot + i * math.pi * 2 / rays;
      final w = 0.06 + 0.04 * (i % 2);
      final path = Path()
        ..moveTo(c.dx, c.dy)
        ..lineTo(c.dx + reach * math.cos(a - w), c.dy + reach * math.sin(a - w))
        ..lineTo(c.dx + reach * math.cos(a + w), c.dy + reach * math.sin(a + w))
        ..close();
      canvas.drawPath(
        path,
        Paint()
          ..shader = RadialGradient(colors: [gold.withValues(alpha: 0.42 * fade), gold.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: c, radius: reach)),
      );
    }
    // Shockwave ring.
    final ring = Curves.easeOutCubic.transform(t);
    canvas.drawCircle(
      c,
      size.shortestSide * 0.3 + size.longestSide * 0.7 * ring,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3 * (1 - ring) + 0.5
        ..color = VColors.white.withValues(alpha: 0.55 * (1 - ring)),
    );
  }

  @override
  bool shouldRepaint(_RaysPainter o) => o.t != t;
}

/// Sparkles bursting out of the card, falling and fading. More for higher tiers.
class _BurstPainter extends CustomPainter {
  _BurstPainter(this.t, this.color, this.tier, this.seed);
  final double t;
  final Color color;
  final int tier, seed;
  @override
  void paint(Canvas canvas, Size size) {
    final rnd = math.Random(seed);
    final c = size.center(Offset.zero);
    final n = 18 + tier * 8;
    final gold = const VColor(0xFFFFD866);
    for (var i = 0; i < n; i++) {
      final a = rnd.nextDouble() * math.pi * 2;
      final speed = (0.35 + rnd.nextDouble() * 0.9) * size.longestSide * (tier >= 4 ? 0.9 : 0.7);
      final life = 0.55 + rnd.nextDouble() * 0.45;
      final lt = (t / life).clamp(0.0, 1.0);
      if (lt >= 1) continue;
      final e = Curves.easeOutCubic.transform(lt);
      final pos = c + Offset(math.cos(a) * speed * e, math.sin(a) * speed * e + 60 * lt * lt);
      final alpha = (1 - lt);
      final pick = rnd.nextDouble();
      final col = (pick < 0.3 ? VColors.white : pick < 0.55 && tier >= 3 ? gold : color).withValues(alpha: alpha);
      final r = (1.2 + rnd.nextDouble() * 2.6) * (1 - 0.5 * lt);
      if (i % 3 == 0) {
        _BackPainter._star(canvas, pos, r, col);
      } else {
        canvas.drawCircle(pos, r, Paint()..color = col);
        // A short trail.
        canvas.drawLine(pos, pos - Offset(math.cos(a), math.sin(a)) * 8 * (1 - lt), Paint()
          ..color = col.withValues(alpha: alpha * 0.5)
          ..strokeWidth = r * 0.8);
      }
    }
  }

  @override
  bool shouldRepaint(_BurstPainter o) => o.t != t;
}

/// A bright diagonal band crossing the card once.
class _ShinePainter extends CustomPainter {
  _ShinePainter(this.t, this.color);
  final double t;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0 || t >= 1) return;
    final x = size.width * (t * 1.6 - 0.3);
    final band = Rect.fromLTWH(x - size.width * 0.2, 0, size.width * 0.4, size.height);
    canvas.drawRect(
      band,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = LinearGradient(colors: [color.withValues(alpha: 0), color.withValues(alpha: 0.28), color.withValues(alpha: 0)]).createShader(band),
    );
  }

  @override
  bool shouldRepaint(_ShinePainter o) => o.t != t;
}

/// The colour of a face-down card: its tier, or the theme picked on the
/// Store Experience page.
Color cardTheme(Item item, {bool night = false, bool hideTier = false}) {
  switch (StorePrefs.instance.get<String>('card.theme')) {
    case 'red':
      return VColors.red;
    case 'violet':
      return VColors.violet;
    case 'gold':
      return VColors.gold;
    case 'teal':
      return const VColor(0xFF3CC9B4);
    default:
      return hideTier ? (night ? VColors.violet : VColors.red) : itemColor(item);
  }
}

/// Afterglow: a soft glow in the tier colour around revealed cards ('revealed')
/// or around every store card ('always').
Widget afterglow(Item item, Widget child, {bool revealed = false}) {
  final mode = StorePrefs.instance.get<String>('card.afterglow');
  if (mode == 'off' || (mode == 'revealed' && !revealed)) return child;
  final c = itemColor(item);
  return DecoratedBox(
    decoration: BoxDecoration(boxShadow: [BoxShadow(color: c.withValues(alpha: 0.45), blurRadius: 16, spreadRadius: 1)]),
    child: child,
  );
}

/// "Reveal all" for a store: the cards turn over one after another.
void revealAll(String scope, Iterable<String> cards) {
  final keys = cards.where((k) => !StorePrefs.instance.isRevealed(scope, k)).toList();
  if (keys.isEmpty) return;
  revealRequest.value = (scope: scope, keys: keys, stamp: DateTime.now().microsecondsSinceEpoch);
}

/// Scratch to reveal: rub the cover off (with a scratch sound and sparks where
/// you rub); past half of it the card opens with its burst.
class _Scratch extends StatefulWidget {
  const _Scratch({required this.color, required this.night, required this.tier, required this.onDone, required this.child});
  final Color color;
  final bool night;
  final int tier;
  final VoidCallback onDone;
  final Widget child;
  @override
  State<_Scratch> createState() => _ScratchState();
}

class _ScratchState extends State<_Scratch> with SingleTickerProviderStateMixin {
  final List<Offset> _points = [];
  final Set<int> _cells = {};
  static const _grid = 12;
  bool _done = false;
  DateTime _lastSound = DateTime(2000);
  late final AnimationController _finish = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));

  @override
  void dispose() {
    _finish.dispose();
    super.dispose();
  }

  void _rub(Offset p, Size size) {
    if (_done) return;
    setState(() => _points.add(p));
    if (DateTime.now().difference(_lastSound).inMilliseconds > 110) {
      _lastSound = DateTime.now();
      RevealSfx.instance.play('reveal_scratch', volume: 0.5);
    }
    final cx = (p.dx / size.width * _grid).floor(), cy = (p.dy / size.height * _grid).floor();
    for (var dx = -1; dx <= 1; dx++) {
      for (var dy = -1; dy <= 1; dy++) {
        final x = cx + dx, y = cy + dy;
        if (x >= 0 && y >= 0 && x < _grid && y < _grid) _cells.add(y * _grid + x);
      }
    }
    if (_cells.length >= _grid * _grid * 0.5) {
      _done = true;
      HapticFeedback.mediumImpact();
      // The rest of the cover melts away with a burst, then the card is revealed.
      _finish.forward().whenComplete(widget.onDone);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _finish,
      builder: (context, _) => Stack(clipBehavior: Clip.none, fit: StackFit.passthrough, children: [
        widget.child,
        Positioned.fill(
          child: Opacity(
            opacity: 1 - _finish.value,
            child: GestureDetector(
              onPanStart: (d) => _rub(d.localPosition, context.size ?? const Size(200, 200)),
              onPanUpdate: (d) => _rub(d.localPosition, context.size ?? const Size(200, 200)),
              child: CustomPaint(painter: _CoverPainter(_points, widget.color, widget.night)),
            ),
          ),
        ),
        if (_finish.value > 0)
          Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _BurstPainter(_finish.value, widget.color, widget.tier, 11)))),
      ]),
    );
  }
}

class _CoverPainter extends CustomPainter {
  _CoverPainter(this.points, this.color, this.night);
  final List<Offset> points;
  final Color color;
  final bool night;
  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    canvas.saveLayer(r, Paint());
    _BackPainter(t: 0.3, glow: color, night: night, sparkle: true, extra: false, charge: 0, dim: false).paint(canvas, size);
    // A brushed-metal foil with the scratch label.
    canvas.drawRect(r, Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [VColors.white.withValues(alpha: 0.10), VColors.white.withValues(alpha: 0.02), VColors.white.withValues(alpha: 0.12), VColors.white.withValues(alpha: 0.03)],
        stops: const [0, 0.4, 0.6, 1],
      ).createShader(r));
    final tp = TextPainter(
      text: TextSpan(children: [
        TextSpan(text: '✦  SCRATCH  ✦\n', style: VText.m(12, color: VColors.white, spacing: 3)),
        TextSpan(text: 'RUB TO REVEAL', style: VText.m(9, color: color)),
      ]),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: size.width);
    tp.paint(canvas, Offset((size.width - tp.width) / 2, (size.height - tp.height) / 2));
    final clear = Paint()
      ..blendMode = BlendMode.clear
      ..strokeWidth = 34
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < points.length; i++) {
      canvas.drawCircle(points[i], 17, clear);
      if (i > 0 && (points[i] - points[i - 1]).distance < 60) canvas.drawLine(points[i - 1], points[i], clear);
    }
    canvas.restore();
    // Sparks along the freshest strokes.
    final recent = points.length > 8 ? points.sublist(points.length - 8) : points;
    for (final (i, p) in recent.indexed) {
      final a = (i + 1) / recent.length;
      _BackPainter._star(canvas, p + Offset(10 * math.sin(i * 2.3), 10 * math.cos(i * 1.7)), 1.6, VColors.white.withValues(alpha: 0.8 * a));
      _BackPainter._star(canvas, p + Offset(-12 * math.cos(i * 1.1), 8 * math.sin(i * 2.9)), 1.2, color.withValues(alpha: 0.9 * a));
    }
  }

  @override
  bool shouldRepaint(_CoverPainter old) => true;
}
