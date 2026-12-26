// 22.0: every Minigames section, card, game, shop tab and gambling game has a
// colour of its own. Colours come from one list of keys, spaced around the
// colour wheel by the golden angle, so no two are alike. A key that isn't in
// the list yet (a new tab or game) still gets its own new colour: it joins the
// end of the list the first time it's drawn.
import 'package:flutter/material.dart';

import 'card_shop.dart' show kShopTabIds;
import 'gambling.dart' show kGambleGames;
import 'minigames_screen.dart' show kMiniGames;

/// Hub cards and sections, in the order they appear.
const kMiniHubKeys = [
  'section:Agents', 'section:Maps', 'section:Skins', 'section:Weapons', 'section:Ranks',
  'hub:shop', 'hub:rip', 'hub:singles', 'hub:coll', 'hub:earn', 'hub:collectors', 'hub:boards',
  'hub:packages', 'hub:gamble', 'hub:wheelReel', 'hub:market', 'hub:vault', 'hub:daily', 'hub:multi',
  'gamble:tables', 'gamble:risk',
];

Map<String, List<String>>? _groups;
final Map<String, Color> _memo = {};

/// Keys by what's shown together: the hub, the games, the shop tabs and the
/// gambling games. Colours are spread evenly around the wheel within each, so
/// things on one screen are never alike, and no colour repeats anywhere.
Map<String, List<String>> _all() => _groups ??= {
      'hub': [...kMiniHubKeys],
      'game': [for (final g in kMiniGames) 'game:${g.id}'],
      'shop': [for (final t in kShopTabIds) 'shop:$t'],
      'gamble': [for (final g in kGambleGames) 'gamble:${g.id}'],
    };

const _offset = {'hub': 0.0, 'game': 4.0, 'shop': 8.0, 'gamble': 12.0};

int _gcd(int a, int b) => b == 0 ? a : _gcd(b, a % b);

Color _colorAt(String group, int i, int n) {
  // Neighbours jump far around the wheel instead of stepping to the next hue.
  var step = n ~/ 2 + 1;
  while (n > 1 && _gcd(step, n) != 1) {
    step++;
  }
  final pos = n <= 1 ? 0 : (i * step) % n;
  final hue = ((_offset[group] ?? 16.0) + pos * 360 / n) % 360;
  // Each group has its own lightness too, so no colour can repeat across groups.
  final base = const {'hub': 0.58, 'game': 0.6, 'shop': 0.62, 'gamble': 0.56}[group] ?? 0.64;
  final light = i.isEven ? base : base + 0.08;
  final sat = i.isEven ? 0.85 : 0.72;
  return HSLColor.fromAHSL(1, hue, sat, light).toColor();
}

/// The colour of a Minigames section, card, game, shop tab or gambling game.
Color uniqueColor(String key) {
  final hit = _memo[key];
  if (hit != null) return hit;
  final groups = _all();
  var group = '';
  for (final e in groups.entries) {
    if (e.value.contains(key)) group = e.key;
  }
  if (group.isEmpty) {
    // Something new: it joins its group (by its prefix) with a colour of its own.
    final prefix = key.split(':').first;
    group = switch (prefix) { 'game' => 'game', 'shop' => 'shop', 'gamble' => 'gamble', _ => 'hub' };
    groups[group]!.add(key);
    _memo.clear();
  }
  final l = groups[group]!;
  return _memo[key] = _colorAt(group, l.indexOf(key), l.length);
}

/// Every key's colour, for the check that none repeat.
Map<String, Color> allUniqueColors() => {for (final l in _all().values) for (final k in l) k: uniqueColor(k)};
