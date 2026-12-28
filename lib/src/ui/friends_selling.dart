// VALOWISH 39.1: your friends who sell a card, on its page: buy from them right
// there, sorted by price, a page at a time. The rest of the player market is one
// button away.
import 'package:flutter/material.dart';

import '../data/card_book.dart';
import '../data/catalog.dart' show Item;
import '../data/people.dart';
import '../engine/engine.dart' show fmt;
import 'card_deck.dart' show DeckTitle;
import 'card_market.dart' show buyListing;
import 'card_shop.dart' show CoinAmount;
import 'market_cards.dart';
import 'profile_parts.dart' show ProfileRows;
import 'theme.dart';
import 'widgets.dart';

/// Listings by price; the same price: the oldest listing first.
List<Map<String, dynamic>> byPrice(List<Map<String, dynamic>> l, {bool down = false}) => [...l]..sort((a, b) {
    final p = (a['price'] as num).compareTo(b['price'] as num);
    return p != 0 ? (down ? -p : p) : '${a['at']}'.compareTo('${b['at']}');
  });

class FriendsSelling extends StatefulWidget {
  const FriendsSelling({super.key, required this.item, required this.market, required this.failed, required this.again});
  final Item item;
  final CardMarket? market;
  final bool failed;

  /// Asks the market again (after buying, or when it didn't answer).
  final VoidCallback again;
  @override
  State<FriendsSelling> createState() => _FriendsSellingState();
}

class _FriendsSellingState extends State<FriendsSelling> {
  static const per = 6;
  bool down = false;
  int page = 0;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context), m = widget.market, book = CardBook(s.data);
    final l = byPrice(m?.friends ?? const [], down: down);
    final pages = l.isEmpty ? 1 : (l.length / per).ceil(), at = page.clamp(0, pages - 1);
    final shown = l.skip(at * per).take(per).toList();
    if (shown.isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => People.instance.([for (final x in shown) '${x['seller']}']));
    final others = m == null ? 0 : m.count - l.length - m.listings.where((x) => x['mine'] == true).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DeckTitle('FRIENDS SELLING IT',
          icon: Icons.group_outlined,
          color: kMarketBlue,
          sub: m == null ? (widget.failed ? 'The market didn\'t answer' : 'Asking the market…') : l.isEmpty ? 'None of your friends sells it right now' : '${fmt(l.length)} for sale by your friends',
          trailing: l.length < 2
              ? null
              : OutlinedButton.icon(
                  onPressed: () => setState(() {
                    down = !down;
                    page = 0;
                  }),
                  icon: Icon(down ? Icons.arrow_downward : Icons.arrow_upward, size: 17),
                  label: Text(down ? 'HIGHEST PRICE' : 'LOWEST PRICE'),
                )),
      if (m == null && widget.failed) Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: widget.again, child: const Text('TRY AGAIN'))),
      if (shown.isNotEmpty)
        ProfileRows([
          for (final x in shown)
            Row(children: [
              Expanded(child: SellerPlate('${x['seller']}')),
              const SizedBox(width: 8),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                CoinAmount((x['price'] as num).toInt(), size: 18),
                UsualPrice((x['price'] as num).toInt(), m?.value, short: true, size: 12),
              ]),
              const SizedBox(width: 11),
              SizedBox(
                width: 78,
                height: 40,
                child: FilledButton(
                  style: FilledButton.styleFrom(padding: EdgeInsets.zero, backgroundColor: book.coins >= (x['price'] as num) ? VColors.red : VColors.line),
                  onPressed: () async {
                    if (await buyListing(context, s, x)) widget.again();
                  },
                  child: const Text('BUY'),
                ),
              ),
            ]),
        ]),
      if (pages > 1)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            IconButton(tooltip: 'Page before', onPressed: at == 0 ? null : () => setState(() => page = at - 1), icon: const Icon(Icons.chevron_left)),
            Text('Page ${at + 1} of $pages', style: VText.b(14, weight: FontWeight.w700)),
            IconButton(tooltip: 'Next page', onPressed: at >= pages - 1 ? null : () => setState(() => page = at + 1), icon: const Icon(Icons.chevron_right)),
          ]),
        ),
      const SizedBox(height: 10),
      SizedBox(
        height: 46,
        child: OutlinedButton.icon(
          onPressed: () => searchMarket(context, widget.item),
          icon: const Icon(Icons.search, size: 19),
          label: Text(others > 0 ? 'SEARCH THE MARKET, ${fmt(others)} MORE FOR SALE' : 'SEARCH THE PLAYER MARKET'),
        ),
      ),
    ]);
  }
}
