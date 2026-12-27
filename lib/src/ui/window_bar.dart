// VALOWISH 34.0: the app's own title bar on computers, in your theme: hold it
// to move the window, double-click to maximise.
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart' show DragToMoveArea, DragToResizeArea;

import '../platform/app_window.dart';
import 'theme.dart';

const kWindowBarHeight = 34.0;

/// Puts the title bar over the whole app (nothing on phones and the website).
class WindowFrame extends StatelessWidget {
  const WindowFrame({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!AppWindow.supported) return child;
    return ListenableBuilder(
      listenable: AppWindow.instance,
      builder: (context, _) {
        final bar = AppWindow.instance.showBar;
        final mq = MediaQuery.of(context);
        final h = bar ? kWindowBarHeight : 0.0;
        // Always the same widgets, so the app under it is never built again
        // when the bar comes or goes.
        final page = Column(textDirection: TextDirection.ltr, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(height: h, child: bar ? const WindowBar() : null),
          Expanded(child: MediaQuery(data: mq.copyWith(size: Size(mq.size.width, (mq.size.height - h).clamp(0, double.infinity))), child: child)),
        ]);
        return ColoredBox(
          color: VColors.bg,
          child: Platform.isLinux ? DragToResizeArea(enableResizeEdges: bar && !AppWindow.instance.maximized ? null : const [], child: page) : page,
        );
      },
    );
  }
}

class WindowBar extends StatelessWidget {
  const WindowBar({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: AppWindow.instance, builder: (context, _) => _bar(AppWindow.instance));

  Widget _bar(AppWindow w) {
    return Material(
      color: VColors.panel2,
      child: DecoratedBox(
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: VColors.line))),
        child: Row(textDirection: TextDirection.ltr, children: [
          Expanded(
            child: DragToMoveArea(
              child: SizedBox(
                height: kWindowBarHeight,
                child: Row(textDirection: TextDirection.ltr, children: [
                  const SizedBox(width: 12),
                  Image.asset('assets/branding/valowish-mark-256.png', height: 17, filterQuality: FilterQuality.medium),
                  const SizedBox(width: 9),
                  Text('VALOWISH', textDirection: TextDirection.ltr, style: VText.d(16, weight: FontWeight.w900, spacing: 1.4)),
                  const SizedBox(width: 10),
                  // The red cut that marks everything VALOWISH.
                  Expanded(child: Align(alignment: Alignment.centerLeft, child: Container(width: 46, height: 2, color: VColors.red))),
                ]),
              ),
            ),
          ),
          _Btn(label: 'Full screen', painter: _Glyph.full, onTap: w.toggleFull),
          _Btn(label: 'Minimise', painter: _Glyph.min, onTap: w.minimize),
          _Btn(label: w.maximized ? 'Restore' : 'Maximise', painter: w.maximized ? _Glyph.restore : _Glyph.max, onTap: w.toggleMaximize),
          _Btn(label: 'Close', painter: _Glyph.close, onTap: w.close, close: true),
        ]),
      ),
    );
  }
}

enum _Glyph { full, min, max, restore, close }

class _Btn extends StatefulWidget {
  const _Btn({required this.label, required this.painter, required this.onTap, this.close = false});
  final String label;
  final _Glyph painter;
  final VoidCallback onTap;
  final bool close;
  @override
  State<_Btn> createState() => _BtnState();
}

class _BtnState extends State<_Btn> {
  bool over = false;
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: widget.label,
        child: MouseRegion(
          onEnter: (_) => setState(() => over = true),
          onExit: (_) => setState(() => over = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 110),
              width: 46,
              height: kWindowBarHeight,
              decoration: ShapeDecoration(
                color: !over ? Colors.transparent : widget.close ? VColors.red : VColors.lineHi,
                shape: const BeveledRectangleBorder(borderRadius: BorderRadius.only(bottomLeft: Radius.circular(8))),
              ),
              child: CustomPaint(painter: _GlyphPainter(widget.painter, over && widget.close ? Colors.white : over ? VColors.text : VColors.muted)),
            ),
          ),
        ),
      );
}

class _GlyphPainter extends CustomPainter {
  const _GlyphPainter(this.g, this.color);
  final _Glyph g;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.3
      ..style = PaintingStyle.stroke;
    final c = Offset((size.width / 2).roundToDouble() + 0.5, (size.height / 2).roundToDouble() + 0.5);
    switch (g) {
      case _Glyph.min:
        canvas.drawLine(c + const Offset(-5, 0), c + const Offset(5, 0), p);
      case _Glyph.max:
        canvas.drawPath(Path()..moveTo(c.dx - 5, c.dy - 5)..lineTo(c.dx + 2, c.dy - 5)..lineTo(c.dx + 5, c.dy - 2)..lineTo(c.dx + 5, c.dy + 5)..lineTo(c.dx - 5, c.dy + 5)..close(), p);
      case _Glyph.restore:
        canvas.drawRect(Rect.fromLTWH(c.dx - 5, c.dy - 2, 7, 7), p);
        canvas.drawPath(Path()..moveTo(c.dx - 2, c.dy - 2)..lineTo(c.dx - 2, c.dy - 5)..lineTo(c.dx + 5, c.dy - 5)..lineTo(c.dx + 5, c.dy + 2)..lineTo(c.dx + 2, c.dy + 2), p);
      case _Glyph.close:
        canvas.drawLine(c + const Offset(-4.5, -4.5), c + const Offset(4.5, 4.5), p);
        canvas.drawLine(c + const Offset(4.5, -4.5), c + const Offset(-4.5, 4.5), p);
      case _Glyph.full:
        canvas.drawPath(Path()..moveTo(c.dx + 1, c.dy - 5)..lineTo(c.dx + 5, c.dy - 5)..lineTo(c.dx + 5, c.dy - 1), p);
        canvas.drawPath(Path()..moveTo(c.dx - 1, c.dy + 5)..lineTo(c.dx - 5, c.dy + 5)..lineTo(c.dx - 5, c.dy + 1), p);
        canvas.drawLine(c + const Offset(5, -5), c + const Offset(-5, 5), p);
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter o) => o.g != g || o.color != color;
}
