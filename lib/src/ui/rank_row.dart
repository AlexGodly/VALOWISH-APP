// One ranked skin on a line, as used by the Priority list and the Priority
// plan: the full position number, the full skin name (wraps, never cut), the
// full edition name and the full price.
import 'package:flutter/material.dart';

import '../data/catalog.dart';
import 'theme.dart';
import 'widgets.dart';
import 'net_image.dart';

class RankRow extends StatelessWidget {
  const RankRow({
    super.key,
    required this.rank,
    required this.item,
    required this.price,
    this.accent,
    this.highlight = false,
    this.extra = '',
    this.onTap,
    this.onLongPress,
    this.onRankTap,
    this.trailing = const [],
  });
  final int rank;
  final Item item;
  final String price;
  final Color? accent;
  final bool highlight;
  final String extra;
  final VoidCallback? onTap, onLongPress, onRankTap;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final e = item.editionInfo;
    final edition = e == null ? (item.edition.isEmpty ? '' : item.edition) : '${e.name} Edition';
    final rankText = Text('#$rank', softWrap: false, style: VText.d(16, color: VColors.red, weight: FontWeight.w900));
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      onSecondaryTap: onLongPress,
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 6, 6, 6),
        decoration: BoxDecoration(
          color: highlight ? VColors.red.withValues(alpha: 0.14) : VColors.panel,
          border: Border(left: BorderSide(color: accent ?? (e == null ? VColors.line : Color(e.color)), width: 3)),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 40),
            child: onRankTap == null ? rankText : InkWell(onTap: onRankTap, child: rankText),
          ),
          const SizedBox(width: 6),
          SizedBox(width: 64, height: 28, child: Art(item, height: 28)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(item.name, softWrap: true, style: VText.b(14, weight: FontWeight.w700)),
              const SizedBox(height: 2),
              Wrap(spacing: 10, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
                if (edition.isNotEmpty)
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    if (e != null && e.icon.isNotEmpty) ...[
                      webImage(e.icon, width: 13, height: 13, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                      const SizedBox(width: 4),
                    ],
                    Text(edition.toUpperCase(), style: VText.m(10, color: e == null ? VColors.muted : Color(e.color))),
                  ]),
                if (extra.isNotEmpty) Text(extra.toUpperCase(), style: VText.m(10)),
                Text(price, style: VText.m(11, color: VColors.gold)),
              ]),
            ]),
          ),
          ...trailing,
        ]),
      ),
    );
  }
}
