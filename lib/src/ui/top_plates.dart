// VALOWISH 42.0: the two plates of the top bar, you and the Riot account that is
// open. They lean on each other along one slanted line, each with its own
// picture and background.
import 'package:flutter/material.dart';

import 'look.dart' show Look;
import 'theme.dart';

/// How far the slanted side leans, and the space between the two plates.
double plateSlant(double h) => h * 0.22;
const kPlateGap = 6.0;
const kPlateShadow = [Shadow(color: Color(0xCC000000), blurRadius: 6, offset: Offset(0, 1))];

/// A plate: straight on one side with a cut corner, slanted on the other.
class PlateShape extends ShapeBorder {
  const PlateShape({required this.left, this.cut = 11, this.both = false});

  /// 45.0: slanted on both sides, with another plate on its right.
  final bool both;

  /// The left one of the pair: cut at the top left, slanted on its right.
  final bool left;
  final double cut;
  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;
  @override
  Path getInnerPath(Rect r, {TextDirection? textDirection}) => getOuterPath(r);
  @override
  Path getOuterPath(Rect r, {TextDirection? textDirection}) {
    final k = plateSlant(r.height);
    if (both) {
      return Path()
        ..moveTo(r.left + k, r.top)
        ..lineTo(r.right, r.top)
        ..lineTo(r.right - k, r.bottom)
        ..lineTo(r.left, r.bottom)
        ..close();
    }
    return left
        ? (Path()
          ..moveTo(r.left + cut, r.top)
          ..lineTo(r.right, r.top)
          ..lineTo(r.right - k, r.bottom)
          ..lineTo(r.left, r.bottom)
          ..lineTo(r.left, r.top + cut)
          ..close())
        : (Path()
          ..moveTo(r.left + k, r.top)
          ..lineTo(r.right, r.top)
          ..lineTo(r.right, r.bottom - cut)
          ..lineTo(r.right - cut, r.bottom)
          ..lineTo(r.left, r.bottom)
          ..close());
  }

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}
  @override
  ShapeBorder scale(double t) => PlateShape(left: left, cut: cut * t, both: both);
}

/// Two thin slanted lines, and the edge.
class _PlateInk extends CustomPainter {
  _PlateInk(this.shape, this.plain, this.accent, this.edge, this.dark);
  final PlateShape shape;
  final bool plain;
  final Color accent;
  final List<Color> edge;
  final bool dark;
  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size, path = shape.getOuterPath(r), k = plateSlant(size.height) * 1.9;
    canvas.save();
    canvas.clipPath(path);
    for (final (x, a) in plain ? const <(double, double)>[] : [(size.width * 0.54, 0.34), (size.width * 0.54 + size.height * 0.38, 0.22)]) {
      canvas.drawLine(Offset(x, 0), Offset(x - k, size.height), Paint()
        ..color = accent.withValues(alpha: a)
        ..strokeWidth = 1.6);
    }
    canvas.restore();
    canvas.drawPath(
      shape.getOuterPath(r.deflate(0.7)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..shader = LinearGradient(colors: edge).createShader(r),
    );
  }

  @override
  bool shouldRepaint(_PlateInk old) => old.accent != accent || old.shape.left != shape.left || old.shape.both != shape.both || old.shape.cut != shape.cut || old.dark != dark || old.edge.first != edge.first;
}

/// 45.0: plates in a row, leaning on each other: each one's slanted side slides
/// under the one before it.
class PlateStrip extends StatelessWidget {
  const PlateStrip({super.key, required this.height, required this.width, required this.children});
  final double height, width;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    final lean = plateSlant(height) - kPlateGap;
    Widget at(int i, Widget c) => Transform.translate(offset: Offset(-lean * i, 0), child: c);
    return SizedBox(
      width: width,
      height: height,
      child: OverflowBox(
        alignment: Alignment.centerLeft,
        minWidth: 0,
        maxWidth: width + lean * (children.length - 1),
        child: Row(children: [
          for (final (i, c) in children.indexed)
            c is Flexible ? Flexible(flex: c.flex, fit: c.fit, child: at(i, c.child)) : at(i, c),
        ]),
      ),
    );
  }
}

class TopPlate extends StatelessWidget {
  const TopPlate({super.key, required this.left, required this.height, required this.accent, required this.tint, required this.child, this.art, this.onTap, this.both = false, this.plain = false, this.edge});
  final bool left, both;

  /// Without the two thin lines, for a small one.
  final bool plain;

  /// The edge, when it isn't [accent].
  final List<Color>? edge;
  final double height;

  /// The colour of the edge and the lines, and of the plate's far end.
  final Color accent, tint;

  /// What fills it from the right, fading out towards the picture.
  final Widget? art;
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final shape = PlateShape(left: left, both: both, cut: height * 0.2);
    // The words sit on a picture: dark on every theme.
    return SizedBox(
      height: height,
      child: DecoratedBox(
        decoration: ShapeDecoration(shape: shape, color: const Color(0xFF0B0E14), shadows: [BoxShadow(color: accent.withValues(alpha: Look.light ? 0.22 : 0.16), blurRadius: 14)]),
        child: ClipPath(
          clipper: ShapeBorderClipper(shape: shape),
          child: CustomPaint(
            foregroundPainter: _PlateInk(shape, plain, accent, edge ?? [accent.withValues(alpha: 0.65), accent], Look.light),
            child: Stack(fit: StackFit.passthrough, children: [
              Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.centerLeft, end: Alignment.centerRight, colors: [const Color(0xFF0B0E14), Color.lerp(const Color(0xFF0B0E14), tint, 0.62)!])))),
              if (art != null)
                Positioned.fill(
                  child: ShaderMask(
                    blendMode: BlendMode.dstIn,
                    shaderCallback: (r) => const LinearGradient(colors: [Color(0x2E000000), Color(0x59000000), Color(0xC7000000)], stops: [0, 0.4, 1]).createShader(r),
                    child: art,
                  ),
                ),
              Material(color: Colors.transparent, child: InkWell(onTap: onTap, child: child)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// The square picture on a plate, two corners cut.
class PlatePic extends StatelessWidget {
  const PlatePic({super.key, required this.size, required this.color, required this.child});
  final double size;
  final Color color;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final shape = BeveledRectangleBorder(
      side: BorderSide(color: color, width: 1.6),
      borderRadius: BorderRadius.only(topRight: Radius.circular(size * 0.2), bottomLeft: Radius.circular(size * 0.2)),
    );
    return Container(width: size, height: size, clipBehavior: Clip.antiAlias, decoration: ShapeDecoration(shape: shape, color: VColors.panel2), foregroundDecoration: ShapeDecoration(shape: shape), child: child);
  }
}
