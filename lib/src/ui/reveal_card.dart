// Click to reveal: store cards start face down and turn over when tapped, like
// the game's Night Market (a lift, a half turn, a flash in the tier colour).
// Used by the Daily Store and the Night Market; each store has its own switch
// on the Store Experience page, and both are on by default.
import 'dart:math' as math;

import 'package:flutter/material.dart';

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
  });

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
        if (p.isRevealed(widget.scope, widget.cardKey)) return widget.child;
        final tier = p.on('reveal.hideTier') ? null : widget.item.editionInfo;
        final glow = tier == null ? (widget.night ? VColors.violet : VColors.red) : itemColor(widget.item);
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

  Widget _back(Color glow, String tierName) {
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
          Positioned(
            left: 0, right: 0, top: 10,
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              for (var i = 0; i < 5; i++)
                Icon(widget.night ? Icons.light : Icons.star_rounded, size: 12, color: const Color(0xFFFFC47A).withValues(alpha: 0.75)),
            ]),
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
                Text(widget.label, style: VText.m(10, color: VColors.text, spacing: 1.2)),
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

/// "Reveal all" for a store: turns every card over at once.
void revealAll(String scope, Iterable<String> cards) => StorePrefs.instance.reveal(scope, cards);
