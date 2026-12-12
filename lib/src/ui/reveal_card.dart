// Click to reveal: store cards start face down and turn over when tapped, like
// the game's Night Market (a lift, a half turn, a flash in the tier colour).
// Used by the Daily Store and the Night Market; each store has its own switch
// on the Store Experience page, and both are on by default.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/catalog.dart';
import '../data/store_prefs.dart';
import 'cosmetics.dart';
import 'theme.dart';

class RevealCard extends StatefulWidget {
  const RevealCard({
    super.key,
    required this.scope,
    required this.cardKey,
    required this.item,
    required this.child,
    this.night = false,
    this.label = 'TAP TO REVEAL',
    this.minHeight = 170,
    this.queue,
  });

  /// The store's cards in order, for one-by-one reveal: only the first card
  /// still face down can be opened.
  final List<String>? queue;

  final double minHeight;

  /// Where the reveal is remembered: "<account>:<store>:<day>".
  final String scope;
  final String cardKey;
  final Item item;
  final Widget child;
  /// Night Market look (violet sky) instead of the Daily Store look.
  final bool night;
  final String label;

  @override
  State<RevealCard> createState() => _RevealCardState();
}

class _RevealCardState extends State<RevealCard> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _open() {
    if (_c.isAnimating) return;
    final p = StorePrefs.instance;
    if (p.on('reveal.sound')) SystemSound.play(SystemSoundType.click);
    if (!p.on('reveal.effects')) {
      p.reveal(widget.scope, [widget.cardKey]);
      return;
    }
    _c.forward(from: 0).whenComplete(() {
      p.reveal(widget.scope, [widget.cardKey]);
      if (mounted) _c.reset();
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: StorePrefs.instance,
      builder: (context, _) {
        final p = StorePrefs.instance;
        if (p.isRevealed(widget.scope, widget.cardKey)) return afterglow(widget.item, widget.child, revealed: true);
        final tier = p.on('reveal.hideTier') ? null : widget.item.editionInfo;
        final glow = cardTheme(widget.item, night: widget.night, hideTier: tier == null);
        final q = widget.queue;
        final waiting = p.on('reveal.oneByOne') && q != null && q.takeWhile((k) => k != widget.cardKey).any((k) => !p.isRevealed(widget.scope, k));
        if (waiting) return Opacity(opacity: 0.55, child: IgnorePointer(child: _back(glow, tier?.name ?? '', label: 'NEXT')));
        if (p.revealMode(widget.night ? 'night' : 'daily') == 'scratch') {
          return _Scratch(color: glow, night: widget.night, onDone: () {
            if (p.on('reveal.sound')) SystemSound.play(SystemSoundType.click);
            p.reveal(widget.scope, [widget.cardKey]);
          }, child: widget.child);
        }
        return AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            final t = _c.value;
            // 0 – 0.25: lift; 0.25 – 0.75: half turn; 0.75 – 1: flash and settle.
            final lift = t < 0.25 ? t / 0.25 : (t < 0.75 ? 1.0 : 1 - (t - 0.75) / 0.25);
            final turn = t < 0.25 ? 0.0 : (t < 0.75 ? (t - 0.25) / 0.5 : 1.0);
            final flash = t < 0.6 ? 0.0 : math.sin(((t - 0.6) / 0.4) * math.pi);
            final front = turn > 0.5;
            final angle = front ? (1 - turn) * math.pi : turn * math.pi;
            return Transform.translate(
              offset: Offset(0, -10.0 * lift),
              child: Transform.scale(
              scale: 1 + 0.04 * lift,
              child: Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.0012)
                ..rotateY(angle),
              child: Stack(fit: StackFit.passthrough, children: [
                if (front) widget.child else _back(glow, tier?.name ?? ''),
                if (flash > 0)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(colors: [glow.withValues(alpha: 0.55 * flash), glow.withValues(alpha: 0)]),
                        ),
                      ),
                    ),
                  ),
              ]),
            )));
          },
        );
      },
    );
  }

  Widget _back(Color glow, String tierName, {String? label}) {
    final sky = widget.night ? const [Color(0xFF3A1F5C), Color(0xFF120B22)] : const [Color(0xFF2A1F2E), Color(0xFF0F1419)];
    return GestureDetector(
      onTap: _open,
      child: Container(
        constraints: BoxConstraints(minHeight: widget.minHeight),
        decoration: ShapeDecoration(
          shape: cutShape(cut: 12, side: BorderSide(color: glow.withValues(alpha: 0.8), width: 1.4)),
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: sky),
          shadows: [BoxShadow(color: glow.withValues(alpha: 0.25), blurRadius: 18)],
        ),
        child: Stack(children: [
          // Lanterns / stars along the top, like the game's market sky.
          if (StorePrefs.instance.get<String>('card.flair') != 'none')
            Positioned(
              left: 0, right: 0, top: 10,
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                for (var i = 0; i < 5; i++)
                  Icon(widget.night ? Icons.light : Icons.star_rounded, size: 12, color: const Color(0xFFFFC47A).withValues(alpha: 0.75)),
              ]),
            ),
          if (StorePrefs.instance.get<String>('card.flair') == 'sparkle')
            for (final (x, y, sz) in const [(0.12, 0.35, 14.0), (0.85, 0.3, 10.0), (0.2, 0.78, 9.0), (0.8, 0.72, 13.0), (0.5, 0.9, 8.0)])
              Positioned.fill(
                child: Align(alignment: Alignment(x * 2 - 1, y * 2 - 1), child: Icon(Icons.auto_awesome, size: sz, color: glow.withValues(alpha: 0.8))),
              ),
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 22),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: glow.withValues(alpha: 0.18),
                    border: Border.all(color: glow, width: 2),
                    boxShadow: [BoxShadow(color: glow.withValues(alpha: 0.5), blurRadius: 16)],
                  ),
                  child: Icon(widget.night ? Icons.nightlight_round : Icons.auto_awesome, color: glow, size: 26),
                ),
                const SizedBox(height: 10),
                Text(label ?? widget.label, style: VText.m(10, color: VColors.text, spacing: 1.2)),
                if (tierName.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(tierName.toUpperCase(), style: VText.m(9, color: glow)),
                ],
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

/// The colour of a face-down card: its tier, or the theme picked on the
/// Store Experience page.
Color cardTheme(Item item, {bool night = false, bool hideTier = false}) {
  switch (StorePrefs.instance.get<String>('card.theme')) {
    case 'red':
      return VColors.red;
    case 'violet':
      return VColors.violet;
    case 'gold':
      return VColors.gold;
    case 'teal':
      return const Color(0xFF3CC9B4);
    default:
      return hideTier ? (night ? VColors.violet : VColors.red) : itemColor(item);
  }
}

/// Afterglow: a soft glow in the tier colour around revealed cards ('revealed')
/// or around every store card ('always').
Widget afterglow(Item item, Widget child, {bool revealed = false}) {
  final mode = StorePrefs.instance.get<String>('card.afterglow');
  if (mode == 'off' || (mode == 'revealed' && !revealed)) return child;
  final c = itemColor(item);
  return DecoratedBox(
    decoration: BoxDecoration(boxShadow: [BoxShadow(color: c.withValues(alpha: 0.45), blurRadius: 16, spreadRadius: 1)]),
    child: child,
  );
}

/// "Reveal all" for a store: turns every card over at once.
void revealAll(String scope, Iterable<String> cards) => StorePrefs.instance.reveal(scope, cards);

/// Scratch to reveal: rub the cover off; past half of it the card opens.
class _Scratch extends StatefulWidget {
  const _Scratch({required this.color, required this.night, required this.onDone, required this.child});
  final Color color;
  final bool night;
  final VoidCallback onDone;
  final Widget child;
  @override
  State<_Scratch> createState() => _ScratchState();
}

class _ScratchState extends State<_Scratch> {
  final List<Offset> _points = [];
  final Set<int> _cells = {};
  static const _grid = 12;
  bool _done = false;

  void _rub(Offset p, Size size) {
    if (_done) return;
    setState(() => _points.add(p));
    final cx = (p.dx / size.width * _grid).floor(), cy = (p.dy / size.height * _grid).floor();
    for (var dx = -1; dx <= 1; dx++) {
      for (var dy = -1; dy <= 1; dy++) {
        final x = cx + dx, y = cy + dy;
        if (x >= 0 && y >= 0 && x < _grid && y < _grid) _cells.add(y * _grid + x);
      }
    }
    if (_cells.length >= _grid * _grid * 0.5) {
      _done = true;
      widget.onDone();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      widget.child,
      Positioned.fill(
        child: GestureDetector(
          onPanStart: (d) => _rub(d.localPosition, context.size ?? const Size(200, 200)),
          onPanUpdate: (d) => _rub(d.localPosition, context.size ?? const Size(200, 200)),
          child: CustomPaint(painter: _CoverPainter(_points, widget.color, widget.night)),
        ),
      ),
    ]);
  }
}

class _CoverPainter extends CustomPainter {
  _CoverPainter(this.points, this.color, this.night);
  final List<Offset> points;
  final Color color;
  final bool night;
  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    canvas.saveLayer(r, Paint());
    canvas.drawRect(r, Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: night ? const [Color(0xFF3A1F5C), Color(0xFF120B22)] : [Color.lerp(color, Colors.black, 0.45)!, const Color(0xFF0F1419)],
      ).createShader(r));
    final tp = TextPainter(text: TextSpan(text: 'SCRATCH', style: VText.m(11, color: Colors.white70, spacing: 2)), textDirection: TextDirection.ltr)..layout();
    tp.paint(canvas, Offset((size.width - tp.width) / 2, (size.height - tp.height) / 2));
    final clear = Paint()
      ..blendMode = BlendMode.clear
      ..strokeWidth = 34
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < points.length; i++) {
      canvas.drawCircle(points[i], 17, clear);
      if (i > 0 && (points[i] - points[i - 1]).distance < 60) canvas.drawLine(points[i - 1], points[i], clear);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CoverPainter old) => true;
}
