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

List<String>? _keys;
final Map<String, Color> _memo = {};

List<String> _all() => _keys ??= [
      ...kMiniHubKeys,
      for (final g in kMiniGames) 'game:${g.id}',
      for (final t in kShopTabIds) 'shop:$t',
      for (final g in kGambleGames) 'gamble:${g.id}',
    ];

Color _colorAt(int i) {
  final hue = (i * 137.50776) % 360;
  // Three tones so close hues still read apart.
  const light = [0.6, 0.7, 0.52];
  const sat = [0.82, 0.7, 0.9];
  return HSLColor.fromAHSL(1, hue, sat[i % 3], light[(i ~/ 3) % 3]).toColor();
}

/// The colour of a Minigames section, card, game, shop tab or gambling game.
Color uniqueColor(String key) => _memo.putIfAbsent(key, () {
      final keys = _all();
      var i = keys.indexOf(key);
      if (i < 0) {
        keys.add(key);
        i = keys.length - 1;
      }
      return _colorAt(i);
    });

/// Every key's colour, for the check that none repeat.
Map<String, Color> allUniqueColors() => {for (final k in _all()) k: uniqueColor(k)};
