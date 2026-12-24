// 14.1: the WishCoin, Minigames' currency: a gold coin stamped with the
// VALOWISH V. Vector, so it stays crisp at any size.
import 'package:flutter/material.dart';

import '../engine/engine.dart' show fmt;

class WishCoin extends StatelessWidget {
  const WishCoin({super.key, this.size = 18, this.dim = false});
  final double size;
  /// Greyed out (not enough WishCoins, a crossed-out price).
  final bool dim;
  @override
  Widget build(BuildContext context) => SizedBox(width: size, height: size, child: CustomPaint(painter: _CoinPainter(dim)));
}

class _CoinPainter extends CustomPainter {
  _CoinPainter(this.dim);
  final bool dim;

  // The V of the VALOWISH wordmark, on its 10-unit grid (8.2 wide).
  static const _v = [Offset(0.00, 0.00), Offset(2.50, 0.00), Offset(4.10, 6.00), Offset(5.70, 0.00), Offset(8.20, 0.00), Offset(5.40, 10.00), Offset(2.80, 10.00)];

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
    // The V, stamped (a light edge under a dark mark).
    final k = r * 0.95 / 10;
    final off = Offset(c.dx - 4.1 * k, c.dy - 5.0 * k);
    final path = Path()..addPolygon([for (final o in _v) off + o * k], true);
    canvas.drawPath(path.shift(Offset(0, r * 0.05)), Paint()..color = hi.withValues(alpha: 0.7));
    canvas.drawPath(path, Paint()..color = dim ? const Color(0xFF3A3A38) : const Color(0xFF8A2A1E));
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
