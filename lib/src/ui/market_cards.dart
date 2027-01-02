// VALOWISH 39.0: cards on the player market: who sells them (picture, name and
// badge, a tap opens their profile), what they usually sell for, and what you
// can do with a card anywhere when you hold or right click it.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/card_rules.dart';
import '../data/card_book.dart';
import '../data/catalog.dart' show Item;
import '../data/json_util.dart';
import '../data/monthly_packs.dart' show PackRarity;
import '../data/people.dart';
import '../data/store_prefs.dart';
import '../data/tcg_book.dart';
import '../data/vw_friends.dart';
import 'card_shape.dart';
import 'made_card.dart';
import 'card_market.dart';
import 'market_tab.dart' show MarketTab;
import 'card_shop.dart';
import 'collectors.dart' show collectorPic;
import 'friends_with.dart' show FriendsWithCard;
import 'pack_rip.dart' show showCard3D;
import 'person.dart' show openPerson;
import 'profile_page.dart' show loadProfile;
import 'profile_parts.dart' show ItemArt;
import 'theme.dart';
import 'vw_badges.dart' show badgeChip;
import 'widgets.dart';

const kMarketBlue = VColor(0xFF4FB8E8);

/// What the market knows about one card. Asked when a card page opens, kept for
/// a minute.
class CardMarket {
  CardMarket(Map j)
      : count = (j['n'] as num?)?.toInt() ?? 0,
        value = (j['value'] as num?)?.toInt(),
        listings = [for (final x in asList(j['listings'])) if (x is Map) Map<String, dynamic>.from(x)],
        friends = [for (final x in asList(j['friends'])) if (x is Map) Map<String, dynamic>.from(x)],
        sales = [
          for (final x in asList(j['sales']))
            if (x is Map && x['p'] is num) (price: (x['p'] as num).toInt(), at: DateTime.tryParse('${x['at']}')?.toLocal() ?? DateTime.now()),
        ];
  final int count;
  final int? value;
  final List<Map<String, dynamic>> listings;

  /// 39.1: your friends' listings of it, cheapest first.
  final List<Map<String, dynamic>> friends;
  final List<({int price, DateTime at})> sales;

  static final Map<String, (Future<CardMarket>, DateTime)> _known = {};

  /// Tests answer for the server here.
  @visibleForTesting
  static Future<Map> Function(String id)? ask;

  static Future<CardMarket> of(String id, {bool fresh = false}) {
    final k = _known[id];
    if (!fresh && k != null && DateTime.now().difference(k.$2).inSeconds < 60) return k.$1;
    if (_known.length > 200) _known.clear();
    final f = () async {
      final m = CardMarket(asMap(ask != null ? await ask!(id) : await Supabase.instance.client.rpc('vw_market_card', params: {'c': id})));
      return m;
    }();
    _known[id] = (f, DateTime.now());
    f.then((_) {}, onError: (_) {
      _known.remove(id);
    });
    return f;
  }
}

/// How far a price is from what a card usually sells for: -20 is 20% below.
int? offUsual(int price, int? value) => value == null || value <= 0 ? null : ((price - value) / value * 100).round();

/// "20% below usual" in its color. Nothing when nobody knows.
class UsualPrice extends StatelessWidget {
  const UsualPrice(this.price, this.value, {super.key, this.size = 12.5, this.short = false});
  final int price;
  final int? value;
  final double size;
  final bool short;
  @override
  Widget build(BuildContext context) {
    final p = offUsual(price, value);
    if (p == null) return const SizedBox.shrink();
    final c = p < 0 ? VColors.green : p == 0 ? VColors.muted : VColors.amber;
    final t = p == 0 ? (short ? 'Usual price' : 'At its usual price') : '${p.abs()}% ${p < 0 ? 'below' : 'above'}${short ? '' : ' its usual price'}';
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(p < 0 ? Icons.south_east : p == 0 ? Icons.drag_handle : Icons.north_east, size: size + 1.5, color: c),
      const SizedBox(width: 4),
      Flexible(child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(size, weight: FontWeight.w700, color: c))),
    ]);
  }
}

/// A person's picture that opens their profile.
class PersonPic extends StatelessWidget {
  const PersonPic(this.username, {super.key, this.size = 34, this.border, this.tap = true});
  final String username;
  final double size;
  final Color? border;
  final bool tap;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([People.instance, TcgBook.instance]),
        builder: (context, _) {
          final pic = collectorPic(AppScope.of(context), People.instance.pfp(username), size: size, border: border);
          return tap ? InkWell(onTap: () => openPerson(context, username), child: Tooltip(message: nameOf(username), child: pic)) : pic;
        },
      );
}

/// Who sells a card: their picture, name and badge. A tap opens their profile.
class SellerPlate extends StatelessWidget {
  const SellerPlate(this.username, {super.key, this.mine = false, this.label = '', this.big = false});
  final String username, label;
  final bool mine, big;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([People.instance, TcgBook.instance]),
        builder: (context, _) {
          final badge = mine ? '' : People.instance.badge(username);
          return Material(
            color: big ? VColors.panel2 : Colors.transparent,
            shape: big ? cutShape(cut: 9, side: BorderSide(color: kMarketBlue.withValues(alpha: 0.45))) : cutShape(cut: 6),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: mine ? null : () => openPerson(context, username, tab: big ? '' : 'cards'),
              child: Padding(
                padding: big ? const EdgeInsets.all(11) : const EdgeInsets.fromLTRB(8, 7, 5, 6),
                child: Row(children: [
                  collectorPic(AppScope.of(context), People.instance.pfp(username), size: big ? 48 : 30, border: mine ? VColors.gold : kMarketBlue),
                  SizedBox(width: big ? 12 : 8),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      if (label.isNotEmpty) Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, color: VColors.muted, weight: FontWeight.w600)),
                      Text(mine ? 'You' : nameOf(username), maxLines: 1, overflow: TextOverflow.ellipsis, style: big ? VText.d(19, weight: FontWeight.w900) : VText.b(13, weight: FontWeight.w800)),
                      if (badge.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: SizedBox(height: big ? 20 : 16, child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: IgnorePointer(child: badgeChip(badge, compact: true)))),
                        ),
                    ]),
                  ),
                  if (!mine) Icon(Icons.chevron_right, size: big ? 22 : 17, color: VColors.muted),
                ]),
              ),
            ),
          );
        },
      );
}

/// A card's picture alone, for lists.
class CardThumb extends StatelessWidget {
  const CardThumb(this.it, {super.key, this.width = 46});
  final Item it;
  final double width;
  @override
  Widget build(BuildContext context) => it.kind.startsWith('tcg:') || CardRules.instance.crop(it.id) != null
      ? ListenableBuilder(listenable: CardSides.instance, builder: (context, _) => _thumb(CardSides.instance.sideways(it)))
      : _thumb(false);

  Widget _thumb(bool side) {
    final t = Container(
        width: width,
        height: side ? width * 0.72 : width / 0.72,
        clipBehavior: Clip.antiAlias,
        decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 5, side: BorderSide(color: cardColor(it).withValues(alpha: 0.7)))),
        child: cropped(
          it,
          madeBody(it) != null
              ? MadeCard.of(it, madeBody(it)!)
              : it.kind.startsWith('tcg:')
              ? (it.icon.isEmpty && it.small.isEmpty ? DrawnCard(it) : cardPic(it.small.isNotEmpty ? it.small : it.icon, fit: BoxFit.cover, missing: DrawnCard(it), frame: learnShape(it)))
              : Padding(padding: EdgeInsets.all(it.kind == 'playercards' ? 0 : 3), child: ItemArt(it)),
          picture: CardSides.whole(it) && it.icon.isNotEmpty ? (f) => cardPic(it.small.isNotEmpty ? it.small : it.icon, fit: BoxFit.fill, missing: DrawnCard(it), frame: f) : null,
        ),
      );
    return side ? SizedBox(width: width, height: width / 0.72, child: Center(child: t)) : t;
  }
}

/// Cards in columns of about [card] wide, each with [extra] pixels under it.
class CardColumns extends StatelessWidget {
  const CardColumns(this.children, {super.key, required this.card, this.extra = 0, this.min = 2});
  final List<Widget> children;
  final double card, extra;
  final int min;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final n = ((box.maxWidth + 12) / (card * cardScale(context) + 12)).floor(), cols = n < min ? min : n;
        final w = (box.maxWidth - 12 * (cols - 1)) / cols;
        return GridView.builder(
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, crossAxisSpacing: 12, mainAxisSpacing: 14, mainAxisExtent: w / 0.72 + extra),
          itemCount: children.length,
          itemBuilder: (_, i) => children[i],
        );
      });
}

/// How big market cards are, remembered.
double marketCardSize() => switch (StorePrefs.instance.get<String>('market.size')) { 's' => 150.0, 'l' => 262.0, _ => 196.0 };

/// Room under a market card for its seller and price.
const kListingExtra = 112.0;

/// One card for sale: the card, who sells it, and its price to buy it.
Widget listingCard(BuildContext context, AppScope s, Map l, VoidCallback changed, {bool showSeller = true}) {
  final it = cardItem(s.catalog, '${l['card']}');
  final book = CardBook(s.data);
  final price = (l['price'] as num?)?.toInt() ?? 0;
  final value = (l['value'] as num?)?.toInt();
  final mine = l['mine'] == true;
  final seller = '${l['seller'] ?? ''}';
  final off = offUsual(price, value);
  Future<void> buy() async {
    if (await buyListing(context, s, l)) changed();
  }

  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Expanded(
      child: Stack(fit: StackFit.expand, children: [
        CollectCard(
          item: it,
          big: true,
          count: book.count(it.id),
          seller: mine ? '' : seller,
          onTap: () => openCardViewer(context, [it], 0,
              listing: l,
              buyOf: mine
                  ? null
                  : (_) => (
                        price: price,
                        where: '',
                        done: false,
                        doneLabel: 'BOUGHT',
                        label: 'Buy',
                        buy: () async {
                          if (await buyListing(context, s, l)) {
                            changed();
                            if (context.mounted) Navigator.of(context).maybePop();
                          }
                        },
                      )),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: 26,
          child: IgnorePointer(
            child: Row(children: [
              if (!book.has(it.id)) _Tag('NEW', VColors.green),
              const Spacer(),
              if (off != null && off < 0) _Tag('−${off.abs()}%', VColors.green),
            ]),
          ),
        ),
      ]),
    ),
    const SizedBox(height: 6),
    if (showSeller) SizedBox(height: 58, child: SellerPlate(seller, mine: mine)) else SizedBox(height: 58, child: Center(child: UsualPrice(price, value, short: true))),
    SizedBox(
      height: 44,
      child: mine
          ? OutlinedButton(
              style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)),
              onPressed: () async {
                if (await cancelListing(context, s, l)) changed();
              },
              child: FittedBox(child: Row(mainAxisSize: MainAxisSize.min, children: [CoinAmount(price, size: 14), const SizedBox(width: 9), const Text('Take back')])),
            )
          : FilledButton(
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8), backgroundColor: book.coins >= price ? VColors.red : VColors.line),
              onPressed: buy,
              child: FittedBox(child: Row(mainAxisSize: MainAxisSize.min, children: [CoinAmount(price, size: 17, color: Colors.white), const SizedBox(width: 9), Text('Buy', style: VText.d(15, weight: FontWeight.w900, color: Colors.white))])),
            ),
    ),
  ]);
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, this.color);
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 7),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: ShapeDecoration(color: color, shape: cutShape(cut: 4)),
        child: Text(text, style: VText.d(13, weight: FontWeight.w900, color: Colors.black)),
      );
}

// ---------------------------------------------------------------- what you can do

/// One thing to do with a card.
typedef CardAction = ({String id, IconData icon, String label, VoidCallback run});

/// Everything you can do with a card, the same on its page and in its menu.
List<CardAction> cardActions(BuildContext context, AppScope s, Item it) {
  final has = CardBook(s.data).has(it.id), market = marketReady(s);
  return [
    if (has) (id: 'sell', icon: Icons.sell_outlined, label: 'Sell on the market', run: () => listCard(context, s, it)),
    if (has && market) (id: 'trade', icon: Icons.swap_horiz, label: 'Add to a trade', run: () => tradeCard(context, s, it)),
    if (has && market) (id: 'gift', icon: Icons.card_giftcard, label: 'Send as a gift', run: () => giftCard(context, s, it)),
    if (market) (id: 'market', icon: Icons.search, label: 'Search in the market', run: () => searchMarket(context, it)),
    (id: '3d', icon: Icons.view_in_ar, label: 'View in 3D', run: () => showCard3D(context, it, PackRarity(cardRarity(it), cardColor(it).toARGB32(), cardRarity(it).toLowerCase().contains('common') ? 0 : 2))),
  ];
}

/// The market, looking for this card.
Future<void> searchMarket(BuildContext context, Item it) => Navigator.of(context).push(MaterialPageRoute(
      settings: const RouteSettings(name: 'Market search'),
      builder: (_) => Scaffold(appBar: AppBar(title: const Text('Player market')), body: MarketTab(search: it.name)),
    ));

/// Hold (phones) or right click (computers): what to do with a card. [at]: where
/// the mouse was, for a menu right there; a sheet from the bottom without it.
Future<void> showCardMenu(BuildContext context, Item it, {Offset? at, String seller = '', VoidCallback? open, List<CardAction> extra = const []}) async {
  final s = AppScope.of(context);
  final n = CardBook(s.data).count(it.id);
  final all = <CardAction>[
    ...extra,
    if (open != null) (id: 'open', icon: Icons.open_in_full, label: 'Open its page', run: open),
    ...cardActions(context, s, it),
    if (seller.isNotEmpty) (id: 'seller', icon: Icons.person_outline, label: 'Profile of ${nameOf(seller)}', run: () => openPerson(context, seller)),
  ];
  Widget row(CardAction a) => Row(children: [Icon(a.icon, size: 20, color: VColors.red), const SizedBox(width: 13), Expanded(child: Text(a.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(15, weight: FontWeight.w700)))]);
  if (at != null) {
    final box = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final p = box.globalToLocal(at);
    final i = await showMenu<int>(
      context: context,
      position: RelativeRect.fromLTRB(p.dx, p.dy, box.size.width - p.dx, box.size.height - p.dy),
      constraints: const BoxConstraints(minWidth: 236, maxWidth: 300),
      items: [for (final (i, a) in all.indexed) PopupMenuItem(value: i, height: 44, child: row(a))],
    );
    if (i != null && context.mounted) all[i].run();
    return;
  }
  final a = await showModalBottomSheet<CardAction>(
    context: context,
    isScrollControlled: true,
    constraints: BoxConstraints(maxWidth: 560, maxHeight: MediaQuery.sizeOf(context).height * 0.86),
    builder: (c) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            CardThumb(it, width: 58),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(it.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.d(22, weight: FontWeight.w900)),
                Text([cardRarity(it), n == 0 ? 'not in your collection' : 'you have $n'].join(', '), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13.5, color: VColors.muted)),
              ]),
            ),
          ]),
          const SizedBox(height: 10),
          for (final a in all) InkWell(onTap: () => Navigator.pop(c, a), child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 14), child: row(a))),
        ]),
      ),
    ),
  );
  if (a != null && context.mounted) a.run();
}

/// Which friend? Null when you change your mind. 40.0: with a search, and who
/// already has [item].
Future<String?> pickFriend(BuildContext context, {required String title, Item? item}) {
  VwFriends.instance.load();
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    constraints: BoxConstraints(maxWidth: 560, maxHeight: MediaQuery.sizeOf(context).height * 0.86),
    builder: (_) => _PickFriend(title: title, item: item),
  );
}

class _PickFriend extends StatefulWidget {
  const _PickFriend({required this.title, this.item});
  final String title;
  final Item? item;
  @override
  State<_PickFriend> createState() => _PickFriendState();
}

class _PickFriendState extends State<_PickFriend> {
  String q = '';
  Map<String, int>? has;

  @override
  void initState() {
    super.initState();
    if (widget.item != null) {
      FriendsWithCard.of(widget.item!.id).then((l) {
        if (mounted) setState(() => has = {for (final x in l) x.user: x.count});
      }, onError: (_) {});
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: ListenableBuilder(
            listenable: Listenable.merge([VwFriends.instance, People.instance]),
            builder: (context, _) {
              final f = VwFriends.instance, ql = q.trim().toLowerCase().replaceFirst('@', '');
              final l = [for (final x in f.friends) if (ql.isEmpty || '${x['username']}'.contains(ql) || nameOf(x['username']).toLowerCase().contains(ql)) '${x['username']}'];
              return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Padding(padding: const EdgeInsets.fromLTRB(16, 18, 16, 10), child: Text(widget.title, style: VText.d(24, weight: FontWeight.w900))),
                if (f.friends.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 9),
                    child: TextField(onChanged: (v) => setState(() => q = v), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search your friends', isDense: true)),
                  ),
                if (!f.loaded && f.error == null)
                  const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()))
                else if (f.friends.isEmpty)
                  Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 20), child: Muted(f.error ?? 'Add friends in the VALOWISH tab first. You can also trade and gift from anyone\'s profile.', size: 14))
                else if (l.isEmpty)
                  const Padding(padding: EdgeInsets.all(24), child: Center(child: EmptyPlate('No friend has that name.')))
                else
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      itemCount: l.length,
                      itemBuilder: (context, i) {
                        final n = has?[l[i]] ?? 0;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 7),
                          child: Material(
                            color: VColors.panel,
                            shape: cutShape(cut: 9, side: const BorderSide(color: VColors.line)),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () => Navigator.pop(context, l[i]),
                              child: Padding(
                                padding: const EdgeInsets.all(10),
                                child: Row(children: [
                                  PersonPic(l[i], size: 42, tap: false),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Text(nameOf(l[i]), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(18, weight: FontWeight.w900)),
                                      if (has != null) Text(n == 0 ? 'Doesn\'t show it in their cards' : 'Has $n already', style: VText.b(13, color: n == 0 ? VColors.muted : VColors.gold)),
                                    ]),
                                  ),
                                  const Icon(Icons.chevron_right, color: VColors.muted),
                                ]),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ]);
            },
          ),
        ),
      );
}

Future<void> giftCard(BuildContext context, AppScope s, Item it, {String who = ''}) async {
  final u = who.isNotEmpty ? who : await pickFriend(context, title: 'Who gets ${it.name}?', item: it);
  if (u != null && context.mounted) await openGift(context, u, pfp: People.instance.pfp(u), cards: [it.id]);
}

/// Opens a trade with this card on your side. Their cards come from their
/// profile, so you can ask for something back.
Future<void> tradeCard(BuildContext context, AppScope s, Item it, {String who = '', bool want = false}) async {
  final u = who.isNotEmpty ? who : await pickFriend(context, title: 'Trade ${it.name} with who?', item: it);
  if (u == null || !context.mounted) return;
  var theirs = <String, int>{};
  try {
    final p = await loadProfile(u);
    theirs = {for (final e in asMap(asMap(p?['cards'])['cards']).entries) e.key: (e.value as num?)?.toInt() ?? 0}..removeWhere((k, v) => v <= 0);
  } catch (_) {}
  if (context.mounted) await openTradeOffer(context, u, theirs, pfp: People.instance.pfp(u), give: want ? const [] : [it.id], want: want ? [it.id] : const []);
}
