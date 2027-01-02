// VALOWISH 32.0: My collection as a book: a leather cover, card pockets on
// each page, and pages that turn under your finger. One page on phones, two on
// wide screens. Only the open pages and their neighbours exist, so a
// collection of tens of thousands of cards stays light.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../data/perf.dart';
import 'pack_sfx.dart';
import 'theme.dart';
import 'ui_sfx.dart' show SfxTag;

const kBookPockets = 9;

/// Pages a book of [cards] has, the cover included.
int bookPages(int cards) => 1 + math.max(1, (cards / kBookPockets).ceil());

/// Goes to a page: first, back, a slider for long lists, next, last.
class PageBarControl extends StatefulWidget {
  const PageBarControl({super.key, required this.page, required this.pages, required this.onPage, this.label, this.color = VColors.gold});
  final int page, pages;
  final ValueChanged<int> onPage;
  final String Function(int page)? label;
  final Color color;
  @override
  State<PageBarControl> createState() => _PageBarControlState();
}

class _PageBarControlState extends State<PageBarControl> {
  double? _drag;
  @override
  Widget build(BuildContext context) {
    final last = math.max(0, widget.pages - 1);
    final p = widget.page.clamp(0, last);
    final shown = (_drag?.round() ?? p).clamp(0, last);
    Widget b(IconData i, String tip, int to) => IconButton(
          tooltip: tip,
          visualDensity: VisualDensity.compact,
          onPressed: to < 0 || to > last || to == p ? null : () => widget.onPage(to),
          icon: Icon(i),
        );
    return SfxTag('none', child: Column(mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        b(Icons.first_page, 'First page', 0),
        b(Icons.chevron_left, 'Previous page', p - 1),
        Expanded(child: Text(widget.label?.call(shown) ?? 'Page ${shown + 1} of ${last + 1}', textAlign: TextAlign.center, style: VText.d(17, weight: FontWeight.w900, color: widget.color))),
        b(Icons.chevron_right, 'Next page', p + 1),
        b(Icons.last_page, 'Last page', last),
      ]),
      if (last > 3)
        SliderTheme(
          data: SliderTheme.of(context).copyWith(trackHeight: 3, activeTrackColor: widget.color, thumbColor: widget.color, inactiveTrackColor: VColors.line, overlayShape: const RoundSliderOverlayShape(overlayRadius: 14)),
          child: Slider(
            value: (_drag ?? p.toDouble()).clamp(0, last.toDouble()),
            max: last.toDouble(),
            onChanged: (v) => setState(() => _drag = v),
            onChangeEnd: (v) {
              setState(() => _drag = null);
              if (v.round() != p) widget.onPage(v.round());
            },
          ),
        ),
    ]));
  }
}

String bookLabel(int p, int cards) => p == 0 ? 'COVER' : 'Page $p of ${bookPages(cards) - 1}';

/// The book on a page of its own. Answers the page it was left on.
Future<int> openBookScreen(BuildContext context, {required String title, required String subtitle, required Color color, required int count, required Widget Function(BuildContext context, int index) card, int page = 1}) async {
  final key = GlobalKey<CollectionBookState>();
  var at = math.max(1, page);
  await Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => StatefulBuilder(
      builder: (c, set) => Scaffold(
        appBar: AppBar(title: Text(title.toUpperCase())),
        body: SafeArea(
          child: Column(children: [
            Expanded(
              child: LayoutBuilder(
                builder: (_, box) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: CollectionBook(
                    key: key,
                    title: title,
                    subtitle: subtitle,
                    color: color,
                    count: count,
                    initialPage: at,
                    maxHeight: box.maxHeight,
                    card: card,
                    onPage: (p) {
                      if (c.mounted) set(() => at = p);
                    },
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: PageBarControl(page: at, pages: bookPages(count), color: color, label: (p) => bookLabel(p, count), onPage: (p) => key.currentState?.goTo(p)),
            ),
          ]),
        ),
      ),
    ),
  ));
  return at;
}

class CollectionBook extends StatefulWidget {
  const CollectionBook({
    super.key,
    required this.title,
    required this.subtitle,
    required this.count,
    required this.card,
    this.color = VColors.gold,
    this.initialPage = 0,
    this.onPage,
    this.maxHeight,
    this.version = '',
  });
  final String title, subtitle;
  final int count, initialPage;

  /// The card in a pocket.
  final Widget Function(BuildContext context, int index) card;
  final Color color;
  final ValueChanged<int>? onPage;
  final double? maxHeight;

  /// Changes when the cards do, so pages are made again.
  final String version;
  @override
  State<CollectionBook> createState() => CollectionBookState();
}

class CollectionBookState extends State<CollectionBook> with SingleTickerProviderStateMixin {
  /// The open leaf: 0 is the closed book, 2.4 is 40% through turning leaf 2.
  late final AnimationController pos = AnimationController.unbounded(vsync: this, value: _leafOf(widget.initialPage).toDouble());
  bool _spread = false;
  double _pageW = 300, _from = 0;
  final Map<int, GlobalKey> _keys = {};
  final Map<int, Widget> _made = {};
  String _madeFor = '';

  int get pages => bookPages(widget.count);
  int get leaves => _spread ? 1 + (pages - 1) ~/ 2 : pages - 1;
  int _leafOf(int page) => _spread ? (page + 1) ~/ 2 : page;
  int _pageOf(int leaf) => _spread ? math.max(0, leaf * 2 - 1) : leaf;
  int get page => _pageOf(pos.value.round()).clamp(0, pages - 1);

  @override
  void didUpdateWidget(CollectionBook old) {
    super.didUpdateWidget(old);
    if (pos.value > leaves) pos.value = leaves.toDouble();
  }

  @override
  void dispose() {
    pos.dispose();
    super.dispose();
  }

  Future<void> _turnTo(int leaf) async {
    final to = leaf.clamp(0, leaves);
    if ((to - pos.value).abs() < 0.001) return;
    PackSfx.instance.page();
    HapticFeedback.selectionClick();
    // A jump turns just one leaf, however far it goes.
    if ((to - pos.value).abs() > 1.01) pos.value = to > pos.value ? to - 1.0 : to + 1.0;
    final ms = liteEffects ? 160 : (520 * (to - pos.value).abs()).clamp(180, 520).round();
    await pos.animateTo(to.toDouble(), duration: Duration(milliseconds: ms), curve: Curves.easeInOutCubic);
    if (mounted) widget.onPage?.call(page);
  }

  void goTo(int page) => _turnTo(_leafOf(page));
  void _next(int by) => _turnTo((by > 0 ? pos.value.floor() : pos.value.ceil()) + by);

  // ------------------------------------------------------------ pages

  Widget _page(int i) {
    if (i < 0 || i >= pages) return const SizedBox.shrink();
    return _made.putIfAbsent(
      i,
      () => RepaintBoundary(
        key: _keys.putIfAbsent(i, GlobalKey.new),
        child: i == 0
            ? _Cover(title: widget.title, subtitle: widget.subtitle, color: vivid(widget.color))
            : _Sheet(
                color: widget.color,
                number: i,
                of: pages - 1,
                left: _spread && i.isOdd,
                child: _pockets(i),
              ),
      ),
    );
  }

  Widget _pockets(int i) => LayoutBuilder(builder: (context, box) {
        const gap = 7.0;
        final w = (box.maxWidth - gap * 2) / 3, h = (box.maxHeight - gap * 2) / 3;
        return Stack(children: [
          for (var k = 0; k < kBookPockets; k++)
            Positioned(
              left: (k % 3) * (w + gap),
              top: (k ~/ 3) * (h + gap),
              width: w,
              height: h,
              child: _Pocket(child: (i - 1) * kBookPockets + k < widget.count ? SfxTag('click', child: widget.card(context, (i - 1) * kBookPockets + k)) : null),
            ),
        ]);
      });

  /// A leaf part-way through turning. [front]: hinged on its left edge.
  Widget _turning(Widget child, double angle, {required bool front}) => Transform(
        alignment: front ? Alignment.centerLeft : Alignment.centerRight,
        transform: Matrix4.identity()
          ..setEntry(3, 2, 0.0006)
          ..rotateY(front ? angle : angle - math.pi),
        child: Stack(fit: StackFit.expand, children: [
          child,
          // The light changes as the page lifts.
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: front ? Alignment.centerLeft : Alignment.centerRight,
                  end: front ? Alignment.centerRight : Alignment.centerLeft,
                  colors: [VColors.black.withValues(alpha: 0.5 * math.sin(angle)), VColors.white.withValues(alpha: 0.1 * math.sin(angle)), VColors.black.withValues(alpha: 0.28 * math.sin(angle))],
                  stops: const [0, 0.6, 1],
                ),
              ),
            ),
          ),
        ]),
      );

  Widget _shade(double a, {required bool fromLeft}) => IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(gradient: LinearGradient(begin: fromLeft ? Alignment.centerLeft : Alignment.centerRight, end: fromLeft ? Alignment.centerRight : Alignment.centerLeft, colors: [VColors.black.withValues(alpha: a), Colors.transparent])),
        ),
      );

  Widget _scene(double pw, double ph) {
    final v = pos.value.clamp(0.0, leaves.toDouble());
    final a = v.floor(), f = v - a;
    final turning = f > 0.0005;
    final angle = f * math.pi;
    final keep = <int>{};
    Widget pg(int i) {
      keep.add(i);
      return _page(i);
    }

    final children = <Widget>[];
    Widget at(double left, Widget c) => Positioned(left: left, top: 0, width: pw, height: ph, child: c);
    if (_spread) {
      final l = a * 2 - 1, r = a * 2;
      // Closed: the cover alone, centred by sliding the book.
      if (l > 0) children.add(at(0, pg(l)));
      if (turning) {
        if (r + 2 < pages) children.add(at(pw, pg(r + 2)));
        children.add(at(pw, _shade(0.4 * (1 - f), fromLeft: true)));
        if (l > 0) children.add(at(0, _shade(0.4 * f, fromLeft: false)));
        final front = angle < math.pi / 2;
        final face = front ? r : r + 1;
        if (face < pages) children.add(at(front ? pw : 0, _turning(pg(face), angle, front: front)));
      } else if (r < pages) {
        children.add(at(pw, pg(r)));
      }
    } else {
      if (turning && a + 1 < pages) {
        children.add(at(0, pg(a + 1)));
        children.add(at(0, _shade(0.45 * (1 - f), fromLeft: true)));
      }
      if (!turning) {
        children.add(at(0, pg(a)));
      } else if (angle < math.pi / 2) {
        children.add(at(0, _turning(pg(a), angle, front: true)));
      }
    }
    // The neighbours wait off screen, their pictures already loading.
    final ahead = _spread ? [for (var k = a * 2 - 3; k <= a * 2 + 4; k++) k] : [a - 1, a, a + 1, a + 2];
    for (final k in ahead) {
      if (k >= 0 && k < pages && !keep.contains(k)) {
        keep.add(k);
        children.insert(0, at(0, Offstage(child: SizedBox(width: pw, height: ph, child: _page(k)))));
      }
    }
    _made.removeWhere((k, _) => !keep.contains(k));
    _keys.removeWhere((k, _) => !keep.contains(k));

    final w = _spread ? pw * 2 : pw;
    // A closed book on a wide screen sits in the middle.
    final slide = _spread ? (v < 1 ? -(1 - v) * pw / 2 : 0.0) : 0.0;
    return Transform.translate(
      offset: Offset(slide, 0),
      child: SizedBox(width: w, height: ph, child: Stack(clipBehavior: _spread ? Clip.none : Clip.hardEdge, children: children)),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final spread = box.maxWidth >= 720;
        if (spread != _spread) {
          final p = page;
          _spread = spread;
          _made.clear();
          pos.value = _leafOf(p).toDouble().clamp(0, leaves.toDouble());
        }
        // 3 × 3 cards at 0.72 plus the page's edges.
        const ratio = 1.44;
        var pw = math.min(spread ? box.maxWidth / 2 : box.maxWidth, 520.0);
        if (widget.maxHeight != null) pw = math.min(pw, widget.maxHeight! / ratio);
        final ph = pw * ratio;
        final key = '${widget.version}|$pw|$spread|${widget.count}|${widget.title}|${widget.subtitle}';
        if (key != _madeFor) {
          _madeFor = key;
          _made.clear();
        }
        _pageW = pw;
        return Center(
          child: SfxTag('none', child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (_) {
              pos.stop();
              _from = pos.value.roundToDouble();
            },
            onHorizontalDragUpdate: (d) => pos.value = (pos.value - d.primaryDelta! / _pageW).clamp(math.max(0, _from - 1), math.min(leaves.toDouble(), _from + 1)).toDouble(),
            onHorizontalDragEnd: (d) {
              final v = d.primaryVelocity ?? 0, moved = pos.value - _from;
              final to = v < -250 ? _from + 1 : v > 250 ? _from - 1 : moved.abs() > 0.35 ? _from + moved.sign : _from;
              _turnTo(to.round());
            },
            onHorizontalDragCancel: () => _turnTo(pos.value.round()),
            // The closed book opens with a tap.
            onTap: () {
              if (pos.value < 0.5) _next(1);
            },
            child: AnimatedBuilder(animation: pos, builder: (context, _) => _scene(pw, ph)),
          )),
        );
      });
}

/// The front cover: stitched leather with gold corners.
class _Cover extends StatelessWidget {
  const _Cover({required this.title, required this.subtitle, required this.color});
  final String title, subtitle;
  final Color color;
  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _CoverPainter(color),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(46, 40, 30, 34),
          child: Column(children: [
            const Spacer(flex: 2),
            Image.asset('assets/branding/valowish-mark-256.png', height: 74, color: color, colorBlendMode: BlendMode.srcIn),
            const SizedBox(height: 22),
            FittedBox(fit: BoxFit.scaleDown, child: Text(title.toUpperCase(), style: VText.d(38, weight: FontWeight.w900, color: color, spacing: 2))),
            const SizedBox(height: 8),
            Text(subtitle, textAlign: TextAlign.center, style: VText.b(13, color: color.withValues(alpha: 0.8))),
            const Spacer(flex: 3),
            Row(mainAxisSize: MainAxisSize.min, children: [
              Text('Swipe or tap to open', style: VText.b(12, color: color.withValues(alpha: 0.7))),
              Icon(Icons.chevron_right, size: 18, color: color.withValues(alpha: 0.7)),
            ]),
          ]),
        ),
      );
}

class _CoverPainter extends CustomPainter {
  _CoverPainter(this.c);
  final Color c;
  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    final shape = RRect.fromRectAndCorners(r, topRight: const Radius.circular(12), bottomRight: const Radius.circular(12), topLeft: const Radius.circular(4), bottomLeft: const Radius.circular(4));
    canvas.save();
    canvas.clipRRect(shape);
    final base = Color.lerp(const Color(0xFF4A1118), c, 0.08)!;
    canvas.drawRect(r, Paint()..shader = RadialGradient(center: const Alignment(-0.2, -0.4), radius: 1.2, colors: [Color.lerp(base, Colors.white, 0.1)!, base, Color.lerp(base, Colors.black, 0.6)!], stops: const [0, 0.5, 1]).createShader(r));
    // Leather grain.
    final rnd = math.Random(7);
    final dark = Paint()..color = const Color(0x1A000000), lit = Paint()..color = const Color(0x0DFFFFFF);
    for (var i = 0; i < 900; i++) {
      final o = Offset(rnd.nextDouble() * size.width, rnd.nextDouble() * size.height);
      canvas.drawOval(Rect.fromCenter(center: o, width: 2 + rnd.nextDouble() * 5, height: 1 + rnd.nextDouble() * 2), i.isEven ? dark : lit);
    }
    // The spine.
    final spine = Rect.fromLTWH(0, 0, 26, size.height);
    canvas.drawRect(spine, Paint()..shader = const LinearGradient(colors: [Color(0x99000000), Color(0x22FFFFFF), Color(0x77000000)]).createShader(spine));
    canvas.restore();
    // Stitches and a gold frame.
    final frame = Rect.fromLTRB(38, 16, size.width - 16, size.height - 16);
    canvas.drawRect(
        frame,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = c.withValues(alpha: 0.75));
    final stitch = Paint()
      ..color = c.withValues(alpha: 0.35)
      ..strokeWidth = 1.2;
    final s = frame.deflate(-7);
    for (var x = s.left; x < s.right - 4; x += 10) {
      canvas.drawLine(Offset(x, s.top), Offset(x + 5, s.top), stitch);
      canvas.drawLine(Offset(x, s.bottom), Offset(x + 5, s.bottom), stitch);
    }
    for (var y = s.top; y < s.bottom - 4; y += 10) {
      canvas.drawLine(Offset(s.left, y), Offset(s.left, y + 5), stitch);
      canvas.drawLine(Offset(s.right, y), Offset(s.right, y + 5), stitch);
    }
    final gold = Paint()..shader = LinearGradient(colors: [Color.lerp(c, Colors.white, 0.35)!, c, Color.lerp(c, Colors.black, 0.45)!]).createShader(r);
    for (final (o, dx, dy) in [(Offset(size.width, 0), -1.0, 1.0), (Offset(size.width, size.height), -1.0, -1.0)]) {
      canvas.drawPath(
          Path()
            ..moveTo(o.dx, o.dy)
            ..lineTo(o.dx + 44 * dx, o.dy)
            ..lineTo(o.dx, o.dy + 44 * dy)
            ..close(),
          gold);
    }
  }

  @override
  bool shouldRepaint(_CoverPainter old) => old.c != c;
}

/// One page of pockets.
class _Sheet extends StatelessWidget {
  const _Sheet({required this.child, required this.number, required this.of, required this.left, required this.color});
  final Widget child;
  final int number, of;
  final bool left;
  final Color color;
  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.horizontal(left: Radius.circular(left ? 10 : 2), right: Radius.circular(left ? 2 : 10)),
          border: Border.all(color: const VColor(0xFF39424E)),
          gradient: LinearGradient(
            begin: left ? Alignment.centerRight : Alignment.centerLeft,
            end: left ? Alignment.centerLeft : Alignment.centerRight,
            colors: const [VColor(0xFF0B0E13), VColor(0xFF1D242E), VColor(0xFF181E27)],
            stops: const [0, 0.09, 1],
          ),
        ),
        child: Stack(children: [
          // Binder rings by the spine.
          for (final y in const [0.18, 0.5, 0.82])
            Align(
              alignment: Alignment(left ? 1 : -1, y * 2 - 1),
              child: Container(
                width: 13,
                height: 9,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(5), gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color.lerp(color, VColors.white, 0.4)!, color, Color.lerp(color, VColors.black, 0.5)!])),
              ),
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(left ? 9 : 20, 10, left ? 20 : 9, 24),
            child: child,
          ),
          Positioned(
            left: left ? 12 : null,
            right: left ? null : 12,
            bottom: 6,
            child: Text('$number / $of', style: VText.m(9, color: color.withValues(alpha: 0.8))),
          ),
        ]),
      );
}

class _Pocket extends StatelessWidget {
  const _Pocket({this.child});
  final Widget? child;
  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(color: const VColor(0xFF0C1016), borderRadius: BorderRadius.circular(4), border: Border.all(color: const VColor(0xFF2B333E))),
        child: child == null
            ? null
            : Stack(fit: StackFit.expand, children: [
                Padding(padding: const EdgeInsets.all(2), child: child),
                // The plastic sleeve catches the light.
                const IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [VColor(0x1FFFFFFF), VColor(0x00FFFFFF), VColor(0x00FFFFFF), VColor(0x12FFFFFF)], stops: [0, 0.28, 0.75, 1]),
                    ),
                  ),
                ),
              ]),
      );
}
