// VALOWISH 46.0: chess, checkers, reversi, four in a row, dots and boxes,
// mancala, go and sea battle on the screen.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../games/board_match.dart';
import '../games/boards.dart';
import 'board_page.dart';
import 'theme.dart';

/// A board as large as there is room for, [ratio] wide for every 1 high.
class Fitted extends StatelessWidget {
  const Fitted({super.key, required this.build_, this.ratio = 1, this.most = 860, this.pad = 10});
  final double ratio, most, pad;
  final Widget Function(Size size) build_;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final w = math.min(most, box.maxWidth - pad * 2), h = math.max(60.0, box.maxHeight - pad * 2);
        final s = w / ratio <= h ? Size(w, w / ratio) : Size(h * ratio, h);
        return Center(child: SizedBox.fromSize(size: s, child: build_(s)));
      });
}

/// The frame every board lies in.
BoxDecoration boardFrame(Color wood, {double radius = 10}) => BoxDecoration(
      color: wood,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: Color.lerp(wood, Colors.white, 0.18)!, width: 1.5),
      boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 26, offset: Offset(0, 12))],
    );

/// Squares with something on them.
class GridTable extends StatelessWidget {
  const GridTable({super.key, required this.w, required this.h, required this.size, required this.color, this.on, this.onTap, this.gap = 0, this.flip = false, this.over, this.radius = 0});
  final int w, h;
  final Size size;
  final Color Function(int i) color;
  final Widget? Function(int i, double s)? on;
  final ValueChanged<int>? onTap;
  final double gap, radius;

  /// Seen from the other side.
  final bool flip;

  /// Something over all of it.
  final Widget? over;
  @override
  Widget build(BuildContext context) {
    final cw = (size.width - gap * (w - 1)) / w, ch = (size.height - gap * (h - 1)) / h;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: onTap == null
          ? null
          : (d) {
              final x = (d.localPosition.dx / (cw + gap)).floor().clamp(0, w - 1), y = (d.localPosition.dy / (ch + gap)).floor().clamp(0, h - 1), i = y * w + x;
              onTap!(flip ? w * h - 1 - i : i);
            },
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(child: CustomPaint(painter: _GridPaint([for (var i = 0; i < w * h; i++) color(flip ? w * h - 1 - i : i)], w, gap, radius))),
        if (on != null)
          for (var k = 0; k < w * h; k++)
            if (on!(flip ? w * h - 1 - k : k, cw) case final x?) Positioned(left: k % w * (cw + gap), top: k ~/ w * (ch + gap), width: cw, height: ch, child: IgnorePointer(child: x)),
        if (over != null) Positioned.fill(child: IgnorePointer(child: over)),
      ]),
    );
  }
}

class _GridPaint extends CustomPainter {
  _GridPaint(this.colors, this.w, this.gap, this.radius);
  final List<Color> colors;
  final int w;
  final double gap, radius;
  @override
  void paint(Canvas c, Size s) {
    final h = colors.length ~/ w, cw = (s.width - gap * (w - 1)) / w, ch = (s.height - gap * (h - 1)) / h, p = Paint();
    for (final (i, x) in colors.indexed) {
      if (x.a == 0) continue;
      final r = Rect.fromLTWH(i % w * (cw + gap), i ~/ w * (ch + gap), cw + (gap == 0 ? 0.4 : 0), ch + (gap == 0 ? 0.4 : 0));
      radius == 0 ? c.drawRect(r, p..color = x) : c.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(radius)), p..color = x);
    }
  }

  @override
  bool shouldRepaint(_GridPaint o) => true;
}

/// Comes from somewhere else on the board, [by] squares away.
class MovedIn extends StatelessWidget {
  const MovedIn({super.key, required this.by, required this.child, this.size = 40, this.ms = 260});
  final Offset by;
  final double size;
  final int ms;
  final Widget child;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 1, end: 0),
        duration: Duration(milliseconds: ms),
        curve: Curves.easeOutCubic,
        builder: (_, v, c) => Transform.translate(offset: by * size * v, child: c),
        child: child,
      );
}

/// Something that pops up once.
class PopIn extends StatelessWidget {
  const PopIn({super.key, required this.child, this.ms = 240});
  final Widget child;
  final int ms;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(tween: Tween(begin: 0.4, end: 1), duration: Duration(milliseconds: ms), curve: Curves.easeOutBack, builder: (_, v, c) => Transform.scale(scale: v, child: c), child: child);
}

/// A round stone, disc or checker with light from above.
class Stone extends StatelessWidget {
  const Stone(this.color, {super.key, this.part = 0.82, this.ring = false, this.child, this.glow = false});
  final Color color;
  final double part;
  final bool ring, glow;
  final Widget? child;
  @override
  Widget build(BuildContext context) => Center(
        child: FractionallySizedBox(
          widthFactor: part,
          heightFactor: part,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(center: const Alignment(-0.35, -0.45), radius: 1.05, colors: [Color.lerp(color, Colors.white, 0.45)!, color, Color.lerp(color, Colors.black, 0.45)!], stops: const [0, 0.45, 1]),
              boxShadow: [const BoxShadow(color: Color(0x80000000), blurRadius: 5, offset: Offset(0, 2.5)), if (glow) const BoxShadow(color: VColors.gold, blurRadius: 12, spreadRadius: 1)],
            ),
            child: ring
                ? Center(
                    child: FractionallySizedBox(
                      widthFactor: 0.66,
                      heightFactor: 0.66,
                      child: DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Color.lerp(color, Colors.black, 0.35)!, width: 2)), child: child == null ? null : Center(child: child)),
                    ),
                  )
                : child == null
                    ? null
                    : Center(child: child),
          ),
        ),
      );
}

/// A dot or ring where a piece can go.
class GoHere extends StatelessWidget {
  const GoHere({super.key, this.take = false, this.color = const Color(0xFF2FBF71)});
  final bool take;
  final Color color;
  @override
  Widget build(BuildContext context) => Center(
        child: FractionallySizedBox(
          widthFactor: take ? 0.92 : 0.3,
          heightFactor: take ? 0.92 : 0.3,
          child: DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, color: take ? null : color.withValues(alpha: 0.85), border: take ? Border.all(color: color, width: 3.5) : null)),
        ),
      );
}

// ---------------------------------------------------------------- chess

const _shapes = [
  'M50 14 C60 14 67 21 67 31 C67 37 64 42 60 45 L67 49 L67 54 L58 54 C59 64 63 71 70 76 L72 83 L28 83 L30 76 C37 71 41 64 42 54 L33 54 L33 49 L40 45 C36 42 33 37 33 31 C33 21 40 14 50 14 Z M24 86 L76 86 L76 93 L24 93 Z',
  'M39 7 L46 17 C64 19 77 34 77 58 C77 68 75 76 73 83 L32 83 C32 70 38 63 46 56 C50 52.5 52 49 52 45 C47 50 41 51 35 52 C32 55 29 59 25 59 C20 59 16 55 16 50 C16 45 20 41 23 36 C25 32 26 27 30 22 C33 18.5 36 17 37 15 Z M35.5 29 C33.3 29 31.5 30.6 31.5 32.6 C31.5 34.6 33.3 36.2 35.5 36.2 C37.7 36.2 39.5 34.6 39.5 32.6 C39.5 30.6 37.7 29 35.5 29 Z M26 86 L79 86 L79 93 L26 93 Z',
  'M50 6 C53.5 6 56 8.6 56 12 C56 14 55 15.8 53.6 16.8 C62 22 69 31 69 41 C69 48 66 53 62 56 L62 61 L57 61 C58 68 62 73 68 76 L71 83 L29 83 L32 76 C38 73 42 68 43 61 L38 61 L38 56 C34 53 31 48 31 41 C31 31 38 22 46.4 16.8 C45 15.8 44 14 44 12 C44 8.6 46.5 6 50 6 Z M56 25 L46 41 L50.5 43.5 L60 28.5 C58.8 27.2 57.5 26 56 25 Z M24 86 L76 86 L76 93 L24 93 Z',
  'M26 12 L37 12 L37 20 L44.5 20 L44.5 12 L55.5 12 L55.5 20 L63 20 L63 12 L74 12 L74 31 L66 38 L68 70 L74 77 L74 83 L26 83 L26 77 L32 70 L34 38 L26 31 Z M21 86 L79 86 L79 93 L21 93 Z',
  'M50 8 C53.6 8 56.4 10.8 56.4 14.4 C56.4 16.8 55.2 18.8 53.2 20 L62 40 L74 24.5 C72.6 23.4 71.8 21.8 71.8 19.8 C71.8 16.4 74.5 13.8 77.9 13.8 C81.3 13.8 84 16.4 84 19.8 C84 23.1 81.4 25.7 78.2 25.8 L70 60 L68 66 L32 66 L30 60 L21.8 25.8 C18.6 25.7 16 23.1 16 19.8 C16 16.4 18.7 13.8 22.1 13.8 C25.5 13.8 28.2 16.4 28.2 19.8 C28.2 21.8 27.4 23.4 26 24.5 L38 40 L46.8 20 C44.8 18.8 43.6 16.8 43.6 14.4 C43.6 10.8 46.4 8 50 8 Z M31 69 L69 69 L69 74 L74 83 L26 83 L31 74 Z M21 86 L79 86 L79 93 L21 93 Z',
  'M46.5 4 L53.5 4 L53.5 10 L60 10 L60 17 L53.5 17 L53.5 24 C58 25 60.5 28 61.5 32 C68 28.5 78 30 81.5 38 C85 46 79 56 70 64 L68 67 L32 67 L30 64 C21 56 15 46 18.5 38 C22 30 32 28.5 38.5 32 C39.5 28 42 25 46.5 24 L46.5 17 L40 17 L40 10 L46.5 10 Z M31 70 L69 70 L69 75 L74 83 L26 83 L31 75 Z M21 86 L79 86 L79 93 L21 93 Z',
];
final _paths = [for (final s in _shapes) _path(s)];

/// A drawing in M, L, C and Z on 100 by 100.
Path _path(String s) {
  final t = s.split(' '), p = Path()..fillType = PathFillType.evenOdd;
  var i = 0, op = 'M';
  double n() => double.parse(t[i++]);
  while (i < t.length) {
    if (RegExp('^[MLCZ]').hasMatch(t[i])) {
      op = t[i][0];
      if (op == 'Z') {
        p.close();
        i++;
        continue;
      }
      t[i] = t[i].substring(1);
    }
    switch (op) {
      case 'M':
        p.moveTo(n(), n());
      case 'L':
        p.lineTo(n(), n());
      default:
        p.cubicTo(n(), n(), n(), n(), n(), n());
    }
  }
  return p;
}

/// A chess piece: 1 to 6, and 8 more for black.
class ChessPiece extends StatelessWidget {
  const ChessPiece(this.p, {super.key});
  final int p;
  @override
  Widget build(BuildContext context) => CustomPaint(painter: _PiecePaint(p), size: Size.infinite);
}

class _PiecePaint extends CustomPainter {
  _PiecePaint(this.p);
  final int p;
  @override
  void paint(Canvas c, Size s) {
    final black = p >= 8, path = _paths[(p & 7) - 1];
    c.save();
    c.translate(s.width * 0.04, s.height * 0.02);
    c.scale(s.width * 0.92 / 100, s.height * 0.92 / 100);
    c.drawPath(path.shift(const Offset(1.5, 4)), Paint()
      ..color = const Color(0x66000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5));
    c.drawPath(path, Paint()..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: black ? const [Color(0xFF4A5160), Color(0xFF14171D)] : const [Color(0xFFFFFFFF), Color(0xFFD9CDB8)]).createShader(const Rect.fromLTWH(0, 0, 100, 100)));
    c.drawPath(path, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeJoin = StrokeJoin.round
      ..color = black ? const Color(0xFFE8E0D0) : const Color(0xFF1B1E24));
    c.restore();
  }

  @override
  bool shouldRepaint(_PiecePaint o) => o.p != p;
}

class ChessView extends StatefulWidget {
  const ChessView(this.t, {super.key});
  final BoardTable t;
  @override
  State<ChessView> createState() => _ChessViewState();
}

class _ChessViewState extends State<ChessView> {
  int picked = -1;
  Chess get g => widget.t.g! as Chess;
  int get me => widget.t.me;

  Future<void> _tap(int i) async {
    final t = widget.t;
    if (!t.myTurn) return;
    final to = g.legal().where((m) => m & 63 == picked && m >> 6 & 63 == i).toList();
    if (to.isNotEmpty) {
      var m = to.first;
      if (to.length > 1) {
        final k = await showDialog<int>(
          context: context,
          builder: (c) => Dialog(
            backgroundColor: VColors.panel,
            shape: cutShape(cut: 14, side: const BorderSide(color: VColors.gold)),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('Your pawn becomes', style: VText.d(22, weight: FontWeight.w900)),
                const SizedBox(height: 12),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  for (final q in const [5, 4, 3, 2]) Padding(padding: const EdgeInsets.all(4), child: Material(color: const Color(0xFF6E8B5B), child: InkWell(onTap: () => Navigator.pop(c, q), child: SizedBox(width: 58, height: 58, child: ChessPiece(q + me * 8))))),
                ]),
              ]),
            ),
          ),
        );
        if (k == null || !mounted) return;
        m = to.firstWhere((x) => x >> 12 == k);
      }
      setState(() => picked = -1);
      t.play(Chess.text(m));
      return;
    }
    final p = g.at[i];
    setState(() => picked = p != 0 && (p >= 8 ? 1 : 0) == me && picked != i ? i : -1);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t, l = t.myTurn && picked >= 0 ? {for (final m in g.legal()) if (m & 63 == picked) m >> 6 & 63} : const <int>{};
    final check = !g.over && g.check() ? g.at.indexOf(6 + g.turn * 8) : -1, flip = me == 1;
    // What each side took.
    Widget taken(int s) {
      final left = List.filled(7, 0);
      for (final p in g.at) {
        if (p != 0 && (p >= 8 ? 1 : 0) == 1 - s) left[p & 7]++;
      }
      const full = [0, 8, 2, 2, 2, 1, 1];
      return SizedBox(
        height: 24,
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (final k in const [5, 4, 3, 2, 1]) for (var i = left[k]; i < full[k]; i++) SizedBox(width: k == 1 ? 15 : 20, height: 22, child: ChessPiece(k + (1 - s) * 8)),
        ]),
      );
    }

    return Column(children: [
      TableNote(t, mine: picked < 0 ? 'Your turn: pick a piece' : 'Where to?'),
      taken(1 - me),
      Expanded(
        child: Fitted(
          most: 760,
          build_: (s) => Container(
            padding: const EdgeInsets.all(7),
            decoration: boardFrame(const Color(0xFF3A2A1E)),
            child: LayoutBuilder(
              builder: (_, b) => GridTable(
                w: 8,
                h: 8,
                size: b.biggest,
                flip: flip,
                onTap: _tap,
                color: (i) {
                  final light = (i % 8 + i ~/ 8).isEven, base = light ? const Color(0xFFE9D9B8) : const Color(0xFF9C6B45);
                  if (i == check) return const Color(0xFFE0483E);
                  if (i == picked) return const Color(0xFFD9B84A);
                  if (i == g.last || i == g.from) return Color.lerp(base, const Color(0xFFD9B84A), 0.5)!;
                  return base;
                },
                on: (i, q) {
                  final p = g.at[i];
                  final piece = p == 0
                      ? null
                      : i == g.last && g.from >= 0
                          ? MovedIn(key: ValueKey('m${t.log.length}'), size: q, by: Offset((g.from % 8 - i % 8) * (flip ? -1.0 : 1.0), (g.from ~/ 8 - i ~/ 8) * (flip ? -1.0 : 1.0)), child: ChessPiece(p))
                          : ChessPiece(p);
                  if (!l.contains(i)) return piece;
                  return Stack(fit: StackFit.expand, children: [if (piece != null) piece, GoHere(take: p != 0, color: const Color(0xFF1E8F55))]);
                },
              ),
            ),
          ),
        ),
      ),
      taken(me),
      const SizedBox(height: 8),
    ]);
  }
}

// ---------------------------------------------------------------- checkers

class CheckersView extends StatefulWidget {
  const CheckersView(this.t, {super.key});
  final BoardTable t;
  @override
  State<CheckersView> createState() => _CheckersViewState();
}

class _CheckersViewState extends State<CheckersView> {
  /// The squares of the move so far.
  List<int> path = [];

  @override
  Widget build(BuildContext context) {
    final t = widget.t, g = t.g! as Checkers, flip = t.me == 1;
    final l = t.myTurn ? [for (final m in g.moves(t.me)) [for (final x in m.split('-')) int.parse(x)]] : const <List<int>>[];
    bool fits(List<int> m, List<int> p) => m.length >= p.length && [for (var i = 0; i < p.length; i++) m[i] == p[i]].every((x) => x);
    if (!l.any((m) => fits(m, path))) path = [];
    final next = path.isEmpty ? const <int>{} : {for (final m in l) if (fits(m, path) && m.length > path.length) m[path.length]};
    final can = {for (final m in l) m.first}, must = l.isNotEmpty && (l.first[1] - l.first[0]).abs() > 9;
    void tap(int i) {
      if (!t.myTurn) return;
      if (next.contains(i)) {
        final p = [...path, i], done = l.where((m) => fits(m, p)).toList();
        if (done.every((m) => m.length == p.length)) {
          setState(() => path = []);
          t.play(p.join('-'));
        } else {
          setState(() => path = p);
        }
        return;
      }
      setState(() => path = can.contains(i) && (path.isEmpty || path.first != i) ? [i] : []);
    }

    return Column(children: [
      TableNote(t, mine: path.length > 1 ? 'Keep jumping' : must ? 'You have to take a piece' : 'Your turn'),
      Expanded(
        child: Fitted(
          most: 740,
          build_: (s) => Container(
            padding: const EdgeInsets.all(8),
            decoration: boardFrame(const Color(0xFF2A1D18)),
            child: LayoutBuilder(
              builder: (_, b) => GridTable(
                w: 8,
                h: 8,
                size: b.biggest,
                flip: flip,
                onTap: tap,
                color: (i) => (i % 8 + i ~/ 8).isEven ? const Color(0xFFE4D2AE) : path.contains(i) ? const Color(0xFF8A7A35) : g.path.contains(i) ? const Color(0xFF6A5330) : const Color(0xFF5A3A28),
                on: (i, q) {
                  if (next.contains(i)) return const GoHere();
                  // While jumping, the piece is drawn where it is now.
                  final p = path.length > 1 && i == path.last ? g.at[path.first] : path.length > 1 && i == path.first ? 0 : g.at[i];
                  if (p == 0) return null;
                  final c = p.isOdd ? const Color(0xFFD93A3A) : const Color(0xFF2B2F38);
                  final piece = Stone(c, ring: true, glow: can.contains(i) && (path.isEmpty || path.first == i), child: p > 2 ? Icon(Icons.workspace_premium, size: q * 0.42, color: VColors.gold) : null);
                  return i == g.last && g.path.length > 1 ? MovedIn(key: ValueKey('m${t.log.length}'), size: q, by: Offset((g.path[g.path.length - 2] % 8 - i % 8) * (flip ? -1.0 : 1.0), (g.path[g.path.length - 2] ~/ 8 - i ~/ 8) * (flip ? -1.0 : 1.0)), child: piece) : piece;
                },
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 8),
    ]);
  }
}

// ---------------------------------------------------------------- reversi

class ReversiView extends StatelessWidget {
  const ReversiView(this.t, {super.key});
  final BoardTable t;
  @override
  Widget build(BuildContext context) {
    final g = t.g! as Reversi, can = t.myTurn ? g.moves(t.me).map(int.parse).toSet() : const <int>{};
    return Column(children: [
      TableNote(t, mine: 'Your turn, you are ${t.me == 0 ? 'black' : 'white'}'),
      Expanded(
        child: Fitted(
          most: 740,
          build_: (s) => Container(
            padding: const EdgeInsets.all(8),
            decoration: boardFrame(const Color(0xFF10251B)),
            child: LayoutBuilder(
              builder: (_, b) => GridTable(
                w: 8,
                h: 8,
                gap: 2,
                size: b.biggest,
                onTap: (i) => can.contains(i) ? t.play('$i') : null,
                color: (i) => i == g.last ? const Color(0xFF2E9A66) : const Color(0xFF1F7A50),
                on: (i, q) => g.at[i] == 0
                    ? (can.contains(i) ? GoHere(color: t.me == 0 ? const Color(0xFF0C1410) : Colors.white) : null)
                    : TweenAnimationBuilder<double>(
                        key: ValueKey('$i ${g.at[i]}'),
                        tween: Tween(begin: -1, end: 1),
                        duration: const Duration(milliseconds: 380),
                        builder: (_, v, __) => Transform.scale(scaleX: v.abs().clamp(0.05, 1.0), child: Stone((v < 0) == (g.at[i] == 1) ? const Color(0xFFF1F1F1) : const Color(0xFF1A1D22), part: 0.84)),
                      ),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 8),
    ]);
  }
}

// ---------------------------------------------------------------- four in a row

class FourView extends StatefulWidget {
  const FourView(this.t, {super.key});
  final BoardTable t;
  @override
  State<FourView> createState() => _FourViewState();
}

class _FourViewState extends State<FourView> {
  int over = -1;
  @override
  Widget build(BuildContext context) {
    final t = widget.t, g = t.g! as FourInARow, mine = t.myTurn;
    return Column(children: [
      TableNote(t, mine: 'Your turn: pick a column'),
      Expanded(
        child: Fitted(
          ratio: 7 / 7,
          most: 700,
          build_: (s) {
            final q = s.width / 7;
            return MouseRegion(
              onHover: (e) {
                final x = (e.localPosition.dx / q).floor().clamp(0, 6);
                if (x != over) setState(() => over = x);
              },
              onExit: (_) => setState(() => over = -1),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) => mine ? t.play('${(d.localPosition.dx / q).floor().clamp(0, 6)}') : null,
                child: Stack(children: [
                  if (mine && over >= 0) Positioned(left: over * q, top: 0, width: q, height: q, child: Stone(seatColor(t.me))),
                  for (var i = 0; i < 42; i++)
                    if (g.at[i] != 0)
                      Positioned(
                        left: i % 7 * q,
                        top: q + i ~/ 7 * q,
                        width: q,
                        height: q,
                        child: TweenAnimationBuilder<double>(
                          key: ValueKey('d$i'),
                          tween: Tween(begin: i == g.last ? 1 : 0, end: 0),
                          duration: Duration(milliseconds: 160 + i ~/ 7 * 70),
                          curve: Curves.easeInQuad,
                          builder: (_, v, c) => Transform.translate(offset: Offset(0, -(i ~/ 7 + 1) * q * v), child: c),
                          child: Stone(seatColor(g.at[i] - 1), ring: true, part: 0.86, glow: g.win.contains(i)),
                        ),
                      ),
                  Positioned(left: 0, right: 0, top: q, bottom: 0, child: IgnorePointer(child: CustomPaint(painter: _FourPaint(g.win)))),
                ]),
              ),
            );
          },
        ),
      ),
      const SizedBox(height: 8),
    ]);
  }
}

/// The blue front with its holes.
class _FourPaint extends CustomPainter {
  _FourPaint(this.win);
  final List<int> win;
  @override
  void paint(Canvas c, Size s) {
    final q = s.width / 7, p = Path()..fillType = PathFillType.evenOdd;
    p.addRRect(RRect.fromRectAndRadius(Offset.zero & s, Radius.circular(q * 0.22)));
    for (var i = 0; i < 42; i++) {
      p.addOval(Rect.fromCircle(center: Offset((i % 7 + 0.5) * q, (i ~/ 7 + 0.5) * q), radius: q * 0.38));
    }
    c.drawPath(p, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF2F6BE0), Color(0xFF173A86)]).createShader(Offset.zero & s));
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = q * 0.05;
    for (var i = 0; i < 42; i++) {
      c.drawCircle(Offset((i % 7 + 0.5) * q, (i ~/ 7 + 0.5) * q), q * 0.4, ring..color = win.contains(i) ? VColors.gold : const Color(0x66091A40));
    }
  }

  @override
  bool shouldRepaint(_FourPaint o) => o.win != win;
}

// ---------------------------------------------------------------- dots and boxes

class BoxesView extends StatelessWidget {
  const BoxesView(this.t, {super.key});
  final BoardTable t;
  @override
  Widget build(BuildContext context) {
    final g = t.g! as DotsBoxes, n = g.n;
    return Column(children: [
      TableNote(t, mine: 'Your turn: draw a line'),
      Expanded(
        child: Fitted(
          most: 700,
          pad: 16,
          build_: (s) {
            final m = s.width * 0.05, q = (s.width - m * 2) / n;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) {
                if (!t.myTurn) return;
                // The nearest line that is still free.
                final p = Offset((d.localPosition.dx - m) / q, (d.localPosition.dy - m) / q);
                var best = '', top = 0.45;
                for (var i = 0; i < g.hs.length; i++) {
                  final dist = (Offset(i % n + 0.5, (i ~/ n).toDouble()) - p), e = math.max(0.0, dist.dx.abs() - 0.5) + dist.dy.abs();
                  if (g.hs[i] < 0 && e < top) (best, top) = ('h$i', e);
                  final v = (Offset((i % (n + 1)).toDouble(), i ~/ (n + 1) + 0.5) - p), f = math.max(0.0, v.dy.abs() - 0.5) + v.dx.abs();
                  if (g.vs[i] < 0 && f < top) (best, top) = ('v$i', f);
                }
                if (best.isNotEmpty) t.play(best);
              },
              child: CustomPaint(size: s, painter: _BoxesPaint(g, m, t.log.length)),
            );
          },
        ),
      ),
      const SizedBox(height: 8),
    ]);
  }
}

class _BoxesPaint extends CustomPainter {
  _BoxesPaint(this.g, this.m, this.at);
  final DotsBoxes g;
  final double m;
  final int at;
  @override
  void paint(Canvas c, Size s) {
    final n = g.n, q = (s.width - m * 2) / n;
    Offset o(num x, num y) => Offset(m + x * q, m + y * q);
    for (final (i, b) in g.box.indexed) {
      if (b < 0) continue;
      final r = Rect.fromPoints(o(i % n, i ~/ n), o(i % n + 1, i ~/ n + 1)).deflate(q * 0.06);
      c.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(q * 0.1)), Paint()..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [seatColor(b).withValues(alpha: 0.75), seatColor(b).withValues(alpha: 0.35)]).createShader(r));
    }
    final p = Paint()..strokeCap = StrokeCap.round;
    void line(Offset a, Offset b, int who, bool last) => c.drawLine(a, b, p
      ..strokeWidth = who < 0 ? 2 : math.max(5, q * 0.1)
      ..color = who < 0 ? VColors.lineHi.withValues(alpha: 0.7) : last ? VColors.white : seatColor(who));
    for (final (i, w) in g.hs.indexed) {
      line(o(i % n, i ~/ n), o(i % n + 1, i ~/ n), w, g.last == 'h$i');
    }
    for (final (i, w) in g.vs.indexed) {
      line(o(i % (n + 1), i ~/ (n + 1)), o(i % (n + 1), i ~/ (n + 1) + 1), w, g.last == 'v$i');
    }
    for (var i = 0; i < (n + 1) * (n + 1); i++) {
      c.drawCircle(o(i % (n + 1), i ~/ (n + 1)), math.max(5, q * 0.085), Paint()..color = VColors.text);
    }
  }

  @override
  bool shouldRepaint(_BoxesPaint o) => o.at != at || o.m != m;
}

// ---------------------------------------------------------------- mancala

class MancalaView extends StatelessWidget {
  const MancalaView(this.t, {super.key});
  final BoardTable t;
  static const _gems = [Color(0xFF4FC3F7), Color(0xFFFF8A65), Color(0xFFAED581), Color(0xFFFFD54F), Color(0xFFBA68C8), Color(0xFFF06292)];

  @override
  Widget build(BuildContext context) {
    final g = t.g! as Mancala, me = t.me < 0 ? 0 : t.me;
    return Column(children: [
      TableNote(t, mine: 'Your turn: pick one of your pits'),
      Expanded(
        child: LayoutBuilder(builder: (context, room) {
          // A phone held upright gets the board on its end.
          final tall = room.maxHeight > room.maxWidth * 1.15;
          Widget pit(int i, {bool store = false}) {
            final n = g.at[i], can = t.myTurn && !store && i ~/ 7 == me && n > 0, seat = i ~/ 7;
            return GestureDetector(
              onTap: can ? () => t.play('${i % 7}') : null,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                margin: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(200),
                  gradient: const RadialGradient(center: Alignment(0, 0.3), radius: 0.9, colors: [Color(0xFF6B4528), Color(0xFF2C1A0F)]),
                  border: Border.all(color: i == g.last ? VColors.gold : can ? seatColor(seat) : const Color(0xFF8A5E3B), width: can || i == g.last ? 2.6 : 1.4),
                ),
                child: Stack(children: [
                  Positioned.fill(child: CustomPaint(painter: _SeedPaint(n, i))),
                  Align(
                    alignment: store ? Alignment.topCenter : Alignment.bottomCenter,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                        decoration: BoxDecoration(color: const Color(0xCC140C07), borderRadius: BorderRadius.circular(20)),
                        child: Text('$n', style: VText.d(store ? 24 : 18, weight: FontWeight.w900, color: store ? VColors.gold : Colors.white)),
                      ),
                    ),
                  ),
                ]),
              ),
            );
          }

          final o = 1 - me, far = [for (var k = 5; k >= 0; k--) pit(o * 7 + k)], near = [for (var k = 0; k < 6; k++) pit(me * 7 + k)];
          final size = tall ? Size(math.min(room.maxWidth - 24, 360), math.min(room.maxHeight - 12, 680)) : Size(math.min(room.maxWidth - 24, 980), math.min(room.maxHeight - 12, 330));
          return Center(
            child: Container(
              width: size.width,
              height: size.height,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(46),
                gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFA9734A), Color(0xFF6E4427)]),
                border: Border.all(color: const Color(0xFFC79363), width: 1.6),
                boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 26, offset: Offset(0, 12))],
              ),
              child: tall
                  ? Column(children: [
                      SizedBox(height: size.height * 0.13, width: double.infinity, child: pit(o * 7 + 6, store: true)),
                      Expanded(child: Row(children: [Expanded(child: Column(children: [for (final x in far) Expanded(child: SizedBox(width: double.infinity, child: x))])), Expanded(child: Column(children: [for (final x in near) Expanded(child: SizedBox(width: double.infinity, child: x))]))])),
                      SizedBox(height: size.height * 0.13, width: double.infinity, child: pit(me * 7 + 6, store: true)),
                    ])
                  : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      SizedBox(width: size.width * 0.12, child: pit(o * 7 + 6, store: true)),
                      Expanded(child: Column(children: [Expanded(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final x in far) Expanded(child: x)])), Expanded(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final x in near) Expanded(child: x)]))])),
                      SizedBox(width: size.width * 0.12, child: pit(me * 7 + 6, store: true)),
                    ]),
            ),
          );
        }),
      ),
      const SizedBox(height: 10),
    ]);
  }
}

class _SeedPaint extends CustomPainter {
  _SeedPaint(this.n, this.pit);
  final int n, pit;
  @override
  void paint(Canvas c, Size s) {
    final r = math.Random(pit * 31 + 5), q = math.min(s.width, s.height), d = math.max(4.5, q * 0.09);
    for (var i = 0; i < n; i++) {
      // Each stone keeps its own place.
      final a = i * 2.39996 + pit, k = math.sqrt((i + 0.6) / math.max(7, n)) * 0.33;
      final p = Offset(s.width / 2 + math.cos(a) * k * s.width, s.height * 0.46 + math.sin(a) * k * s.height), col = MancalaView._gems[r.nextInt(6)];
      c.drawCircle(p + const Offset(0, 2), d, Paint()..color = const Color(0x77000000));
      c.drawCircle(p, d, Paint()..shader = RadialGradient(center: const Alignment(-0.4, -0.5), colors: [Color.lerp(col, Colors.white, 0.6)!, col, Color.lerp(col, Colors.black, 0.4)!]).createShader(Rect.fromCircle(center: p, radius: d)));
    }
  }

  @override
  bool shouldRepaint(_SeedPaint o) => o.n != n;
}

// ---------------------------------------------------------------- go

class GoView extends StatefulWidget {
  const GoView(this.t, {super.key});
  final BoardTable t;
  @override
  State<GoView> createState() => _GoViewState();
}

class _GoViewState extends State<GoView> {
  int hover = -1;
  @override
  Widget build(BuildContext context) {
    final t = widget.t, g = t.g! as GoGame, n = g.w, land = g.over || g.passes > 0 ? g.land() : null;
    return Column(children: [
      TableNote(t, mine: 'Your turn, you are ${t.me == 0 ? 'black' : 'white'}'),
      Expanded(
        child: Fitted(
          most: 740,
          build_: (s) {
            final q = s.width / n;
            int at(Offset p) => (p.dy / q).floor().clamp(0, n - 1) * n + (p.dx / q).floor().clamp(0, n - 1);
            return MouseRegion(
              onHover: (e) {
                final i = at(e.localPosition);
                if (i != hover) setState(() => hover = i);
              },
              onExit: (_) => setState(() => hover = -1),
              child: GestureDetector(
                onTapUp: (d) => t.myTurn ? t.play('${at(d.localPosition)}') : null,
                child: Container(
                  decoration: boardFrame(const Color(0xFFD9A860)),
                  child: CustomPaint(painter: _GoPaint(g, t.myTurn ? hover : -1, t.me, land, t.log.length)),
                ),
              ),
            );
          },
        ),
      ),
      TableActions([tableButton('Pass', t.myTurn ? () => t.play('pass') : null, main: false, icon: Icons.skip_next), Text('Taken: ${g.taken[0]} by black, ${g.taken[1]} by white', style: VText.b(13.5, color: VColors.white70))]),
    ]);
  }
}

class _GoPaint extends CustomPainter {
  _GoPaint(this.g, this.hover, this.me, this.land, this.at);
  final GoGame g;
  final int hover, me, at;
  final List<int>? land;
  @override
  void paint(Canvas c, Size s) {
    final n = g.w, q = s.width / n, p = Paint()
      ..color = const Color(0xFF5B3D17)
      ..strokeWidth = 1.3;
    Offset o(int i) => Offset((i % n + 0.5) * q, (i ~/ n + 0.5) * q);
    for (var i = 0; i < n; i++) {
      c.drawLine(o(i * n), o(i * n + n - 1), p);
      c.drawLine(o(i), o(n * n - n + i), p);
    }
    for (final (x, y) in const [(2, 2), (6, 2), (4, 4), (2, 6), (6, 6)]) {
      c.drawCircle(o(y * n + x), q * 0.075, p);
    }
    void stone(int i, int who, double a) {
      final m = o(i), r = q * 0.46, col = who == 0 ? const Color(0xFF17191E) : const Color(0xFFF2EFE8);
      if (a == 1) c.drawCircle(m + Offset(0, q * 0.05), r, Paint()..color = const Color(0x66000000));
      c.drawCircle(m, r, Paint()..shader = RadialGradient(center: const Alignment(-0.4, -0.5), radius: 1, colors: [Color.lerp(col, Colors.white, who == 0 ? 0.4 : 1)!.withValues(alpha: a), col.withValues(alpha: a), Color.lerp(col, Colors.black, 0.25)!.withValues(alpha: a)]).createShader(Rect.fromCircle(center: m, radius: r)));
    }

    for (var i = 0; i < n * n; i++) {
      if (g.at[i] != 0) stone(i, g.at[i] - 1, 1);
      if (land != null && g.at[i] == 0 && land![i] >= 0) c.drawRect(Rect.fromCenter(center: o(i), width: q * 0.26, height: q * 0.26), Paint()..color = land![i] == 0 ? const Color(0xFF17191E) : const Color(0xFFF2EFE8));
    }
    if (hover >= 0 && g.at[hover] == 0) stone(hover, me, 0.45);
    if (g.last >= 0 && g.at[g.last] != 0) {
      c.drawCircle(o(g.last), q * 0.16, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = g.at[g.last] == 1 ? Colors.white : Colors.black);
    }
  }

  @override
  bool shouldRepaint(_GoPaint o) => true;
}

// ---------------------------------------------------------------- sea battle

class SeaView extends StatelessWidget {
  const SeaView(this.t, {super.key});
  final BoardTable t;

  Widget _sea(SeaBattle g, int whose, Size s, {bool tap = false}) {
    final foe = whose != t.me, shots = g.shots[1 - whose];
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: boardFrame(const Color(0xFF0B2A3E)),
      child: LayoutBuilder(
        builder: (_, b) => GridTable(
          w: 10,
          h: 10,
          gap: 1.5,
          radius: 3,
          size: b.biggest,
          onTap: tap ? (i) => t.play('$i') : null,
          color: (i) => i == g.last && shots.contains(i) ? const Color(0xFF3E7FA3) : (i % 10 + i ~/ 10).isEven ? const Color(0xFF17496A) : const Color(0xFF144161),
          on: (i, q) {
            final hit = shots.contains(i);
            if (!hit) return null;
            return g.hit(whose, i)
                ? PopIn(key: ValueKey('h$whose$i'), child: Icon(Icons.local_fire_department, size: q * 0.86, color: const Color(0xFFFF7A3D)))
                : PopIn(key: ValueKey('h$whose$i'), child: Center(child: Container(width: q * 0.34, height: q * 0.34, decoration: const BoxDecoration(color: Color(0xCCE6F3FA), shape: BoxShape.circle))));
          },
          over: CustomPaint(painter: _ShipPaint(g, whose, all: !foe || g.over, at: t.log.length)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final g = t.g! as SeaBattle, me = t.me, laying = !(g.ok[0] && g.ok[1]), mine = t.myTurn;
    final wide = MediaQuery.sizeOf(context).width > 820;
    Widget name(String x, int s) => Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('$x, ${g.left(s)} ships left', style: VText.b(14, weight: FontWeight.w800, color: seatColor(s))));
    if (laying) {
      return Column(children: [
        TableNote(t, text: g.ok[me] ? 'Waiting for the other fleet' : 'Your fleet'),
        Expanded(child: Fitted(most: 560, build_: (s) => _sea(g, me, s))),
        TableActions([
          if (!g.ok[me]) ...[
            tableButton('Shuffle', () => t.play('new'), main: false, icon: Icons.shuffle),
            tableButton('I\'m ready', () => t.play('ok'), icon: Icons.check),
          ],
        ]),
      ]);
    }
    final there = Column(children: [name('Their sea', 1 - me), Expanded(child: Fitted(most: 620, pad: 4, build_: (s) => _sea(g, 1 - me, s, tap: mine)))]);
    final here = Column(children: [name('Your sea', me), Expanded(child: Fitted(most: 620, pad: 4, build_: (s) => _sea(g, me, s)))]);
    return Column(children: [
      TableNote(t, mine: 'Your turn: shoot at their sea'),
      Expanded(child: wide ? Row(children: [Expanded(child: there), Expanded(child: here)]) : Column(children: [Expanded(flex: 3, child: there), Expanded(flex: 2, child: here)])),
      const SizedBox(height: 10),
    ]);
  }
}

class _ShipPaint extends CustomPainter {
  _ShipPaint(this.g, this.whose, {required this.all, required this.at});
  final SeaBattle g;
  final int whose, at;
  final bool all;
  @override
  void paint(Canvas c, Size s) {
    final q = (s.width - 1.5 * 9) / 10;
    for (final ship in g.ships[whose]) {
      final gone = g.sunk(whose, ship);
      if (!all && !gone) continue;
      Rect r(int i) => Rect.fromLTWH(i % 10 * (q + 1.5), i ~/ 10 * (q + 1.5), q, q);
      final box = r(ship.first).expandToInclude(r(ship.last)).deflate(q * 0.1), across = box.width > box.height;
      final hull = RRect.fromRectAndCorners(box, topLeft: Radius.circular(q * 0.45), bottomLeft: Radius.circular(across ? q * 0.45 : q * 0.2), topRight: Radius.circular(across ? q * 0.2 : q * 0.45), bottomRight: Radius.circular(q * 0.2));
      final a = gone ? 0.45 : 0.95;
      c.drawRRect(hull, Paint()..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [const Color(0xFFB4BEC9).withValues(alpha: a), const Color(0xFF5D6875).withValues(alpha: a)]).createShader(box));
      c.drawRRect(hull, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = gone ? const Color(0xFFFF4655) : const Color(0xFF26303A));
      for (final i in ship.skip(1).take(ship.length - 2)) {
        c.drawCircle(r(i).center, q * 0.16, Paint()..color = const Color(0xFF36404B).withValues(alpha: a));
      }
    }
  }

  @override
  bool shouldRepaint(_ShipPaint o) => true;
}
