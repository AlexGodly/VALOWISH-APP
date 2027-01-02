// VALOWISH 43.0: the special drops admins make (Shop, Drops), and what happens
// when an admin bans a card: owners are paid and told.
import 'dart:async';

import 'package:flutter/material.dart';

import '../data/card_book.dart';
import '../data/card_rules.dart';
import '../data/monthly_packs.dart';
import '../data/tcg_book.dart';
import '../engine/engine.dart' show fmt;
import 'cases_crates.dart' show boxArt;
import 'card_deck.dart' show DeckTitle;
import 'card_shop.dart';
import 'net_image.dart';
import 'pack_rip.dart' show PackCount, PackDetailScreen, PackWrapper;
import 'theme.dart' hide editionColor;
import 'widgets.dart';

String _left(Duration d) => d.inDays > 0 ? '${d.inDays}d ${d.inHours % 24}h' : d.inHours > 0 ? '${d.inHours}h ${d.inMinutes % 60}m' : '${d.inMinutes < 1 ? 1 : d.inMinutes}m';

/// The drops that are on, or coming, as cards to open.
class SpecialDrops extends StatefulWidget {
  const SpecialDrops({super.key});
  @override
  State<SpecialDrops> createState() => _SpecialDropsState();
}

class _SpecialDropsState extends State<SpecialDrops> {
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    // Drops start and end on the minute.
    _clock = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
    for (final d in CardRules.instance.live) {
      TcgBook.instance.ensureCards([for (final c in d.cards) c.id]);
    }
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([CardRules.instance, TcgBook.instance]),
        builder: (context, _) {
          final packs = [for (final d in CardRules.instance.live) if (dropPack(d) case final p?) p];
          if (packs.isEmpty) return const SizedBox.shrink();
          final open = [for (final p in packs) if (p.drop!.live) p];
          return Padding(
            padding: const EdgeInsets.only(bottom: 26),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const DeckTitle('SPECIAL DROPS', icon: Icons.auto_awesome, color: VColors.violet, sub: 'Made by the VALOWISH team, each with its own cards and odds'),
              LayoutBuilder(builder: (context, box) {
                final cols = box.maxWidth >= 1200 ? 3 : box.maxWidth >= 720 ? 2 : 1, w = (box.maxWidth - 12 * (cols - 1)) / cols;
                return Wrap(spacing: 12, runSpacing: 12, children: [for (final p in packs) SizedBox(width: w, child: _tile(context, p, open))]);
              }),
            ]),
          );
        },
      );

  Widget _tile(BuildContext context, MonthlyPack p, List<MonthlyPack> open) {
    final s = AppScope.of(context), book = CardBook(s.data), x = p.drop!, c = Color(p.palette.$2);
    final now = DateTime.now().toUtc(), left = book.dropLeft(x);
    final when = x.soon ? 'Starts in ${_left(x.start!.difference(now))}' : x.end != null ? 'Ends in ${_left(x.end!.difference(now))}' : 'On now';
    final rules = [
      if (!x.duplicates) 'No duplicates',
      if (left != null) left == 0 ? 'No openings left' : '$left opening${left == 1 ? '' : 's'} left',
      if (!x.tokens) 'No tokens',
      p.single ? '1 card each' : '${x.per} cards each',
    ];
    return Opacity(
      opacity: x.soon ? 0.7 : 1,
      child: Material(
        color: VColors.panel,
        shape: cutShape(cut: 14, side: BorderSide(color: c.withValues(alpha: 0.75), width: 1.4)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PackDetailScreen(pack: p, all: x.soon ? const [] : open))),
          child: Ink(
            decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.withValues(alpha: 0.34), VColors.panel, c.withValues(alpha: 0.1)])),
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              SizedBox(
                width: 104,
                height: 132,
                child: Center(
                  child: x.picture.isNotEmpty
                      ? webImage(x.picture, fit: BoxFit.contain, errorBuilder: (_, __, ___) => PackWrapper(pack: p, width: 78, shine: false))
                      : p.kind.isNotEmpty
                          ? boxArt(p, 104)
                          : PackWrapper(pack: p, width: 80, shine: false),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(when, style: VText.b(13, weight: FontWeight.w800, color: x.soon ? VColors.muted : VColors.amber)),
                  const SizedBox(height: 2),
                  Text(x.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.d(22, weight: FontWeight.w900, height: 1.05)),
                  const SizedBox(height: 5),
                  Text(rules.join(', '), maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(12.5, color: VColors.muted)),
                  const SizedBox(height: 10),
                  Row(children: [
                    p.price == 0 ? Text('Free', style: VText.d(18, weight: FontWeight.w900, color: VColors.green)) : CoinAmount(p.price, size: 17, color: book.coins >= p.price ? VColors.gold : VColors.muted),
                    const Spacer(),
                    PackCount(p),
                    const Icon(Icons.chevron_right, size: 20, color: VColors.muted),
                  ]),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// After the admins' rules arrived: banned cards leave the collection for what
/// they are worth, allowed ones come back. Shown once as a message.
Future<void> applyCardRules(BuildContext context, AppScope s) async {
  final book = CardBook(s.data), rules = CardRules.instance;
  final gone = [for (final id in book.cards.keys) if (rules.banned(id)) id];
  if (gone.isNotEmpty) {
    for (final k in const ['skins', ...kAccessoryKinds]) {
      s.catalog.ensure(k);
    }
    await TcgBook.instance.ensureCards(gone);
    // The worth of a VALORANT card needs the catalog.
    if (gone.any((id) => !id.startsWith('tcg:')) && s.catalog.kind('skins').isEmpty) return;
  }
  final (out, back, pay) = book.settleBans(s.catalog);
  if (!context.mounted || (out.isEmpty && back.isEmpty)) return;
  if (out.isNotEmpty) toast(context, '${out.length == 1 ? 'A card of yours was' : '${out.length} of your cards were'} taken out of the game. You got ${fmt(pay)} WishCoins for ${out.length == 1 ? 'it' : 'them'}.');
  if (back.isNotEmpty) toast(context, '${back.length == 1 ? 'A card is' : '${back.length} cards are'} back in the game and in your collection.');
}
