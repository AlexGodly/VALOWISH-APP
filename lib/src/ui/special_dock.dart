// VALOWISH 40.0: the slanted dock and sidebar. Three panels stand out in the
// middle (VALOWISH and the two tabs next to it, in your order), the rest sit on
// each side of them. The old ones are still there: Your tabs, "New look".
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/store_prefs.dart';
import 'theme.dart';

/// Switched on for everyone, off in Your tabs or Settings.
bool get specialDock => StorePrefs.instance.on('dock.special');

/// One place of the dock. [icon] draws it at a size and in a color.
class DockEntry {
  const DockEntry({required this.label, required this.icon, required this.active, required this.onTap, this.center = false, this.onHold});
  final String label;
  final Widget Function(double size, Color color) icon;
  final bool active;

  /// The one that takes the middle when it can (VALOWISH).
  final bool center;
  final VoidCallback onTap;
  final VoidCallback? onHold;
}

/// Where the three middle panels start, for [n] tabs with VALOWISH at [mark]
/// (-1 when it is hidden). -1: too few tabs for a middle.
int middleStart(int n, int mark) {
  if (n < 3) return -1;
  if (mark >= 1 && mark <= n - 2) return mark - 1;
  return (n - 3) ~/ 2;
}

/// A shape from a few points, with a thin line around it.
class SlantShape extends ShapeBorder {
  const SlantShape(this.points, {this.line = const Color(0xFF28323D), this.width = 1.2});

  /// The corners for a box of this size, clockwise.
  final List<Offset> Function(Size z) points;
  final Color line;
  final double width;
  Path _path(Rect r) => Path()..addPolygon([for (final p in points(r.size)) p + r.topLeft], true);
  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;
  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => _path(rect);
  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => _path(rect);
  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) => canvas.drawPath(
      _path(rect.deflate(width / 2)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..color = line);
  @override
  ShapeBorder scale(double t) => this;
}

const _side = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [VColor(0xFF10171E), VColor(0xFF0C1319)]);
const _mid = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [VColor(0xFF1B252E), VColor(0xFF15171F)]);
const _top = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [VColor(0xFF223039), VColor(0xFF191C26)]);
const _on = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFF5B68), Color(0xFFE63443)]);

Widget _panel({required SlantShape shape, required Gradient fill, required Widget child, Key? key}) => Material(
      key: key,
      color: Colors.transparent,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: Ink(decoration: BoxDecoration(gradient: fill), child: child),
    );

/// The red block behind an open tab at the side.
const _block = BeveledRectangleBorder(borderRadius: BorderRadius.only(topRight: Radius.circular(9), bottomLeft: Radius.circular(9)));

/// An icon on a side panel, or alone in the sidebar.
class _Place extends StatelessWidget {
  const _Place(this.e, {required this.size, required this.block});
  final DockEntry e;
  final double size;
  final Size block;
  @override
  Widget build(BuildContext context) {
    final names = StorePrefs.instance.on('tabs.labels');
    return _tap(
      context,
      e,
      Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          width: block.width,
          height: names ? block.height - 8 : block.height,
          decoration: ShapeDecoration(shape: _block, color: e.active ? VColors.red : Colors.transparent),
          child: Center(child: e.icon(size, e.active ? Colors.white : VColors.muted)),
        ),
        if (names) _name(e.label, e.active, block.width + 6),
      ]),
    );
  }
}

Widget _name(String t, bool on, double w) => SizedBox(
      width: w,
      child: Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Text(t, maxLines: 1, softWrap: false, overflow: TextOverflow.fade, textAlign: TextAlign.center, style: VText.b(math.min(10.5, w / 5), weight: FontWeight.w800, color: on ? VColors.text : VColors.muted)),
      ),
    );

Widget _tap(BuildContext context, DockEntry e, Widget child) => Semantics(
      button: true,
      selected: e.active,
      label: e.label,
      child: Tooltip(message: e.label, child: InkWell(onTap: e.onTap, onLongPress: e.onHold, child: child)),
    );

class _Middle extends StatelessWidget {
  const _Middle(this.e, {required this.size, this.shift = 0});
  final DockEntry e;
  final double size, shift;
  @override
  Widget build(BuildContext context) => _tap(
        context,
        e,
        Center(
          child: Transform.translate(
            offset: Offset(shift, 0),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              e.icon(size, e.active ? Colors.white : const VColor(0xFFF1EDE6)),
              if (StorePrefs.instance.on('tabs.labels')) _name(e.label, true, 52),
            ]),
          ),
        ),
      );
}

/// Phones: one bar, cut into slanted panels.
class SpecialDock extends StatelessWidget {
  const SpecialDock({super.key, required this.tabs, this.height = 64});
  final List<DockEntry> tabs;
  final double height;

  /// Narrower than this and the old dock, which can scroll, takes over.
  static bool fits(double width, int n) => n >= 3 && width / (n + 1.2) >= 25;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final n = tabs.length, from = middleStart(n, tabs.indexWhere((t) => t.center)), w = box.maxWidth, h = height;
        // A side tab takes one part, a middle one 1.4; the ends get a little more.
        final left = from, right = n - from - 3, ends = (left > 0 ? 0.12 : 0.0) + (right > 0 ? 0.12 : 0.0);
        final part = w / (left + right + 4.2 + ends);
        const gap = 2.0;
        final outer = math.min(h * 0.40, part * 0.75), inner = h * 0.12;
        // Where one panel ends and the next starts, half way down.
        final a = left == 0 ? 0.0 : part * (left + 0.12), b = a + part * 1.4, c = b + part * 1.4, d = right == 0 ? w : c + part * 1.4;
        final la = left == 0 ? 0.0 : outer / 2, ld = right == 0 ? 0.0 : outer / 2, li = inner / 2;
        Widget at(double x0, double x1, List<Offset> Function() p, Gradient fill, Widget child, {Color? line}) => Positioned(
              left: x0,
              width: x1 - x0,
              top: 0,
              height: h,
              child: _panel(shape: SlantShape((_) => [for (final o in p()) o.translate(-x0, 0)], line: line ?? VColors.lineHi), fill: fill, child: child),
            );
        final icon = (part * 0.56).clamp(17.0, 24.0), big = (part * 0.78).clamp(22.0, 32.0);
        final block = Size(math.min(46, part - 3), 40);
        Widget row(int i0, int i1) => Row(children: [for (var i = i0; i < i1; i++) SizedBox(width: part, child: _Place(tabs[i], size: icon, block: block))]);
        Gradient fill(DockEntry e, Gradient usual) => e.active ? _on : usual;
        final m = [tabs[from], tabs[from + 1], tabs[from + 2]];
        return SizedBox(
          height: h,
          child: Stack(clipBehavior: Clip.none, children: [
            // The page doesn't show through the lines between the panels.
            const Positioned.fill(
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  shape: BeveledRectangleBorder(borderRadius: BorderRadius.only(topLeft: Radius.circular(12), bottomRight: Radius.circular(12))),
                  color: VColor(0xFF070B0F),
                  shadows: [BoxShadow(color: VShadow(0xAA000000), blurRadius: 24, offset: Offset(0, 8))],
                ),
              ),
            ),
            if (left > 0)
              at(0, a + la, () => [const Offset(12, 0), Offset(a - la - gap, 0), Offset(a + la - gap, h), Offset(0, h), const Offset(0, 12)], _side, Padding(padding: EdgeInsets.only(left: part * 0.05), child: row(0, left))),
            if (right > 0)
              at(d - ld, w, () => [Offset(d + ld + gap, 0), Offset(w, 0), Offset(w, h - 12), Offset(w - 12, h), Offset(d - ld + gap, h)], _side, Padding(padding: EdgeInsets.only(left: ld + part * 0.07), child: row(from + 3, n))),
            at(a - la, b + li, () => [Offset(a - la + (left == 0 ? 12 : gap), 0), Offset(b - li - gap, 0), Offset(b + li - gap, h), Offset(a + la + (left == 0 ? 0 : gap), h), if (left == 0) const Offset(0, 12)], fill(m[0], _mid), _Middle(m[0], size: big, shift: (la - li) / 4),
                line: m[0].active ? const Color(0xFFFF8A93) : null),
            at(c - li, d + ld, () => [Offset(c + li + gap, 0), Offset(d + ld - (right == 0 ? 0 : gap), 0), if (right == 0) Offset(w, h - 12), Offset(d - ld - (right == 0 ? 12 : gap), h), Offset(c - li + gap, h)], fill(m[2], _mid), _Middle(m[2], size: big, shift: -(ld - li) / 4),
                line: m[2].active ? const Color(0xFFFF8A93) : null),
            at(b - li, c + li, () => [Offset(b - li + gap, 0), Offset(c + li - gap, 0), Offset(c - li - gap, h), Offset(b + li + gap, h)], fill(m[1], _top), _Middle(m[1], size: big * 1.1), line: m[1].active ? const Color(0xFFFF8A93) : const VColor(0xFF33424E)),
          ]),
        );
      });
}

/// Computers: the same down the left edge. The three panels lean up to the right.
class SpecialRail extends StatelessWidget {
  const SpecialRail({super.key, required this.tabs, this.top});
  final List<DockEntry> tabs;

  /// The logo.
  final Widget? top;

  static const width = 85.0;

  @override
  Widget build(BuildContext context) {
    final n = tabs.length, from = middleStart(n, tabs.indexWhere((t) => t.center));
    const w = 61.0, lean = 9.5;
    Widget side(DockEntry e) => SizedBox(height: 60, width: width, child: Center(child: SizedBox(width: 62, height: 58, child: Material(type: MaterialType.transparency, child: _Place(e, size: 23, block: const Size(52, 42))))));
    // Every panel is as tall as its place plus the lean, so they sit close.
    Widget mid(DockEntry e, int k) {
      final h = switch (k) { 0 => 61.0, 1 => 59.0, _ => 61.0 };
      return Positioned(
        left: (width - w) / 2,
        width: w,
        top: k * 62.0,
        height: h + lean,
        child: _panel(
          shape: SlantShape(
            (z) => [
              if (k == 0) ...[const Offset(0, lean + 13), const Offset(10, lean - 1)] else const Offset(0, lean),
              Offset(z.width, 0),
              if (k == 2) ...[Offset(z.width, z.height - lean - 11), Offset(z.width - 10, z.height - lean + 2)] else Offset(z.width, z.height - lean),
              Offset(0, z.height),
            ],
            line: e.active ? const Color(0xFFFF8A93) : k == 1 ? const VColor(0xFF33424E) : VColors.lineHi,
          ),
          fill: e.active ? _on : k == 1 ? _top : _mid,
          child: _Middle(e, size: k == 1 ? 30 : 26),
        ),
      );
    }

    return Container(
      width: width,
      decoration: const BoxDecoration(
        gradient: LinearGradient(colors: [VColor(0xFF0F151C), VColor(0xFF0B1013)]),
        border: Border(right: BorderSide(color: VColors.line)),
      ),
      child: SafeArea(
        right: false,
        child: Column(children: [
          const SizedBox(height: 18),
          if (top != null) ...[top!, const SizedBox(height: 16)],
          Expanded(
            child: SingleChildScrollView(
              child: Column(children: [
                if (from < 0) for (final e in tabs) side(e) else ...[
                  for (final e in tabs.take(from)) side(e),
                  const SizedBox(height: 14),
                  SizedBox(width: width, height: 62 * 3 + lean, child: Stack(children: [for (var k = 0; k < 3; k++) mid(tabs[from + k], k)])),
                  const SizedBox(height: 14),
                  for (final e in tabs.skip(from + 3)) side(e),
                ],
                const SizedBox(height: 20),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
