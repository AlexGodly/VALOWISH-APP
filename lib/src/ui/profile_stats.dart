// VALOWISH 45.0: the numbers under your level in Minigames, also as a tab of
// your profile. One list, so both always show the same ones.
import 'package:flutter/material.dart';

import '../data/json_util.dart';
import '../data/minigames.dart';
import '../data/share_profile.dart';
import '../engine/engine.dart' show fmt;
import 'card_deck.dart' show DeckTitle;
import 'minigames_v29.dart' show LevelRing, levelColor, levelTitle;
import 'profile_parts.dart';
import 'theme.dart';

/// How each number looks; their names and order are in [kProfileStats].
const kStatLook = <String, (IconData, Color)>{
  'level': (Icons.military_tech, VColors.gold),
  'streak': (Icons.local_fire_department, VColors.red),
  'plays': (Icons.sports_esports_outlined, VColors.violet),
  'cards': (Icons.collections_bookmark_outlined, VColors.green),
  'dupes': (Icons.copy_all, VColors.amber),
  'valorant': (Icons.sports_esports, VColors.red),
  'sold': (Icons.sell_outlined, VColors.amber),
  'market': (Icons.storefront_outlined, VColor(0xFF4FB8E8)),
  'bought': (Icons.shopping_bag_outlined, VColors.violet),
  'trades': (Icons.swap_horiz, VColors.green),
  'gamble': (Icons.casino_outlined, VColor(0xFFFF6FB5)),
  'gifts': (Icons.card_giftcard, VColors.gold),
  'giftsIn': (Icons.redeem, VColors.gold),
};

/// Someone's numbers, from the card data their profile sends. A number that
/// isn't in it (hidden, or never counted) is missing.
Map<String, int> profileStats(Map d) {
  int n(Object? v) => (v as num?)?.toInt() ?? 0;
  final out = <String, int>{};
  if (d['xp'] is num) out['level'] = MiniStats.levelFor(n(d['xp']));
  if (d['games'] is Map) out['plays'] = asMap(d['games']).values.fold<int>(0, (a, g) => a + n(asMap(g)['plays']));
  if (d['streak'] is Map) {
    final sk = asMap(d['streak']), at = DateTime.tryParse('${sk['day'] ?? ''}');
    final t = DateTime.now();
    // Yesterday's still counts: today isn't over.
    final gone = at == null ? 9 : DateTime.utc(t.year, t.month, t.day).difference(DateTime.utc(at.year, at.month, at.day)).inDays;
    out['streak'] = gone <= 1 ? n(sk['n']) : 0;
  }
  if (d['cards'] is Map) {
    var one = 0, more = 0;
    for (final v in asMap(d['cards']).values) {
      final c = n(v);
      if (c > 0) one++;
      if (c > 1) more += c - 1;
    }
    out['cards'] = one;
    out['dupes'] = more;
  }
  if (d['counts'] is Map) {
    final c = asMap(d['counts']);
    for (final k in const ['valorant', 'sold', 'market', 'bought', 'trades', 'gamble', 'gifts', 'giftsIn']) {
      out[k] = n(c[k]);
    }
  }
  return out;
}

class ProfileStats extends StatelessWidget {
  const ProfileStats({super.key, required this.data, required this.layout, required this.me, required this.name, this.onEdit});

  /// The card data of a profile.
  final Map data;
  final ProfileLayout layout;
  final bool me;
  final String name;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final all = profileStats(data), show = [for (final k in layout.shownStats) if (all.containsKey(k)) k];
    if (show.isEmpty) {
      return ProfileEmpty(Icons.query_stats, me ? 'You hide every number' : 'No stats to show', me ? 'Bring them back in Edit profile, under Layout.' : '$name keeps them hidden, or hasn\'t played yet.');
    }
    final tiles = [for (final k in show) if (k != 'level') k];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (show.contains('level')) ...[_Level((data['xp'] as num).toInt()), const SizedBox(height: 14)],
      if (tiles.isNotEmpty) ...[
        DeckTitle('NUMBERS', icon: Icons.query_stats, color: VColors.violet, sub: 'From Minigames, cards and trading', trailing: onEdit == null ? null : OutlinedButton.icon(onPressed: onEdit, icon: const Icon(Icons.tune, size: 18), label: const Text('Arrange'))),
        TileGrid([
          for (final k in tiles)
            ProfileTile(kProfileStats.firstWhere((x) => x.$1 == k).$2, ProfileTile.number(k == 'streak' ? '${all[k]} day${all[k] == 1 ? '' : 's'}' : fmt(all[k]!)), icon: kStatLook[k]!.$1, color: kStatLook[k]!.$2),
        ], wide: 4),
      ],
    ]);
  }
}

/// The level, its name and how far the next one is.
class _Level extends StatelessWidget {
  const _Level(this.xp);
  final int xp;
  @override
  Widget build(BuildContext context) {
    final lvl = MiniStats.levelFor(xp), from = MiniStats.xpFor(lvl), to = MiniStats.xpFor(lvl + 1), c = levelColor(lvl);
    final p = to == from ? 0.0 : ((xp - from) / (to - from)).clamp(0.0, 1.0);
    final wide = MediaQuery.sizeOf(context).width >= 760;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: ShapeDecoration(
        shape: cutShape(cut: 16, side: BorderSide(color: c.withValues(alpha: 0.55), width: 1.4)),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.alphaBlend(c.withValues(alpha: 0.18), VColors.panel), VColors.panel]),
      ),
      child: Row(children: [
        LevelRing(level: lvl, progress: p, color: c, size: wide ? 126 : 104),
        SizedBox(width: wide ? 22 : 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(levelTitle(lvl).toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(wide ? 32 : 24, weight: FontWeight.w900)),
            const SizedBox(height: 10),
            Container(
              height: 10,
              alignment: Alignment.centerLeft,
              decoration: BoxDecoration(color: VColors.black.withValues(alpha: 0.4), borderRadius: BorderRadius.circular(6), border: Border.all(color: VColors.line)),
              child: FractionallySizedBox(widthFactor: p.clamp(0.02, 1.0), child: DecoratedBox(decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), gradient: LinearGradient(colors: [c.withValues(alpha: 0.7), c])), child: const SizedBox.expand())),
            ),
            const SizedBox(height: 7),
            Wrap(spacing: 14, runSpacing: 2, children: [
              Text('${fmt(xp)} XP in all', style: VText.b(13, weight: FontWeight.w800)),
              Text('${fmt(to - xp)} to level ${lvl + 1}', style: VText.b(13, color: VColors.muted)),
            ]),
          ]),
        ),
      ]),
    );
  }
}
