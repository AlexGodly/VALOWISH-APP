// VALOWISH 38.0: the VALOWISH tab when it sits in the middle of the dock: a big
// emblem that stands out above the bar, with a ring of light around it. The light
// only runs now and then (and when you tap it), never all the time, so it costs
// next to nothing; the lightest performance mode keeps it still.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/perf.dart';
import 'theme.dart';

class ValowishCore extends StatefulWidget {
  const ValowishCore({super.key, required this.active, required this.onTap, required this.onHold, this.size = 66, this.mark});
  final bool active;
  final VoidCallback onTap, onHold;
  final double size;

  /// What's new, on its corner.
  final Widget? mark;
  @override
  State<ValowishCore> createState() => _ValowishCoreState();
}

class _ValowishCoreState extends State<ValowishCore> with TickerProviderStateMixin {
  late final AnimationController light = AnimationController(vsync: this, duration: const Duration(milliseconds: 1700));
  late final AnimationController pop = AnimationController(vsync: this, duration: const Duration(milliseconds: 620));
  Timer? _again;

  @override
  void initState() {
    super.initState();
    _again = Timer.periodic(const Duration(seconds: 7), (_) => _shine());
    WidgetsBinding.instance.addPostFrameCallback((_) => _shine());
  }

  void _shine() {
    if (!mounted || liteEffects || light.isAnimating || MediaQuery.disableAnimationsOf(context)) return;
    if (WidgetsBinding.instance.lifecycleState != null && WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
    light.forward(from: 0);
  }

  @override
  void didUpdateWidget(ValowishCore old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _burst();
  }

  void _burst() {
    if (liteEffects) return;
    pop.forward(from: 0);
    _shine();
  }

  @override
  void dispose() {
    _again?.cancel();
    light.dispose();
    pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final z = widget.size;
    return RepaintBoundary(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          _burst();
          widget.onTap();
        },
        onLongPress: widget.onHold,
        child: AnimatedBuilder(
          animation: Listenable.merge([light, pop]),
          builder: (context, child) {
            // Down, up past its size, and back.
            final p = pop.isAnimating ? pop.value : 1.0;
            final scale = 1 + math.sin(p * math.pi * 3) * 0.16 * (1 - p) * -1;
            return Transform.scale(
              scale: scale,
              child: CustomPaint(
                painter: _CorePainter(light: light.isAnimating ? light.value : -1, burst: pop.isAnimating ? pop.value : -1, active: widget.active),
                child: SizedBox(width: z, height: z, child: child),
              ),
            );
          },
          child: Stack(clipBehavior: Clip.none, children: [
            Center(child: Image.asset('assets/branding/valowish-mark-256.png', width: z * 0.5, height: z * 0.5, color: Colors.white, colorBlendMode: BlendMode.srcIn, filterQuality: FilterQuality.medium)),
            if (widget.mark != null) Positioned(right: z * 0.06, top: z * 0.06, child: widget.mark!),
          ]),
        ),
      ),
    );
  }
}

/// The emblem's body: a cut diamond with a lit rim.
class _CorePainter extends CustomPainter {
  _CorePainter({required this.light, required this.burst, required this.active});

  /// 0 to 1 while the light goes round, 0 to 1 while it pops; -1 at rest.
  final double light, burst;
  final bool active;

  static Path _shape(Rect r) {
    final c = r.width * 0.29;
    return Path()
      ..moveTo(r.left + c, r.top)
      ..lineTo(r.right - c, r.top)
      ..lineTo(r.right, r.top + c)
      ..lineTo(r.right, r.bottom - c)
      ..lineTo(r.right - c, r.bottom)
      ..lineTo(r.left + c, r.bottom)
      ..lineTo(r.left, r.bottom - c)
      ..lineTo(r.left, r.top + c)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final all = Offset.zero & size, mid = all.center;
    final outer = _shape(all.deflate(2)), inner = _shape(all.deflate(6.5));
    const red = Color(0xFFFF4655), gold = Color(0xFFFFD79A), deep = Color(0xFF7A0F1D);
    // The glow behind it.
    if (!liteEffects) {
      canvas.drawPath(
        outer,
        Paint()
          ..color = red.withValues(alpha: active ? 0.75 : 0.45)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, active ? 13 : 9),
      );
    }
    // Sparks that fly off when it is tapped.
    if (burst >= 0) {
      final t = Curves.easeOut.transform(burst);
      final spark = Paint()..strokeCap = StrokeCap.round;
      for (var i = 0; i < 12; i++) {
        final a = i * math.pi / 6 + 0.26, dir = Offset(math.cos(a), math.sin(a));
        final from = size.width * (0.42 + t * 0.32), long = size.width * 0.13 * (1 - t);
        spark
          ..color = (i.isEven ? red : gold).withValues(alpha: 1 - t)
          ..strokeWidth = 2.6 * (1 - t) + 0.4;
        canvas.drawLine(mid + dir * from, mid + dir * (from + long), spark);
      }
      canvas.drawPath(
        _shape(all.inflate(size.width * 0.2 * t)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4 * (1 - t)
          ..color = red.withValues(alpha: 0.8 * (1 - t)),
      );
    }
    // The rim.
    canvas.drawPath(outer, Paint()..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [gold, red, deep, red]).createShader(all));
    // A light that runs around it.
    if (light >= 0) {
      final fade = math.sin(light * math.pi);
      canvas.drawPath(
        outer,
        Paint()
          ..shader = SweepGradient(
            colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: fade), Colors.white.withValues(alpha: 0)],
            stops: const [0, 0.68, 0.94, 1],
            transform: GradientRotation(Curves.easeInOut.transform(light) * math.pi * 4 - math.pi / 2),
          ).createShader(all),
      );
    }
    // The dark cut between the rim and the heart.
    canvas.drawPath(_shape(all.deflate(4.5)), Paint()..color = const Color(0xFF0B0F15));
    canvas.drawPath(
      inner,
      Paint()..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: active ? const [Color(0xFFFF6B76), red, Color(0xFFB5162A)] : const [Color(0xFFE23847), Color(0xFFA21426), deep]).createShader(all),
    );
    // Glass on its upper half, and a glint that crosses it with the light.
    canvas
      ..save()
      ..clipPath(inner)
      ..drawPath(
        Path()
          ..moveTo(all.left, all.top)
          ..lineTo(all.right, all.top)
          ..lineTo(all.right, all.height * 0.34)
          ..lineTo(all.left, all.height * 0.58)
          ..close(),
        Paint()..color = Colors.white.withValues(alpha: 0.13),
      );
    if (light >= 0) {
      final x = (light * 2.2 - 0.6) * size.width;
      canvas.drawPath(
        Path()
          ..moveTo(x, 0)
          ..lineTo(x + size.width * 0.2, 0)
          ..lineTo(x - size.width * 0.1, size.height)
          ..lineTo(x - size.width * 0.3, size.height)
          ..close(),
        Paint()..color = Colors.white.withValues(alpha: 0.28),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CorePainter old) => old.light != light || old.burst != burst || old.active != active;
}

/// Whether tab [i] of [n] is the middle one (either of the two with an even number).
bool isMiddleTab(int i, int n) => n >= 5 && (i - (n - 1) / 2).abs() <= 0.5;

/// The line of light that leaves the emblem along the top of the dock.
class DockLight extends StatelessWidget {
  const DockLight({super.key});
  @override
  Widget build(BuildContext context) => const IgnorePointer(
        child: SizedBox(
          height: 1.6,
          child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0x00FF4655), Color(0xCCFF4655), Color(0xFFFFD79A), Color(0xCCFF4655), Color(0x00FF4655)], stops: [0.06, 0.38, 0.5, 0.62, 0.94]))),
        ),
      );
}
