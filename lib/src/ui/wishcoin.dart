// 14.1: the WishCoin, Minigames' currency: a gold coin with the VALOWISH
// logo in the middle. Vector, so it stays crisp at any size.
import 'package:flutter/material.dart';

import '../engine/engine.dart' show fmt;

class WishCoin extends StatelessWidget {
  const WishCoin({super.key, this.size = 18, this.dim = false});
  final double size;
  /// Greyed out (not enough WishCoins, a crossed-out price).
  final bool dim;
  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: Stack(fit: StackFit.expand, children: [
          CustomPaint(painter: _CoinPainter(dim)),
          // The VALOWISH logo, stamped in the middle.
          Padding(
            padding: EdgeInsets.all(size * 0.24),
            child: dim
                ? Opacity(
                    opacity: 0.55,
                    child: ColorFiltered(
                      colorFilter: const ColorFilter.matrix(<double>[0.33, 0.33, 0.33, 0, 0, 0.33, 0.33, 0.33, 0, 0, 0.33, 0.33, 0.33, 0, 0, 0, 0, 0, 1, 0]),
                      child: Image.asset('assets/branding/valowish-mark-256.png', fit: BoxFit.contain, filterQuality: FilterQuality.medium),
                    ),
                  )
                : Image.asset('assets/branding/valowish-mark-256.png', fit: BoxFit.contain, filterQuality: FilterQuality.medium),
          ),
        ]),
      );
}

class _CoinPainter extends CustomPainter {
  _CoinPainter(this.dim);
  final bool dim;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2;
    final c = Offset(size.width / 2, size.height / 2);
    final hi = dim ? const Color(0xFF8A8A86) : const Color(0xFFFFE08A);
    final mid = dim ? const Color(0xFF6A6A66) : const Color(0xFFF0B83A);
    final lo = dim ? const Color(0xFF4A4A47) : const Color(0xFFB07A12);
    final rect = Rect.fromCircle(center: c, radius: r);
    // Rim.
    canvas.drawCircle(c, r, Paint()..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [hi, lo]).createShader(rect));
    // Face.
    canvas.drawCircle(c, r * 0.80, Paint()..shader = RadialGradient(center: const Alignment(-0.35, -0.45), radius: 1.1, colors: [hi, mid, lo]).createShader(rect));
    // Inner ring.
    canvas.drawCircle(c, r * 0.80, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.07
      ..color = lo.withValues(alpha: 0.85));
    // Shine.
    if (!dim) {
      canvas.drawArc(Rect.fromCircle(center: c, radius: r * 0.66), 3.6, 1.2, false, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.08
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.55));
    }
  }

  @override
  bool shouldRepaint(_CoinPainter old) => old.dim != dim;
}

/// "1,775 WishCoins".
String wishCoins(int n) => '${fmt(n)} WishCoin${n == 1 ? '' : 's'}';
