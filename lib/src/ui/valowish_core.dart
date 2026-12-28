// VALOWISH 38.0: the VALOWISH tab when it sits in the middle of the dock: the W
// itself, big, standing out above the bar, white while it is open. The light that
// crosses it only runs now and then (and when you tap it), never all the time, so it costs
// next to nothing; the lightest performance mode keeps it still.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/perf.dart';

class ValowishCore extends StatefulWidget {
  const ValowishCore({super.key, required this.active, required this.onTap, required this.onHold, this.size = 84, this.mark});
  final bool active;
  final VoidCallback onTap, onHold;

  /// How wide the W is; it is three quarters as high.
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
  bool over = false;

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
    final w = widget.size, h = w * kMarkHeight;
    return RepaintBoundary(
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => over = true),
        onExit: (_) => setState(() => over = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            _burst();
            widget.onTap();
          },
          onLongPress: widget.onHold,
          child: AnimatedScale(
            scale: over ? 1.06 : 1,
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: widget.active ? 1 : 0),
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOut,
              builder: (context, on, _) => AnimatedBuilder(
                animation: Listenable.merge([light, pop]),
                builder: (context, child) {
                  // Down a little, past its size, and back.
                  final p = pop.isAnimating ? pop.value : 1.0;
                  return Transform.scale(
                    scale: 1 - math.sin(p * math.pi * 2) * 0.1 * (1 - p),
                    child: CustomPaint(
                      painter: _CorePainter(light: light.isAnimating ? light.value : -1, burst: pop.isAnimating ? pop.value : -1, on: on, over: over),
                      child: SizedBox(width: w, height: h, child: child),
                    ),
                  );
                },
                child: widget.mark == null ? null : Stack(clipBehavior: Clip.none, children: [Positioned(right: -3, top: -5, child: widget.mark!)]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The height of the W for a width of 1.
const kMarkHeight = 332 / 440;

/// The W, from the same corners as the logo, so it is sharp at every size.
Path markPath(Size z) {
  const blades = [
    [36, 92, 128, 92, 204, 372, 160, 424],
    [176, 168, 232, 168, 266, 316, 236, 396],
    [280, 168, 336, 168, 276, 396, 246, 316],
    [384, 92, 476, 92, 352, 424, 308, 372],
  ];
  final k = z.width / 440;
  final path = Path();
  for (final b in blades) {
    path.addPolygon([for (var i = 0; i < b.length; i += 2) Offset((b[i] - 36) * k, (b[i + 1] - 92) * k)], true);
  }
  return path;
}

class _CorePainter extends CustomPainter {
  _CorePainter({required this.light, required this.burst, required this.on, required this.over});

  /// 0 to 1 while the light crosses it, 0 to 1 while it pops; -1 at rest.
  final double light, burst;

  /// 1 while its page is open: from red to white.
  final double on;
  final bool over;

  @override
  void paint(Canvas canvas, Size size) {
    final all = Offset.zero & size, w = markPath(size);
    const red = Color(0xFFFF4655);
    // The glow behind it: a wide soft one and a tight one.
    if (!liteEffects) {
      canvas
        ..drawPath(
          w,
          Paint()
            ..color = red.withValues(alpha: 0.38 + 0.3 * on + (over ? 0.14 : 0))
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, size.width * 0.15),
        )
        ..drawPath(
          w,
          Paint()
            ..color = red.withValues(alpha: 0.3 + 0.35 * on)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, size.width * 0.05),
        );
    }
    // One wave of its own shape when it is tapped.
    if (burst >= 0) {
      final t = Curves.easeOutCubic.transform(burst), k = 1 + t * 0.55;
      canvas
        ..save()
        ..translate(all.center.dx, all.center.dy)
        ..scale(k)
        ..translate(-all.center.dx, -all.center.dy)
        ..drawPath(
          w,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6 / k
            ..color = red.withValues(alpha: 0.7 * (1 - t)),
        )
        ..restore();
    }
    // A dark edge that lifts it off the bar.
    canvas.drawPath(
      w,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.width * 0.06
        ..strokeJoin = StrokeJoin.miter
        ..color = const Color(0xFF080B11),
    );
    Color mix(int a, int b) => Color.lerp(Color(a), Color(b), on)!;
    canvas.drawPath(
      w,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [mix(0xFFFF7C86, 0xFFFFFFFF), mix(0xFFFF4655, 0xFFFFF1F2), mix(0xFFC0142A, 0xFFFFB3BA)],
          stops: const [0, 0.5, 1],
        ).createShader(all),
    );
    canvas
      ..save()
      ..clipPath(w);
    // A fine line of light along its top edges.
    canvas.drawPath(
      w,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.white.withValues(alpha: 0.75), Colors.white.withValues(alpha: 0)], stops: const [0, 0.55]).createShader(all),
    );
    if (light >= 0) {
      final x = (Curves.easeInOut.transform(light) * 1.9 - 0.45) * size.width, band = size.width * 0.34;
      canvas.drawRect(
        all,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: on > 0.5 ? const [Color(0x00FF4655), Color(0x99FF4655), Color(0x00FF4655)] : const [Color(0x00FFFFFF), Color(0xB3FFFFFF), Color(0x00FFFFFF)],
            transform: const GradientRotation(0.35),
          ).createShader(Rect.fromLTWH(x - band / 2, 0, band, size.height)),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CorePainter old) => old.light != light || old.burst != burst || old.on != on || old.over != over;
}

/// Whether tab [i] of [n] is the middle one (either of the two with an even number).
bool isMiddleTab(int i, int n) => n >= 5 && (i - (n - 1) / 2).abs() <= 0.5;

/// The line of light on both sides of the W, along the top of the dock.
class DockLight extends StatelessWidget {
  const DockLight({super.key});
  @override
  Widget build(BuildContext context) => const IgnorePointer(
        child: SizedBox(
          height: 1.6,
          child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0x00FF4655), Color(0xCCFF4655), Color(0x00FF4655), Color(0x00FF4655), Color(0xCCFF4655), Color(0x00FF4655)], stops: [0.05, 0.33, 0.37, 0.63, 0.67, 0.95]))),
        ),
      );
}

/// The W in the sidebar: wider than the sidebar, whose edge opens around it with
/// a line of light that runs up and down from there.
class RailCore extends StatelessWidget {
  const RailCore({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: const _RailEdge(),
        child: SizedBox(
          height: 108,
          width: 84,
          child: OverflowBox(maxWidth: 104, alignment: Alignment.centerLeft, child: Padding(padding: const EdgeInsets.only(left: 5), child: Center(widthFactor: 1, child: child))),
        ),
      );
}

class _RailEdge extends CustomPainter {
  const _RailEdge();
  @override
  void paint(Canvas canvas, Size size) {
    const out = 14.0, cut = 15.0, far = 120.0;
    final x = size.width - 0.5, h = size.height;
    canvas.drawPath(
      Path()
        ..moveTo(x - 1.5, 0)
        ..lineTo(x, 0)
        ..lineTo(x + out, cut)
        ..lineTo(x + out, h - cut)
        ..lineTo(x, h)
        ..lineTo(x - 1.5, h)
        ..close(),
      Paint()..color = const Color(0xFF0B1015),
    );
    final edge = Path()
      ..moveTo(x, -far)
      ..lineTo(x, 0)
      ..lineTo(x + out, cut)
      ..lineTo(x + out, h - cut)
      ..lineTo(x, h)
      ..lineTo(x, h + far);
    Paint line(double width, double alpha) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeJoin = StrokeJoin.miter
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [const Color(0x00FF4655), const Color(0xFFFF4655).withValues(alpha: alpha), const Color(0xFFFF4655).withValues(alpha: alpha), const Color(0x00FF4655)],
        stops: const [0, 0.38, 0.62, 1],
      ).createShader(Rect.fromLTRB(0, -far, size.width + out, h + far));
    if (!liteEffects) canvas.drawPath(edge, line(5, 0.35)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5));
    canvas.drawPath(edge, line(1.6, 0.95));
  }

  @override
  bool shouldRepaint(_RailEdge old) => false;
}

/// The sidebar's list may only stick out to the right.
class RailClip extends CustomClipper<Rect> {
  const RailClip();
  @override
  Rect getClip(Size size) => Rect.fromLTRB(0, 0, size.width + 40, size.height);
  @override
  bool shouldReclip(RailClip old) => false;
}
