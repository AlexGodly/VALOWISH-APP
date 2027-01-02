// VALOWISH 43.1: how a card's picture sits in its frame, the same everywhere:
// moved, zoomed and turned the way an admin set it, in an upright or a sideways
// frame. Cards whose own picture lies on its side (some Arkham Horror cards)
// get a sideways frame by themselves, once their picture has been seen.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/card_rules.dart';
import '../data/catalog.dart';
import '../data/store_prefs.dart';
import '../data/tcg_book.dart';

class CardSides extends ChangeNotifier {
  CardSides._();
  static final CardSides instance = CardSides._();
  static const _key = 'cards.sideways';

  /// Width through height of the pictures seen since the app started.
  final Map<String, double> _shape = {};
  Set<String>? _side;
  Set<String> get _sides => _side ??= {for (final x in StorePrefs.instance.get<String>(_key).split('|')) if (x.isNotEmpty) x};

  /// Only whole cards are turned: not items (CS2, Fortnite), anime portraits or
  /// VALOWISH's own cards, which have a frame of their own.
  static bool whole(Item it) {
    final g = tcgGameOf(it.id);
    return g.isNotEmpty && g != 'cs2skins' && g != 'fortnitecosmetics' && g != 'marvelsnap' && !g.startsWith('ani-') && !g.startsWith('own-');
  }

  double? shape(String id) => _shape[id];

  void saw(Item it, double shape) {
    if (_shape[it.id] == shape) return;
    final first = !_shape.containsKey(it.id);
    if (_shape.length > 4000) _shape.clear();
    _shape[it.id] = shape;
    final side = shape > 1.15 && whole(it);
    if (side == _sides.contains(it.id)) {
      // The picture editor moves by the picture's real size.
      if (first && listening) WidgetsBinding.instance.addPostFrameCallback((_) => notifyListeners());
      return;
    }
    side ? _sides.add(it.id) : _sides.remove(it.id);
    StorePrefs.instance.put(_key, _sides.take(3000).join('|'));
    WidgetsBinding.instance.addPostFrameCallback((_) => notifyListeners());
  }

  /// The editor is open.
  bool listening = false;

  /// Whether a card's frame lies on its side: what an admin chose, or the
  /// picture's own shape (turned upright again by a quarter turn).
  bool sideways(Item it, [CardCrop? crop]) {
    final c = crop ?? CardRules.instance.crop(it.id);
    return c?.side ?? (_sides.contains(it.id) != (c != null && c.turn.isOdd));
  }
}

/// Learns a picture's shape when it is drawn.
ImageFrameBuilder learnShape(Item it, [Widget Function(double shape, Widget picture)? place]) => (context, child, frame, sync) {
      var w = child;
      while (w is Semantics && w.child != null) {
        w = w.child!;
      }
      final img = w is RawImage ? w.image : null;
      if (img == null || img.height == 0) return place == null ? child : const SizedBox.expand();
      final shape = img.width / img.height;
      CardSides.instance.saw(it, shape);
      return place == null ? child : place(shape, child);
    };

/// How far a picture can be moved past its edges, as a part of the frame.
const _spare = 0.3;

/// The picture's size in a [box], filling it, before the zoom. [shape] is null
/// for art that already fits.
Size _filled(Size box, double? shape, int turn) {
  if (shape == null) return box;
  final s = turn.isOdd ? 1 / shape : shape;
  return s > box.width / box.height ? Size(box.height * s, box.height) : Size(box.width, box.width / s);
}

/// How many pixels [CardCrop.x] and y 1 move the picture.
Offset cropReach(Size box, double? shape, CardCrop c) {
  final f = _filled(box, shape, c.turn);
  return Offset(math.max(0, (f.width * c.zoom - box.width) / 2) + box.width * _spare, math.max(0, (f.height * c.zoom - box.height) / 2) + box.height * _spare);
}

/// A picture placed in its frame by [c]. [shape]: a picture known to be that
/// wide, which then fills the frame whole; null: art that fits by itself.
Widget placed(CardCrop c, Widget child, {double? shape}) => LayoutBuilder(builder: (context, b) {
      final box = b.biggest;
      if (!box.isFinite || box.isEmpty) return child;
      final f = _filled(box, shape, c.turn), r = cropReach(box, shape, c);
      return ClipRect(
        child: OverflowBox(
          minWidth: 0,
          minHeight: 0,
          maxWidth: double.infinity,
          maxHeight: double.infinity,
          child: Transform.translate(
            offset: Offset(-c.x * r.dx, -c.y * r.dy),
            child: SizedBox(width: f.width * c.zoom, height: f.height * c.zoom, child: RotatedBox(quarterTurns: c.turn, child: child)),
          ),
        ),
      );
    });
