// The VALOWISH wordmark, drawn in the VALORANT logo style: sharp cuts, an A
// with no crossbar. Vector, so it stays crisp at any size.
import 'theme.dart';
import 'package:flutter/material.dart';

const double _kWordWidth = 67.60;

/// Width of the wordmark for each unit of height.
const double kWordmarkRatio = _kWordWidth / 10;

/// Each letter's outline(s) on a 10-unit-high grid (holes use even-odd fill).
const List<List<Offset>> _kWordPolys = [
    [Offset(0.00, 0.00), Offset(2.50, 0.00), Offset(4.10, 6.00), Offset(5.70, 0.00), Offset(8.20, 0.00), Offset(5.40, 10.00), Offset(2.80, 10.00)],
    [Offset(12.10, 0.00), Offset(14.70, 0.00), Offset(17.50, 10.00), Offset(15.00, 10.00), Offset(13.40, 4.00), Offset(11.80, 10.00), Offset(9.30, 10.00)],
    [Offset(18.60, 0.00), Offset(20.90, 0.00), Offset(20.90, 7.70), Offset(25.20, 7.70), Offset(24.50, 10.00), Offset(18.60, 10.00)],
    [Offset(28.00, 0.00), Offset(34.30, 0.00), Offset(34.30, 8.30), Offset(32.60, 10.00), Offset(26.30, 10.00), Offset(26.30, 1.70)],
    [Offset(28.60, 2.30), Offset(32.00, 2.30), Offset(32.00, 7.70), Offset(28.60, 7.70)],
    [Offset(35.40, 0.00), Offset(37.80, 0.00), Offset(39.00, 5.60), Offset(40.20, 0.00), Offset(42.00, 0.00), Offset(43.20, 5.60), Offset(44.40, 0.00), Offset(46.80, 0.00), Offset(44.50, 10.00), Offset(42.10, 10.00), Offset(41.10, 5.00), Offset(40.10, 10.00), Offset(37.70, 10.00)],
    [Offset(47.90, 0.00), Offset(50.20, 0.00), Offset(50.20, 10.00), Offset(47.90, 10.00)],
    [Offset(52.80, 0.00), Offset(58.90, 0.00), Offset(58.90, 2.30), Offset(53.60, 2.30), Offset(53.60, 3.85), Offset(57.40, 3.85), Offset(58.90, 5.35), Offset(58.90, 8.50), Offset(57.40, 10.00), Offset(51.30, 10.00), Offset(51.30, 7.70), Offset(56.60, 7.70), Offset(56.60, 6.15), Offset(52.80, 6.15), Offset(51.30, 4.65), Offset(51.30, 1.50)],
    [Offset(60.00, 0.00), Offset(62.30, 0.00), Offset(62.30, 3.85), Offset(65.30, 3.85), Offset(65.30, 0.00), Offset(67.60, 0.00), Offset(67.60, 10.00), Offset(65.30, 10.00), Offset(65.30, 6.15), Offset(62.30, 6.15), Offset(62.30, 10.00), Offset(60.00, 10.00)],
];

class ValowishWordmark extends StatelessWidget {
  const ValowishWordmark({super.key, this.height = 20, this.color = const VColor(0xFFECECE8), this.reveal = 1});
  final double height;
  final Color color;
  /// 0–1: how much of the word is drawn, left to right (for the loading screen).
  final double reveal;
  @override
  Widget build(BuildContext context) => SizedBox(
        width: height * _kWordWidth / 10,
        height: height,
        child: CustomPaint(painter: _WordPainter(color, reveal)),
      );
}

class _WordPainter extends CustomPainter {
  _WordPainter(this.color, this.reveal);
  final Color color;
  final double reveal;
  @override
  void paint(Canvas canvas, Size size) {
    final k = size.height / 10;
    final path = Path()..fillType = PathFillType.evenOdd;
    for (final p in _kWordPolys) {
      path.addPolygon([for (final o in p) o * k], true);
    }
    if (reveal < 1) canvas.clipRect(Rect.fromLTWH(0, 0, size.width * reveal.clamp(0, 1), size.height));
    canvas.drawPath(path, Paint()..color = color..isAntiAlias = true);
  }

  @override
  bool shouldRepaint(_WordPainter old) => old.color != color || old.reveal != reveal;
}
