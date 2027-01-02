// VALOWISH 43.1: cards made in Admin, drawn by the app: a frame, two colours,
// a picture, a line under the name, a text and a corner value. Everything is a
// few words in the card itself, so nothing is stored but the picture's link.
import 'package:flutter/material.dart';

import '../data/card_book.dart' show cardRarity;
import '../data/card_rules.dart';
import '../data/catalog.dart';
import 'card_shop.dart' show cardPic;
import 'theme.dart';

const kMadeFrames = [('classic', 'Classic'), ('full', 'Full picture'), ('neon', 'Neon'), ('plain', 'Picture only')];

Color madeColor(Object? h, int or) => Color(0xFF000000 | (int.tryParse('${h ?? ''}'.replaceFirst('#', ''), radix: 16) ?? or));

/// The made card of an item, or null for every other card.
Map? madeBody(Item it) {
  if (!it.id.startsWith('tcg:own-')) return null;
  final b = CardRules.instance.cards[it.id.split(':').last];
  return '${b?['frame'] ?? ''}'.isEmpty ? null : b;
}

class MadeCard extends StatelessWidget {
  const MadeCard(this.body, {super.key, this.rarity = ''});
  MadeCard.of(Item it, this.body, {super.key}) : rarity = cardRarity(it);
  final Map body;
  final String rarity;

  static const _w = 360.0, _h = 500.0;

  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.cover,
        clipBehavior: Clip.hardEdge,
        child: SizedBox(width: _w, height: _h, child: _card()),
      );

  Widget _card() {
    final a = madeColor(body['c1'], 0xFF4655), b = madeColor(body['c2'], 0x12161D), pic = '${body['pic'] ?? ''}';
    final name = '${body['name'] ?? ''}', line = '${body['line'] ?? ''}', text = '${body['text'] ?? ''}', corner = '${body['corner'] ?? ''}';
    final onA = a.computeLuminance() > 0.45 ? Colors.black : Colors.white, onB = b.computeLuminance() > 0.45 ? Colors.black : Colors.white;
    final art = pic.startsWith('http') ? cardPic(pic, fit: BoxFit.cover, missing: ColoredBox(color: b)) : ColoredBox(color: Color.lerp(a, b, 0.6)!);
    final soft = Color.lerp(a, b, 0.35)!;
    Widget value(Color back, Color ink) => corner.isEmpty
        ? const SizedBox.shrink()
        : Container(
            constraints: const BoxConstraints(minWidth: 46),
            height: 46,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: ShapeDecoration(color: back, shape: cutShape(cut: 10, side: BorderSide(color: ink.withValues(alpha: 0.5), width: 1.5))),
            child: Text(corner, maxLines: 1, style: VText.d(25, weight: FontWeight.w900, color: ink, height: 1)),
          );
    Widget title(Color ink, {double size = 27}) => Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(size, weight: FontWeight.w900, color: ink, height: 1.1));
    return switch ('${body['frame']}') {
      'plain' => art,
      'full' => Stack(fit: StackFit.expand, children: [
          art,
          DecoratedBox(decoration: BoxDecoration(border: Border.all(color: a, width: 9))),
          Positioned(right: 20, top: 20, child: value(a, onA)),
          Positioned(
            left: 9,
            right: 9,
            bottom: 9,
            child: Container(
              padding: const EdgeInsets.fromLTRB(18, 60, 18, 16),
              decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [b.withValues(alpha: 0), b.withValues(alpha: 0.9), b], stops: const [0, 0.45, 1])),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                title(onB, size: 32),
                if (line.isNotEmpty) Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(16, weight: FontWeight.w800, color: a)),
                if (text.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 7), child: Text(text, maxLines: 4, overflow: TextOverflow.ellipsis, style: VText.b(15.5, color: onB.withValues(alpha: 0.92)))),
              ]),
            ),
          ),
        ]),
      'neon' => Container(
          color: b,
          padding: const EdgeInsets.all(13),
          child: DecoratedBox(
            decoration: ShapeDecoration(shape: cutShape(cut: 26, side: BorderSide(color: a, width: 3)), shadows: [BoxShadow(color: a.withValues(alpha: 0.75), blurRadius: 22)]),
            child: ClipPath(
              clipper: ShapeBorderClipper(shape: cutShape(cut: 26)),
              child: Stack(fit: StackFit.expand, children: [
                art,
                DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [b.withValues(alpha: 0.72), b.withValues(alpha: 0), b.withValues(alpha: 0), b.withValues(alpha: 0.95)], stops: const [0, 0.2, 0.55, 0.86]))),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text(line.isNotEmpty ? line : rarity, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(16, weight: FontWeight.w800, color: a))),
                      value(b, a),
                    ]),
                    const Spacer(),
                    Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.d(34, weight: FontWeight.w900, color: a, height: 1).copyWith(shadows: [Shadow(color: a, blurRadius: 16)])),
                    if (text.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(text, maxLines: 4, overflow: TextOverflow.ellipsis, style: VText.b(15.5, color: onB))),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      _ => Container(
          decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [a, soft, b])),
          padding: const EdgeInsets.all(15),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              height: 46,
              child: Row(children: [
                Expanded(
                  child: Container(
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: ShapeDecoration(color: b, shape: cutShape(cut: 9)),
                    child: title(onB),
                  ),
                ),
                if (corner.isNotEmpty) ...[const SizedBox(width: 8), value(b, onB)],
              ]),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(border: Border.all(color: b, width: 4)),
                child: art,
              ),
            ),
            if (line.isNotEmpty || text.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.fromLTRB(13, 9, 13, 12),
                constraints: BoxConstraints(minHeight: text.isEmpty ? 0 : 104),
                decoration: ShapeDecoration(color: b.withValues(alpha: 0.94), shape: cutShape(cut: 9)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (line.isNotEmpty) Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(16, weight: FontWeight.w800, color: a.computeLuminance() > 0.12 ? a : onB)),
                  if (text.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(text, maxLines: 5, overflow: TextOverflow.ellipsis, style: VText.b(15, color: onB))),
                ]),
              ),
            ],
          ]),
        ),
    };
  }
}
