import 'theme.dart';
import 'package:flutter/material.dart';

/// VALOWISH's own tab icons: sharp, angular shapes in VALORANT's style,
/// drawn on a 24×24 grid. [active] fills them.
enum VGlyph { store, battlepass, collection, plan, profile, settings, history, rules, riot, live, discover, social, stats, find, minigames }

class VIcon extends StatelessWidget {
  const VIcon(this.glyph, {super.key, this.size = 24, this.color, this.active = false});
  final VGlyph glyph;
  final double size;
  final Color? color;
  final bool active;
  @override
  Widget build(BuildContext context) {
    // The Riot icon comes from assets/riot, in the same color as the icons
    // next to it (red has its own file).
    if (glyph == VGlyph.riot) {
      final red = color == VColors.red;
      return SizedBox.square(
        dimension: size,
        child: Transform.scale(scale: 1.14, child: Image.asset(red ? 'assets/riot/riot_red.png' : 'assets/riot/riot_open.png', color: red ? null : color, colorBlendMode: BlendMode.srcIn, filterQuality: FilterQuality.medium)),
      );
    }
    return CustomPaint(
      size: Size.square(size),
      painter: _GlyphPainter(glyph, color ?? IconTheme.of(context).color ?? VColors.white, active),
    );
  }
}

class _GlyphPainter extends CustomPainter {
  _GlyphPainter(this.glyph, this.color, this.active);
  final VGlyph glyph;
  final Color color;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 24;
    canvas.scale(k, k);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9
      ..strokeJoin = StrokeJoin.miter
      ..strokeCap = StrokeCap.square;
    final fill = Paint()..color = color;
    final soft = Paint()..color = color.withValues(alpha: 0.28);
    Path poly(List<double> p) {
      final path = Path()..moveTo(p[0], p[1]);
      for (var i = 2; i < p.length; i += 2) {
        path.lineTo(p[i], p[i + 1]);
      }
      return path..close();
    }

    switch (glyph) {
      case VGlyph.minigames:
        // 19.1: an angular gamepad.
        final pad = poly([3, 9, 7, 6, 17, 6, 21, 9, 22, 17, 19, 19, 15, 15, 9, 15, 5, 19, 2, 17]);
        if (active) canvas.drawPath(pad, fill);
        canvas.drawPath(pad, stroke);
        final ink = active ? (Paint()..color = const VColor(0xFF080B10)) : fill;
        canvas.drawRect(const Rect.fromLTWH(6, 10, 4, 1.8), ink);
        canvas.drawRect(const Rect.fromLTWH(7.1, 8.9, 1.8, 4), ink);
        canvas.drawPath(poly([16, 9, 17.5, 10.5, 16, 12, 14.5, 10.5]), ink);
        canvas.drawPath(poly([18.5, 11, 19.8, 12.3, 18.5, 13.6, 17.2, 12.3]), ink);
      case VGlyph.store:
        final bag = poly([4, 8, 20, 8, 18.5, 21, 5.5, 21]);
        if (active) canvas.drawPath(bag, fill);
        canvas.drawPath(bag, stroke);
        canvas.drawPath(Path()..moveTo(8.5, 8)..lineTo(8.5, 5.5)..lineTo(10.5, 3)..lineTo(13.5, 3)..lineTo(15.5, 5.5)..lineTo(15.5, 8), stroke);
        canvas.drawPath(poly([10, 12, 14, 12, 12, 16]), active ? (Paint()..color = const VColor(0xFF080B10)) : fill);
      case VGlyph.battlepass:
        final top = poly([4, 3, 20, 3, 20, 9, 12, 14, 4, 9]);
        final bottom = Path()..moveTo(4, 13)..lineTo(12, 18)..lineTo(20, 13)..lineTo(20, 16)..lineTo(12, 21)..lineTo(4, 16)..close();
        if (active) {
          canvas.drawPath(top, fill);
          canvas.drawPath(bottom, fill);
        } else {
          canvas.drawPath(top, stroke);
          canvas.drawPath(bottom, soft);
          canvas.drawPath(bottom, stroke);
        }
      case VGlyph.collection:
        Path diamond(double cx, double cy, double r) => poly([cx, cy - r, cx + r, cy, cx, cy + r, cx - r, cy]);
        final tiles = [diamond(12, 5.4, 3.7), diamond(5.4, 12, 3.7), diamond(18.6, 12, 3.7), diamond(12, 18.6, 3.7)];
        for (var i = 0; i < tiles.length; i++) {
          canvas.drawPath(tiles[i], (active && (i == 0 || i == 3)) ? fill : stroke);
        }
      case VGlyph.plan:
        final ring = poly([9, 3.5, 15, 3.5, 20.5, 9, 20.5, 15, 15, 20.5, 9, 20.5, 3.5, 15, 3.5, 9]);
        if (active) canvas.drawPath(ring, soft);
        canvas.drawPath(ring, stroke);
        for (final l in [
          [12.0, 1.0, 12.0, 7.0], [12.0, 17.0, 12.0, 23.0], [1.0, 12.0, 7.0, 12.0], [17.0, 12.0, 23.0, 12.0]
        ]) {
          canvas.drawLine(Offset(l[0], l[1]), Offset(l[2], l[3]), stroke);
        }
        canvas.drawRect(const Rect.fromLTWH(10.6, 10.6, 2.8, 2.8), fill);
      case VGlyph.profile:
        final head = poly([8, 4, 16, 4, 17.5, 8.5, 15, 12.5, 9, 12.5, 6.5, 8.5]);
        final body = poly([3.5, 21, 6, 15.5, 18, 15.5, 20.5, 21]);
        if (active) {
          canvas.drawPath(head, fill);
          canvas.drawPath(body, fill);
        } else {
          canvas.drawPath(head, stroke);
          canvas.drawPath(body, stroke);
        }
        canvas.drawLine(const Offset(9.5, 8.5), const Offset(14.5, 8.5),
            stroke..color = active ? const VColor(0xFF080B10) : color);
      case VGlyph.settings:
        final hex = poly([12, 2.5, 20.2, 7.25, 20.2, 16.75, 12, 21.5, 3.8, 16.75, 3.8, 7.25]);
        if (active) canvas.drawPath(hex, soft);
        canvas.drawPath(hex, stroke);
        canvas.drawPath(poly([12, 8.3, 15.7, 12, 12, 15.7, 8.3, 12]), active ? fill : stroke);
      case VGlyph.history:
        final clock = poly([9, 3.5, 15, 3.5, 20.5, 9, 20.5, 15, 15, 20.5, 9, 20.5, 3.5, 15, 3.5, 9]);
        canvas.drawPath(clock, stroke);
        canvas.drawPath(Path()..moveTo(12, 7)..lineTo(12, 12)..lineTo(16, 14.5), stroke);
      case VGlyph.rules:
        for (final y in [6.0, 12.0, 18.0]) {
          canvas.drawLine(Offset(3, y), Offset(21, y), stroke);
        }
        for (final p in [const Offset(8, 6), const Offset(15, 12), const Offset(10, 18)]) {
          canvas.drawPath(poly([p.dx, p.dy - 2.6, p.dx + 2.6, p.dy, p.dx, p.dy + 2.6, p.dx - 2.6, p.dy]), fill);
        }
      case VGlyph.live:
        // Crosshair: four arms with a gap, a center dot, and a pulse ring when active.
        for (final l in [
          [12.0, 2.5, 12.0, 8.0], [12.0, 16.0, 12.0, 21.5], [2.5, 12.0, 8.0, 12.0], [16.0, 12.0, 21.5, 12.0]
        ]) {
          canvas.drawLine(Offset(l[0], l[1]), Offset(l[2], l[3]), stroke);
        }
        final ring = poly([12, 5.5, 18.5, 12, 12, 18.5, 5.5, 12]);
        canvas.drawPath(ring, active ? soft : (Paint()..color = color.withValues(alpha: 0)));
        if (active) canvas.drawPath(ring, stroke);
        canvas.drawRect(const Rect.fromLTWH(10.5, 10.5, 3, 3), fill);
      case VGlyph.social:
        // Two cut-corner heads with shoulders, the front one filled when active.
        final back = poly([14.5, 3.5, 19.5, 3.5, 20.5, 4.5, 20.5, 9.5, 15.5, 9.5, 14.5, 8.5]);
        final front = poly([5.5, 6.5, 11.5, 6.5, 12.5, 7.5, 12.5, 13, 6.5, 13, 5.5, 12]);
        canvas.drawPath(back, stroke);
        canvas.drawPath(front, active ? fill : stroke);
        canvas.drawPath(poly([13.5, 19, 14.5, 13.5, 21.5, 13.5, 22.5, 19]), stroke);
        final body = poly([1.5, 21.5, 3, 15.5, 15, 15.5, 16.5, 21.5]);
        if (active) canvas.drawPath(body, soft);
        canvas.drawPath(body, stroke);
      case VGlyph.stats:
        // Three cut-top bars rising, the tallest filled when active.
        canvas.drawPath(poly([3, 21, 3, 14, 6, 13, 7.5, 13, 7.5, 21]), stroke);
        canvas.drawPath(poly([10, 21, 10, 9, 13, 8, 14.5, 8, 14.5, 21]), stroke);
        final tall = poly([17, 21, 17, 4, 20, 3, 21.5, 3, 21.5, 21]);
        if (active) canvas.drawPath(tall, fill);
        canvas.drawPath(tall, stroke);
        canvas.drawLine(const Offset(1.5, 21.5), const Offset(22.5, 21.5), stroke);
      case VGlyph.find:
        // A magnifier with a cut-corner lens and a person inside.
        final lens = poly([5, 3, 14, 3, 17, 6, 17, 15, 14, 17, 3, 17, 3, 5]);
        if (active) canvas.drawPath(lens, soft);
        canvas.drawPath(lens, stroke);
        canvas.drawCircle(const Offset(10, 8.5), 2, active ? fill : stroke);
        canvas.drawPath(poly([6.5, 14, 7.5, 11.5, 12.5, 11.5, 13.5, 14]), stroke);
        canvas.drawLine(const Offset(16.5, 16.5), const Offset(21.5, 21.5), stroke..strokeWidth = stroke.strokeWidth * 1.4);
      case VGlyph.discover:
        // Compass: a diamond frame with a needle.
        canvas.drawPath(poly([12, 2.5, 21.5, 12, 12, 21.5, 2.5, 12]), stroke);
        final needle = poly([15.5, 8.5, 13.2, 13.2, 8.5, 15.5, 10.8, 10.8]);
        canvas.drawPath(needle, active ? fill : stroke);
      case VGlyph.riot:
        break; // Image files, see VIcon.
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter old) => old.glyph != glyph || old.color != color || old.active != active;
}
