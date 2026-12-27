// 12.0: the map board used by the Playbook and Lineups: the minimap with
// agents, abilities, tools, text, pictures and drawings on it. Positions are
// stored 0–1 on the minimap; Defense shows the map turned round.

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/discover_data.dart';
import '../data/playbook.dart';
import 'discover_screen.dart' show agentColor;
import 'net_image.dart';
import 'theme.dart';

const kAllyColor = VColor(0xFF4DA3FF);
const kEnemyColor = VColor(0xFFFF4655);

/// Tools: id → (label, icon, color).
const kPlanTools = <String, (String, IconData, int)>{
  'spike': ('Spike', Icons.hexagon_outlined, 0xFFF2C94C),
  'pin': ('Pin', Icons.location_on_outlined, 0xFF4DA3FF),
  'danger': ('Danger', Icons.warning_amber_rounded, 0xFFFF4655),
  'flag': ('Flag', Icons.flag_outlined, 0xFF3FD18B),
  'anchor': ('Anchor', Icons.anchor, 0xFF4DA3FF),
  'sniper': ('Sniper', Icons.gps_fixed, 0xFF4DA3FF),
  'star': ('Star', Icons.star_border, 0xFFF2C94C),
  'cone_narrow': ('Narrow view', Icons.navigation_outlined, 0xFF4DA3FF),
  'cone_medium': ('Medium view', Icons.change_history, 0xFF4DA3FF),
  'cone_wide': ('Wide view', Icons.signal_wifi_0_bar, 0xFF4DA3FF),
  'area': ('Area', Icons.radio_button_checked, 0xFF4DA3FF),
};

double coneAngle(String ref) => switch (ref) { 'cone_narrow' => 0.35, 'cone_medium' => 0.8, _ => 1.4 };

/// Turns a stored minimap position into the shown one (and back): Defense turns the map round.
(double, double) shown(double x, double y, bool flip) => flip ? (1 - x, 1 - y) : (x, y);

Widget planImage(String src, {BoxFit fit = BoxFit.cover}) {
  if (src.startsWith('data:')) {
    try {
      return Image.memory(base64Decode(src.substring(src.indexOf(',') + 1)), fit: fit);
    } catch (_) {
      return const Icon(Icons.broken_image_outlined);
    }
  }
  return webImage(src, fit: fit);
}

class PlanCanvas extends StatelessWidget {
  const PlanCanvas({
    super.key,
    required this.map,
    required this.items,
    this.flip = false,
    this.iconSize = 1,
    this.selected,
    this.onMove,
    this.onMoveEnd,
    this.onTapItem,
    this.onTapMap,
    this.drawing,
    this.onStroke,
    this.onErase,
    this.extra = const [],
  });
  final MapInfo? map;
  final List<PlanItem> items;
  final bool flip;
  final double iconSize;
  final String? selected;
  final void Function(PlanItem item, double x, double y)? onMove;
  final VoidCallback? onMoveEnd;
  final void Function(PlanItem item)? onTapItem;
  final void Function(double x, double y)? onTapMap;
  /// When set, dragging on the map draws ('pen') or erases ('eraser').
  final String? drawing;
  final void Function(List<(double, double)> points)? onStroke;
  final void Function(double x, double y)? onErase;
  /// More widgets on top (lineup markers), positioned by the caller with [LayoutBuilder] size.
  final List<Widget Function(Size)> extra;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1,
      child: LayoutBuilder(builder: (context, box) {
        final size = box.biggest;
        final icon = 30.0 * iconSize * (size.width / 420).clamp(0.6, 1.6);
        Offset at(double x, double y) {
          final (sx, sy) = shown(x, y, flip);
          return Offset(sx * size.width, sy * size.height);
        }

        (double, double) back(Offset p) {
          final x = (p.dx / size.width).clamp(0.0, 1.0), y = (p.dy / size.height).clamp(0.0, 1.0);
          return shown(x, y, flip);
        }

        final strokes = items.where((i) => i.kind == 'draw').toList();
        return _StrokeLayer(
          drawing: drawing,
          back: back,
          onStroke: onStroke,
          onErase: onErase,
          onTap: onTapMap == null ? null : (p) {
            final (x, y) = back(p);
            onTapMap!(x, y);
          },
          child: Stack(clipBehavior: Clip.none, children: [
            Positioned.fill(
              child: map == null || map!.minimap.isEmpty
                  ? const ColoredBox(color: VColors.panel2)
                  : Transform.rotate(angle: flip ? math.pi : 0, child: webImage(map!.minimap, fit: BoxFit.contain)),
            ),
            // Areas, view cones and drawings under the icons.
            Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _ShapesPainter(items, strokes, flip, icon)))),
            for (final it in items.where((i) => i.kind != 'draw'))
              _placed(context, it, at(it.x, it.y), icon, size, back),
            for (final e in extra) e(size),
          ]),
        );
      }),
    );
  }

  Widget _placed(BuildContext context, PlanItem it, Offset p, double icon, Size size, (double, double) Function(Offset) back) {
    final sel = it.id == selected;
    final w = it.kind == 'text' ? null : (it.kind == 'image' ? icon * 2.4 : icon);
    final child = switch (it.kind) {
      'agent' => _agent(it, icon, sel),
      'ability' => _ability(it, icon, sel),
      'text' => Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: BoxDecoration(color: VColors.black.withValues(alpha: 0.75), borderRadius: BorderRadius.circular(4), border: Border.all(color: sel ? VColors.white : Color(it.color))),
          child: Text(it.text, style: VText.b(11 * iconSize, weight: FontWeight.w800, color: VColors.white)),
        ),
      'image' => Container(
          width: w,
          height: w! * 0.66,
          decoration: BoxDecoration(border: Border.all(color: sel ? VColors.white : VColors.line, width: 2), borderRadius: BorderRadius.circular(4)),
          clipBehavior: Clip.antiAlias,
          child: planImage(it.ref),
        ),
      _ => _tool(it, icon, sel),
    };
    final h = it.kind == 'image' ? w! * 0.66 : (it.kind == 'text' ? 22.0 * iconSize : icon);
    return Positioned(
      left: p.dx - (w ?? 0) / 2 - (it.kind == 'text' ? 0 : 0),
      top: p.dy - h / 2,
      child: FractionalTranslation(
        translation: it.kind == 'text' ? const Offset(-0.5, 0) : Offset.zero,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTapItem == null ? null : () => onTapItem!(it),
          onPanUpdate: onMove == null || drawing != null
              ? null
              : (d) {
                  final now = Offset(p.dx, p.dy) + d.delta;
                  final (x, y) = back(now);
                  onMove!(it, x, y);
                },
          onPanEnd: onMoveEnd == null ? null : (_) => onMoveEnd!(),
          child: child,
        ),
      ),
    );
  }

  Widget _agent(PlanItem it, double s, bool sel) {
    final a = DiscoverData.instance.agent(it.ref);
    final c = it.team == 'enemy' ? kEnemyColor : kAllyColor;
    return Container(
      width: s,
      height: s,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: a == null ? VColors.raised : agentColor(a),
        border: Border.all(color: sel ? VColors.white : c, width: sel ? 3 : 2),
        boxShadow: const [BoxShadow(color: VShadow(0x8A000000), blurRadius: 4)],
      ),
      clipBehavior: Clip.antiAlias,
      child: a == null ? const Icon(Icons.person, size: 16) : webImage(a.icon, fit: BoxFit.cover),
    );
  }

  Widget _ability(PlanItem it, double s, bool sel) {
    final c = it.team == 'enemy' ? kEnemyColor : kAllyColor;
    return Container(
      width: s,
      height: s,
      padding: EdgeInsets.all(s * 0.14),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const VColor(0xEE0F1923),
        border: Border.all(color: sel ? VColors.white : c, width: sel ? 3 : 2),
      ),
      child: it.ref.isEmpty ? const Icon(Icons.bolt, size: 16) : webImage(it.ref, fit: BoxFit.contain),
    );
  }

  Widget _tool(PlanItem it, double s, bool sel) {
    final t = kPlanTools[it.ref];
    final c = it.ref.startsWith('cone') || it.ref == 'area' || it.ref == 'pin' || it.ref == 'anchor' || it.ref == 'sniper'
        ? (it.team == 'enemy' ? kEnemyColor : kAllyColor)
        : Color(t?.$3 ?? 0xFFFFFFFF);
    return Container(
      width: s,
      height: s,
      decoration: BoxDecoration(shape: BoxShape.circle, color: const VColor(0xDD0F1923), border: Border.all(color: sel ? VColors.white : c, width: sel ? 3 : 1.5)),
      child: Icon(t?.$2 ?? Icons.circle, size: s * 0.58, color: c),
    );
  }
}

class _ShapesPainter extends CustomPainter {
  _ShapesPainter(this.items, this.strokes, this.flip, this.icon);
  final List<PlanItem> items, strokes;
  final bool flip;
  final double icon;

  @override
  void paint(Canvas canvas, Size size) {
    Offset at(double x, double y) {
      final (sx, sy) = shown(x, y, flip);
      return Offset(sx * size.width, sy * size.height);
    }

    for (final it in items) {
      final c = it.team == 'enemy' ? kEnemyColor : kAllyColor;
      final p = at(it.x, it.y);
      // Abilities and Area: a circle you can size (smokes, mollies…).
      if ((it.kind == 'ability' && it.size > 1) || (it.kind == 'tool' && it.ref == 'area')) {
        final r = size.width * 0.03 * it.size;
        canvas.drawCircle(p, r, Paint()..color = c.withValues(alpha: 0.22));
        canvas.drawCircle(p, r, Paint()
          ..color = c.withValues(alpha: 0.8)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5);
      }
      if (it.kind == 'tool' && it.ref.startsWith('cone')) {
        final len = size.width * 0.16 * it.size;
        final half = coneAngle(it.ref) / 2;
        final dir = it.angle + (flip ? math.pi : 0) - math.pi / 2;
        final path = Path()
          ..moveTo(p.dx, p.dy)
          ..arcTo(Rect.fromCircle(center: p, radius: len), dir - half, half * 2, false)
          ..close();
        canvas.drawPath(path, Paint()
          ..shader = RadialGradient(colors: [c.withValues(alpha: 0.45), c.withValues(alpha: 0.05)]).createShader(Rect.fromCircle(center: p, radius: len)));
      }
    }
    for (final s in strokes) {
      if (s.points.length < 2) continue;
      final paint = Paint()
        ..color = Color(s.color)
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      final pts = [for (final (x, y) in s.points) at(x, y)];
      if (s.dashed) {
        for (var i = 0; i < pts.length - 1; i++) {
          if (i % 2 == 0) canvas.drawLine(pts[i], pts[i + 1], paint);
        }
      } else {
        final path = Path()..moveTo(pts.first.dx, pts.first.dy);
        for (final q in pts.skip(1)) {
          path.lineTo(q.dx, q.dy);
        }
        canvas.drawPath(path, paint);
      }
      if (s.arrow) {
        final a = pts[pts.length - 1], b = pts[math.max(0, pts.length - 4)];
        final ang = math.atan2(a.dy - b.dy, a.dx - b.dx);
        const l = 12.0;
        final head = Path()
          ..moveTo(a.dx, a.dy)
          ..lineTo(a.dx - l * math.cos(ang - 0.45), a.dy - l * math.sin(ang - 0.45))
          ..moveTo(a.dx, a.dy)
          ..lineTo(a.dx - l * math.cos(ang + 0.45), a.dy - l * math.sin(ang + 0.45));
        canvas.drawPath(head, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ShapesPainter o) => true;
}

/// Catches drawing and erasing on the map (only when [drawing] is set).
class _StrokeLayer extends StatefulWidget {
  const _StrokeLayer({required this.child, required this.drawing, required this.back, this.onStroke, this.onErase, this.onTap});
  final Widget child;
  final String? drawing;
  final (double, double) Function(Offset) back;
  final void Function(List<(double, double)>)? onStroke;
  final void Function(double, double)? onErase;
  final void Function(Offset)? onTap;
  @override
  State<_StrokeLayer> createState() => _StrokeLayerState();
}

class _StrokeLayerState extends State<_StrokeLayer> {
  final pts = <(double, double)>[];
  final live = <Offset>[];

  @override
  Widget build(BuildContext context) {
    if (widget.drawing == null) {
      return GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTapUp: widget.onTap == null ? null : (d) => widget.onTap!(d.localPosition),
        child: widget.child,
      );
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (d) => setState(() {
        pts.clear();
        live.clear();
        _add(d.localPosition);
      }),
      onPanUpdate: (d) => setState(() => _add(d.localPosition)),
      onPanEnd: (_) {
        if (widget.drawing == 'pen' && pts.length > 1) widget.onStroke?.call([...pts]);
        setState(() {
          pts.clear();
          live.clear();
        });
      },
      onTapUp: (d) {
        if (widget.drawing == 'eraser') {
          final (x, y) = widget.back(d.localPosition);
          widget.onErase?.call(x, y);
        }
      },
      child: Stack(children: [
        widget.child,
        if (live.length > 1)
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(painter: _LivePainter([...live], widget.drawing == 'eraser')),
            ),
          ),
      ]),
    );
  }

  void _add(Offset p) {
    live.add(p);
    final (x, y) = widget.back(p);
    if (widget.drawing == 'eraser') {
      widget.onErase?.call(x, y);
    } else {
      pts.add((x, y));
    }
  }
}

class _LivePainter extends CustomPainter {
  _LivePainter(this.pts, this.eraser);
  final List<Offset> pts;
  final bool eraser;
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final p in pts.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(path, Paint()
      ..color = eraser ? VColors.white38 : VColors.white
      ..strokeWidth = eraser ? 14 : 3
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

/// A small picture of a plan's first step (Playbook list).
class PlanThumb extends StatelessWidget {
  const PlanThumb({super.key, required this.plan});
  final Plan plan;
  @override
  Widget build(BuildContext context) {
    final m = DiscoverData.instance.maps.where((x) => x.id == plan.map).firstOrNull;
    return IgnorePointer(child: PlanCanvas(map: m, items: plan.steps.isEmpty ? const [] : plan.steps.first, flip: plan.side == 'defense', iconSize: 0.55));
  }
}
