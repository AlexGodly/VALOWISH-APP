// 24.0.1: every Minigames card, section, game, shop tab and gambling game has
// its own colour from a set of clearly different colours. The colours are
// dealt again each time the app opens and each time you open Minigames, so
// they change, but on one screen no two are ever alike.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'card_shop.dart' show kShopTabIds;
import 'gambling.dart' show kGambleGames;
import 'minigames_screen.dart' show kMiniGames;

/// Clearly different colours, in an order where neighbours contrast.
const kDistinct = <int>[
  0xFFFF4655, // red
  0xFF3D7BFF, // blue
  0xFFFFC23D, // amber
  0xFF2FD18B, // green
  0xFFC84BFF, // purple
  0xFFFF8A1F, // orange
  0xFF4FD8EB, // cyan
  0xFFFF5FB4, // pink
  0xFF9BE15D, // lime
  0xFF7B61FF, // indigo
  0xFFE8E34A, // yellow
  0xFF1FA79A, // teal
  0xFFB5651D, // brown
  0xFF8FA3BF, // slate
  0xFFFF7F6E, // coral
  0xFF00A3FF, // azure
  0xFFD4AF37, // gold
  0xFF5E9C3A, // forest
  0xFFB23A48, // crimson
  0xFF7FFFD4, // mint
  0xFFE0E0E0, // silver
  0xFFA3A847, // olive
  0xFF9B6BFF, // violet
  0xFFFF4FD8, // magenta
];

/// The Minigames home: each card and section by hand, all different.
const _hub = <String, int>{
  'hub:shop': 0xFFFF4655, // red
  'hub:rip': 0xFFFF8A1F, // orange
  'hub:singles': 0xFF3D7BFF, // blue
  'hub:coll': 0xFFFFC23D, // amber
  'hub:earn': 0xFF9BE15D, // lime
  'hub:collectors': 0xFF4FD8EB, // cyan
  'hub:boards': 0xFF7B61FF, // indigo
  'hub:packages': 0xFFFF4FD8, // magenta
  'hub:gamble': 0xFFC84BFF, // purple
  'hub:wheelReel': 0xFF2FD18B, // green
  'hub:market': 0xFFFF5FB4, // pink
  'hub:vault': 0xFF1FA79A, // teal
  'hub:daily': 0xFFFF7F6E, // coral
  'hub:multi': 0xFFE8E34A, // yellow
  'section:Agents': 0xFFB23A48, // crimson
  'section:Maps': 0xFF00A3FF, // azure
  'section:Skins': 0xFFD4AF37, // gold
  'section:Weapons': 0xFF5E9C3A, // forest
  'section:Ranks': 0xFFE0E0E0, // silver
  'section:Words': 0xFF7FFFD4, // mint
  'section:Puzzles': 0xFF9B6BFF, // violet
  'section:Dailies': 0xFFA3A847, // olive
  'section:Board games': 0xFFFFB347, // honey
  'section:Card games': 0xFFE85D75, // rose
  'section:Party games': 0xFF6FD3FF, // sky
  'section:Duels and arcade': 0xFFFF6B35, // ember
  'gamble:tables': 0xFFB5651D, // brown
  'gamble:risk': 0xFFB23A48, // crimson
};

final Map<String, Color> _memo = {};
var _seed = DateTime.now().microsecondsSinceEpoch;

/// Deals new colours (called on app start and whenever Minigames opens).
void reshuffleColors() {
  _seed = DateTime.now().microsecondsSinceEpoch;
  _memo.clear();
}

/// The distinct colours in this visit's order for a group.
List<int> _deck(String group) => [...kDistinct]..shuffle(math.Random(_seed ^ _hash(group)));

List<String> _group(String prefix) => switch (prefix) {
      'game' => [for (final g in kMiniGames) 'game:${g.id}'],
      'shop' => [for (final t in kShopTabIds) 'shop:$t'],
      'gamble' => [for (final g in kGambleGames) 'gamble:${g.id}'],
      _ => const [],
    };

int _hash(String s) {
  var h = 0;
  for (final c in s.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return h;
}

/// Colours past the 24: the same 24 in a darker and a lighter tone.
Color _tone(List<int> deck, int i) {
  final base = Color(deck[i % deck.length]);
  final round = i ~/ kDistinct.length;
  if (round == 0) return base;
  final hsl = HSLColor.fromColor(base);
  // 46.0: each round also leans a bit further round the wheel, so none repeat.
  return hsl.withHue((hsl.hue + (round - 1) * 9) % 360).withSaturation((hsl.saturation + (hsl.saturation < 0.2 ? 0.16 : 0) * round).clamp(0.0, 1.0)).withLightness((hsl.lightness + const [0.0, -0.18, 0.14, -0.1, 0.08, -0.24, 0.2][round % 7]).clamp(0.25, 0.85)).toColor();
}

/// The colour of a Minigames section, card, game, shop tab or gambling game.
Color uniqueColor(String key) => _memo[key] ??= () {
      if (_hub.containsKey(key)) {
        // The home's cards and sections share one deck, so none repeat.
        final i = _hub.keys.toList().indexOf(key);
        return _tone(_deck('hub'), i);
      }
      final prefix = key.split(':').first;
      final l = _group(prefix);
      final i = l.indexOf(key);
      if (i >= 0) return _tone(_deck(prefix), i);
      return _tone(_deck(prefix), _hash(key) % (kDistinct.length * 3));
    }();

/// Every key's colour within its group, for the check that none repeat.
Map<String, Color> allUniqueColors() => {
      for (final k in _hub.keys) 'hub:$k': uniqueColor(k),
      for (final p in const ['game', 'shop', 'gamble'])
        for (final k in _group(p)) k: uniqueColor(k),
    };
